extends GdUnitTestSuite
## A bench run passes --supplied (#622): the server tops up a supplied player's loose
## magazines with their calibre's plain rounds, so a bot that keeps firing and reloading
## never runs the starting kit dry. Other players are not topped up.

const PLAYER := "res://modules/player/scenes/player.tscn"
const MODULE := "res://modules/inventory/inventory_module.gd"

var _module: Node


func before_test() -> void:
	Net.extra_args = PackedStringArray()
	_module = auto_free((load(MODULE) as GDScript).new())
	add_child(_module)


func after_test() -> void:
	Net.extra_args = PackedStringArray()


func _spawn(peer: int) -> void:
	var player: PlayerController = auto_free((load(PLAYER) as PackedScene).instantiate())
	player.set_meta(&"peer_id", peer)
	player.add_to_group(&"players")
	add_child(player)
	EventBus.publish(&"player.spawned", {"player": player, "local": false})


## The loose magazines in `peer`'s rig, pockets and backpack.
func _mags(peer: int) -> Array[int]:
	var out: Array[int] = []
	for placed: Dictionary in (_module.call(&"grid_of", peer) as InventoryGear).all_items():
		if placed.has("grid") and int(_module.call(&"capacity_of", str(placed["item"]))) > 0:
			out.append(int(placed["uid"]))
	return out


func _spend(peer: int, uids: Array[int]) -> void:
	for uid: int in uids:
		_module.call(&"server_set_item_data", peer, uid, {"rounds": []}, false)


func test_a_supplied_player_s_spent_magazines_refill_with_the_plain_round() -> void:
	Net.extra_args = PackedStringArray(["--supplied"])
	_spawn(71)
	var mags := _mags(71)
	assert_int(mags.size()).is_greater(0)
	_spend(71, mags)
	for i in 5:
		await get_tree().physics_frame
	for uid: int in mags:
		var item := str(_module.call(&"item_of", 71, uid))
		var rounds: Array = _module.call(&"rounds_of", uid)
		assert_int(rounds.size()).is_equal(int(_module.call(&"capacity_of", item)))
		var plain := str(_module.call(&"plain_round", str(_module.call(&"calibre_of", item))))
		assert_bool(rounds.all(func(r: Variant) -> bool: return str(r) == plain)).is_true()


func test_the_refill_lands_within_one_pass() -> void:
	Net.extra_args = PackedStringArray(["--supplied"])
	_spawn(72)
	var mags := _mags(72)
	_spend(72, mags)
	# physics_frame fires before the tick, so one more frame for the pass to have run.
	for i in 2:
		await get_tree().physics_frame
	for uid: int in mags:
		var item := str(_module.call(&"item_of", 72, uid))
		assert_int((_module.call(&"rounds_of", uid) as Array).size()).is_equal(int(_module.call(&"capacity_of", item)))


func test_an_ordinary_player_s_spent_magazines_stay_spent() -> void:
	_spawn(73)
	var mags := _mags(73)
	_spend(73, mags)
	for i in 5:
		await get_tree().physics_frame
	for uid: int in mags:
		assert_int((_module.call(&"rounds_of", uid) as Array).size()).is_equal(0)
