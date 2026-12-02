extends GdUnitTestSuite
## Where rounds come from (#563, slice 3): found stacks hold a rolled count, found magazines
## are part filled with their calibre's plain rounds (soldiers' partly spent), crates hold
## them, and starting gear and saved empty magazines stay empty.

const PLAYER := "res://modules/player/scenes/player.tscn"
const MODULE := "res://modules/inventory/inventory_module.gd"

var _module: Node


func before_test() -> void:
	_module = auto_free((load(MODULE) as GDScript).new())
	add_child(_module)


func _contents() -> Dictionary:
	return (_module.get(&"_data") as Dictionary)["contents"]


func test_a_found_stack_holds_a_count_from_its_range() -> void:
	var span: Array = (_contents()["rounds"] as Dictionary)["ammo_556"]
	for i in 30:
		var count := int((_module.call(&"rolled_data", "ammo_556", "loot") as Dictionary)["count"])
		assert_int(count).is_between(int(span[0]), int(span[1]))


func test_a_soldiers_magazine_is_partly_spent_with_its_calibres_rounds() -> void:
	var fill: Array = (_contents()["magazine_fill"] as Dictionary)["npc"]
	for i in 30:
		var rounds: Array = (_module.call(&"rolled_data", "mag_ar_30", "npc") as Dictionary).get("rounds", [])
		assert_int(rounds.size()).is_between(roundi(30 * float(fill[0])), roundi(30 * float(fill[1])))
		for r: Variant in rounds:
			assert_str(str(r)).is_equal("ammo_556")


func test_a_belt_box_is_filled_with_rifle_rounds() -> void:
	assert_str(_module.call(&"plain_round", "7.62x51")).is_equal("ammo_762")
	var rounds: Array = (_module.call(&"rolled_data", "belt_mg_100", "npc") as Dictionary).get("rounds", [])
	assert_int(rounds.size()).is_greater(0)


func test_crates_hold_rounds_and_magazines_with_contents() -> void:
	var found := 0
	for i in 20:
		var crate: LootCrate = _module.call(&"server_spawn_crate", Vector3(i * 3.0, 0, 0))
		var grid: InventoryGear = (_module.get(&"_containers") as Dictionary)[int(crate.get_meta(&"container"))]
		for placed: Dictionary in grid.all_items():
			var item := str(placed["item"])
			var uid := int(placed["uid"])
			if int(_module.call(&"stack_size", item)) > 1:
				assert_int(int(_module.call(&"count_of", uid))).is_greater(0)
				found += 1
	assert_int(found).override_failure_message("20 crates held no rounds at all").is_greater(0)


func test_starting_gear_guns_start_empty_and_its_spare_magazines_full() -> void:
	var player: PlayerController = auto_free((load(PLAYER) as PackedScene).instantiate())
	player.set_meta(&"peer_id", 51)
	player.add_to_group(&"players")
	add_child(player)
	EventBus.publish(&"player.spawned", {"player": player, "local": false})
	var spares := 0
	for placed: Dictionary in (_module.call(&"grid_of", 51) as InventoryGear).all_items():
		var uid := int(placed["uid"])
		var capacity := int(_module.call(&"capacity_of", str(placed["item"])))
		if placed.has("slot"):
			assert_array(_module.call(&"rounds_of", uid)).is_empty()
		elif capacity > 0:
			assert_int((_module.call(&"rounds_of", uid) as Array).size()).is_equal(capacity)
			spares += 1
	assert_int(spares).is_greater(0)


func test_a_saved_empty_magazine_stays_empty_after_a_restore() -> void:
	_module.call(&"server_spawn_crate", Vector3.ZERO)
	_module.call(&"server_restore_world", {"loot": [], "crates": [{"index": 0, "items": ["mag_ar_30"], "data": [""], "refill_seconds": -1.0}]})
	var state: Dictionary = _module.call(&"server_world_state")
	var saved: Dictionary = (state["crates"] as Array)[0]
	assert_str(str(saved["data"][0])).is_empty()
