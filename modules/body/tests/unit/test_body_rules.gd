extends GdUnitTestSuite
## The rules of a body in parts (#567), one test per rule.

var _cfg: Dictionary
var _body: Dictionary
var _rng := RandomNumberGenerator.new()


func before_test() -> void:
	_cfg = (Data.load_json("res://modules/body/data/body.json") as Dictionary).duplicate(true)
	_rng.seed = 7
	_body = BodyRules.fresh(_cfg)


func _part(part: String) -> Dictionary:
	return _body["parts"][part]


func _always(wound: String) -> void:
	for key: String in ["light_chance", "heavy_chance", "fracture_chance"]:
		_cfg["wounds"][key] = 1.0 if key == wound else 0.0


func test_a_hit_takes_health_from_the_part_it_lands_on() -> void:
	assert_float(BodyRules.hit(_body, "left_arm", 20.0, BodyRules.ROUND, _cfg, _rng)["dealt"]).is_equal(20.0)
	assert_float(_part("left_arm")["health"]).is_equal(40.0)
	assert_float(BodyRules.total(_body)).is_equal(420.0)


func test_a_destroyed_part_spreads_further_damage() -> void:
	_part("left_arm")["health"] = 0.0
	var before := BodyRules.total(_body)
	BodyRules.hit(_body, "left_arm", 38.0, BodyRules.OTHER, _cfg, _rng)
	assert_float(before - BodyRules.total(_body)).is_equal_approx(38.0 * float(_cfg["overflow"]), 0.001)
	assert_float(_part("chest")["health"]).is_less(85.0)


func test_head_or_chest_at_zero_kills_and_other_parts_do_not() -> void:
	for part: String in _cfg["parts"]:
		_body = BodyRules.fresh(_cfg)
		_part(part)["health"] = 0.0
		assert_bool(BodyRules.is_dead(_body, _cfg)).override_failure_message(part).is_equal(part in ["head", "chest"])


func test_heavy_bleeding_drains_faster_and_kills_in_the_end() -> void:
	_part("left_leg")["bleeding"] = BodyRules.Bleeding.LIGHT
	var light := BodyRules.tick(_body, 1.0, _cfg)
	_part("left_leg")["bleeding"] = BodyRules.Bleeding.HEAVY
	assert_float(BodyRules.tick(_body, 1.0, _cfg)).is_greater(light)
	for second in 1200:
		BodyRules.tick(_body, 1.0, _cfg)
	assert_bool(BodyRules.is_dead(_body, _cfg)).is_true()


func test_light_bleeding_stops_by_itself() -> void:
	_part("chest")["bleeding"] = BodyRules.Bleeding.LIGHT
	for second in int(_cfg["bleeding"]["light_stops_after"]) + 1:
		BodyRules.tick(_body, 1.0, _cfg)
	assert_int(_part("chest")["bleeding"]).is_equal(BodyRules.Bleeding.NONE)


func test_a_bandage_stops_light_bleeding_only() -> void:
	_always("light_chance")
	BodyRules.hit(_body, "chest", 20.0, BodyRules.ROUND, _cfg, _rng)
	assert_bool(BodyRules.treat(_body, "chest", BodyRules.BANDAGE, _cfg)).is_true()
	assert_int(_part("chest")["bleeding"]).is_equal(BodyRules.Bleeding.NONE)
	_always("heavy_chance")
	BodyRules.hit(_body, "chest", 30.0, BodyRules.ROUND, _cfg, _rng)
	assert_bool(BodyRules.treat(_body, "chest", BodyRules.BANDAGE, _cfg)).is_false()
	assert_bool(BodyRules.treat(_body, "chest", BodyRules.HEMOSTATIC, _cfg)).is_true()


func test_a_tourniquet_holds_a_limbs_bleeding_and_keeps_it_from_use() -> void:
	for part: String in ["right_leg", "chest"]:
		_part(part)["bleeding"] = BodyRules.Bleeding.HEAVY
	assert_bool(BodyRules.treat(_body, "chest", BodyRules.TOURNIQUET, _cfg)).is_false()
	_part("chest")["bleeding"] = BodyRules.Bleeding.NONE
	assert_bool(BodyRules.treat(_body, "right_leg", BodyRules.TOURNIQUET, _cfg)).is_true()
	assert_float(BodyRules.tick(_body, 1.0, _cfg)).is_equal(0.0)
	assert_bool(BodyRules.effects(_body, _cfg)["sprint"]).is_false()
	assert_bool(BodyRules.treat(_body, "right_leg", BodyRules.BANDAGE, _cfg)).is_true()
	assert_float(BodyRules.tick(_body, 1.0, _cfg)).is_equal(0.0)
	assert_bool(BodyRules.effects(_body, _cfg)["sprint"]).is_true()


func test_a_fall_can_break_a_leg_and_a_splint_mends_it() -> void:
	_always("fracture_chance")
	BodyRules.hit(_body, "left_leg", 35.0, BodyRules.FALL, _cfg, _rng)
	assert_bool(_part("left_leg")["fracture"]).is_true()
	assert_int(_part("left_leg")["bleeding"]).is_equal(BodyRules.Bleeding.NONE)
	assert_bool(BodyRules.effects(_body, _cfg)["sprint"]).is_false()
	assert_bool(BodyRules.treat(_body, "left_leg", BodyRules.SPLINT, _cfg)).is_true()
	assert_bool(BodyRules.effects(_body, _cfg)["sprint"]).is_true()


func test_only_limbs_break() -> void:
	_always("fracture_chance")
	BodyRules.hit(_body, "stomach", 60.0, BodyRules.ROUND, _cfg, _rng)
	assert_bool(_part("stomach")["fracture"]).is_false()


func test_painkillers_let_you_sprint_on_a_broken_leg_but_not_a_destroyed_one() -> void:
	_part("left_leg")["fracture"] = true
	assert_bool(BodyRules.in_pain(_body)).is_true()
	assert_bool(BodyRules.treat(_body, "left_leg", BodyRules.PAINKILLERS, _cfg)).is_true()
	assert_bool(BodyRules.in_pain(_body)).is_false()
	assert_bool(BodyRules.effects(_body, _cfg)["sprint"]).is_true()
	_part("left_leg")["health"] = 0.0
	assert_bool(BodyRules.effects(_body, _cfg)["sprint"]).is_false()
	BodyRules.tick(_body, float(_cfg["painkiller_seconds"]), _cfg)
	assert_bool(BodyRules.in_pain(_body)).is_true()


func test_a_destroyed_arm_doubles_sway_and_slows_handling() -> void:
	_part("right_arm")["health"] = 0.0
	var effects := BodyRules.effects(_body, _cfg)
	assert_float(effects["sway"]).is_equal(2.0)
	assert_float(effects["handling"]).is_greater(1.0)


func test_only_a_destroyed_limb_is_severed_and_only_by_a_blast_or_a_heavy_round() -> void:
	_cfg["sever"]["chance"] = 1.0
	assert_bool(BodyRules.hit(_body, "left_arm", 60.0, BodyRules.BLAST, _cfg, _rng)["severed"]).is_false()
	assert_bool(BodyRules.hit(_body, "left_arm", 20.0, BodyRules.ROUND, _cfg, _rng)["severed"]).is_false()
	assert_bool(BodyRules.hit(_body, "left_arm", 90.0, BodyRules.FALL, _cfg, _rng)["severed"]).is_false()
	assert_bool(BodyRules.hit(_body, "left_arm", 5.0, BodyRules.BLAST, _cfg, _rng)["severed"]).is_true()
	assert_bool(BodyRules.in_pain(_body)).is_true()
	assert_int(_part("left_arm")["bleeding"]).is_equal(BodyRules.Bleeding.HEAVY)
	assert_bool(BodyRules.hit(_body, "left_arm", 5.0, BodyRules.BLAST, _cfg, _rng)["severed"]).is_false()
	_part("stomach")["health"] = 0.0
	assert_bool(BodyRules.hit(_body, "stomach", 5.0, BodyRules.BLAST, _cfg, _rng)["severed"]).is_false()


func test_severing_happens_as_often_as_the_data_says() -> void:
	var severed := 0
	for i in 2000:
		_body = BodyRules.fresh(_cfg)
		_part("left_leg")["health"] = 0.0
		severed += int(BodyRules.hit(_body, "left_leg", 1.0, BodyRules.BLAST, _cfg, _rng)["severed"])
	assert_float(severed / 2000.0).is_equal_approx(float(_cfg["sever"]["chance"]), 0.04)


func test_a_lost_leg_means_crawling_and_a_lost_arm_one_hand() -> void:
	for limb: String in ["left_leg", "left_arm"]:
		_part(limb)["health"] = 0.0
		_part(limb)["gone"] = true
	var effects := BodyRules.effects(_body, _cfg)
	assert_bool(effects["crawl"]).is_true()
	assert_bool(effects["one_handed"]).is_true()
	assert_float(effects["speed"]).is_equal(float(_cfg["effects"]["crawl_speed"]))


func test_surgery_without_the_limb_only_seals_the_stump() -> void:
	_part("left_leg").merge({"health": 0.0, "gone": true, "bleeding": BodyRules.Bleeding.HEAVY}, true)
	assert_bool(BodyRules.treat(_body, "left_leg", BodyRules.SURGERY, _cfg)).is_true()
	assert_bool(_part("left_leg")["gone"]).is_true()
	assert_int(_part("left_leg")["bleeding"]).is_equal(BodyRules.Bleeding.NONE)
	assert_bool(BodyRules.treat(_body, "left_leg", BodyRules.SURGERY, _cfg)).is_false()


func test_surgery_with_the_limb_puts_it_back_with_less_health() -> void:
	_part("left_leg").merge({"health": 0.0, "gone": true}, true)
	assert_bool(BodyRules.treat(_body, "left_leg", BodyRules.SURGERY, _cfg, true)).is_true()
	assert_bool(_part("left_leg")["gone"]).is_false()
	assert_float(_part("left_leg")["most"]).is_equal(65.0 * 0.75)
	assert_float(_part("left_leg")["health"]).is_greater(0.0)


func test_surgery_mends_a_destroyed_part() -> void:
	_part("stomach")["health"] = 0.0
	assert_bool(BodyRules.treat(_body, "stomach", BodyRules.SURGERY, _cfg)).is_true()
	assert_float(_part("stomach")["health"]).is_greater(0.0)
	assert_float(_part("stomach")["most"]).is_less(70.0)


func test_healing_fills_hurt_parts_but_not_destroyed_ones() -> void:
	_part("chest")["health"] = 10.0
	_part("left_arm")["health"] = 0.0
	_part("head")["health"] = 30.0
	assert_float(BodyRules.heal(_body, 1000.0)).is_equal_approx(80.0, 0.01)
	assert_float(_part("chest")["health"]).is_equal(85.0)
	assert_float(_part("left_arm")["health"]).is_equal(0.0)


func test_a_body_survives_being_sent() -> void:
	(_part("left_leg") as Dictionary).merge({"health": 0.0, "gone": true, "bleeding": BodyRules.Bleeding.HEAVY}, true)
	(_part("right_arm") as Dictionary).merge({"health": 12.0, "fracture": true, "tourniquet": true, "pain": 20.0}, true)
	_body["painkillers"] = 60.0
	var bytes := BodyRules.pack(_body, _cfg)
	assert_int(bytes.size()).is_less(32)
	assert_dict(BodyRules.unpack(bytes, _cfg)).is_equal(_body)


func test_first_aid_goes_to_a_hurt_part_and_never_a_destroyed_one() -> void:
	_part("left_arm")["health"] = 0.0
	assert_str(BodyRules.neediest(_body, BodyRules.FIRST_AID)).is_empty()
	_part("chest")["health"] = 30.0
	_part("head")["health"] = 30.0
	assert_str(BodyRules.neediest(_body, BodyRules.FIRST_AID)).is_equal("chest")
