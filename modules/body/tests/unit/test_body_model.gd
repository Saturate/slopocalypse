extends GdUnitTestSuite
## A body in parts behind a HealthComponent (#567).

var _person: Node3D
var _health: HealthComponent
var _model: BodyModel
var _deaths := 0


func before_test() -> void:
	_deaths = 0
	_person = auto_free(Node3D.new())
	_health = HealthComponent.new()
	_person.add_child(_health)
	add_child(_person)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	_model = BodyModel.new(_person, Data.load_json("res://modules/body/data/body.json"), 1.0, rng)
	_health.model = _model
	_health.died.connect(func(_source: Node) -> void: _deaths += 1)


func test_health_follows_the_parts_out_of_a_hundred() -> void:
	assert_float(_health.server_apply_damage(44.0, null, &"left_arm", &"round")).is_equal(44.0)
	assert_float(_health.health).is_equal_approx(90.0, 0.001)


func test_the_chest_giving_out_kills_once_with_the_limbs_whole() -> void:
	_health.server_apply_damage(85.0, null, &"chest", &"round")
	assert_bool(_health.is_dead()).is_true()
	_health.server_apply_damage(85.0, null, &"chest", &"round")
	assert_int(_deaths).is_equal(1)


func test_damage_without_a_part_is_out_of_a_hundred_for_the_whole_body() -> void:
	_health.server_apply_damage(99.0)
	assert_float(_health.health).is_equal_approx(1.0, 0.01)
	assert_int(_deaths).is_equal(0)
	_health.server_apply_damage(2.0)
	assert_int(_deaths).is_equal(1)


func test_bleeding_out_kills_through_the_component() -> void:
	(_model.body["parts"]["stomach"] as Dictionary)["bleeding"] = BodyRules.Bleeding.HEAVY
	for second in 1200:
		if BodyRules.tick(_model.body, 1.0, Data.load_json("res://modules/body/data/body.json")) > 0.0:
			_health.server_drained()
	assert_int(_deaths).is_equal(1)


func test_a_blast_at_the_feet_hurts_the_legs_more_than_the_head() -> void:
	_health.server_apply_blast(30.0, Vector3.ZERO, 3.0)
	var parts: Dictionary = _model.body["parts"]
	assert_float(float(parts["left_leg"]["health"]) / 65.0).is_less(float(parts["head"]["health"]) / 35.0)
	assert_float(parts["head"]["health"]).is_less(35.0)


func test_healing_and_coming_back_are_shares_of_the_body() -> void:
	_health.server_apply_damage(50.0)
	assert_float(_health.server_heal(20.0)).is_equal_approx(20.0, 0.01)
	assert_float(_health.health).is_equal_approx(70.0, 0.01)
	_health.server_reset()
	assert_float(_health.health).is_equal(100.0)
	_health.server_set(40.0)
	assert_float(BodyRules.total(_model.body)).is_equal_approx(176.0, 0.01)
