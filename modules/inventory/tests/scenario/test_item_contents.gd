extends GdUnitTestSuite
## Items carry their own data wherever they go (docs/decisions/0023): a stack's count and a
## magazine's rounds survive lying on the ground or in a crate through a save, the owner's
## client receives the data of their items, and a tile shows a stack's count.

const PLAYER := "res://modules/player/scenes/player.tscn"
const MODULE := "res://modules/inventory/inventory_module.gd"

var _module: Node


func before_test() -> void:
	_module = auto_free((load(MODULE) as GDScript).new())
	add_child(_module)


func _spawn(peer: int) -> PlayerController:
	var player: PlayerController = auto_free((load(PLAYER) as PackedScene).instantiate())
	player.set_meta(&"peer_id", peer)
	player.add_to_group(&"players")
	add_child(player)
	EventBus.publish(&"player.spawned", {"player": player, "local": false})
	return player


func _loot() -> Array:
	return get_tree().get_nodes_in_group(&"loot").filter(func(n: Node) -> bool: return not n.is_queued_for_deletion())


func test_loot_on_the_ground_keeps_its_data_through_a_save() -> void:
	_module.call(&"server_spawn_loot", "medkit", Vector3(1, 0, 1), {"count": 3})
	await get_tree().process_frame
	var state: Dictionary = _module.call(&"server_world_state")
	var saved: Array = state["loot"]
	assert_int(saved.size()).is_equal(1)
	_module.call(&"server_restore_world", state)
	await get_tree().process_frame
	var back := _loot()
	assert_int(back.size()).is_equal(1)
	# A save goes through JSON, which reads every number back as a float.
	assert_int(int((back[0].get_meta(&"data", {}) as Dictionary).get("count", 0))).is_equal(3)


func test_crate_items_keep_their_data_through_a_save() -> void:
	var player := _spawn(31)
	var crate: LootCrate = _module.call(&"server_spawn_crate", player.global_position + Vector3(0, 0, -1.5))
	var rounds := {"rounds": ["ammo_556", "ammo_556"]}
	_module.call(&"server_restore_world", {"loot": [], "crates": [{"index": 0, "items": ["medkit", "mag_ar_30"], "data": ["", JSON.stringify(rounds)], "refill_seconds": -1.0}]})
	var state: Dictionary = _module.call(&"server_world_state")
	var saved: Dictionary = (state["crates"] as Array)[0]
	var by_item := {}
	for i in (saved["items"] as Array).size():
		by_item[str(saved["items"][i])] = str(saved["data"][i])
	assert_str(by_item["medkit"]).is_empty()
	assert_dict(JSON.parse_string(by_item["mag_ar_30"])).is_equal(rounds)
	assert_object(crate).is_not_null()


func test_the_owner_receives_the_data_of_their_items() -> void:
	_spawn(32)
	assert_bool(_module.call(&"server_give", 32, "medkit", {"count": 4})).is_true()
	var gear: InventoryGear = _module.call(&"grid_of", 32)
	var snapshot: Dictionary = _module.call(&"_snapshot", gear)
	var data: Dictionary = snapshot["data"]
	assert_bool(data.values().has({"count": 4})).is_true()


func test_a_client_keeps_the_data_it_receives() -> void:
	_module.call(&"_receive", {"slots": {}, "grids": {}, "data": {9001: {"count": 7}}})
	assert_dict(_module.call(&"data_of", 9001)).is_equal({"count": 7})


func test_a_stack_shows_its_count_on_its_tile_and_a_single_item_none() -> void:
	_spawn(33)
	_module.call(&"server_give", 33, "medkit", {"count": 5})
	_module.call(&"server_give", 33, "medkit")
	var gear: InventoryGear = _module.call(&"grid_of", 33)
	var tags := []
	for placed: Dictionary in gear.all_items():
		if str(placed["item"]) == "medkit":
			tags.append(_module.call(&"tile_tag", placed))
	# The starting kit may hold medkits of its own; none of them is a stack.
	assert_int(tags.size()).is_greater_equal(2)
	var shown := tags.filter(func(t: Array) -> bool: return not t.is_empty())
	assert_int(shown.size()).is_equal(1)
	assert_str(str(shown[0][0])).is_equal("5")


func test_data_goes_with_items_that_go_for_good() -> void:
	var player := _spawn(34)
	_module.call(&"server_spawn_crate", player.global_position + Vector3(0, 0, -1.5))
	# A new crate rolls its contents (with data); empty it first for a clean count.
	_module.call(&"server_restore_world", {"loot": [], "crates": [{"index": 0, "items": [], "data": [], "refill_seconds": -1.0}]})
	var before := (_module.get(&"_item_data") as Dictionary).size()
	_module.call(&"server_restore_world", {"loot": [], "crates": [{"index": 0, "items": ["mag_ar_30"], "data": ["{\"rounds\":[\"ammo_556\"]}"], "refill_seconds": -1.0}]})
	assert_int((_module.get(&"_item_data") as Dictionary).size()).is_equal(before + 1)
	# Restoring again wipes the crate first: the old magazine's data must not linger.
	_module.call(&"server_restore_world", {"loot": [], "crates": [{"index": 0, "items": [], "data": [], "refill_seconds": -1.0}]})
	assert_int((_module.get(&"_item_data") as Dictionary).size()).is_equal(before)
