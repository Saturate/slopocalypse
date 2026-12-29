extends GdUnitTestSuite
## Eating what you carry, going hungry, and what others smell (#568).

const PLAYER := "res://modules/player/scenes/player.tscn"
const INVENTORY := "res://modules/inventory/inventory_module.gd"
const FOOD := "res://modules/food/food_module.gd"
const BODY := "res://modules/body/body_module.gd"
const TRADER := "res://modules/trader/trader_module.gd"
const ANA := 81
const BO := 82

var _inventory: Node
var _food: Node
var _ana: PlayerController


func before_test() -> void:
	_inventory = _module(INVENTORY)
	_food = _module(FOOD)
	_food.set_physics_process(false)
	_ana = _person(ANA, Vector3.ZERO)


func _module(path: String) -> Node:
	var module: Node = auto_free((load(path) as GDScript).new())
	add_child(module)
	return module


func _person(peer: int, at: Vector3, group := &"players") -> PlayerController:
	var person: PlayerController = auto_free((load(PLAYER) as PackedScene).instantiate())
	person.set_meta(&"peer_id", peer)
	person.add_to_group(group)
	add_child(person)
	person.set_physics_process(false)
	person.global_position = at
	EventBus.publish(&"player.spawned", {"player": person, "local": false})
	return person


func _need(who: PlayerController, need: String) -> float:
	return float((_food.call(&"server_stomach", who) as Dictionary)[need])


func _run(seconds: float) -> void:
	for i in ceili(seconds * 60.0):
		_food.call(&"_physics_process", 1.0 / 60.0)


func _hungry(who: PlayerController, energy := 20.0, hydration := 20.0) -> void:
	_food.call(&"server_set_need", who, "energy", energy)
	_food.call(&"server_set_need", who, "hydration", hydration)


func _give(item: String, data: Dictionary = {}) -> void:
	assert_bool(_inventory.call(&"server_give", ANA, item, data)).is_true()


func _count(item: String) -> int:
	return int(_inventory.call(&"count", ANA, item))


func _use(item: String) -> bool:
	return _inventory.call(&"server_use", ANA, item)


func test_a_loaf_is_three_meals() -> void:
	_hungry(_ana, 10.0)
	_give("rugbroed")
	for meal in 3:
		_food.call(&"server_set_need", _ana, "energy", 10.0)
		assert_int(_count("rugbroed")).is_equal(1)
		assert_bool(_use("rugbroed")).is_true()
		_run(5.0)
		assert_float(_need(_ana, "energy")).is_less(11.0)
		_run(1.2)
		assert_float(_need(_ana, "energy")).is_between(69.0, 70.0)
	assert_int(_count("rugbroed")).is_equal(0)


func test_firing_stops_a_meal_and_keeps_it() -> void:
	_hungry(_ana)
	_give("lefse")
	assert_bool(_use("lefse")).is_true()
	_ana.intent().fire = true
	_run(3.0)
	assert_int(_count("lefse")).is_equal(1)
	assert_float(_need(_ana, "energy")).is_less(21.0)


func test_a_full_stomach_wastes_nothing() -> void:
	_give("lefse")
	assert_bool(_use("lefse")).is_false()
	assert_int(_count("lefse")).is_equal(1)


func test_flat_pack_dinner_fails_when_you_move_and_leaves_a_screw() -> void:
	var notes: Array[String] = []
	var hear := func(p: Dictionary) -> void: notes.append(str(p["note"]))
	_food.get_node(^"Eating").connect(&"changed", func(_who: PlayerController, news: Dictionary) -> void: hear.call(news))
	_hungry(_ana)
	_give("snabbmiddag")
	_use("snabbmiddag")
	_run(10.0)
	_ana.velocity = Vector3(2.0, 0.0, 0.0)
	_run(0.1)
	assert_str(notes[-1]).contains("Step 7")
	assert_int(_count("snabbmiddag")).is_equal(1)
	_ana.velocity = Vector3.ZERO
	_use("snabbmiddag")
	_run(25.5)
	assert_int(_count("snabbmiddag")).is_equal(0)
	assert_int(_count("spare_screw")).is_equal(1)
	assert_int(_count("insexnyckel")).is_equal(1)
	assert_float(_need(_ana, "energy")).is_greater(99.0)


func test_the_bag_never_holds_what_it_says_for_long() -> void:
	_give("koettbollar")
	var eaten := 0
	while _count("koettbollar") > 0 and eaten < 6:
		_hungry(_ana, 5.0)
		_use("koettbollar")
		_run(4.1)
		eaten += 1
	assert_int(eaten).is_between(3, 4)


func test_running_dry_hurts_everywhere_and_stops_the_sprint() -> void:
	_module(BODY).set_physics_process(false)
	_ana = _person(BO, Vector3(50.0, 0.0, 0.0))
	var health := _ana.get_node(^"Health") as HealthComponent
	_hungry(_ana, 50.0, 0.0)
	_run(1.0)
	assert_bool(_ana.limits.exhausted).is_true()
	assert_float(health.health).is_equal(100.0)
	_run(20.0)
	assert_float(health.health).is_between(97.0, 98.5)
	_food.call(&"server_set_need", _ana, "hydration", 50.0)
	_run(1.0)
	assert_bool(_ana.limits.exhausted).is_false()


func test_coming_back_from_the_dead_is_coming_back_full() -> void:
	_hungry(_ana, 3.0, 0.0)
	_ana.set_meta(&"dead", true)
	_run(0.5)
	_ana.set_meta(&"dead", false)
	_run(0.5)
	assert_float(_need(_ana, "energy")).is_greater(99.0)
	assert_bool(_ana.limits.exhausted).is_false()


func test_the_tin_throws_everyone_near_and_nobody_far() -> void:
	var near := _person(-7, Vector3(8.0, 0.0, 0.0), &"enemies")
	var far := _person(-8, Vector3(30.0, 0.0, 0.0), &"enemies")
	var mate := _person(BO, Vector3(-5.0, 0.0, 0.0))
	_hungry(_ana)
	_give("surstroemming")
	_use("surstroemming")
	_run(5.5)
	assert_float(near.limits.pace).is_equal(0.0)
	assert_float(near.limits.unsteady).is_greater(1.0)
	assert_float(mate.limits.unsteady).is_greater(1.0)
	assert_float(far.limits.unsteady).is_equal(1.0)
	assert_float(far.limits.pace).is_equal(1.0)
	_run(6.0)
	assert_float(near.limits.pace).is_equal(1.0)
	assert_float(near.limits.unsteady).is_equal(1.0)
	assert_float(mate.limits.unsteady).is_equal(1.0)


func test_a_sandwich_on_the_ground_goes_off() -> void:
	var loot: LootItem = _inventory.call(&"server_spawn_loot", "smoerrebroed", Vector3.ZERO)
	var keeps: LootItem = _inventory.call(&"server_spawn_loot", "toerrfisk", Vector3.ZERO)
	var now := Time.get_unix_time_from_system()
	_inventory.call(&"server_clear_spoiled", now + 60.0)
	assert_bool(loot.is_queued_for_deletion()).is_false()
	_inventory.call(&"server_clear_spoiled", now + 3600.0)
	assert_bool(loot.is_queued_for_deletion()).is_true()
	assert_bool(keeps.is_queued_for_deletion()).is_false()


func test_crates_hold_food_and_the_trader_sells_it() -> void:
	var found := {}
	for i in 300:
		for item: String in _inventory.call(&"roll_crate_loot"):
			found[item] = true
	assert_bool(found.has("rugbroed")).is_true()
	assert_bool(found.has("insexnyckel")).is_false()
	var trader := _module(TRADER)
	assert_int(trader.call(&"price_of", "korv")).is_equal(1)
	assert_bool((trader.call(&"stock") as Array).any(func(e: Dictionary) -> bool: return e["item"] == "korv")).is_true()
	var tabs: Array = trader.call(&"tabs")
	assert_str(tabs[-2]["category"]).is_equal("food")
	assert_str(tabs[-1]["category"]).is_equal("gear")
	assert_int(trader.call(&"worn_value", "insexnyckel", 1, {})).is_equal(0)
	assert_int(trader.call(&"sell_price", "insexnyckel")).is_equal(0)
	assert_int(trader.call(&"worn_value", "rugbroed", 1, {"uses": 1})).is_less(trader.call(&"worn_value", "rugbroed", 1, {}))


func test_a_save_brings_the_hunger_back() -> void:
	_hungry(_ana, 33.0, 44.0)
	var fields: Dictionary = _food.call(&"server_stomach_fields", _ana)
	_hungry(_ana, 90.0, 90.0)
	_food.call(&"server_restore_stomach", _ana, fields)
	assert_float(_need(_ana, "energy")).is_equal(33.0)
	assert_float(_need(_ana, "hydration")).is_equal(44.0)
