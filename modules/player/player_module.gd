extends Node
## Owns the players. The server spawns one per peer through a MultiplayerSpawner, which
## replicates them to every client; each instance then wires input, camera and first-person
## view to its own player only. Solo is the same path with this instance as peer 1.
## Also parks a player while they drive (the car module decides) and rescues anyone who
## falls out of the world.

const SCENE := "res://modules/player/scenes/player.tscn"
## How far down a held player looks for ground before letting go.
const GROUND_PROBE := 40.0
## Random spots near the spawn tried before falling back to the rings round it.
const NEAR_SPAWN_TRIES := 8

var _spawner := MultiplayerSpawner.new()
var _players: Dictionary[int, PlayerController] = {}
var _spawn := Vector3.ZERO
var _kill_y := -INF
## How far under the untouched ground (digging can't go this deep) counts as fallen through.
var _rescue_depth := INF
var _world_ready := false
## Server: players held still until there is ground under them -> seconds left to wait.
var _holding: Dictionary = {}
## Server: dead player -> seconds until they come back.
var _respawn_in: Dictionary = {}
var _rng := RandomNumberGenerator.new()
## Server: how far apart players who join together start; -1 until read.
var _spacing := -1.0
## Server: player -> seconds until they may go back to the spawn again.
var _back_cooldown: Dictionary = {}

## Kept loaded: Godot's resource cache lets go of a scene once nothing holds it, and loading
## a generated scene again from text costs tens of milliseconds per spawn.
var _packed_scene: PackedScene


func _scene() -> PackedScene:
	if _packed_scene == null:
		_packed_scene = load(SCENE)
	return _packed_scene


func _ready() -> void:
	_spawner.name = "Spawner"
	_spawner.spawn_path = NodePath("..")
	_spawner.spawn_function = _spawn_player
	add_child(_spawner)
	EventBus.subscribe(&"world.ready", _on_world_ready)
	EventBus.subscribe(&"car.entered", _on_car_entered)
	EventBus.subscribe(&"car.exited", _on_car_exited)
	EventBus.subscribe(&"player.died", _on_player_died)
	EventBus.subscribe(&"player.respawned", _on_player_respawned)
	EventBus.subscribe(&"session.back_to_spawn", _on_back_to_spawn_asked)
	EventBus.subscribe(&"admin.teleport", _on_admin_teleport)
	EventBus.subscribe(&"player.move_requested", _on_admin_teleport)
	EventBus.subscribe(&"settings.changed", _on_settings_changed)
	Net.peer_joined.connect(_on_peer_joined)
	Net.peer_left.connect(_on_peer_left)


func _exit_tree() -> void:
	EventBus.unsubscribe(&"world.ready", _on_world_ready)
	EventBus.unsubscribe(&"car.entered", _on_car_entered)
	EventBus.unsubscribe(&"car.exited", _on_car_exited)
	EventBus.unsubscribe(&"player.died", _on_player_died)
	EventBus.unsubscribe(&"player.respawned", _on_player_respawned)
	EventBus.unsubscribe(&"session.back_to_spawn", _on_back_to_spawn_asked)
	EventBus.unsubscribe(&"admin.teleport", _on_admin_teleport)
	EventBus.unsubscribe(&"player.move_requested", _on_admin_teleport)
	EventBus.unsubscribe(&"settings.changed", _on_settings_changed)


## Colour-blind colours switched on or off: every band in the world changes at once.
func _on_settings_changed(p: Dictionary) -> void:
	if str(p.get("key", "")) == Armband.SETTING:
		Armband.repaint()


func players() -> Array[PlayerController]:
	var out: Array[PlayerController] = []
	out.assign(_players.values())
	return out


func _physics_process(delta: float) -> void:
	var prof := Prof.start()
	_physics_tick(delta)
	Prof.stop(&"player/module:physics", prof)


func _physics_tick(delta: float) -> void:
	if not multiplayer.is_server():
		return
	for player: PlayerController in _back_cooldown.keys():
		_back_cooldown[player] = float(_back_cooldown[player]) - delta
		if float(_back_cooldown[player]) <= 0.0 or not is_instance_valid(player):
			_back_cooldown.erase(player)
	for player: PlayerController in _players.values():
		if player.intent().consume_back_to_spawn():
			server_back_to_spawn(player)
	for player: PlayerController in _respawn_in.keys():
		if not is_instance_valid(player):
			_respawn_in.erase(player)
			continue
		_respawn_in[player] = float(_respawn_in[player]) - delta
		if float(_respawn_in[player]) <= 0.0:
			server_respawn(player)
	_release_grounded(delta)
	# Safety net: anyone who slips under the terrain is lifted back on top where they were and
	# held there until its collision is in. Parked, held and dead players don't move.
	for player: PlayerController in _players.values():
		if not player.is_physics_processing() or not player.can_process():
			continue
		var at := player.global_position
		var ground := _ground_height(at)
		if at.y < ground - _rescue_depth or at.y < _kill_y:
			Log.warn(&"player", "fell through the ground at %s, putting them back on top" % at)
			player.put_at(Vector3(at.x, ground + 1.0, at.z))
			server_hold(player)


## Server: freezes a player in place until a ray finds ground under them (or `hold_seconds`
## pass), so nobody drops through terrain whose collision is still being built.
func server_hold(player: PlayerController) -> void:
	player.set_physics_process(false)
	_holding[player] = float(player.config.get("hold_seconds", 10.0))


func _release_grounded(delta: float) -> void:
	for player: PlayerController in _holding.keys():
		if not is_instance_valid(player):
			_holding.erase(player)
			continue
		_holding[player] = float(_holding[player]) - delta
		if _has_ground(player) or float(_holding[player]) <= 0.0:
			_holding.erase(player)
			if not player.get_meta(&"dead", false):
				player.set_physics_process(true)


func _has_ground(player: PlayerController) -> bool:
	var at := player.global_position
	var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP, at + Vector3.DOWN * GROUND_PROBE, PhysicsLayers.SOLID)
	query.exclude = [player.get_rid()]
	return not player.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## The untouched ground under a point, from the world's height function (it answers even
## where no terrain is loaded); the spawn height when there is no world.
func _ground_height(at: Vector3) -> float:
	var ground := get_tree().get_first_node_in_group(&"ground")
	if ground == null:
		return _spawn.y
	return float(ground.call(&"ground_height", at.x, at.z))


func _on_world_ready(payload: Dictionary) -> void:
	_spawn = payload["spawn"]
	_kill_y = payload.get("kill_y", -INF)
	_rescue_depth = payload.get("rescue_depth", INF)
	_world_ready = true
	if not multiplayer.is_server():
		return
	if Net.has_local_player():
		_server_spawn(Net.local_peer_id())
	server_spawn_joined(multiplayer.get_peers())


## Server, once the world is ready: a body for each of `peers` that has said who they are.
## One still connecting gets theirs on `peer_joined`, and one turned away never does: a body
## spawned before the hello has no name, so nothing keyed by it (a saved spot, gear) reaches
## them, and only peers who said hello are ever let go (`peer_left`), so it would stay (#552).
func server_spawn_joined(peers: PackedInt32Array) -> void:
	for peer in peers:
		if not Net.identity_of(peer).is_empty():
			_server_spawn(peer)


func _on_peer_joined(peer: int) -> void:
	if multiplayer.is_server() and _world_ready:
		_server_spawn(peer)


func _on_peer_left(peer: int) -> void:
	if multiplayer.is_server() and _players.has(peer):
		# Freeing the node makes the spawner remove it on every client.
		_players[peer].queue_free()
		_players.erase(peer)


## Server only.
func _server_spawn(peer: int) -> void:
	if _players.has(peer):
		return
	var taken: Array[Vector3] = []
	for p: PlayerController in _players.values():
		taken.append(p.global_position if p.is_inside_tree() else p.position)
	# The name rides along so clients can label other players (the compass, #455).
	var who := str(Net.identity_of(peer).get("name", ""))
	_spawner.spawn({"peer": peer, "position": free_spawn_point(_spawn, taken, _spawn_spacing(), _car_at), "name": who})


## How far apart players who join together start, from player.json, read once; 0 (everyone
## on the spawn) if the file is broken, which Data.require has already reported.
func _spawn_spacing() -> float:
	if _spacing < 0.0:
		var data: Variant = Data.load_json(PlayerController.CONFIG)
		var fields := {"spawn_spacing": TYPE_FLOAT, "spawn_min_gap": TYPE_FLOAT, "radius": TYPE_FLOAT}
		_spacing = spawn_spacing_from(data) if data is Dictionary and Data.require(PlayerController.CONFIG, data, fields) else 0.0
	return _spacing


## `spawn_spacing`, but never so tight that two bodies overlap: at least two radii plus
## `spawn_min_gap` between their centres.
static func spawn_spacing_from(config: Dictionary) -> float:
	return maxf(float(config["spawn_spacing"]), float(config["radius"]) * 2.0 + float(config["spawn_min_gap"]))


## The spawn itself when nobody stands on it, else the first spot on rings `spacing` apart
## around it that is `spacing` from everyone. Two bodies in one spot push each other out the
## same way every tick and slide off together at tens of metres a second.
## `blocked(at) -> bool` turns down a spot for anything else in the way (a parked car, #406).
static func free_spawn_point(spawn: Vector3, taken: Array[Vector3], spacing: float, blocked := Callable()) -> Vector3:
	const PER_RING := 8
	const MAX_RINGS := 4
	for ring in MAX_RINGS + 1:
		for i in (1 if ring == 0 else PER_RING):
			var angle := TAU * float(i) / float(PER_RING)
			var at := spawn + Vector3(cos(angle), 0.0, sin(angle)) * spacing * float(ring)
			if blocked.is_valid() and bool(blocked.call(at)):
				continue
			if taken.all(func(t: Vector3) -> bool: return Vector2(t.x - at.x, t.z - at.z).length() >= spacing):
				return at
	return spawn


## A spot within `respawn_spread` of the spawn with no car on it (one parked on the spawn
## would trap whoever is put inside it, #406) and nobody else standing there; the free spawn
## rings if every draw has something.
func _near_spawn(player: PlayerController) -> Vector3:
	var spread := float(player.config.get("respawn_spread", 0.0))
	var spacing := _spawn_spacing()
	var others: Array[Vector3] = []
	for p: PlayerController in _players.values():
		if p != player and p.is_inside_tree():
			others.append(p.global_position)
	for i in NEAR_SPAWN_TRIES:
		var at := _spawn + Vector3(_rng.randf_range(-spread, spread), 0.5, _rng.randf_range(-spread, spread))
		if not _car_at(at) and others.all(func(o: Vector3) -> bool: return Vector2(o.x - at.x, o.z - at.z).length() >= spacing):
			return at
	return free_spawn_point(_spawn, others, spacing, _car_at) + Vector3.UP * 0.5


## Whether a car stands where a person would with their feet at `at`: a body put there would
## start inside it and could not move.
func _car_at(at: Vector3) -> bool:
	return PlayerController.vehicle_at(get_viewport().find_world_3d(), at) if is_inside_tree() else false


## Runs on the server and, through the spawner, on every client.
func _spawn_player(data: Variant) -> Node:
	var info: Dictionary = data
	var peer: int = info["peer"]
	var player: PlayerController = _scene().instantiate()
	player.name = str(peer)
	player.position = info["position"]
	player.set_meta(&"peer_id", peer)
	player.set_meta(&"player_name", str(info.get("name", "")))
	player.add_to_group(&"players")
	_players[peer] = player
	var local := Net.has_local_player() and peer == Net.local_peer_id()
	# The server simulates every player; copies of others on a client only show what it sends
	# (#10). Your own copy keeps its step: eye height, floor contact and camera feel come from it.
	if not multiplayer.is_server() and not local:
		PlayerController.hold_still(player)
	# Others are shown a moment in the past, blended between updates; our own camera can't lag.
	player.set_meta(&"net_smooth", not local)
	player.ready.connect(_on_player_ready.bind(player, local), CONNECT_ONE_SHOT)
	return player


## Server: a player's health ran out. Everyone sees them go down; they come back at the
## spawn after `respawn_seconds`. Other modules react to `player.died` (the inventory drops
## the backpack).
func _server_died(source: Node, player: PlayerController) -> void:
	if player.get_meta(&"dead", false):
		return
	Net.server_broadcast(&"player.died", {"player": player, "source": source, "position": player.global_position})
	_respawn_in[player] = float(player.config.get("respawn_seconds", 5.0))


## Server: brings a dead player back at full health near the spawn.
func server_respawn(player: PlayerController) -> void:
	_respawn_in.erase(player)
	(player.get_node("Health") as HealthComponent).server_reset()
	player.put_at(_near_spawn(player))
	Net.server_broadcast(&"player.respawned", {"player": player})
	server_hold(player)


## The Esc menu's "Back to spawn" on this instance: ask for our own player.
func _on_back_to_spawn_asked(_p: Dictionary) -> void:
	if not Net.has_local_player():
		return
	var player: PlayerController = _players.get(Net.local_peer_id())
	if player == null:
		return
	if multiplayer.is_server():
		player.intent().back_to_spawn = true
	else:
		player.intent().submit_action.rpc_id(1, &"back_to_spawn")


## Server: puts a living player back at the spawn (stuck, lost, wedged somewhere), health and
## gear as they were, out of any car first. Not again for `back_to_spawn_cooldown_seconds`.
## False when refused.
func server_back_to_spawn(player: PlayerController) -> bool:
	var who := str(player.name)
	if player.get_meta(&"dead", false):
		Log.info(&"player", "%s asked to go back to the spawn while dead; refused" % who)
		return false
	if _back_cooldown.has(player):
		Log.info(&"player", "%s asked to go back to the spawn again too soon; refused" % who)
		return false
	_back_cooldown[player] = float(player.config.get("back_to_spawn_cooldown_seconds", 10.0))
	EventBus.publish(&"player.back_to_spawn", {"player": player})
	server_move_to(player, _near_spawn(player))
	Log.info(&"player", "%s went back to the spawn" % who)
	return true


## Server: moves a living player to `at` and holds them there until the ground under them
## exists. A car lets them out first (and puts them beside it); then they move.
func server_move_to(player: PlayerController, at: Vector3) -> void:
	EventBus.publish(&"player.teleporting", {"player": player})
	player.put_at(at)
	server_hold(player)


## Where the server places `body`'s head for headshots (HeadHitbox): playtests aim there.
func head_centre(body: Node3D) -> Vector3:
	return HeadHitbox.transform_of(body).origin


## Server: takes `amount` health from a player as a hit with no shooter would (scripted
## playtests kill someone this way). Returns the damage dealt; god mode deals none.
func server_damage(player: PlayerController, amount: float) -> float:
	var health := player.get_node_or_null("Health") as HealthComponent
	return health.server_apply_damage(amount) if health != null else 0.0


## Everywhere: a dead player is hidden, cannot be hit and does not move; the camera stays
## where they fell.
func _on_player_died(p: Dictionary) -> void:
	var player := p.get("player") as PlayerController
	if player != null:
		# Clients: a ragdoll falls where they stood; the body itself waits for the respawn.
		if not player.get_meta(&"dead", false):
			Corpse.from_body(player, Corpse.push_from(player, p.get("source")), player.velocity)
		_set_dead(player, true)


func _on_player_respawned(p: Dictionary) -> void:
	var player := p.get("player") as PlayerController
	if player != null:
		_set_dead(player, false)


func _set_dead(player: PlayerController, dead: bool) -> void:
	player.set_meta(&"dead", dead)
	(player.get_node("Body") as Node3D).visible = not dead
	(player.get_node("Shape") as CollisionShape3D).set_deferred(&"disabled", dead)
	if multiplayer.is_server():
		player.set_physics_process(not dead)


func _on_player_ready(player: PlayerController, local: bool) -> void:
	if multiplayer.is_server():
		var health := player.get_node_or_null("Health") as HealthComponent
		if health != null:
			health.died.connect(_server_died.bind(player))
	# Before the spawn is announced: HUD rows built on `player.spawned` (glowstick, charge
	# hints) read their key caps from the InputMap once, and showed "?" when this came after.
	if local:
		InputBindings.register(player.config.get("bindings", {}), &"player")
	# Other modules (weapons, world viewer, later inventory) equip players through this.
	EventBus.publish(&"player.spawned", {"player": player, "local": local})
	var bot := _bot_behaviour()
	if local and bot in PlayerBot.BEHAVIOURS:
		var driver := PlayerBot.new()
		driver.name = "Bot"
		driver.player = player
		driver.behaviour = bot
		player.add_child(driver)
	if DisplayServer.get_name() == "headless":
		return
	var animator := PlayerBodyAnimator.new()
	animator.name = "BodyAnimator"
	animator.player = player
	animator.lod = not local
	player.add_child(animator)
	if local:
		_setup_local(player)


func _setup_local(player: PlayerController) -> void:
	var hud := PlayerHud.new()
	hud.name = "Hud"
	hud.player = player
	player.add_child(hud)
	# A bot drives this player (the benchmark): no keyboard or mouse, so whoever sits at the
	# machine can't steer, look or shoot, the mouse is never captured and the window runs on
	# without focus. Every run is then the same (#377).
	if _bot_behaviour().is_empty():
		var input := PlayerInput.new()
		input.name = "Input"
		input.intent = player.intent()
		input.player = player
		input.sensitivity = player.config["mouse_sensitivity"]
		player.add_child(input)
	var feel := PlayerCameraFeel.new()
	feel.name = "CameraFeel"
	feel.player = player
	feel.camera = _camera(player)
	player.add_child(feel)
	_camera(player).current = true
	# The camera sits inside the head: the torso only casts its shadow, while the player's
	# own arms and rifle stay in view.
	PlayerBody.first_person(player.get_node("Body"))


func _on_car_entered(payload: Dictionary) -> void:
	var player := payload.get("player") as PlayerController
	if player == null or not _players.values().has(player):
		return
	player.clear_shove()
	player.let_go()
	# Parked, not freed: the same player comes back on exit.
	player.process_mode = Node.PROCESS_MODE_DISABLED
	player.visible = false
	(player.get_node("Shape") as CollisionShape3D).set_deferred(&"disabled", true)


func _on_car_exited(payload: Dictionary) -> void:
	var player := payload.get("player") as PlayerController
	if player == null or not _players.values().has(player):
		return
	player.put_at(payload["position"])
	player.process_mode = Node.PROCESS_MODE_INHERIT
	player.visible = true
	(player.get_node("Shape") as CollisionShape3D).set_deferred(&"disabled", false)
	var peer: int = player.get_meta(&"peer_id", 0)
	if DisplayServer.get_name() != "headless" and Net.has_local_player() and peer == Net.local_peer_id():
		_camera(player).current = true


## `--bot=NAME` makes this instance's own player drive itself (tests, soak, benchmarks): from
## the command line after `--`, or added by a menu choice (the Benchmark adds `--bot=city`).
func _bot_behaviour() -> String:
	for arg in Net.session_args():
		if arg.begins_with("--bot="):
			return arg.trim_prefix("--bot=")
	return ""


func _camera(player: PlayerController) -> Camera3D:
	return player.get_node("Head/Camera")


## Server: an admin's teleport, or another module moving a player (`player.move_requested`,
## e.g. missions riding the group out): `{player, position}`.
func _on_admin_teleport(p: Dictionary) -> void:
	var player := p.get("player") as PlayerController
	if player != null and multiplayer.is_server() and not player.get_meta(&"dead", false):
		server_move_to(player, p["position"])
