extends Node
## Food and water (#568): what players carry to eat and drink, and how hungry and thirsty they
## are. The server decides; each player is told only their own. The module brings its own items,
## loot and trader goods, so without it nobody finds food or needs any.

const CONFIG := "res://modules/food/data/food.json"
const REQUIRED := {"drain_per_minute": TYPE_DICTIONARY, "sprint_drain": TYPE_FLOAT, "low": TYPE_FLOAT, "starving_per_second": TYPE_FLOAT, "starving_every": TYPE_FLOAT, "pep_pace": TYPE_FLOAT, "wobble_spread": TYPE_FLOAT, "pairs": TYPE_ARRAY, "still_speed": TYPE_FLOAT, "crate_rolls": TYPE_ARRAY, "warehouse_rolls": TYPE_ARRAY, "pocket_rolls": TYPE_ARRAY, "reward": TYPE_DICTIONARY, "colour": TYPE_ARRAY, "foods": TYPE_DICTIONARY}
const EAT := &"food.eat"
const TICK_EVERY := 0.25
const SPOIL_CHECK_EVERY := 5.0

var config: Dictionary = {}
## Server: everyone's stomach (FoodRules).
var _stomachs: Dictionary[PlayerController, Dictionary] = {}
## Server: what each player was last told.
var _told: Dictionary[PlayerController, Array] = {}
## Server: seconds each starving player has left until it hurts again.
var _starving: Dictionary[PlayerController, float] = {}
## Server: soldiers thrown by a smell -> `{stopped, unsteady}`, seconds left.
var _reeling: Dictionary[PlayerController, Dictionary] = {}
var _eating: Eating
var _tick_left := 0.0
var _spoil_left := 0.0
## My own `{energy, hydration}` as the server last sent it; empty while unknown.
var _mine: Dictionary = {}


func _ready() -> void:
	var data: Variant = Data.load_json(CONFIG)
	if not (data is Dictionary and Data.require(CONFIG, data, REQUIRED)):
		set_physics_process(false)
		return
	config = data
	add_to_group(&"food_api")
	_eating = Eating.new()
	_eating.name = "Eating"
	_eating.config = config
	_eating.stomach_of = func(player: PlayerController) -> Dictionary: return _stomachs.get(player, {})
	_eating.changed.connect(_on_eating)
	_eating.smelled.connect(_on_smelled)
	add_child(_eating)
	EventBus.subscribe(&"player.spawned", _on_player_spawned)
	EventBus.subscribe(EAT, _on_eat_asked)
	EventBus.subscribe(&"inventory.loot_spawned", _on_loot_spawned)
	EventBus.subscribe(&"inventory.item_stats", _on_item_stats)
	EventBus.subscribe(&"inventory.tile_tag", _on_tile_tag)
	EventBus.subscribe(&"inventory.screen_built", _on_screen_built)
	EventBus.subscribe(&"trader.stocking", _on_stocking)
	EventBus.subscribe(&"trader.appraise", _on_appraise)
	var inventory := _inventory()
	if inventory != null:
		inventory.call(&"add_items", brought())


func _exit_tree() -> void:
	EventBus.unsubscribe(&"player.spawned", _on_player_spawned)
	EventBus.unsubscribe(EAT, _on_eat_asked)
	EventBus.unsubscribe(&"inventory.loot_spawned", _on_loot_spawned)
	EventBus.unsubscribe(&"inventory.item_stats", _on_item_stats)
	EventBus.unsubscribe(&"inventory.tile_tag", _on_tile_tag)
	EventBus.unsubscribe(&"inventory.screen_built", _on_screen_built)
	EventBus.unsubscribe(&"trader.stocking", _on_stocking)
	EventBus.unsubscribe(&"trader.appraise", _on_appraise)


func _inventory() -> Node:
	return get_tree().get_first_node_in_group(&"inventory_api")


# --- Items --------------------------------------------------------------------------------

## The foods as the inventory takes items (its `add_items`).
func brought() -> Dictionary:
	var items := {}
	var weights := {}
	var in_warehouses := {}
	for id: String in config["foods"]:
		var food: Dictionary = config["foods"][id]
		var def := {"kind": "food"}
		for field: String in ["name", "short", "size", "model", "about", "price"]:
			def[field] = food[field]
		if food.has("eat"):
			def["use"] = {"event": String(EAT)}
			def["uses"] = uses_of(id)
		items[id] = def
		if float(food["loot"]) > 0.0:
			weights[id] = float(food["loot"])
		if food.has("warehouse"):
			in_warehouses[id] = float(food["warehouse"])
	return {
		"items": items,
		"kinds": {"food": config["colour"]},
		"categories": {"food": "food"},
		"loot": {
			"crates": {"rolls": config["crate_rolls"], "items": weights},
			"warehouse": {"rolls": config["warehouse_rolls"], "items": in_warehouses},
			"npc_loot": {"rolls": config["pocket_rolls"], "items": weights},
			"reward_loot": config["reward"],
		},
	}


## What eating `item` does, or {} for something nobody can eat.
func eating_of(item: String) -> Dictionary:
	return (config["foods"].get(item, {}) as Dictionary).get("eat", {})


func uses_of(item: String) -> int:
	return int(eating_of(item).get("uses", 1))


func _on_stocking(goods: Dictionary) -> void:
	for id: String in config["foods"]:
		if config["foods"][id].has("eat"):
			(goods["stock"] as Array).append({"item": id, "price": float(config["foods"][id]["price"])})
	# The last tab also holds whatever no tab names, so it stays last.
	var tabs: Array = goods["tabs"]
	tabs.insert(maxi(0, tabs.size() - 1), {"category": "food", "label": "Food"})


## A half-eaten loaf sells for less, and nobody buys an Allen key.
func _on_appraise(ask: Dictionary) -> void:
	var item := str(ask["item"])
	if not (config["foods"] as Dictionary).has(item):
		return
	if eating_of(item).is_empty():
		ask["refused"] = "no thanks"
	elif uses_of(item) > 1:
		ask["share"] = minf(1.0, float((ask["data"] as Dictionary).get("uses", uses_of(item))) / uses_of(item))


func _on_item_stats(ask: Dictionary) -> void:
	var item := str(ask.get("item", ""))
	var eating := eating_of(item)
	if eating.is_empty():
		return
	var rows: Array = ask["stats"]
	var pieces := FoodRules.bite(eating, uses_of(item))
	for need: Array in [["Energy", "energy"], ["Water", "hydration"]]:
		var gives := roundi(float(eating[need[1]]) * pieces)
		if gives != 0:
			rows.append({"label": need[0], "value": "%+d" % gives, "brief": true})
	if uses_of(item) > 1:
		rows.append({"label": "Left", "value": "%d of %d" % [int((ask.get("data", {}) as Dictionary).get("uses", uses_of(item))), uses_of(item)], "brief": true})
	rows.append({"label": "Takes", "value": "%.0f s" % FoodRules.seconds(eating), "brief": true})


func _on_tile_tag(ask: Dictionary) -> void:
	var item := str(ask.get("item", ""))
	if uses_of(item) > 1:
		ask["tag"] = ["%d" % int((ask.get("data", {}) as Dictionary).get("uses", uses_of(item))), UiPalette.TEXT]


## Fresh food left on the ground goes off, from when it was first put there: a world loaded
## from a save goes on counting.
func _on_loot_spawned(p: Dictionary) -> void:
	var minutes := float(eating_of(str(p["item"])).get("rots_minutes", 0.0))
	if minutes <= 0.0:
		return
	var loot := p["loot"] as Node
	var data: Dictionary = (loot.get_meta(&"data", {}) as Dictionary).duplicate()
	if data.has("spoils_at"):
		return
	data["spoils_at"] = Time.get_unix_time_from_system() + minutes * 60.0
	loot.set_meta(&"data", data)


# --- Server: hunger and thirst ------------------------------------------------------------

func _on_player_spawned(p: Dictionary) -> void:
	var player := p.get("player") as PlayerController
	if player == null:
		return
	if bool(p.get("local", false)) and DisplayServer.get_name() != "headless":
		var hud := FoodHud.new()
		hud.name = "FoodHud"
		hud.module = self
		hud.player = player
		player.add_child(hud)
	if player.is_in_group(&"players") and not multiplayer.is_server() and int(player.get_meta(&"peer_id", 0)) == multiplayer.get_unique_id() and not _mine.is_empty():
		_apply(player, _mine)
	if not multiplayer.is_server():
		return
	player.tree_exiting.connect(func() -> void:
		_stomachs.erase(player)
		_told.erase(player)
		_starving.erase(player)
		_reeling.erase(player)
		if is_inside_tree():
			_eating.stop(player))
	if player.is_in_group(&"players"):
		_stomachs[player] = FoodRules.fresh()


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return
	var prof := Prof.start()
	_eating.tick(delta)
	_tick_left -= delta
	if _tick_left <= 0.0:
		_tick(TICK_EVERY - _tick_left)
		_tick_left = TICK_EVERY
	Prof.stop(&"food/module:physics", prof)


func _tick(seconds: float) -> void:
	for player: PlayerController in _stomachs:
		if bool(player.get_meta(&"dead", false)):
			_stomachs[player] = FoodRules.fresh()
			_starving.erase(player)
		else:
			_digest(player, seconds)
		_tell(player)
	for soldier: PlayerController in _reeling.keys():
		var reel: Dictionary = _reeling[soldier]
		reel["stopped"] = float(reel["stopped"]) - seconds
		reel["unsteady"] = float(reel["unsteady"]) - seconds
		soldier.limits.retching = float(reel["stopped"]) > 0.0
		soldier.limits.pace = 0.0 if soldier.limits.retching else 1.0
		soldier.limits.unsteady = float(config["wobble_spread"]) if float(reel["unsteady"]) > 0.0 else 1.0
		if float(reel["stopped"]) <= 0.0 and float(reel["unsteady"]) <= 0.0:
			_reeling.erase(soldier)
	_spoil_left -= seconds
	if _spoil_left <= 0.0:
		_spoil_left = SPOIL_CHECK_EVERY
		if _inventory() != null:
			_inventory().call(&"server_clear_spoiled", Time.get_unix_time_from_system())


func _digest(player: PlayerController, seconds: float) -> void:
	var health := player.get_node_or_null(^"Health") as HealthComponent
	if health == null:
		return
	var bodies := get_tree().get_first_node_in_group(&"body_api")
	var effort := float(bodies.call(&"server_drain_of", player)) if bodies != null else 1.0
	if player.can_process() and player.is_sprinting():
		effort *= float(config["sprint_drain"])
	if health.invulnerable:
		effort = 0.0
	var stomach := _stomachs[player]
	FoodRules.tick(stomach, seconds, effort, config)
	var out := FoodRules.empty(stomach)
	if out == 0:
		_starving.erase(player)
		return
	# In steps, so each is felt as a hit rather than a health bar that creeps.
	var every := float(config["starving_every"])
	_starving[player] = float(_starving.get(player, every)) - seconds
	if _starving[player] <= 0.0:
		_starving[player] = every
		health.server_apply_damage(float(config["starving_per_second"]) * every * out)


## Server: puts the stomach's state to work on its owner and tells them, when it changed.
func _tell(player: PlayerController) -> void:
	var stomach := _stomachs[player]
	var news := [ceili(float(stomach["energy"])), ceili(float(stomach["hydration"])), float(stomach["pep"]) > 0.0, float(stomach["wobble"]) > 0.0]
	if _told.get(player, []) == news:
		return
	_told[player] = news
	var peer := int(player.get_meta(&"peer_id", 1))
	_apply(player, _as_stomach(news))
	if peer == multiplayer.get_unique_id():
		_receive(news)
	elif multiplayer.get_peers().has(peer):
		_receive.rpc_id(peer, news)


@rpc("authority", "call_remote", "reliable")
func _receive(news: Array) -> void:
	_mine = _as_stomach(news)
	if multiplayer.is_server():
		return
	for node in get_tree().get_nodes_in_group(&"players"):
		if int(node.get_meta(&"peer_id", 0)) == multiplayer.get_unique_id():
			_apply(node as PlayerController, _mine)


static func _as_stomach(news: Array) -> Dictionary:
	return {"energy": float(news[0]), "hydration": float(news[1]), "pep": float(news[2]), "wobble": float(news[3])}


func _apply(player: PlayerController, stomach: Dictionary) -> void:
	var effects := FoodRules.effects(stomach, config)
	player.limits.exhausted = bool(effects["exhausted"])
	player.limits.pace = float(effects["pace"])
	player.limits.unsteady = float(effects["unsteady"])


## Client: my own `{energy, hydration, ...}`, or {} before the server has said.
func needs_of_me() -> Dictionary:
	return _mine


# --- Eating -------------------------------------------------------------------------------

func _on_eat_asked(ask: Dictionary) -> void:
	ask["handled"] = true
	ask["used"] = server_eat(int(ask["peer"]), str(ask["item"]))


## Server: starts `peer` eating an `item` they carry. Returns whether it began.
func server_eat(peer: int, item: String) -> bool:
	for player: PlayerController in _stomachs:
		if int(player.get_meta(&"peer_id", 0)) == peer:
			var why := _eating.start(player, item)
			if not why.is_empty():
				_tell_eating(peer, {"item": item, "refused": why})
			return why.is_empty()
	return false


func _on_eating(player: PlayerController, news: Dictionary) -> void:
	_tell_eating(int(player.get_meta(&"peer_id", 1)), news)


func _tell_eating(peer: int, news: Dictionary) -> void:
	if peer == multiplayer.get_unique_id():
		_receive_eating(news)
	elif multiplayer.get_peers().has(peer):
		_receive_eating.rpc_id(peer, news)


@rpc("authority", "call_remote", "reliable")
func _receive_eating(news: Dictionary) -> void:
	EventBus.publish(&"food.eating", news)


## Server: `player` opened something that smells: everyone sees it over them, and those too close
## lose their aim. Soldiers stop to retch.
func _on_smelled(player: PlayerController, stink: Dictionary) -> void:
	Net.server_broadcast(&"food.stink", {"peer": int(player.get_meta(&"peer_id", 1)), "seconds": float(stink["seconds"])})
	var radius := float(stink["radius"])
	if radius <= 0.0:
		return
	for near: PlayerController in _stomachs:
		if near.global_position.distance_to(player.global_position) <= radius:
			_stomachs[near]["wobble"] = maxf(float(_stomachs[near]["wobble"]), float(stink["wobble"]))
	for node in get_tree().get_nodes_in_group(&"enemies"):
		var soldier := node as PlayerController
		if soldier != null and not bool(soldier.get_meta(&"dead", false)) and soldier.global_position.distance_to(player.global_position) <= radius:
			_reeling[soldier] = {"stopped": float(stink["retch"]), "unsteady": float(stink["wobble"])}


func _on_screen_built(p: Dictionary) -> void:
	if bool(p["two_sided"]):
		return
	var panel := FoodPanel.new()
	panel.module = self
	(p["sides"] as Control).get_child(0).add_child(panel)


# --- Saves, playtests, the debug API ------------------------------------------------------

func server_stomach_fields(player: PlayerController) -> Dictionary:
	return FoodRules.to_fields(_stomachs[player]) if _stomachs.has(player) else {}


func server_restore_stomach(player: PlayerController, fields: Dictionary) -> void:
	if _stomachs.has(player):
		FoodRules.apply_fields(_stomachs[player], fields)


func server_stomach(player: PlayerController) -> Dictionary:
	return (_stomachs.get(player, {}) as Dictionary).duplicate(true)


## Server: sets `energy` or `hydration` of `player`.
func server_set_need(player: PlayerController, need: String, value: float) -> void:
	if _stomachs.has(player) and need in ["energy", "hydration"]:
		_stomachs[player][need] = clampf(value, 0.0, FoodRules.FULL)
