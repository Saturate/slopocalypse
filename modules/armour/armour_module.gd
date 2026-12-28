extends Node
## Armour (#565): vests and helmets worn in their own gear slots. A gun asks what reaches the
## body (`weapon.hit_body`); the server answers by the round, the class and what is left of
## the armour, and wears it down. How worn a piece is lives with the item, so it survives
## being dropped, looted and saved. Everyone hears what each person wears (`armour.worn`)
## to draw it and to slow them down by it.

const CONFIG := "res://modules/armour/data/armour.json"
const REQUIRED := {"items": TYPE_DICTIONARY, "rules": TYPE_DICTIONARY, "zones": TYPE_DICTIONARY, "repair": TYPE_DICTIONARY, "soldiers": TYPE_DICTIONARY}
## How much of its worn depth a vest on the ground keeps.
const EMPTY_VEST_DEPTH := 0.35
## How far (radians) the arm that held the handguard falls open on a body in a vest: ragdoll
## parts pass through each other, so it would lie inside the plate it was held across.
const SUPPORT_ARM_OPENS := 0.9
const SUPPORT_ARM_SLACK := 15.0
const HELMET_TIPPED := PI / 2.0
const SLOTS: Array[String] = ["armour", "helmet"]

var config: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _camp: CampLayout
## Peer (or soldier) id -> {slot: item} for everyone wearing something.
var _worn: Dictionary[int, Dictionary] = {}
## Server: whose gear changed this frame, told to everyone once it is over: a body that falls
## must fall in its armour, and the slots empty before its death is sent out.
var _changed: Dictionary[int, bool] = {}


func _ready() -> void:
	var data: Variant = Data.load_json(CONFIG)
	if not (data is Dictionary and Data.require(CONFIG, data, REQUIRED)):
		return
	config = data
	EventBus.subscribe(&"world.ready", _on_world_ready)
	EventBus.subscribe(&"player.spawned", _on_player_spawned)
	EventBus.subscribe(&"inventory.slot_changed", _on_slot_changed)
	EventBus.subscribe(&"inventory.item_model", _on_item_model)
	EventBus.subscribe(&"inventory.item_stats", _on_item_stats)
	EventBus.subscribe(&"inventory.tile_tag", _on_tile_tag)
	EventBus.subscribe(&"weapon.hit_body", _on_hit_body)
	EventBus.subscribe(&"trader.appraise", _on_appraise)
	EventBus.subscribe(&"armour.worn", _on_worn)
	EventBus.subscribe(&"inventory.loot_spawned", _on_loot_spawned)
	EventBus.subscribe(&"player.corpse_fell", _on_corpse_fell)
	Net.peer_joined.connect(_on_peer_joined)


func _exit_tree() -> void:
	EventBus.unsubscribe(&"world.ready", _on_world_ready)
	EventBus.unsubscribe(&"player.spawned", _on_player_spawned)
	EventBus.unsubscribe(&"inventory.slot_changed", _on_slot_changed)
	EventBus.unsubscribe(&"inventory.item_model", _on_item_model)
	EventBus.unsubscribe(&"inventory.item_stats", _on_item_stats)
	EventBus.unsubscribe(&"inventory.tile_tag", _on_tile_tag)
	EventBus.unsubscribe(&"weapon.hit_body", _on_hit_body)
	EventBus.unsubscribe(&"trader.appraise", _on_appraise)
	EventBus.unsubscribe(&"armour.worn", _on_worn)
	EventBus.unsubscribe(&"inventory.loot_spawned", _on_loot_spawned)
	EventBus.unsubscribe(&"player.corpse_fell", _on_corpse_fell)
	if Net.peer_joined.is_connected(_on_peer_joined):
		Net.peer_joined.disconnect(_on_peer_joined)


## What `item` is as armour (armour.json `items`), or {} for anything else.
func piece(item: String) -> Dictionary:
	return (config.get("items", {}) as Dictionary).get(item, {})


## `{left, most}` durability of `item` whose own data is `data`: new when it has none.
func condition(item: String, data: Dictionary) -> Dictionary:
	var most := float(data.get("most", piece(item).get("durability", 0.0)))
	return {"left": clampf(float(data.get("durability", most)), 0.0, most), "most": most}


func _inventory() -> Node:
	return get_tree().get_first_node_in_group(&"inventory_api")


func _on_world_ready(payload: Dictionary) -> void:
	_camp = CampLayout.of_ready(payload)


# --- Hits ---------------------------------------------------------------------------------

## Server: a round is about to hurt someone: `{target, point, headshot, round, damage,
## armour}`. Takes `damage` down to what reaches the body and sets `armour` to what happened
## (ArmourRules.Result), wearing down the piece that covers the spot.
func _on_hit_body(ask: Dictionary) -> void:
	var target := ask.get("target") as Node3D
	var inventory := _inventory()
	if not multiplayer.is_server() or target == null or inventory == null or not target.has_meta(&"peer_id"):
		return
	var peer := int(target.get_meta(&"peer_id"))
	var zone := "head" if bool(ask.get("headshot", false)) else ArmourRules.zone_at(_height_share(target, ask["point"]), config["zones"])
	for slot in SLOTS:
		var worn: Dictionary = inventory.call(&"slot_item", peer, slot)
		var kind := piece(str(worn.get("item", "")))
		if kind.is_empty() or not (kind["zones"] as Array).has(zone):
			continue
		var data: Dictionary = (worn["data"] as Dictionary).duplicate(true)
		var now := condition(str(worn["item"]), data)
		var share := float(now["left"]) / maxf(float(now["most"]), 1.0)
		var out := ArmourRules.hit(float(ask["damage"]), ask["round"], float(kind["class"]), share, _rng.randf(), config["rules"])
		ask["damage"] = out["damage"]
		ask["armour"] = out["result"]
		data["durability"] = maxf(0.0, float(now["left"]) - float(out["wear"]))
		data["most"] = now["most"]
		inventory.call(&"server_set_item_data", peer, int(worn["uid"]), data, peer > 0)
		return


static func _height_share(target: Node3D, point: Vector3) -> float:
	var body := target as PlayerController
	var tall := body.height() if body != null else 1.8
	return (point.y - target.global_position.y) / maxf(tall, 0.1)


# --- Who wears what -----------------------------------------------------------------------

func _on_player_spawned(p: Dictionary) -> void:
	var player := p["player"] as PlayerController
	if player == null:
		return
	var peer := int(player.get_meta(&"peer_id", 1))
	if multiplayer.is_server():
		player.tree_exiting.connect(func() -> void: _worn.erase(peer))
		if bool(p.get("npc", false)) and not bool(p.get("unarmed", false)):
			_dress_soldier(peer, player)
	_apply(player)


## Server: what a soldier wears, by how deep in the map it spawned and its faction, already
## worn down.
func _dress_soldier(peer: int, soldier: Node3D) -> void:
	var inventory := _inventory()
	if inventory == null:
		return
	var distance := _camp.distance(soldier.global_position) if _camp != null else 0.0
	var soldiers: Dictionary = config["soldiers"]
	var pieces := ArmourRules.soldier_wears(soldiers, config["items"], distance, str(soldier.get_meta(&"faction", "")), _rng)
	for slot: String in pieces:
		var item := str(pieces[slot])
		var most := float(piece(item)["durability"])
		var worn: Array = soldiers["worn"]
		var left := roundf(most * _rng.randf_range(float(worn[0]), float(worn[1])))
		inventory.call(&"server_wear", peer, slot, item, {"durability": left, "most": most})


## Server: puts `item`, new, on `person` (playtests, the debug API). False when it
## is no armour or they already wear one there.
func server_dress(person: Node, item: String) -> bool:
	var inventory := _inventory()
	if not multiplayer.is_server() or person == null or inventory == null or piece(item).is_empty():
		return false
	return bool(inventory.call(&"server_wear", int(person.get_meta(&"peer_id", 1)), str(piece(item)["slot"]), item))


## Server: `{item, left, most}` of what `person` wears in `slot`, or {}.
func server_condition(person: Node, slot: String) -> Dictionary:
	var inventory := _inventory()
	if person == null or inventory == null:
		return {}
	var worn: Dictionary = inventory.call(&"slot_item", int(person.get_meta(&"peer_id", 1)), slot)
	var out := condition(str(worn.get("item", "")), worn.get("data", {}))
	out["item"] = worn.get("item", "")
	return out if not worn.is_empty() else {}


## Server: a vest or helmet went on or off someone.
func _on_slot_changed(p: Dictionary) -> void:
	if not multiplayer.is_server() or not SLOTS.has(str(p.get("slot", ""))):
		return
	var peer := int(p["peer"])
	var item := str(p.get("item", ""))
	if item.is_empty() and not _worn.has(peer) and not _changed.has(peer):
		return
	if _changed.is_empty():
		_tell_changes.call_deferred()
	_changed[peer] = true


func _tell_changes() -> void:
	var inventory := _inventory()
	for peer: int in _changed:
		var worn := {}
		for slot in SLOTS:
			var item := str((inventory.call(&"slot_item", peer, slot) as Dictionary).get("item", "")) if inventory != null else ""
			if not piece(item).is_empty():
				worn[slot] = item
		if worn != _worn.get(peer, {}):
			Net.server_broadcast(&"armour.worn", {"peer": peer, "worn": worn})
	_changed.clear()


## Everywhere: what someone wears now.
func _on_worn(p: Dictionary) -> void:
	var peer := int(p["peer"])
	var worn: Dictionary = p["worn"]
	if worn.is_empty():
		_worn.erase(peer)
	else:
		_worn[peer] = worn
	for group: StringName in [&"players", &"enemies"]:
		for node in get_tree().get_nodes_in_group(group):
			if node is PlayerController and int(node.get_meta(&"peer_id", 1)) == peer:
				_apply(node as PlayerController)


func _apply(player: PlayerController) -> void:
	var worn: Dictionary = _worn.get(int(player.get_meta(&"peer_id", 1)), {})
	var speed := 1.0
	for slot: String in worn:
		speed *= 1.0 - float(piece(str(worn[slot])).get("slowdown", 0.0))
	player.worn_speed_multiplier = speed
	if DisplayServer.get_name() != "headless":
		WornArmour.show_on(player, worn)


## Server: someone who joins late learns what everyone wears.
func _on_peer_joined(peer: int) -> void:
	if multiplayer.is_server() and not _worn.is_empty():
		_catch_up.rpc_id(peer, _worn)


@rpc("authority", "call_remote", "reliable")
func _catch_up(everyone: Dictionary) -> void:
	for peer: int in everyone:
		_on_worn({"peer": peer, "worn": everyone[peer]})


# --- Items on screens and at the stall ----------------------------------------------------

func _on_item_model(ask: Dictionary) -> void:
	if ask.get("model") == null and not piece(str(ask.get("item", ""))).is_empty():
		ask["model"] = WornArmour.model_of(str(ask["item"]))


## Armour on the ground: a vest lies on its back, collapsed with nobody in
## it, a helmet on its side (standing, its chin straps hold it up like a stalk).
func _on_loot_spawned(p: Dictionary) -> void:
	var loot := p.get("loot") as LootItem
	var item := str(p.get("item", ""))
	if DisplayServer.get_name() == "headless" or loot == null or piece(item).is_empty():
		return
	loot.set_visual(lying(item))


## `item`'s model as it lies on the ground.
func lying(item: String) -> Node3D:
	var model := WornArmour.model_of(item)
	if str(piece(item)["slot"]) == "armour":
		model.rotation.x = PI / 2.0
		model.scale = Vector3(1.0, 1.0, EMPTY_VEST_DEPTH)
		model.position = Vector3(0.0, 0.06, -0.2)
	else:
		model.rotation.z = HELMET_TIPPED
	return model


func _on_corpse_fell(p: Dictionary) -> void:
	var corpse := p["corpse"] as Corpse
	WornArmour.show_on_corpse(corpse.skeleton)
	if corpse.skeleton.has_node(WornArmour.PREFIX + "armour"):
		corpse.open_support_arm(SUPPORT_ARM_OPENS, SUPPORT_ARM_SLACK)


func _on_item_stats(ask: Dictionary) -> void:
	var item := str(ask.get("item", ""))
	var kind := piece(item)
	if kind.is_empty():
		return
	var rows: Array = ask["stats"]
	var now := condition(item, ask.get("data", {}))
	rows.append({"label": "Class", "value": "%d" % int(kind["class"]), "brief": true})
	rows.append({"label": "Durability", "value": durability_text(now), "brief": true})
	rows.append({"label": "Covers", "value": ", ".join(PackedStringArray(kind["zones"]))})
	if float(kind["slowdown"]) > 0.0:
		rows.append({"label": "Slows you", "value": "%.0f %%" % (float(kind["slowdown"]) * 100.0)})


static func durability_text(now: Dictionary) -> String:
	return "%d/%d" % [ceili(float(now["left"])), roundi(float(now["most"]))]


func _on_tile_tag(ask: Dictionary) -> void:
	var item := str(ask.get("item", ""))
	var kind := piece(item)
	if kind.is_empty():
		return
	var now := condition(item, ask.get("data", {}))
	var low := float(now["left"]) < float(now["most"]) * 0.3
	ask["tag"] = ["Cl.%d %s" % [int(kind["class"]), durability_text(now)], UiPalette.BAD if low else UiPalette.TEXT]


## The trader asks what `{item, data}` is worth as it is (`share` of its price) and what
## mending it takes (`tokens`, and `mended`, its data afterwards).
func _on_appraise(ask: Dictionary) -> void:
	var item := str(ask.get("item", ""))
	if piece(item).is_empty():
		return
	var now := condition(item, ask.get("data", {}))
	ask["share"] = float(now["left"]) / maxf(float(piece(item)["durability"]), 1.0)
	var mend := ArmourRules.repair(float(now["left"]), float(now["most"]), float(piece(item)["class"]), config["repair"])
	if not mend.is_empty():
		ask["tokens"] = mend["tokens"]
		ask["mended"] = {"durability": mend["most"], "most": mend["most"]}
