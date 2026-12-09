extends GdUnitTestSuite
## Round types (#564): the data of the round fired. Every round item has its numbers in
## rounds.json, the model names the same calibre and type the item says, the numbers stay
## in their ranges, and the starting set has the spec's types per calibre.

const ROUNDS := "res://modules/weapons/data/rounds.json"
const ITEMS := "res://modules/inventory/data/items.json"


func _rounds() -> Dictionary:
	return (Data.load_json(ROUNDS) as Dictionary).get("rounds", {})


func _items() -> Dictionary:
	return (Data.load_json(ITEMS) as Dictionary).get("items", {})


func test_every_round_item_has_its_numbers_and_versa() -> void:
	var rounds := _rounds()
	var items := _items()
	for item: String in items:
		var info: Dictionary = items[item]
		if str(info.get("kind", "")) != "ammo" or str(info.get("model", "")).is_empty():
			continue
		assert_bool(rounds.has(item)).override_failure_message("%s has no round data" % item).is_true()
	for round_id: String in rounds:
		assert_bool(items.has(round_id)).override_failure_message("%s is not an item" % round_id).is_true()
		assert_str(str((items[round_id] as Dictionary).get("kind", ""))).is_equal("ammo")


func test_the_model_names_the_calibre_the_item_says() -> void:
	for item: String in _rounds():
		var info: Dictionary = _items()[item]
		var model := VoxAmmo.round_of(str(info.get("model", "")))
		assert_int(model.x).override_failure_message("%s: no model" % item).is_greater_equal(0)
		assert_int(model.x).override_failure_message("%s: calibre" % item).is_equal(VoxAmmo.CALIBRES.find(str(info.get("calibre", ""))))


func test_the_numbers_stay_in_their_ranges() -> void:
	for round_id: String in _rounds():
		var r: Dictionary = _rounds()[round_id]
		assert_float(float(r["damage"])).override_failure_message(round_id).is_greater(0.0)
		assert_float(float(r["penetration"])).override_failure_message("%s: penetration" % round_id).is_between(0.0, 60.0)
		assert_float(float(r["armour_damage"])).override_failure_message("%s: armour_damage" % round_id).is_between(0.0, 1.0)
		assert_float(float(r["speed_mps"])).override_failure_message(round_id).is_greater(0.0)
		assert_float(float(r["drag"])).override_failure_message(round_id).is_greater_equal(0.0)
		assert_bool(r["tracer"] is bool).override_failure_message("%s: tracer" % round_id).is_true()
		assert_float(float(r["fragment_chance"])).override_failure_message("%s: fragment_chance" % round_id).is_between(0.0, 1.0)
		assert_int(int(_items()[round_id].get("price", 0))).override_failure_message("%s: price" % round_id).is_greater(0)


func test_the_starting_set_has_the_spec_types_per_calibre() -> void:
	var wanted := {
		"5.56x45": 4,
		"7.62x51": 3,
		"9x19": 3,
		"5.7x28": 2,
		".50 AE": 1,
		".357 Magnum": 2,
	}
	var by_calibre := {}
	for round_id: String in _rounds():
		var calibre := str((_items()[round_id] as Dictionary).get("calibre", ""))
		by_calibre[calibre] = int(by_calibre.get(calibre, 0)) + 1
	for calibre: String in wanted:
		assert_int(int(by_calibre.get(calibre, 0))).override_failure_message(calibre).is_equal(int(wanted[calibre]))


func test_tracer_rounds_are_the_only_ones_that_tracer() -> void:
	for round_id: String in _rounds():
		var is_tracer := bool((_rounds()[round_id] as Dictionary)["tracer"])
		assert_bool(is_tracer).override_failure_message("%s: tracer flag" % round_id).is_equal(round_id.ends_with("_tracer"))


func test_the_fragments_are_the_expanding_rounds() -> void:
	# The soft points, hollow point, JHP and JSP fragment; FMJ, AP and tracer do not.
	var fragmenting := PackedStringArray()
	for round_id: String in _rounds():
		if float((_rounds()[round_id] as Dictionary)["fragment_chance"]) > 0.0:
			fragmenting.append(round_id)
	assert_int(fragmenting.size()).is_equal(4)
	for r: String in fragmenting:
		assert_bool(r.ends_with("_sp") or r.ends_with("_hp") or r.ends_with("_jsp") or r == "ammo_50ae").override_failure_message(r).is_true()


func test_the_fragment_multiplier_is_set() -> void:
	var data: Variant = Data.load_json(ROUNDS)
	assert_float(float((data as Dictionary).get("fragment_multiplier", 0.0))).is_greater(1.0)
