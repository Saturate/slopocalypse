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
var _told: Dictionary[PlayerController, PackedByteArray] = {}
var _treating: Treating
var _tell_left := 0.0
## Every player's body by peer, as the screens here show it.
var _bodies: Dictionary[int, Dictionary] = {}
## What my next medical item is for: a part ("" for the one that needs it most) of this peer.
var picked_part := ""
var picked_peer := 0
var _panel: BodyPanel
## Peer or soldier id -> the limbs that are off, for everyone who has lost any.
var _missing: Dictionary[int, Array] = {}


func _ready() -> void:
	var data: Variant = Data.load_json(CONFIG)
	if not (data is Dictionary and Data.require(CONFIG, data, REQUIRED)):
		set_physics_process(false)
		return
	config = data
	_treating = Treating.new()
	_treating.name = "Treating"
	_treating.config = config
	_treating.model_of = model_of
	_treating.changed.connect(_on_treating)
	add_child(_treating)
	EventBus.subscribe(&"body.treat", _on_treat_asked)
	EventBus.subscribe(&"inventory.using", _on_using)
	EventBus.subscribe(&"inventory.screen_built", _on_screen_built)
	EventBus.subscribe(&"inventory.dropped_at", _on_dropped_at)
	EventBus.subscribe(&"inventory.item_stats", _on_item_stats)
	EventBus.subscribe(&"inventory.tile_tag", _on_tile_tag)
	EventBus.subscribe(&"trader.appraise", _on_appraise)
	add_to_group(&"body_api")
	EventBus.subscribe(&"player.spawned", _on_player_spawned)
	EventBus.subscribe(&"body.limbs", _on_limbs)
	EventBus.subscribe(&"body.changed", _on_changed)
	Net.peer_joined.connect(_on_peer_joined)


func _exit_tree() -> void:
	EventBus.unsubscribe(&"body.treat", _on_treat_asked)
	EventBus.unsubscribe(&"inventory.using", _on_using)
	EventBus.unsubscribe(&"inventory.screen_built", _on_screen_built)
	EventBus.unsubscribe(&"inventory.dropped_at", _on_dropped_at)
	EventBus.unsubscribe(&"inventory.item_stats", _on_item_stats)
	EventBus.unsubscribe(&"inventory.tile_tag", _on_tile_tag)
	EventBus.unsubscribe(&"trader.appraise", _on_appraise)
	EventBus.unsubscribe(&"player.spawned", _on_player_spawned)
	EventBus.unsubscribe(&"body.limbs", _on_limbs)
	EventBus.unsubscribe(&"body.changed", _on_changed)
	if Net.peer_joined.is_connected(_on_peer_joined):
		Net.peer_joined.disconnect(_on_peer_joined)


func model_of(player: PlayerController) -> BodyModel:
	return _models.get(player)


func _on_player_spawned(p: Dictionary) -> void:
	var player := p.get("player") as PlayerController
	var health := player.get_node_or_null(^"Health") as HealthComponent if player != null else null
	if health == null:
		return
	var on_server := multiplayer.is_server()
	player.tree_exiting.connect(func() -> void:
		_models.erase(player)
		_falling.erase(player)
		_told.erase(player)
		# When the whole game closes this module has left before the players do.
		if is_inside_tree():
			_treating.forget(player)
		_bodies.erase(int(player.get_meta(&"peer_id", 1)))
		# Soldiers far away leave this instance and come back as they were; the server only
		# tells what changed, so what they lost is remembered here.
		if on_server or player.is_in_group(&"players"):
			_missing.erase(int(player.get_meta(&"peer_id", 1))))
	if bool(p.get("local", false)) and DisplayServer.get_name() != "headless":
		var hud := BodyHud.new()
		hud.name = "BodyHud"
		hud.module = self
		hud.player = player
		player.add_child(hud)
	if not multiplayer.is_server():
		var id := int(player.get_meta(&"peer_id", 0))
		_show_limbs(player, _missing.get(id, []))
		if id == multiplayer.get_unique_id() and _bodies.has(id):
			apply_effects(player, BodyRules.effects(_bodies[id], config))
		return
	var model := BodyModel.new(player, config, health.max_health / 100.0, _rng)
	health.model = model
	health.server_reset()
	health.damaged.connect(func(_amount: float, source: Node) -> void:
		model.last_source = source.get_instance_id() if source != null else 0)
	model.severed.connect(func(part: String) -> void: _treating.drop_limb(player, part))
	_models[player] = model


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
		if telling:
			model.restless = BodyRules.restless(model.body)
		if model.restless and not health.invulnerable and BodyRules.tick(model.body, delta, config) > 0.0:
			health.server_drained(instance_from_id(model.last_source) as Node if is_instance_id_valid(model.last_source) else null)
		# Soldiers are dropped in and fall asleep in the air far from anyone; only players fall.
		if player.is_in_group(&"players"):
			_track_fall(player)
		if telling:
			_tell(player, model)
	_treating.tick(delta)
	Prof.stop(&"body/module:physics", prof)


## Server: puts the body's state to work on `player`, and tells the players how every player is
## and everyone which limbs are off, when it changed.
func _tell(player: PlayerController, model: BodyModel) -> void:
	var bytes := BodyRules.pack(model.body, config)
	if _told.has(player) and _told[player] == bytes:
		return
	_told[player] = bytes
	apply_effects(player, BodyRules.effects(model.body, config))
	var peer := int(player.get_meta(&"peer_id", 1))
	var missing := BodyRules.missing(model.body)
	if missing != player.limits.missing:
		Net.server_broadcast(&"body.limbs", {"peer": peer, "missing": missing})
	if player.is_in_group(&"players"):
		Net.server_broadcast(&"body.changed", {"peer": peer, "body": bytes})


## Everywhere: how a player is now. The one who plays here is held back by it too.
func _on_changed(p: Dictionary) -> void:
	var peer := int(p["peer"])
	_bodies[peer] = BodyRules.unpack(p["body"], config)
	if multiplayer.is_server() or peer != multiplayer.get_unique_id():
		return
	var player := _player_of(peer)
	if player != null:
		apply_effects(player, BodyRules.effects(_bodies[peer], config))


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
	if not multiplayer.is_server():
		return
	var bodies := {}
	for player: PlayerController in _told:
		if player.is_in_group(&"players"):
			bodies[int(player.get_meta(&"peer_id", 1))] = _told[player]
	_catch_up.rpc_id(peer, _missing, bodies)


@rpc("authority", "call_remote", "reliable")
func _catch_up(limbs: Dictionary, bodies: Dictionary) -> void:
	for peer: int in limbs:
		_on_limbs({"peer": peer, "missing": limbs[peer]})
	for peer: int in bodies:
		_on_changed({"peer": peer, "body": bodies[peer]})


# --- Treating -----------------------------------------------------------------------------

## Server: starts `medic` (a peer) treating `patient` (a peer) with an item they carry; an empty
## `part` is the one that needs it most. Returns whether it began.
func server_treat(medic: int, patient: int, item: String, part: String = "") -> bool:
	var by := _player_of(medic)
	var why := _treating.start(by, _player_of(patient), item, part) if by != null else "not now"
	if not why.is_empty() and by != null:
		_tell_treating(medic, {"item": item, "refused": why})
	return why.is_empty()


## Client: treats whoever and whatever is picked (yourself, the part that needs it most,
## unless the body panel says otherwise) with `item`.
func request_treat(item: String) -> void:
	# Only the open panel shows who and what is picked; a key press in the field is for yourself.
	var picking := is_instance_valid(_panel) and _panel.is_visible_in_tree()
	var patient := picked_or_me() if picking else multiplayer.get_unique_id()
	var part := picked_part if picking else ""
	if multiplayer.is_server():
		server_treat(multiplayer.get_unique_id(), patient, item, part)
	else:
		_request_treat.rpc_id(1, patient, item, part)


@rpc("any_peer", "call_remote", "reliable")
func _request_treat(patient: int, item: String, part: String) -> void:
	if multiplayer.is_server():
		server_treat(multiplayer.get_remote_sender_id(), patient, item, part)


func _on_screen_built(p: Dictionary) -> void:
	if bool(p["two_sided"]):
		return
	_panel = BodyPanel.new()
	_panel.module = self
	(p["sides"] as Control).add_child(_panel)


## A medical item let go over the body figure treats the part under it.
func _on_dropped_at(ask: Dictionary) -> void:
	if not is_instance_valid(_panel) or not _panel.over_figure(ask["at"]):
		return
	ask["handled"] = true
	if not bool(ask["theirs"]) and (config["treatments"] as Dictionary).has(str(ask["item"])):
		picked_part = str(_panel.part_under(ask["at"]))
		request_treat(str(ask["item"]))


func picked_or_me() -> int:
	return picked_peer if picked_peer != 0 else multiplayer.get_unique_id()


## Whether `mate` is there to be treated: alive, and not parked while they drive.
static func is_about(mate: PlayerController) -> bool:
	return not bool(mate.get_meta(&"dead", false)) and mate.can_process() and mate.is_visible_in_tree()


## Me, then the teammates close enough to treat, the nearest first.
func people_in_reach() -> Array[int]:
	var out: Array[int] = [multiplayer.get_unique_id()]
	var me := _player_of(out[0])
	if me == null:
		return out
	var away: Dictionary[int, float] = {}
	for node in get_tree().get_nodes_in_group(&"players"):
		var mate := node as PlayerController
		if mate == null or mate == me or not is_about(mate):
			continue
		var distance := mate.global_position.distance_to(me.global_position)
		if distance <= float(config["treating"]["reach"]):
			away[int(mate.get_meta(&"peer_id", 0))] = distance
	var mates := away.keys()
	mates.sort_custom(func(a: int, b: int) -> bool: return away[a] < away[b])
	out.append_array(mates)
	return out


## The hurt teammate I stand beside, the nearest first, or 0. Also 0 while I bleed: my own
## wounds come first.
func hurt_in_reach() -> int:
	var mine := body_of(multiplayer.get_unique_id())
	if not mine.is_empty() and BodyScreen.is_bleeding(mine):
		return 0
	for peer in people_in_reach().slice(1):
		var body := body_of(peer)
		if not body.is_empty() and not BodyScreen.all_signs(body).is_empty():
			return peer
	return 0


func name_of(peer: int) -> String:
	if peer == multiplayer.get_unique_id():
		return "You"
	var player := _player_of(peer)
	return str(player.get_meta(&"player_name", "Teammate")) if player != null else "Teammate"


## This instance is about to ask the server to use an item: a medical one goes with who and
## which part it is for.
func _on_using(ask: Dictionary) -> void:
	if (config["treatments"] as Dictionary).has(str(ask["item"])):
		ask["asked"] = true
		request_treat(str(ask["item"]))


func _on_treat_asked(ask: Dictionary) -> void:
	ask["handled"] = true
	ask["used"] = server_treat(int(ask["peer"]), int(ask["peer"]), str(ask["item"]))


## Server: tells the medic, and a teammate being treated, how a treatment is going.
func _on_treating(job: Dictionary) -> void:
	var medic := int((job["medic"] as Node).get_meta(&"peer_id", 1))
	var told := {"item": job["item"], "part": job["part"], "seconds": job["seconds"], "done": job["done"], "medic": medic}
	if is_instance_valid(job["patient"]):
		told["patient"] = int((job["patient"] as Node).get_meta(&"peer_id", 1))
	_tell_treating(medic, told)
	if is_instance_valid(job["patient"]) and job["patient"] != job["medic"]:
		_tell_treating(int(told["patient"]), told)


func _tell_treating(peer: int, news: Dictionary) -> void:
	if peer == multiplayer.get_unique_id():
		_receive_treating(news)
	elif multiplayer.get_peers().has(peer):
		_receive_treating.rpc_id(peer, news)


@rpc("authority", "call_remote", "reliable")
func _receive_treating(news: Dictionary) -> void:
	EventBus.publish(&"body.treating", news)


## How many uses a medical item has left, on its tile and in its details.
func _uses_of(item: String, data: Dictionary) -> Vector2i:
	var kind: Dictionary = (config["treatments"] as Dictionary).get(item, {})
	var most := int(kind.get("uses", 0))
	return Vector2i(int(data.get("uses", most)), most)


func _on_item_stats(ask: Dictionary) -> void:
	var item := str(ask.get("item", ""))
	var kind: Dictionary = (config["treatments"] as Dictionary).get(item, {})
	if kind.is_empty():
		return
	var rows: Array = ask["stats"]
	var uses := _uses_of(item, ask.get("data", {}))
	if uses.y > 1:
		rows.append({"label": "Uses", "value": "%d of %d" % [uses.x, uses.y], "brief": true})
	rows.append({"label": "Takes", "value": "%.1f s" % float(kind["seconds"]), "brief": true})


func _on_tile_tag(ask: Dictionary) -> void:
	var uses := _uses_of(str(ask.get("item", "")), ask.get("data", {}))
	if uses.y > 1:
		ask["tag"] = ["%d" % uses.x, UiPalette.TEXT]


## A half-used kit sells for half, a limb for the least the trader pays.
func _on_appraise(ask: Dictionary) -> void:
	var item := str(ask["item"])
	var uses := _uses_of(item, ask["data"])
	if uses.y > 0:
		ask["share"] = float(uses.x) / uses.y
	elif item.begins_with("limb_"):
		ask["share"] = 0.0


## The body of the player `peer` (BodyRules) as this instance knows it; empty while unknown.
func body_of(peer: int) -> Dictionary:
	return _bodies.get(peer, {})


static func apply_effects(player: PlayerController, effects: Dictionary) -> void:
	player.limits.speed = float(effects["speed"])
	player.limits.can_sprint = bool(effects["sprint"])
	player.limits.crawling = bool(effects["crawl"])
	player.limits.spread = float(effects["sway"])
	player.limits.handling = float(effects["handling"])
	player.limits.one_handed = bool(effects["one_handed"])


func _player_of(peer: int) -> PlayerController:
	for group: StringName in [&"players", &"enemies", &"civilians"]:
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


## Server: how much faster than usual `player`'s wounds use up food and water.
func server_drain_of(player: PlayerController) -> float:
	var model := model_of(player)
	return float(BodyRules.effects(model.body, config)["drain"]) if model != null else 1.0


## Server: takes `player`'s pain away for `seconds`, as painkillers do.
func server_dull_pain(player: PlayerController, seconds: float) -> void:
	var model := model_of(player)
	if model != null:
		model.body["painkillers"] = maxf(float(model.body["painkillers"]), seconds)
		model.restless = true


## Server: whether `player` is treating someone: their hands are full.
func server_is_treating(player: PlayerController) -> bool:
	return _treating.is_treating(player)


## How many signs stand beside the health bar for `peer`, so others can stand after them.
func signs_shown(peer: int) -> int:
	var body := body_of(peer)
	return BodyScreen.all_signs(body).size() if not body.is_empty() else 0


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


## Server: sets one field of one part of `player` (playtests, the debug API).
func server_set_part(player: PlayerController, part: String, field: String, value: float) -> void:
	var model := model_of(player)
	if model != null:
		BodyRules.apply_fields(model.body, BodyRules.to_fields(model.body).merged({"%s.%s" % [part, field]: value}, true))
		(player.get_node(^"Health") as HealthComponent).server_drained()


## Server: hurts one part of `player` (playtests, the debug API). Returns the damage dealt.
func server_hurt(player: PlayerController, part: String, amount: float, kind: String = "round") -> float:
	var health := player.get_node_or_null(^"Health") as HealthComponent
	return health.server_apply_damage(amount, null, StringName(part), StringName(kind)) if health != null else 0.0
