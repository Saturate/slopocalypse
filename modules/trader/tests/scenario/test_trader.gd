extends GdUnitTestSuite
## The trader: buying takes tokens and puts the item in your gear if it fits, selling pays a
## share, and nothing trades from away from the stall.

const PLAYER := "res://modules/player/scenes/player.tscn"
const INVENTORY := "res://modules/inventory/inventory_module.gd"
const MISSIONS := "res://modules/missions/missions_module.gd"
const TRADER := "res://modules/trader/trader_module.gd"
const SPAWN := Vector3(0.0, 1.0, 0.0)

var _inventory: Node
var _missions: Node
var _trader: Node
var _player: PlayerController


func before_test() -> void:
	_inventory = auto_free((load(INVENTORY) as GDScript).new())
	add_child(_inventory)
	_missions = auto_free((load(MISSIONS) as GDScript).new())
	add_child(_missions)
	_trader = auto_free((load(TRADER) as GDScript).new())
	add_child(_trader)
	EventBus.publish(&"world.ready", {"spawn": SPAWN})
	_player = auto_free((load(PLAYER) as PackedScene).instantiate())
	_player.set_meta(&"peer_id", 81)
	_player.add_to_group(&"players")
	add_child(_player)
	_player.set_physics_process(false)
	EventBus.publish(&"player.spawned", {"player": _player, "local": false})
	# At the counter.
	var stall := _trader.get_node("TraderStall") as Node3D
	_player.global_position = stall.global_position + Vector3(-1.2, 0, 0)


func _tokens() -> int:
	return int(_missions.call(&"server_tokens_of", 81))


func test_buying_takes_tokens_and_gives_the_item() -> void:
	_missions.call(&"server_set_tokens", 81, 100)
	var before := int(_inventory.call(&"count", 81, "medkit"))
	assert_bool(_trader.call(&"server_buy", 81, "medkit")).is_true()
	assert_int(int(_inventory.call(&"count", 81, "medkit"))).is_equal(before + 1)
	assert_int(_tokens()).is_equal(100 - int(_trader.call(&"price_of", "medkit")))


func test_no_tokens_no_sale() -> void:
	_missions.call(&"server_set_tokens", 81, 0)
	var before := int(_inventory.call(&"count", 81, "medkit"))
	assert_bool(_trader.call(&"server_buy", 81, "medkit")).is_false()
	assert_int(int(_inventory.call(&"count", 81, "medkit"))).is_equal(before)


func test_only_what_is_in_stock() -> void:
	_missions.call(&"server_set_tokens", 81, 1000)
	assert_bool(_trader.call(&"server_buy", 81, "usb_drive")).is_false()
	assert_int(_tokens()).is_equal(1000)


func test_no_room_keeps_the_tokens() -> void:
	_missions.call(&"server_set_tokens", 81, 100000)
	while _inventory.call(&"server_give", 81, "medkit"):
		pass
	var tokens := _tokens()
	assert_bool(_trader.call(&"server_buy", 81, "bag_large")).is_false()
	assert_int(_tokens()).is_equal(tokens)


func test_selling_pays_a_share_and_takes_the_item() -> void:
	_missions.call(&"server_set_tokens", 81, 0)
	var gear: InventoryGear = _inventory.call(&"grid_of", 81)
	var item: Dictionary = gear.all_items().filter(func(i: Dictionary) -> bool: return i.has("grid") and (_inventory.call(&"rounds_of", int(i["uid"])) as Array).is_empty())[0]
	var before := int(_inventory.call(&"count", 81, str(item["item"])))
	assert_bool(_trader.call(&"server_sell", 81, int(item["uid"]))).is_true()
	assert_int(int(_inventory.call(&"count", 81, str(item["item"])))).is_equal(before - 1)
	assert_int(_tokens()).is_equal(int(_trader.call(&"sell_price", str(item["item"]))))
	assert_int(int(_trader.call(&"sell_price", str(item["item"])))).is_less_equal(int(_trader.call(&"price_of", str(item["item"]))))


func test_nothing_trades_away_from_the_stall() -> void:
	_missions.call(&"server_set_tokens", 81, 100)
	_player.global_position = SPAWN + Vector3(0, 0, -60)
	assert_bool(_trader.call(&"server_buy", 81, "medkit")).is_false()
	var gear: InventoryGear = _inventory.call(&"grid_of", 81)
	assert_bool(_trader.call(&"server_sell", 81, int(gear.all_items()[0]["uid"]))).is_false()
	assert_int(_tokens()).is_equal(100)


func test_f_at_the_stall_opens_the_trade_screen() -> void:
	var stall := _trader.get_node("TraderStall") as Node3D
	_player.look_at(Vector3(stall.global_position.x, _player.global_position.y, stall.global_position.z), Vector3.UP)
	var opened := []
	var on_open := func(p: Dictionary) -> void: opened.append(p)
	EventBus.subscribe(&"trader.opened", on_open)
	var payload := {"player": _player}
	EventBus.publish(&"player.interact", payload)
	EventBus.unsubscribe(&"trader.opened", on_open)
	assert_bool(payload.get("handled", false)).is_true()


func test_rounds_come_in_the_box_the_stock_lists() -> void:
	_missions.call(&"server_set_tokens", 81, 100)
	assert_bool(_trader.call(&"server_buy", 81, "ammo_556")).is_true()
	var stacks: Array = (_inventory.call(&"grid_of", 81) as InventoryGear).all_items().filter(func(p: Dictionary) -> bool: return str(p["item"]) == "ammo_556")
	assert_int(stacks.size()).is_equal(1)
	assert_int(int(_inventory.call(&"count_of", int(stacks[0]["uid"])))).is_equal(30)


func test_magazines_are_sold_empty() -> void:
	_missions.call(&"server_set_tokens", 81, 100)
	assert_bool(_trader.call(&"server_buy", 81, "mag_ar_30")).is_true()
	var mags: Array = (_inventory.call(&"grid_of", 81) as InventoryGear).all_items().filter(func(p: Dictionary) -> bool: return str(p["item"]) == "mag_ar_30")
	assert_array(_inventory.call(&"rounds_of", int(mags[0]["uid"]))).is_empty()


func test_rounds_sell_by_the_round() -> void:
	_missions.call(&"server_set_tokens", 81, 0)
	_inventory.call(&"server_give", 81, "ammo_762", {"count": 40})
	var stack := int((_inventory.call(&"grid_of", 81) as InventoryGear).all_items().filter(func(p: Dictionary) -> bool: return str(p["item"]) == "ammo_762")[0]["uid"])
	assert_bool(_trader.call(&"server_sell", 81, stack)).is_true()
	assert_int(_tokens()).is_equal(int(_trader.call(&"sell_value", "ammo_762", 40)))
	assert_int(_tokens()).is_greater(int(_trader.call(&"sell_price", "ammo_762")))


func test_a_loaded_magazine_sells_with_its_rounds() -> void:
	_missions.call(&"server_set_tokens", 81, 0)
	var rounds := []
	for i in 5:
		rounds.append("ammo_762")
	_inventory.call(&"server_give", 81, "mag_bolt_5", {"rounds": rounds})
	var mag := int((_inventory.call(&"grid_of", 81) as InventoryGear).all_items().filter(func(p: Dictionary) -> bool: return str(p["item"]) == "mag_bolt_5")[0]["uid"])
	assert_bool(_trader.call(&"server_sell", 81, mag)).is_true()
	assert_int(_tokens()).is_equal(int(_trader.call(&"sell_price", "mag_bolt_5")) + int(_trader.call(&"sell_value", "ammo_762", 5)))


## Stands in for whichever module knows about worn things (armour).
func _appraise(ask: Dictionary) -> void:
	var data: Dictionary = ask["data"]
	if not data.has("durability"):
		return
	ask["share"] = float(data["durability"]) / 60.0
	if float(data["durability"]) < 52.0:
		ask["tokens"] = 51
		ask["mended"] = {"durability": 52.0, "most": 52.0}


func after_test() -> void:
	EventBus.unsubscribe(&"trader.appraise", _appraise)


func _worn_vest() -> int:
	EventBus.subscribe(&"trader.appraise", _appraise)
	assert_bool(_inventory.call(&"server_wear", 81, "armour", "armour_3", {"durability": 10.0, "most": 60.0})).is_true()
	return int(_inventory.call(&"slot_item", 81, "armour")["uid"])


func test_a_repair_costs_tokens_and_lowers_the_most_it_can_hold() -> void:
	var uid := _worn_vest()
	_missions.call(&"server_set_tokens", 81, 100)
	assert_bool(_trader.call(&"server_repair", 81, uid)).is_true()
	assert_dict(_inventory.call(&"data_of", uid)).is_equal({"durability": 52.0, "most": 52.0})
	assert_int(_tokens()).is_equal(49)
	assert_bool(_trader.call(&"server_repair", 81, uid)).is_false()


func test_no_repair_without_tokens_or_away_from_the_stall_or_for_others() -> void:
	var uid := _worn_vest()
	_missions.call(&"server_set_tokens", 81, 5)
	assert_bool(_trader.call(&"server_repair", 81, uid)).is_false()
	_missions.call(&"server_set_tokens", 81, 500)
	assert_bool(_trader.call(&"server_repair", 82, uid)).is_false()
	_player.global_position += Vector3(50.0, 0.0, 0.0)
	assert_bool(_trader.call(&"server_repair", 81, uid)).is_false()
	assert_float(_inventory.call(&"data_of", uid)["durability"]).is_equal(10.0)


func test_a_worn_vest_sells_for_less() -> void:
	var uid := _worn_vest()
	_missions.call(&"server_set_tokens", 81, 0)
	assert_bool(_trader.call(&"server_sell", 81, uid)).is_true()
	assert_int(_tokens()).is_between(1, int(_trader.call(&"sell_price", "armour_3")) / 4)
