extends GdUnitTestSuite
## Which part of a body a shot lands on (#567).

var _zones: Dictionary


func before() -> void:
	_zones = Data.load_json(BodyZones.CONFIG)


func test_a_body_facing_away_from_z_has_its_right_at_plus_x() -> void:
	assert_str(BodyZones.part_at(Vector3(0.27, 1.2, 0.0), 1.8, _zones)).is_equal("right_arm")
	assert_str(BodyZones.part_at(Vector3(-0.27, 1.2, 0.0), 1.8, _zones)).is_equal("left_arm")
	assert_str(BodyZones.part_at(Vector3(0.1, 0.4, 0.0), 1.8, _zones)).is_equal("right_leg")
	assert_str(BodyZones.part_at(Vector3(-0.1, 0.4, 0.0), 1.8, _zones)).is_equal("left_leg")


func test_the_trunk_is_chest_over_stomach() -> void:
	assert_str(BodyZones.part_at(Vector3(0.0, 1.3, 0.0), 1.8, _zones)).is_equal("chest")
	assert_str(BodyZones.part_at(Vector3(0.0, 1.0, 0.0), 1.8, _zones)).is_equal("stomach")


func test_every_parts_middle_lies_in_that_part() -> void:
	for part: String in _zones["middles"]:
		if part == "head":
			continue
		var middle: Array = _zones["middles"][part]
		assert_str(BodyZones.part_at(Vector3(float(middle[0]), float(middle[1]) * 1.8, 0.0), 1.8, _zones)).is_equal(part)


func test_a_shot_from_the_side_aimed_at_the_middle_hits_the_trunk_not_the_near_arm() -> void:
	var met := Vector3(0.35, 1.3, 0.0)
	assert_str(BodyZones.part_at(BodyZones.nearest_to_axis(Vector3(20.0, 1.3, 0.0), met), 1.8, _zones)).is_equal("chest")


func test_a_shot_that_passes_beside_the_trunk_hits_the_arm() -> void:
	var met := Vector3(0.28, 1.3, -0.2)
	assert_str(BodyZones.part_at(BodyZones.nearest_to_axis(Vector3(0.28, 1.3, -20.0), met), 1.8, _zones)).is_equal("right_arm")
