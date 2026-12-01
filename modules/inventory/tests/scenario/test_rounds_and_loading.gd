extends GdUnitTestSuite
## Rounds and hand-loaded magazines (#563, slice 2): rounds stack up to their size, a stack
## dragged onto rounds of the same kind merges, onto a magazine of its calibre it loads one
## round a step, a magazine dragged onto rounds unloads, the wrong calibre is refused, and
## moving either item stops it.

const PLAYER := "res://modules/player/scenes/player.tscn"
const MODULE := "res://modules/inventory/inventory_module.gd"
const PEER := 41

var _module: Node


func before_test() -> void:
	_module = auto_free((load(MODULE) as GDScript).new())
	add_child(_module)
	var player: PlayerController = auto_free((load(PLAYER) as PackedScene).instantiate())
	player.set_meta(&"peer_id", PEER)
	player.add_to_group(&"players")
	add_child(player)
	EventBus.publish(&"player.spawned", {"player": player, "local": false})


func _uids(item: String) -> Array[int]:
	var out: Array[int] = []
	for placed: Dictionary in (_module.call(&"grid_of", PEER) as InventoryGear).all_items():
		if str(placed["item"]) == item:
			out.append(int(placed["uid"]))
	return out


func _count(uid: int) -> int:
	return int(_module.call(&"count_of", uid))


func _rounds(uid: int) -> Array:
	return (_module.call(&"data_of", uid) as Dictionary).get("rounds", [])


## Runs the server's ticks for `seconds`, in steps a little under a round's loading time.
func _wait(seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		_module.call(&"_physics_tick", 0.05)
		t += 0.05


func _load_seconds() -> float:
	return float(((_module.get(&"_data") as Dictionary)["ammo"] as Dictionary)["load_seconds_per_round"])


func test_rounds_picked_up_fill_a_stack_before_starting_another() -> void:
	_module.call(&"server_give", PEER, "ammo_556", {"count": 40})
	_module.call(&"server_give", PEER, "ammo_556", {"count": 30})
	var stacks := _uids("ammo_556")
	assert_int(stacks.size()).is_equal(2)
	var counts := stacks.map(func(u: int) -> int: return _count(u))
	counts.sort()
	assert_array(counts).is_equal([10, 60])


func test_a_stack_dropped_on_one_of_the_same_rounds_merges() -> void:
	_module.call(&"server_give", PEER, "ammo_9mm", {"count": 50})
	_module.call(&"server_give", PEER, "ammo_9mm", {"count": 20})
	var stacks := _uids("ammo_9mm")
	var full := stacks[0] if _count(stacks[0]) == 50 else stacks[1]
	var small := stacks[1] if full == stacks[0] else stacks[0]
	(_module.get(&"_item_data") as Dictionary)[full] = {"count": 35}
	assert_bool(_module.call(&"server_combine", PEER, small, full)).is_true()
	assert_int(_count(full)).is_equal(50)
	assert_int(_count(small)).is_equal(5)


func test_rounds_dropped_on_a_magazine_load_it_one_round_a_step() -> void:
	_module.call(&"server_give", PEER, "mag_ar_30")
	_module.call(&"server_give", PEER, "ammo_556", {"count": 5})
	var mag := _uids("mag_ar_30")[0]
	var stack := _uids("ammo_556")[0]
	assert_bool(_module.call(&"server_combine", PEER, stack, mag)).is_true()
	_wait(_load_seconds() * 3.0 + 0.01)
	assert_int(_rounds(mag).size()).is_equal(3)
	assert_int(_count(stack)).is_equal(2)
	_wait(_load_seconds() * 3.0)
	assert_int(_rounds(mag).size()).is_equal(5)
	assert_array(_uids("ammo_556")).is_empty()


func test_the_wrong_calibre_is_refused() -> void:
	_module.call(&"server_give", PEER, "mag_ar_30")
	_module.call(&"server_give", PEER, "ammo_9mm", {"count": 5})
	assert_bool(_module.call(&"server_combine", PEER, _uids("ammo_9mm")[0], _uids("mag_ar_30")[0])).is_false()
	assert_dict(_module.get(&"_loading") as Dictionary).is_empty()


func test_a_magazine_dropped_on_rounds_unloads_into_them() -> void:
	_module.call(&"server_give", PEER, "mag_ar_30", {"rounds": ["ammo_556", "ammo_556", "ammo_556"]})
	_module.call(&"server_give", PEER, "ammo_556", {"count": 1})
	var mag := _uids("mag_ar_30")[0]
	var stack := _uids("ammo_556")[0]
	assert_bool(_module.call(&"server_combine", PEER, mag, stack)).is_true()
	_wait(_load_seconds() * 3.0 + 0.01)
	assert_int(_count(stack)).is_equal(4)
	assert_array(_rounds(mag)).is_empty()


func test_moving_either_item_stops_the_loading() -> void:
	_module.call(&"server_give", PEER, "mag_ar_30")
	_module.call(&"server_give", PEER, "ammo_556", {"count": 10})
	var mag := _uids("mag_ar_30")[0]
	var stack := _uids("ammo_556")[0]
	_module.call(&"server_combine", PEER, stack, mag)
	_wait(_load_seconds() + 0.01)
	_module.call(&"server_stop_loading", PEER)
	var loaded := _rounds(mag).size()
	_wait(_load_seconds() * 3.0)
	assert_int(_rounds(mag).size()).is_equal(loaded)
	_module.call(&"server_combine", PEER, stack, mag)
	_module.call(&"server_drop", PEER, mag)
	assert_dict(_module.get(&"_loading") as Dictionary).is_empty()


func test_a_magazine_tile_shows_its_load() -> void:
	_module.call(&"server_give", PEER, "mag_ar_30", {"rounds": ["ammo_556", "ammo_556"]})
	var tag: Array = _module.call(&"tile_tag", {"uid": _uids("mag_ar_30")[0], "item": "mag_ar_30"})
	assert_str(str(tag[0])).is_equal("2/30")


## Fills every free cell of the player's gear with medkits, so nothing new fits.
func _fill_gear() -> void:
	while _module.call(&"server_give", PEER, "medkit"):
		pass


func test_rounds_that_do_not_all_fit_are_not_taken_at_all() -> void:
	_module.call(&"server_give", PEER, "ammo_556", {"count": 30})
	_fill_gear()
	var stack := _uids("ammo_556")[0]
	# 45 more: 30 would top the stack up, 15 need a cell there is not.
	assert_bool(_module.call(&"server_give", PEER, "ammo_556", {"count": 45})).is_false()
	assert_int(_count(stack)).is_equal(30)
	assert_int(_uids("ammo_556").size()).is_equal(1)
	# 30 fit in the stack alone: taken.
	assert_bool(_module.call(&"server_give", PEER, "ammo_556", {"count": 30})).is_true()
	assert_int(_count(stack)).is_equal(60)


func test_more_rounds_than_a_stack_holds_come_as_several_stacks() -> void:
	_module.call(&"server_give", PEER, "ammo_9mm", {"count": 120})
	var counts := _uids("ammo_9mm").map(func(u: int) -> int: return _count(u))
	counts.sort()
	assert_array(counts).is_equal([20, 50, 50])


func test_fitting_a_magazine_part_takes_an_empty_one_first() -> void:
	_module.call(&"server_give", PEER, "mag_ar_30", {"rounds": ["ammo_556"]})
	_module.call(&"server_give", PEER, "mag_ar_30")
	assert_bool(_module.call(&"server_take", PEER, "mag_ar_30")).is_true()
	var left := _uids("mag_ar_30")
	assert_int(left.size()).is_equal(1)
	assert_int(_rounds(left[0]).size()).is_equal(1)
