extends GdUnitTestSuite
## Energy, hydration and what eating does (#568).

const CONFIG := "res://modules/food/data/food.json"

var _cfg: Dictionary
var _stomach: Dictionary


func before_test() -> void:
	_cfg = Data.load_json(CONFIG)
	_stomach = FoodRules.fresh()


func _pass(seconds: float, effort := 1.0) -> void:
	for i in int(seconds):
		FoodRules.tick(_stomach, 1.0, effort, _cfg)


func test_two_minutes_cost_one_energy_and_a_bit_more_water() -> void:
	_pass(120.0)
	assert_float(_stomach["energy"]).is_equal_approx(99.0, 0.01)
	assert_float(_stomach["hydration"]).is_equal_approx(98.33, 0.01)


func test_effort_drains_faster() -> void:
	_pass(120.0, 2.0)
	assert_float(_stomach["energy"]).is_equal_approx(98.0, 0.01)


func test_it_stops_at_nothing_and_at_full() -> void:
	_pass(100.0, 500.0)
	assert_float(_stomach["energy"]).is_equal(0.0)
	assert_int(FoodRules.empty(_stomach)).is_equal(2)
	FoodRules.eat(_stomach, "snabbmiddag", 1, _cfg)
	FoodRules.eat(_stomach, "snabbmiddag", 1, _cfg)
	assert_float(_stomach["energy"]).is_equal(100.0)


func test_an_empty_stomach_stops_the_sprint() -> void:
	assert_bool(FoodRules.effects(_stomach, _cfg)["exhausted"]).is_false()
	_stomach["hydration"] = 0.0
	assert_bool(FoodRules.effects(_stomach, _cfg)["exhausted"]).is_true()


func test_soda_is_paid_for_later() -> void:
	_stomach["hydration"] = 50.0
	FoodRules.eat(_stomach, "sola", 1, _cfg)
	assert_float(_stomach["hydration"]).is_equal(85.0)
	_pass(119.0, 0.0)
	assert_float(_stomach["hydration"]).is_equal(85.0)
	_pass(2.0, 0.0)
	assert_float(_stomach["hydration"]).is_equal(77.0)


func test_foods_that_go_together_give_more_once() -> void:
	_stomach["energy"] = 10.0
	assert_float(FoodRules.eat(_stomach, "koettbollar", 5, _cfg)).is_equal(0.0)
	assert_float(_stomach["energy"]).is_equal_approx(25.0, 0.01)
	_pass(50.0, 0.0)
	assert_float(FoodRules.eat(_stomach, "lingonsylt", 1, _cfg)).is_equal(10.0)
	assert_float(FoodRules.eat(_stomach, "lingonsylt", 1, _cfg)).is_equal(0.0)


func test_too_late_is_just_jam() -> void:
	FoodRules.eat(_stomach, "koettbollar", 5, _cfg)
	_pass(61.0, 0.0)
	assert_float(FoodRules.eat(_stomach, "lingonsylt", 1, _cfg)).is_equal(0.0)


func test_a_spring_in_the_step_and_a_wobble_wear_off() -> void:
	FoodRules.eat(_stomach, "ga_joel", 1, _cfg)
	FoodRules.eat(_stomach, "toesborg", 1, _cfg)
	assert_float(FoodRules.effects(_stomach, _cfg)["pace"]).is_greater(1.0)
	assert_float(FoodRules.effects(_stomach, _cfg)["unsteady"]).is_greater(1.0)
	_pass(121.0, 0.0)
	assert_float(FoodRules.effects(_stomach, _cfg)["pace"]).is_equal(1.0)
	assert_float(FoodRules.effects(_stomach, _cfg)["unsteady"]).is_equal(1.0)


func test_the_last_bite_is_what_is_left() -> void:
	var bag: Dictionary = _cfg["foods"]["koettbollar"]["eat"]
	assert_int(FoodRules.bite(bag, 16)).is_equal(5)
	assert_int(FoodRules.bite(bag, 1)).is_equal(1)


func test_a_save_keeps_both() -> void:
	_stomach["energy"] = 40.0
	_stomach["hydration"] = 12.5
	var back := FoodRules.fresh()
	FoodRules.apply_fields(back, FoodRules.to_fields(_stomach))
	assert_float(back["energy"]).is_equal(40.0)
	assert_float(back["hydration"]).is_equal(12.5)
	FoodRules.apply_fields(back, {"chest.health": 3.0})
	assert_float(back["energy"]).is_equal(40.0)


func test_every_food_has_its_model_and_leaves_things_that_exist() -> void:
	var foods: Dictionary = _cfg["foods"]
	assert_array(foods.keys()).contains_exactly_in_any_order(VoxFood.MODELS)
	for id: String in foods:
		var eating: Dictionary = foods[id].get("eat", {})
		for left: String in eating.get("leaves", []):
			assert_bool(foods.has(left)).override_failure_message("%s leaves %s" % [id, left]).is_true()
	for pair: Dictionary in _cfg["pairs"]:
		for id: String in pair["items"]:
			assert_bool(foods.has(id)).is_true()


func test_a_save_takes_what_sugar_still_costs() -> void:
	var stomach := FoodRules.fresh()
	stomach["hydration"] = 50.0
	stomach["later"] = [{"left": 60.0, "hydration": -8.0}]
	assert_float(FoodRules.to_fields(stomach)["food.hydration"]).is_equal(42.0)
