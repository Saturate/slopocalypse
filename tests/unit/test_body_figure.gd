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
