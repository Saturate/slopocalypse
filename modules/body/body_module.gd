extends Node
## A body in parts (#567): gives every person's HealthComponent a BodyModel on the server, runs
## their bleeding, and hurts players' legs when they fall. Without this module health is one
## number again.

const CONFIG := "res://modules/body/data/body.json"
const REQUIRED := {"parts": TYPE_DICTIONARY, "vital": TYPE_ARRAY, "overflow": TYPE_FLOAT, "wounds": TYPE_DICTIONARY, "bleeding": TYPE_DICTIONARY, "sever": TYPE_DICTIONARY, "surgery": TYPE_DICTIONARY, "blast_on_limbs": TYPE_FLOAT, "falls": TYPE_DICTIONARY, "effects": TYPE_DICTIONARY}

var config: Dictionary = {}
var _rng := RandomNumberGenerator.new()
## Server: everyone with a body.
var _models: Dictionary[PlayerController, BodyModel] = {}
## Server: how fast each player in the air was falling last tick.
var _falling: Dictionary[PlayerController, float] = {}


func _ready() -> void:
	var data: Variant = Data.load_json(CONFIG)
	if not (data is Dictionary and Data.require(CONFIG, data, REQUIRED)):
		set_physics_process(false)
		return
	config = data
	add_to_group(&"body_api")
	EventBus.subscribe(&"player.spawned", _on_player_spawned)


func _exit_tree() -> void:
	EventBus.unsubscribe(&"player.spawned", _on_player_spawned)


func model_of(player: PlayerController) -> BodyModel:
	return _models.get(player)


func _on_player_spawned(p: Dictionary) -> void:
	var player := p.get("player") as PlayerController
	var health := player.get_node_or_null(^"Health") as HealthComponent if player != null else null
	if health == null or not multiplayer.is_server():
		return
	var model := BodyModel.new(player, config, health.max_health / 100.0, _rng)
	health.model = model
	health.server_reset()
	health.damaged.connect(func(_amount: float, source: Node) -> void:
		model.last_source = source.get_instance_id() if source != null else 0)
	_models[player] = model
	player.tree_exiting.connect(func() -> void:
		_models.erase(player)
		_falling.erase(player))


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return
	var prof := Prof.start()
	for player: PlayerController in _models.keys():
		if player.get_meta(&"dead", false):
			_falling.erase(player)
			continue
		var model: BodyModel = _models[player]
		var health := player.get_node(^"Health") as HealthComponent
		if not health.invulnerable and BodyRules.tick(model.body, delta, config) > 0.0:
			health.server_drained(instance_from_id(model.last_source) as Node if is_instance_id_valid(model.last_source) else null)
		# Soldiers are dropped in and fall asleep in the air far from anyone; only players fall.
		if player.is_in_group(&"players"):
			_track_fall(player, health)
	Prof.stop(&"body/module:physics", prof)


func _track_fall(player: PlayerController, health: HealthComponent) -> void:
	if not player.is_physics_processing() or player.climbing or player.swimming:
		_falling.erase(player)
		return
	if not player.grounded():
		_falling[player] = maxf(0.0, -player.velocity.y)
		return
	if _falling.has(player):
		var speed := _falling[player]
		_falling.erase(player)
		server_land(health, speed)


## Server: someone met the ground at `speed` (m/s): each leg takes what is over the safe speed.
func server_land(health: HealthComponent, speed: float) -> void:
	var falls: Dictionary = config["falls"]
	var over := speed - float(falls["safe_speed"])
	if over <= 0.0:
		return
	for leg in BodyRules.LEGS:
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
