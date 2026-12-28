extends Node
## A body in parts (#567): gives every person's HealthComponent a BodyModel on the server, runs
## their bleeding, and hurts players' legs when they fall. Without this module health is one
## number again.

const CONFIG := "res://modules/body/data/body.json"
## Seconds between looks for a change to tell.
const TELL_EVERY := 0.2
const REQUIRED := {"parts": TYPE_DICTIONARY, "vital": TYPE_ARRAY, "overflow": TYPE_FLOAT, "wounds": TYPE_DICTIONARY, "bleeding": TYPE_DICTIONARY, "sever": TYPE_DICTIONARY, "surgery": TYPE_DICTIONARY, "blast_on_limbs": TYPE_FLOAT, "falls": TYPE_DICTIONARY, "effects": TYPE_DICTIONARY}

var config: Dictionary = {}
var _rng := RandomNumberGenerator.new()
## Server: everyone with a body.
var _models: Dictionary[PlayerController, BodyModel] = {}
## Server: how fast each player in the air was falling last tick.
var _falling: Dictionary[PlayerController, float] = {}
## Server: what was last told of each body.
var _told: Dictionary[PlayerController, Dictionary] = {}
var _tell_left := 0.0
## Client: my own body as the server last sent it; empty until then.
var _mine: Dictionary = {}
## Peer or soldier id -> the limbs that are off, for everyone who has lost any.
var _missing: Dictionary[int, Array] = {}


func _ready() -> void:
	var data: Variant = Data.load_json(CONFIG)
	if not (data is Dictionary and Data.require(CONFIG, data, REQUIRED)):
		set_physics_process(false)
		return
	config = data
	add_to_group(&"body_api")
	EventBus.subscribe(&"player.spawned", _on_player_spawned)
	EventBus.subscribe(&"body.limbs", _on_limbs)
	Net.peer_joined.connect(_on_peer_joined)


func _exit_tree() -> void:
	EventBus.unsubscribe(&"player.spawned", _on_player_spawned)
	EventBus.unsubscribe(&"body.limbs", _on_limbs)
	if Net.peer_joined.is_connected(_on_peer_joined):
		Net.peer_joined.disconnect(_on_peer_joined)


func model_of(player: PlayerController) -> BodyModel:
	return _models.get(player)


func _on_player_spawned(p: Dictionary) -> void:
	var player := p.get("player") as PlayerController
	var health := player.get_node_or_null(^"Health") as HealthComponent if player != null else null
	if health == null:
		return
	if not multiplayer.is_server():
		var id := int(player.get_meta(&"peer_id", 0))
		_show_limbs(player, _missing.get(id, []))
		return
	var model := BodyModel.new(player, config, health.max_health / 100.0, _rng)
	health.model = model
	health.server_reset()
	health.damaged.connect(func(_amount: float, source: Node) -> void:
		model.last_source = source.get_instance_id() if source != null else 0)
	_models[player] = model
	player.tree_exiting.connect(func() -> void:
		_models.erase(player)
		_falling.erase(player)
		_told.erase(player)
		_missing.erase(int(player.get_meta(&"peer_id", 1))))


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return
	var prof := Prof.start()
	_tell_left -= delta
	var telling := _tell_left <= 0.0
	if telling:
		_tell_left = TELL_EVERY
	for player: PlayerController in _models.keys():
		if player.get_meta(&"dead", false):
			_falling.erase(player)
			_told.erase(player)
			continue
		var model: BodyModel = _models[player]
		var health := player.get_node(^"Health") as HealthComponent
		if not health.invulnerable and BodyRules.tick(model.body, delta, config) > 0.0:
			health.server_drained(instance_from_id(model.last_source) as Node if is_instance_id_valid(model.last_source) else null)
		# Soldiers are dropped in and fall asleep in the air far from anyone; only players fall.
		if player.is_in_group(&"players"):
			_track_fall(player)
		if telling:
			_tell(player, model)
	Prof.stop(&"body/module:physics", prof)


## Server: puts the body's state to work on `player`, and tells the owner all of it and everyone
## which limbs are off, when it changed.
func _tell(player: PlayerController, model: BodyModel) -> void:
	var fields := BodyRules.shown_fields(model.body)
	var before: Dictionary = _told.get(player, {})
	if fields == before:
		return
	_told[player] = fields
	apply_effects(player, BodyRules.effects(model.body, config))
	var peer := int(player.get_meta(&"peer_id", 1))
	var missing := BodyRules.missing(model.body)
	if missing != player.limits.missing:
		Net.server_broadcast(&"body.limbs", {"peer": peer, "missing": missing})
	if peer == multiplayer.get_unique_id():
		_mine = model.body
		EventBus.publish(&"body.changed", {"player": player, "body": _mine})
	elif multiplayer.get_peers().has(peer):
		_receive_body.rpc_id(peer, fields)


## Client: my own body, from the server.
@rpc("authority", "call_remote", "reliable")
func _receive_body(fields: Dictionary) -> void:
	var player := _player_of(multiplayer.get_unique_id())
	if player == null or config.is_empty():
		return
	_mine = BodyRules.fresh(config)
	BodyRules.apply_fields(_mine, fields)
	apply_effects(player, BodyRules.effects(_mine, config))
	EventBus.publish(&"body.changed", {"player": player, "body": _mine})


## Everywhere: the limbs someone is without changed.
func _on_limbs(p: Dictionary) -> void:
	var peer := int(p["peer"])
	var missing: Array = p["missing"]
	if missing.is_empty():
		_missing.erase(peer)
	else:
		_missing[peer] = missing
	var player := _player_of(peer)
	if player != null:
		_show_limbs(player, missing)


static func _show_limbs(player: PlayerController, missing: Array) -> void:
	player.limits.missing.assign(missing)
	player.limits.crawling = BodyRules.LEGS.any(func(leg: String) -> bool: return StringName(leg) in player.limits.missing)


func _on_peer_joined(peer: int) -> void:
	if multiplayer.is_server() and not _missing.is_empty():
		_catch_up.rpc_id(peer, _missing)


@rpc("authority", "call_remote", "reliable")
func _catch_up(everyone: Dictionary) -> void:
	for peer: int in everyone:
		_on_limbs({"peer": peer, "missing": everyone[peer]})


## My own body on this instance (BodyRules), for the screens; empty while it is unknown.
func mine() -> Dictionary:
	return _mine


static func apply_effects(player: PlayerController, effects: Dictionary) -> void:
	player.limits.speed = float(effects["speed"])
	player.limits.can_sprint = bool(effects["sprint"])
	player.limits.crawling = bool(effects["crawl"])
	player.limits.spread = float(effects["sway"])
	player.limits.handling = float(effects["handling"])
	player.limits.one_handed = bool(effects["one_handed"])


func _player_of(peer: int) -> PlayerController:
	for group: StringName in [&"players", &"enemies"]:
		for node in get_tree().get_nodes_in_group(group):
			if int(node.get_meta(&"peer_id", 0)) == peer:
				return node as PlayerController
	return null


func _track_fall(player: PlayerController) -> void:
	if not player.is_physics_processing() or player.climbing or player.swimming:
		_falling.erase(player)
		return
	if not player.grounded():
		_falling[player] = maxf(0.0, -player.velocity.y)
		return
	if _falling.has(player):
		var speed := _falling[player]
		_falling.erase(player)
		server_land(player, speed)


## Server: someone met the ground at `speed` (m/s): each leg takes what is over the speed it can
## stand, far less for a broken one, so jumping on it hurts.
func server_land(player: PlayerController, speed: float) -> void:
	var falls: Dictionary = config["falls"]
	var health := player.get_node(^"Health") as HealthComponent
	var parts: Dictionary = model_of(player).body["parts"]
	for leg in BodyRules.LEGS:
		var over := speed - float(falls["broken_leg_safe_speed" if bool(parts[leg]["fracture"]) else "safe_speed"])
		if over > 0.0:
			health.server_apply_damage(over * float(falls["damage_per_speed"]), null, StringName(leg), BodyRules.FALL)


## Server: `player`'s body for their save, and back from it. Someone saved with nothing left in
## a vital part keeps the body their health gave them: nobody is restored dead.
func server_body_fields(player: PlayerController) -> Dictionary:
	var model := model_of(player)
	return BodyRules.to_fields(model.body) if model != null else {}


func server_restore_body(player: PlayerController, fields: Dictionary) -> void:
	var model := model_of(player)
	if model == null or fields.is_empty():
		return
	var body := model.body.duplicate(true)
	BodyRules.apply_fields(body, fields)
	if BodyRules.is_dead(body, config):
		return
	model.body = body
	(player.get_node(^"Health") as HealthComponent).server_drained()


## Server: `player`'s body as BodyRules keeps it, for playtests and the debug API.
func server_body(player: PlayerController) -> Dictionary:
	var model := model_of(player)
	return model.body.duplicate(true) if model != null else {}


## Server: hurts one part of `player` (playtests, the debug API). Returns the damage dealt.
func server_hurt(player: PlayerController, part: String, amount: float, kind: String = "round") -> float:
	var health := player.get_node_or_null(^"Health") as HealthComponent
	return health.server_apply_damage(amount, null, StringName(part), StringName(kind)) if health != null else 0.0
