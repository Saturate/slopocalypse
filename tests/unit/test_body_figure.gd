extends GdUnitTestSuite
## The body figure and condition signs (#572): every part can be pointed at, left and right are
## the body's own, and states and signs do not rest on colour alone.

const VISIONS: Array[StringName] = [&"normal", &"protan", &"deutan", &"tritan"]

var _figure: BodyFigure


func before_test() -> void:
	_figure = auto_free(BodyFigure.new())
	add_child(_figure)
	_figure.size = Vector2(300.0, 420.0)


func _middle(part: StringName) -> Vector2:
	var total := Vector2.ZERO
	var points := BodyFigure.outline(part)
	for point in points:
		total += point
	return total / points.size()


func test_every_part_is_found_under_the_pointer() -> void:
	var to: Transform2D = _figure.call(&"_to_figure")
	for part in BodyFigure.PARTS:
		assert_str(str(_figure.part_at(to * _middle(part)))).is_equal(str(part))
	assert_str(str(_figure.part_at(Vector2(1.0, 1.0)))).is_empty()


func test_the_bodys_right_arm_is_on_the_left_of_the_picture() -> void:
	assert_float(_middle(BodyFigure.RIGHT_ARM).x).is_less(0.0)
	assert_float(_middle(BodyFigure.LEFT_ARM).x).is_greater(0.0)


func test_parts_do_not_overlap() -> void:
	for i in BodyFigure.PARTS.size():
		for j in range(i + 1, BodyFigure.PARTS.size()):
			var shared := Geometry2D.intersect_polygons(BodyFigure.outline(BodyFigure.PARTS[i]), BodyFigure.outline(BodyFigure.PARTS[j]))
			assert_array(shared).override_failure_message("%s and %s overlap" % [BodyFigure.PARTS[i], BodyFigure.PARTS[j]]).is_empty()


func test_a_part_changes_colour_as_it_gets_worse() -> void:
	assert_object(BodyFigure.colour_for(1.0)).is_equal(BodyFigure.SOUND)
	assert_object(BodyFigure.colour_for(0.7)).is_equal(BodyFigure.HURT)
	assert_object(BodyFigure.colour_for(0.2)).is_equal(BodyFigure.NEARLY)
	assert_object(BodyFigure.colour_for(0.0)).is_equal(BodyFigure.DESTROYED)


func test_destroyed_is_told_from_sound_by_every_kind_of_eye() -> void:
	for vision in VISIONS:
		assert_float(ColourVision.difference(BodyFigure.SOUND, BodyFigure.DESTROYED, vision)).override_failure_message("for %s eyes" % vision).is_greater(0.15)


func test_every_condition_has_a_sign_of_its_own_inside_its_square() -> void:
	var seen: Array[String] = []
	for condition in ConditionIcons.ALL:
		var shapes := ConditionIcons.shapes(condition)
		assert_array(shapes).is_not_empty()
		assert_array(seen).not_contains([str(shapes)])
		seen.append(str(shapes))
		for shape in shapes:
			assert_array(Geometry2D.triangulate_polygon(shape)).override_failure_message("%s has an outline that cannot be filled" % condition).is_not_empty()
			for point in shape:
				assert_float(maxf(absf(point.x), absf(point.y))).override_failure_message("%s leaves its square" % condition).is_less_equal(1.0)


func test_signs_stand_on_their_parts_side_and_clear_of_its_cross() -> void:
	for part in BodyFigure.PARTS:
		var cross := Rect2(BodyFigure.cross_at(part), Vector2.ZERO).grow(BodyFigure.CROSS)
		for place in BodyFigure.sign_places(part, 3):
			assert_bool(Rect2(place, Vector2.ZERO).grow(BodyFigure.SIGN_SIZE * 0.5).intersects(cross)).override_failure_message("a sign covers the cross on %s" % part).is_false()
			var side := signf(_middle(part).x) if absf(_middle(part).x) > 1.0 else 0.0
			if side != 0.0:
				assert_float(signf(place.x)).override_failure_message("a sign for %s is on the other side" % part).is_equal(side)


func test_every_state_draws_at_any_size_without_an_engine_error() -> void:
	# The gate fails on an engine error in the log, which is how a shape that can't be filled shows.
	_figure.custom_minimum_size = Vector2.ZERO
	for left: float in [1.0, 0.5, 0.000001, 0.0]:
		for part in BodyFigure.PARTS:
			_figure.set_part(part, left, false, [ConditionIcons.PAIN, ConditionIcons.FRACTURE])
		_figure.set_part(BodyFigure.LEFT_LEG, 0.0, true, [ConditionIcons.HEAVY_BLEEDING])
		for size: Vector2 in [Vector2(300, 420), Vector2(12, 200), Vector2(3, 3), Vector2.ZERO]:
			_figure.size = size
			_figure.queue_redraw()
			await get_tree().process_frame
			await get_tree().process_frame
	assert_str(str(_figure.part_at(Vector2.ZERO))).is_empty()


func test_setting_a_part_keeps_the_others() -> void:
	_figure.set_part(BodyFigure.HEAD, 0.5)
	_figure.set_part(BodyFigure.CHEST, 0.2, false, [ConditionIcons.LIGHT_BLEEDING])
	assert_float(float((_figure.state[BodyFigure.HEAD] as Dictionary)["left"])).is_equal(0.5)
	assert_array((_figure.state[BodyFigure.CHEST] as Dictionary)["conditions"]).contains_exactly([ConditionIcons.LIGHT_BLEEDING])
