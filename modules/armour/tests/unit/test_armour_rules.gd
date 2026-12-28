extends GdUnitTestSuite
## Rounds against armour (#565): what gets through, what bruises, and what it costs the armour.

const RULES := {"per_class": 10.0, "worn_share": 0.4, "spread": 8.0, "through_per_class": 0.06, "blunt_share": 0.15}
const FMJ := {"penetration": 20.0, "armour_damage": 0.5}
const AP := {"penetration": 45.0, "armour_damage": 0.8}


func test_a_round_matching_the_class_goes_either_way() -> void:
	assert_float(ArmourRules.chance(20.0, ArmourRules.resistance(2.0, 1.0, RULES), RULES)).is_equal_approx(0.5, 0.001)


func test_weak_rounds_never_get_through_and_strong_ones_always_do() -> void:
	assert_float(ArmourRules.chance(20.0, ArmourRules.resistance(4.0, 1.0, RULES), RULES)).is_equal(0.0)
	assert_float(ArmourRules.chance(45.0, ArmourRules.resistance(3.0, 1.0, RULES), RULES)).is_equal(1.0)


func test_the_chance_only_grows_with_penetration_and_with_wear() -> void:
	var before := -1.0
	for pen in range(0, 61, 2):
		var c := ArmourRules.chance(pen, 30.0, RULES)
		assert_float(c).is_greater_equal(before)
		before = c
	before = -1.0
	for i in 11:
		var c := ArmourRules.chance(24.0, ArmourRules.resistance(4.0, 1.0 - i * 0.1, RULES), RULES)
		assert_float(c).is_greater_equal(before)
		before = c
	assert_float(before).is_equal(1.0)


func test_a_stopped_round_bruises_and_wears_the_armour() -> void:
	var out := ArmourRules.hit(40.0, FMJ, 4.0, 1.0, 0.0, RULES)
	assert_int(out["result"]).is_equal(ArmourRules.Result.STOPPED)
	assert_float(out["damage"]).is_equal_approx(6.0, 0.001)
	assert_float(out["wear"]).is_equal_approx(20.0, 0.001)


func test_a_round_that_gets_through_loses_some_damage_by_class() -> void:
	var out := ArmourRules.hit(40.0, AP, 3.0, 1.0, 0.99, RULES)
	assert_int(out["result"]).is_equal(ArmourRules.Result.THROUGH)
	assert_float(out["damage"]).is_equal_approx(40.0 * 0.82, 0.001)
	assert_float(out["wear"]).is_equal_approx(32.0, 0.001)


func test_the_roll_decides_between() -> void:
	assert_int(ArmourRules.hit(25.0, FMJ, 2.0, 1.0, 0.49, RULES)["result"]).is_equal(ArmourRules.Result.THROUGH)
	assert_int(ArmourRules.hit(25.0, FMJ, 2.0, 1.0, 0.51, RULES)["result"]).is_equal(ArmourRules.Result.STOPPED)


func test_zones_by_height() -> void:
	var zones := {"stomach": 0.5, "chest": 0.64}
	assert_str(ArmourRules.zone_at(0.2, zones)).is_equal("legs")
	assert_str(ArmourRules.zone_at(0.55, zones)).is_equal("stomach")
	assert_str(ArmourRules.zone_at(0.8, zones)).is_equal("chest")


func test_each_repair_costs_tokens_and_lowers_the_maximum() -> void:
	var rules := {"tokens_per_point": 0.4, "max_lost": 0.12}
	var fixed := ArmourRules.repair(10.0, 60.0, 3.0, rules)
	assert_float(fixed["most"]).is_equal(52.0)
	assert_int(fixed["tokens"]).is_equal(51)
	assert_dict(ArmourRules.repair(55.0, 60.0, 3.0, rules)).is_empty()
	assert_dict(ArmourRules.repair(0.0, 1.0, 3.0, rules)).is_empty()


func test_soldiers_wear_more_the_further_out_and_their_faction_shifts_the_class() -> void:
	var items := {"a1": {"slot": "armour", "class": 1.0}, "a3": {"slot": "armour", "class": 3.0}, "h2": {"slot": "helmet", "class": 2.0}}
	var soldiers := {"bands": [[100.0, 0.0, 0.0, 1.0, 1.0], [1000.0, 1.0, 1.0, 2.0, 2.0]], "faction_class": {"strong": 1.0, "weak": -1.0}}
	var rng := RandomNumberGenerator.new()
	assert_dict(ArmourRules.soldier_wears(soldiers, items, 50.0, "strong", rng)).is_empty()
	assert_dict(ArmourRules.soldier_wears(soldiers, items, 500.0, "strong", rng)).is_equal({"armour": "a3", "helmet": "h2"})
	assert_dict(ArmourRules.soldier_wears(soldiers, items, 500.0, "weak", rng)).is_equal({"armour": "a1", "helmet": "h2"})
