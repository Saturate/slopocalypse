extends Node
## Enemy soldiers: squads that appear around the map, patrol, and fight players. Each one
## is the real player body and guns driven by an EnemyBrain on the server, spawned through
## a MultiplayerSpawner so everyone sees them. They carry random loot (the inventory module
## fills their backpack) and drop it when they die; squads come back over time so the map
## never empties. Other modules (missions) place guards through the `enemies_api` group:
## `server_spawn_guard` puts one on a post, or on a patrol route.

## Ground probes start this far over the untouched ground, or over the point itself.
const PROBE_ABOVE_GROUND := 3.0
const PROBE_ABOVE_SELF := 1.5
const SCENE := "res://modules/player/scenes/player.tscn"
const CONFIG := "res://modules/enemies/data/enemies.json"
const GRASS_REQUIRED := {"low_metres": TYPE_FLOAT, "share_from": TYPE_FLOAT, "share_hidden": TYPE_FLOAT, "hidden_range": TYPE_FLOAT, "tracked_range": TYPE_FLOAT, "look_down_degrees": TYPE_ARRAY, "fired_seconds": TYPE_FLOAT}
const REQUIRED := {
	"first_spawn_seconds": TYPE_FLOAT, "max_alive": TYPE_FLOAT, "squad_size": TYPE_ARRAY,
	"squad_respawn_seconds": TYPE_FLOAT, "spawn_area": TYPE_ARRAY, "spawn_clear": TYPE_FLOAT, "corpse_seconds": TYPE_FLOAT,
	"max_health": TYPE_FLOAT, "patrol_radius": TYPE_FLOAT, "patrol_pause_seconds": TYPE_ARRAY,
	"walk_speed_share": TYPE_FLOAT, "sight_range": TYPE_FLOAT, "sight_cone_degrees": TYPE_FLOAT, "grass": TYPE_DICTIONARY,
	"hearing_range": TYPE_FLOAT, "reaction_seconds": TYPE_FLOAT, "aim_error_degrees": TYPE_ARRAY,
	"aim_settle_seconds": TYPE_FLOAT, "turn_speed": TYPE_FLOAT, "burst_shots": TYPE_ARRAY,
	"burst_pause_seconds": TYPE_ARRAY, "chase_seconds": TYPE_FLOAT, "forget_seconds": TYPE_FLOAT,
	"damage_scale": TYPE_FLOAT, "uniform_tint": TYPE_ARRAY, "camp_margin": TYPE_FLOAT, "spots": TYPE_DICTIONARY,
}
## Enemy peer ids count down from here so they never collide with real peers.
const FIRST_ID := -1000
## Tries at a squad spot clear of every player before taking the last one.
const SPOT_TRIES := 8
## Metres between soldiers walking one behind the other.
const MARCH_GAP := 2.5

var config: Dictionary = {}
var _spawner := MultiplayerSpawner.new()
var _spawned := 0
var _spawn := Vector3.ZERO
var _world_ready := false
## The open side of the spawn (zero when every direction is open).
var _forward := Vector3.ZERO
## The players' camp: no squad lands within `camp_margin` of its fence, and no soldier walks
## in through its gate. Null until the world is ready.
var _camp: CampLayout
## Server: which ground a new squad may appear on.
var _spots: SquadSpots
var _next_squad_in := -1.0
var _rng := RandomNumberGenerator.new()
## Server: filling up to `max_alive` a soldier a tick, once `first_spawn_seconds` have passed.
var _filling := false
## Server: soldiers of the map's own squads still to land, one a tick: each costs a few
## milliseconds to set up, and a whole squad in one tick stalled the server.
var _queued: Array[Dictionary] = []
var _filled_once := false
## Server: ground somebody holds, which the map's own squads don't appear near: [middle, metres].
var _held: Array[Array] = []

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
	_spawner.spawn_function = _make_enemy
	add_child(_spawner)
	var data: Variant = Data.load_json(CONFIG)
	if not data is Dictionary or not Data.require(CONFIG, data, REQUIRED) or not Data.require(CONFIG + " grass", data["grass"], GRASS_REQUIRED) or not Data.require(CONFIG + " spots", data["spots"], SquadSpots.REQUIRED):
		return
	config = data
	_spots = SquadSpots.new(data["spots"])
	add_to_group(&"enemies_api")
	_rng.randomize()
	EventBus.subscribe(&"world.ready", _on_world_ready)
	EventBus.subscribe(&"enemy.died", _on_enemy_died)
	EventBus.subscribe(&"civilian.died", _on_civilian_died)
	EventBus.subscribe(&"enemy.surrendered", _on_enemy_surrendered)
	EventBus.subscribe(&"admin.spawn", _on_admin_spawn)


func _exit_tree() -> void:
	EventBus.unsubscribe(&"world.ready", _on_world_ready)
	EventBus.unsubscribe(&"enemy.died", _on_enemy_died)
	EventBus.unsubscribe(&"civilian.died", _on_civilian_died)
	EventBus.unsubscribe(&"enemy.surrendered", _on_enemy_surrendered)
	EventBus.unsubscribe(&"admin.spawn", _on_admin_spawn)


func enemies() -> Array[Node]:
	return get_tree().get_nodes_in_group(&"enemies").filter(func(n: Node) -> bool: return not n.get_meta(&"dead", false))


func _on_world_ready(payload: Dictionary) -> void:
	# Squads live on the open side of the start: around and ahead of the highway out of the
	# camp's gate, spread over `spawn_area`.
	_spawn = payload.get("front", payload.get("spawn", Vector3.ZERO))
	_forward = payload.get("forward", Vector3.ZERO)
	_camp = CampLayout.of_ready(payload)
	var ground := get_tree().get_first_node_in_group(&"ground")
	if _spots != null and ground != null and ground.has_method(&"ground_height"):
		_spots.height = Callable(ground, &"ground_height")
	_world_ready = true
	if DisplayServer.get_name() != "headless" and get_node_or_null("BodyWardrobe") == null:
		var looks := BodyWardrobe.new()
		looks.name = "BodyWardrobe"
		looks.wardrobe = (config.get("civilians", {}) as Dictionary).get("wardrobe", {})
		looks.tints = [config["uniform_tint"]]
		if _factions() != null:
			looks.tints.append_array(_factions().call(&"tints"))
		add_child(looks)
	if multiplayer.is_server():
		_next_squad_in = float(config["first_spawn_seconds"])
		if Net.session_args().has(DeathsBot.FLAG) and get_node_or_null("DeathsBot") == null:
			var bot := DeathsBot.new()
			bot.name = "DeathsBot"
			bot.enemies = self
			add_child(bot)
		# Only in a real server session (dedicated, or solo's local server): tests and harnesses
		# drive brains with no player around and expect them to think.
		if Net.mode == Net.Mode.SERVER and get_node_or_null("BrainSleep") == null:
			var sleep := BrainSleep.new()
			sleep.name = "BrainSleep"
			add_child(sleep)
		var crowd := crowd_arg(OS.get_cmdline_user_args())
		if crowd > 0:
			config = config.duplicate()
			config["max_alive"] = float(crowd)


## `--crowd=N` from the command line (benchmarks: exactly N alive), or 0.
static func crowd_arg(args: PackedStringArray) -> int:
	for arg in args:
		if arg.begins_with("--crowd="):
			return maxi(0, int(arg.trim_prefix("--crowd=")))
	return 0


func _physics_process(delta: float) -> void:
	var prof := Prof.start()
	_physics_tick(delta)
	Prof.stop(&"enemies/module:physics", prof)


func _physics_tick(delta: float) -> void:
	if not multiplayer.is_server() or not _world_ready or _next_squad_in < 0.0:
		return
	if not _queued.is_empty():
		_spawn_one(_queued.pop_front())
		return
	if _filling:
		# The first fill: squads until `max_alive`, their soldiers landing one a tick.
		var room := int(config["max_alive"]) - enemies().size()
		if room <= 0:
			_filling = false
		else:
			# Lands from the next tick on, as the respawn's do.
			_queued = _plan_squad(mini(room, _roll(config["squad_size"])))
		return
	_next_squad_in -= delta
	if _next_squad_in > 0.0:
		return
	_next_squad_in = float(config["squad_respawn_seconds"])
	if not _filled_once:
		_filled_once = true
		_filling = true
		return
	var room := int(config["max_alive"]) - enemies().size()
	if room > 0:
		_queued = _plan_squad(mini(room, _roll(config["squad_size"])))


## A spot for a squad: somewhere in `spawn_area` (metres out from the start, on its open
## side), never within `camp_margin` of the camp's fence, and the first of a few tries with
## nothing against it (`_against`). When every try has something, the least bad one, moved
## out past the camp's margin if it fell inside it.
func _spread_spot() -> Vector3:
	var area: Array = config["spawn_area"]
	var people := get_tree().get_nodes_in_group(&"players").filter(func(n: Node) -> bool: return int(n.get_meta(&"peer_id", 0)) > 0 and n is Node3D)
	var best := _spawn
	var least := INF
	for attempt in SPOT_TRIES:
		var a := _rng.randf() * TAU
		if _forward != Vector3.ZERO:
			a = atan2(_forward.z, _forward.x) + _rng.randf_range(-PI / 2.0, PI / 2.0)
		# Even over the area, not bunched near its inner edge.
		var r := sqrt(_rng.randf_range(pow(float(area[0]), 2.0), pow(float(area[1]), 2.0)))
		var spot := _spawn + Vector3(cos(a), 0.0, sin(a)) * r
		var against := _against(spot, people)
		if against < least:
			least = against
			best = spot
		if against <= 0.0:
			break
	return clear_of_camp(best)


## Server: the map's own squads no longer appear within `metres` of `at`.
func server_keep_clear(at: Vector3, metres: float) -> void:
	_held.append([at, metres])


## What speaks against a squad at `spot`, 0 for nothing. Each reason outweighs all the ones
## after it: in the camp's margin, in water, near ground somebody holds, closer than
## `spawn_clear` to a player, in a player's view, where a fight just was.
func _against(spot: Vector3, people: Array[Node]) -> float:
	var clear := float(config["spawn_clear"])
	var out := 0.0
	if near_camp(spot):
		out += 32.0
	if _in_water(spot):
		out += 16.0
	if _held.any(func(held: Array) -> bool: return Vector2(held[0].x - spot.x, held[0].z - spot.z).length() < float(held[1])):
		out += 8.0
	if people.any(func(p: Node) -> bool: return (p as Node3D).global_position.distance_to(spot) < clear):
		out += 4.0
	if people.any(func(p: Node) -> bool: return _spots.in_view(spot, (p as Node3D).global_position, -(p as Node3D).global_basis.z)):
		out += 2.0
	if _spots.is_quiet_ground(spot, _now()):
		out += 1.0
	return out


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


## Whether `at` is in water (a pond, or the sea round an island): no squad lands there.
func _in_water(at: Vector3) -> bool:
	var ground := get_tree().get_first_node_in_group(&"ground")
	return ground != null and ground.has_method(&"water_depth_at") and float(ground.call(&"water_depth_at", at)) > 0.0


## Whether `at` is within `camp_margin` of the camp's fence (or inside it).
func near_camp(at: Vector3) -> bool:
	return _camp != null and _camp.distance(at) < float(config["camp_margin"])


## `at`, or where it is moved straight out from the camp's middle to past its margin.
func clear_of_camp(at: Vector3) -> Vector3:
	if not near_camp(at):
		return at
	var away := Vector3(at.x - _camp.centre.x, 0.0, at.z - _camp.centre.z)
	if away.length() < 0.01:
		away = _camp.out
	# From the middle, the fence's corners are its furthest points.
	var reach := _camp.half * sqrt(2.0) + float(config["camp_margin"]) + 1.0
	var out := _camp.centre + away.normalized() * reach
	out.y = at.y
	return out


## Server: a squad of `size` around `centre`, or around a spread spot (`_spread_spot`), all
## at once (admin spawns, missions, tests). The map's own squads land a soldier a tick.
func server_spawn_squad(size: int, centre: Variant = null) -> Array[Node]:
	var out: Array[Node] = []
	for info in _plan_squad(size, centre):
		out.append(_spawn_one(info))
	return out


## Server: a squad of `faction` on its way (#343), one behind the other at `spots`: what each
## of them is spawned from, for `server_spawn_marcher` to land one a tick.
func server_plan_march(faction: String, spots: Array[Vector3]) -> Array[Dictionary]:
	var plan := _plan_squad(spots.size(), spots[0], faction)
	for i in plan.size():
		plan[i]["position"] = spots[i] + Vector3.UP * 0.3
	return plan


## Server: the soldier `place` in the row of `of`, walking `points` to the end.
func server_spawn_marcher(info: Dictionary, points: Array[Vector3], place: int, of: int) -> Node:
	var soldier := _spawn_one(info)
	_send_marching(soldier, points, place, of)
	return soldier


## Server: `squad` walks `points` one behind the other and stands guard where they end, each a
## few steps short of the one before and looking another way.
func server_march(squad: Array, points: Array[Vector3]) -> void:
	for i in squad.size():
		_send_marching(squad[i], points, i, squad.size())


func _send_marching(soldier: Node, points: Array[Vector3], place: int, of: int) -> void:
	var brain := soldier.get_node_or_null("Brain") as EnemyBrain
	if brain != null:
		brain.march(_short_of(points, place * MARCH_GAP), TAU * place / of)


## `points` cut `metres` before their end, the last one kept when they are shorter than that.
static func _short_of(points: Array[Vector3], metres: float) -> Array[Vector3]:
	var out: Array[Vector3] = points.duplicate()
	var left := metres
	while out.size() > 1:
		var last: Vector3 = out[out.size() - 1]
		var before: Vector3 = out[out.size() - 2]
		var step := last.distance_to(before)
		if step >= left:
			out[out.size() - 1] = last.move_toward(before, left)
			break
		left -= step
		out.pop_back()
	return out


## Spawn data for a squad of `size` around `centre` or a spread spot: one faction to a squad
## (the factions module picks by weight; without it, one side). Its first soldier may be the
## faction's marksman and its last the faction's gunner, each with their own gear.
func _plan_squad(size: int, centre: Variant = null, of_faction := "") -> Array[Dictionary]:
	var at: Vector3 = centre if centre is Vector3 else _spread_spot()
	var api := _factions()
	var faction := of_faction
	if faction.is_empty() and api != null:
		faction = str(api.call(&"pick", _rng))
	var info_of: Dictionary = api.call(&"info", faction) if api != null else {}
	var marksman := role_gear(info_of, "marksman", _rng.randf())
	var gunner := role_gear(info_of, "gunner", _rng.randf())
	var out: Array[Dictionary] = []
	for i in size:
		var offset := Vector3(_rng.randf_range(-3.0, 3.0), 0.0, _rng.randf_range(-3.0, 3.0))
		var info := {"position": _on_ground(at + offset) + Vector3.UP * 0.5, "home": at, "faction": faction}
		if i == 0 and not marksman.is_empty():
			info["gear"] = marksman
		elif i == size - 1 and not gunner.is_empty():
			info["gear"] = gunner
		info["rounds"] = _roll_rounds(_gun_item(info_of, info), faction, info["position"])
		out.append(info)
	return out


## The gear a squad's `role` ("marksman", "gunner") wears, or empty when this squad has none:
## a faction with that role in its data (`squad_chance`, and `gear` worn instead of the
## faction's in those slots) brings one when `roll` (0 to 1) is under the chance.
static func role_gear(faction: Dictionary, role: String, roll: float) -> Dictionary:
	var entry: Dictionary = faction.get(role, {})
	if entry.is_empty() or roll >= float(entry.get("squad_chance", 0.0)):
		return {}
	return _worn_by(faction, role)


## Whether a soldier of `faction` wearing `gear` is its gunner: the gear its gunners wear.
## Known from the gear so the role needn't travel with the spawn to clients, who never use it.
static func is_gunner(faction: Dictionary, gear: Variant) -> bool:
	var theirs := _worn_by(faction, "gunner")
	return not theirs.is_empty() and gear is Dictionary and gear == theirs


static func _worn_by(faction: Dictionary, role: String) -> Dictionary:
	var entry: Dictionary = faction.get(role, {})
	if entry.is_empty():
		return {}
	var gear: Dictionary = (faction.get("gear", {}) as Dictionary).duplicate()
	gear.merge(entry.get("gear", {}), true)
	return gear


## The rounds a soldier at `at` of `faction` carrying `gun_item` loads (#564): one entry per
## magazine slot, each the calibre's plain round or, the deeper from the camp and the more
## regular the faction, a random premium one at the data's odds.
func _roll_rounds(gun_item: String, faction: String, at: Vector3) -> Array:
	var out: Array = []
	var loadout := _gun_loadout(gun_item)
	var calibre := str(loadout["calibre"])
	var magazine := int(loadout["magazine"])
	if calibre.is_empty() or magazine <= 0:
		return out
	var plain := HitscanWeapon.plain_round_of(calibre)
	if plain.is_empty():
		return out
	var premium: Array = HitscanWeapon.premium_rounds_of(calibre)
	var chance := _premium_chance(faction, at)
	for i in magazine:
		if not premium.is_empty() and _rng.randf() < chance:
			out.append(str(premium[_rng.randi() % premium.size()]))
		else:
			out.append(plain)
	return out


## The odds a soldier's round is a premium one: the band for its distance from the players'
## camp plus its faction's offset, clamped to 0..1.
func _premium_chance(faction: String, at: Vector3) -> float:
	var mix: Dictionary = config.get("round_mix", {})
	var distance := 0.0 if _camp == null else _camp.distance(at)
	var share := 0.0
	for band: Array in mix.get("bands", []):
		if distance <= float(band[0]):
			share = float(band[1])
			break
	var offset := float((mix.get("faction_offset", {}) as Dictionary).get(faction, 0.0))
	return clampf(share + offset, 0.0, 1.0)


## The gun a soldier in `info` (of `faction_info`) carries, from its gear's primary slot.
static func _gun_item(faction_info: Dictionary, info: Dictionary) -> String:
	var gear: Dictionary = info.get("gear", faction_info.get("gear", {}))
	return str(gear.get("primary", ""))


## The gun `gun_item` as carried: its calibre and magazine capacity, from the weapons module.
func _gun_loadout(gun_item: String) -> Dictionary:
	var api := get_tree().get_first_node_in_group(&"weapons_api")
	if api == null or gun_item.is_empty():
		return {"calibre": "", "magazine": 0}
	return api.call(&"gun_loadout", gun_item)


func _spawn_one(info: Dictionary) -> Node:
	_spawned += 1
	info["index"] = _spawned
	return _spawner.spawn(info)


func _factions() -> Node:
	return get_tree().get_first_node_in_group(&"factions_api") if is_inside_tree() else null


## Server: one guard standing at `at` watching `yaw`, or walking `route` (points) round and
## round if it has any. Like any soldier it fights when it spots or hears someone, then goes
## back to its post or route.
func server_spawn_guard(at: Vector3, yaw: float, route: Array = [], faction := "") -> Node:
	_spawned += 1
	var api := _factions()
	if faction.is_empty():
		faction = str(api.call(&"guard_faction")) if api != null else ""
	var info := {"index": _spawned, "position": at + Vector3.UP * 0.3, "home": at, "post_yaw": yaw, "route": route, "faction": faction}
	var faction_info: Dictionary = api.call(&"info", faction) if api != null else {}
	info["rounds"] = _roll_rounds(_gun_item(faction_info, info), faction, at)
	# Exactly there: posts are on floors the caller knows, and a probe from above would put a
	# guard meant to stand inside a building on its roof.
	return _spawner.spawn(info)


## Server: an unarmed civilian at `at` (#342), strolling near there and running to the
## nearest of `refuges` (world positions, building doors) when shooting starts. Same body,
## network sync and relevance as soldiers; their own side, which nobody is hostile to. `paths`
## knows the way round what stands there (CivilianBrain.paths); without it they walk straight.
func server_spawn_civilian(at: Vector3, yaw: float, refuges: Array, paths: Object = null) -> Node:
	_spawned += 1
	var person := _spawner.spawn({"index": _spawned, "position": at + Vector3.UP * 0.3, "home": at, "post_yaw": yaw, "civilian": true, "refuges": refuges})
	var brain := person.get_node_or_null("Brain") as CivilianBrain
	if brain != null:
		brain.paths = paths
	return person


## Server: still on a march it was sent on.
func is_marching(soldier: Node) -> bool:
	var brain := soldier.get_node_or_null("Brain") as EnemyBrain
	return brain != null and brain.is_marching()


## Server: is `soldier` on patrol or at its post with nobody in mind (not fighting, chasing or
## pinned)? False for anyone without a brain.
func is_patrolling(soldier: Node) -> bool:
	var brain := soldier.get_node_or_null("Brain") as EnemyBrain
	return brain != null and brain.is_patrolling()


func civilians() -> Array[Node]:
	return get_tree().get_nodes_in_group(&"civilians").filter(func(n: Node) -> bool: return not n.get_meta(&"dead", false))


## Runs on the server and, through the spawner, on every client.
func _make_enemy(data: Variant) -> Node:
	var info: Dictionary = data
	var prof := Prof.start()
	var enemy: PlayerController = _scene().instantiate()
	Prof.stop(&"enemies/instantiate", prof)
	var civilian: bool = info.get("civilian", false)
	enemy.name = ("Civilian%d" if civilian else "Enemy%d") % int(info["index"])
	enemy.position = info["position"]
	enemy.set_meta(&"peer_id", FIRST_ID - int(info["index"]))
	# A soldier's side is its faction; without factions, all soldiers are one side.
	var faction := str(info.get("faction", ""))
	enemy.set_meta(&"team", "civilians" if civilian else (faction if not faction.is_empty() else "enemies"))
	enemy.set_meta(&"faction", faction)
	enemy.set_meta(&"civilian", civilian)
	# Many, spread over the map: each client is sent only those near it (NetRelevance).
	enemy.set_meta(&"net_relevance", true)
	enemy.set_meta(&"net_smooth", true)
	# Soldiers count and scan the `enemies` group; civilians are neither.
	enemy.add_to_group(&"civilians" if civilian else &"enemies")
	if not multiplayer.is_server():
		PlayerController.hold_still(enemy)
	enemy.rotation.y = float(info.get("post_yaw", 0.0))
	enemy.ready.connect(_on_enemy_ready.bind(enemy, info["home"], info), CONNECT_ONE_SHOT)
	return enemy


func _on_enemy_ready(enemy: PlayerController, home: Vector3, info: Dictionary = {}) -> void:
	var prof := Prof.start()
	_set_up(enemy, home, info)
	# Held before its first step if its ground has no collision yet, or it falls through.
	var sleep := get_tree().get_first_node_in_group(&"brain_sleep") as BrainSleep if multiplayer.is_server() else null
	if sleep != null:
		sleep.hold_for_ground(enemy)
	Prof.stop(&"enemies/set_up", prof)


## Runs as each soldier or civilian enters the tree, on the server and every client.
func _set_up(enemy: PlayerController, home: Vector3, info: Dictionary = {}) -> void:
	if enemy.get_meta(&"civilian", false):
		_on_civilian_ready(enemy, home, info)
		return
	var health := enemy.get_node("Health") as HealthComponent
	health.max_health = config["max_health"]
	health.server_reset()
	# Weapons equip it, the inventory fills its pockets with loot, the world streams
	# terrain around it on the server.
	# Their guns hit softer than a player's, so a squad is a fight rather than a wipe (the
	# weapons module applies it to whatever gun they hold).
	enemy.set_meta(&"damage_scale", float(config["damage_scale"]))
	var api := _factions()
	var faction: Dictionary = api.call(&"info", str(enemy.get_meta(&"faction", ""))) if api != null else {}
	var spawned := {"player": enemy, "local": false, "npc": true}
	if faction.has("gear"):
		spawned["gear"] = faction["gear"]
	# A squad's marksman or gunner wears their own.
	if info.has("gear"):
		spawned["gear"] = info["gear"]
	# The loadout the server rolled for this soldier (#564), on its gun when it is looted.
	if info.has("rounds"):
		spawned["rounds"] = info["rounds"]
	EventBus.publish(&"player.spawned", spawned)
	if multiplayer.is_server():
		health.died.connect(_server_died.bind(enemy))
		# Server-local: who hurt whom, for faction standing.
		health.damaged.connect(func(_amount: float, source: Node) -> void:
			EventBus.publish(&"enemy.hurt", {"enemy": enemy, "source": source}))
		var brain := EnemyBrain.new()
		brain.name = "Brain"
		brain.body = enemy
		brain.config = _leaning(faction)
		brain.home = home
		brain.keep_out = _camp
		brain.gunner = is_gunner(faction, info.get("gear"))
		if info.has("post_yaw"):
			brain.post_yaw = float(info["post_yaw"])
			brain.has_post = true
		for point: Variant in info.get("route", []):
			brain.route.append(point as Vector3)
		enemy.add_child(brain)
	if DisplayServer.get_name() != "headless":
		_tint(enemy, faction.get("tint", config["uniform_tint"]))
		var animator := PlayerBodyAnimator.new()
		animator.name = "BodyAnimator"
		animator.player = enemy
		animator.lod = true
		enemy.add_child(animator)


func _on_civilian_ready(person: PlayerController, home: Vector3, info: Dictionary) -> void:
	var cfg: Dictionary = config.get("civilians", {})
	var health := person.get_node("Health") as HealthComponent
	health.max_health = float(cfg.get("max_health", 60.0))
	health.server_reset()
	person.body_scale = CivilianClothes.height_of(int(info["index"]), cfg.get("wardrobe", {}))
	# No gun, no gear: the weapons module equips nothing for an unarmed body.
	EventBus.publish(&"player.spawned", {"player": person, "local": false, "npc": true, "unarmed": true, "gear": {}})
	if multiplayer.is_server():
		health.died.connect(func(source: Node) -> void:
			if person.get_meta(&"dead", false):
				return
			Net.server_broadcast(&"civilian.died", {"civilian": person, "source": source, "position": person.global_position})
			get_tree().create_timer(float(config["corpse_seconds"])).timeout.connect(person.queue_free))
		var brain := CivilianBrain.new()
		brain.name = "Brain"
		brain.body = person
		brain.config = cfg
		brain.home = home
		for r: Variant in info.get("refuges", []):
			brain.refuges.append(r as Vector3)
		person.add_child(brain)
	if DisplayServer.get_name() != "headless":
		CivilianClothes.dress(person, int(info["index"]), cfg.get("wardrobe", {}))
		var animator := PlayerBodyAnimator.new()
		animator.name = "BodyAnimator"
		animator.player = person
		animator.lod = true
		animator.empty_handed = true
		person.add_child(animator)


## Everywhere: a civilian drops like a soldier does.
func _on_civilian_died(p: Dictionary) -> void:
	_on_enemy_died({"enemy": p.get("civilian"), "source": p.get("source")})


## The soldiers' config with a faction's leanings: how far it sees and hears.
func _leaning(faction: Dictionary) -> Dictionary:
	if faction.is_empty():
		return config
	var out := config.duplicate()
	out["sight_range"] = float(config["sight_range"]) * float(faction.get("sight", 1.0))
	out["hearing_range"] = float(config["hearing_range"]) * float(faction.get("hearing", 1.0))
	return out


## A different uniform so enemies read as enemies at a glance (each faction its own): the same
## body with its cloth dyed.
func _tint(enemy: Node, c: Array) -> void:
	BodyWardrobe.dye(enemy.get_node_or_null(^"Body/Skeleton") as Skeleton3D, c)


func _server_died(source: Node, enemy: PlayerController) -> void:
	if enemy.get_meta(&"dead", false):
		return
	Net.server_broadcast(&"enemy.died", {"enemy": enemy, "source": source, "position": enemy.global_position})
	# Connected to the body itself, so the timer quietly forgets it if it is gone first.
	get_tree().create_timer(float(config["corpse_seconds"])).timeout.connect(enemy.queue_free)


## Everywhere: the soldier drops (hidden, not hittable) and its gun goes quiet; on clients a
## ragdoll of it falls in its place.
func _on_enemy_died(p: Dictionary) -> void:
	var enemy := p.get("enemy") as PlayerController
	if enemy == null or enemy.get_meta(&"dead", false):
		return
	Corpse.from_body(enemy, Corpse.push_from(enemy, p.get("source")))
	enemy.set_meta(&"dead", true)
	(enemy.get_node("Body") as Node3D).visible = false
	(enemy.get_node("Shape") as CollisionShape3D).set_deferred(&"disabled", true)
	if multiplayer.is_server():
		if _spots != null:
			_spots.note_death(enemy.global_position, _now())
		enemy.set_physics_process(false)


## Everywhere: a soldier gave up: its gun goes away (out of its hands, and it cannot fire).
func _on_enemy_surrendered(p: Dictionary) -> void:
	var enemy := p.get("enemy") as PlayerController
	if enemy == null:
		return
	enemy.set_meta(&"surrendered", true)
	for weapon in enemy.get_node("Head/Camera").get_children():
		if weapon is HitscanWeapon:
			(weapon as HitscanWeapon).active = false
	var socket := PlayerBody.weapon_socket(enemy)
	var held := socket.get_node_or_null("HeldRifle") as Node3D if socket != null else null
	if held != null:
		held.visible = false


func _roll(range_pair: Array) -> int:
	return _rng.randi_range(int(range_pair[0]), int(range_pair[1]))


func _on_ground(at: Vector3) -> Vector3:
	var world := get_viewport().find_world_3d()
	if world == null:
		return at
	# From just over the ground (or over `at` when that is higher, e.g. on a roof), not from
	# high above: under a roof, like a building's, that would land on the roof.
	var from_y := at.y + 30.0
	var ground_node := get_tree().get_first_node_in_group(&"ground")
	if ground_node != null and ground_node.has_method(&"ground_height"):
		from_y = maxf(at.y + PROBE_ABOVE_SELF, float(ground_node.call(&"ground_height", at.x, at.z)) + PROBE_ABOVE_GROUND)
	var query := PhysicsRayQueryParameters3D.create(Vector3(at.x, from_y, at.z), at + Vector3.DOWN * 60.0, PhysicsLayers.SOLID)
	var hit := world.direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		return hit["position"]
	# Far from players the server has no terrain loaded; the height map knows anyway.
	var ground := get_tree().get_first_node_in_group(&"ground")
	if ground != null and ground.has_method(&"ground_height"):
		return Vector3(at.x, float(ground.call(&"ground_height", at.x, at.z)), at.z)
	return at


## Server: an admin asked for a squad in front of them.
func _on_admin_spawn(p: Dictionary) -> void:
	if p.get("kind") == "squad" and multiplayer.is_server():
		server_spawn_squad(int(p.get("count", 3)), p["position"])
