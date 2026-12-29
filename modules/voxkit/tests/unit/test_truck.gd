extends GdUnitTestSuite
## The lorry is made of named parts round and sound, light enough to draw, and what stops
## people and rounds follows its body but leaves the bed open for whoever climbs in.

const TRIANGLE_BUDGET := 60000
const WHEELS: Array[StringName] = [&"WheelFL", &"WheelFR", &"WheelRL", &"WheelRR"]


func _values(extra := {}) -> Dictionary:
	return VoxTruck.new().with_defaults(extra)


func _model(values: Dictionary) -> PartedModel:
	var model: PartedModel = auto_free(VoxTruck.new().looks(values))
	add_child(model)
	model.show_now()
	return model


func test_every_part_is_there_by_name() -> void:
	var made := TruckParts.build(_values())
	var names: Array = made.map(func(p: Dictionary) -> StringName: return p["name"])
	assert_array(names).contains_exactly(TruckParts.NAMES)
	for p in made:
		assert_bool((p["solid"] as PanelMesh).is_empty()).override_failure_message("%s is empty" % p["name"]).is_false()


func test_every_surface_has_sound_numbers_for_every_number_on_the_doors() -> void:
	for number: int in [1, 23, 45, 67, 89, 90]:
		for p in TruckParts.build(_values({"number": number})):
			var m: PanelMesh = p["solid"]
			for i in m.points.size():
				if not m.points[i].is_finite() or not is_equal_approx(m.normals[i].length(), 1.0):
					fail("%s with %s: point %s, normal %s" % [p["name"], number, m.points[i], m.normals[i]])
					return


func test_it_stands_on_its_wheels_and_is_as_big_as_a_lorry() -> void:
	var model := _model(_values())
	var size := model.bounds()
	assert_float(size.position.y).is_equal_approx(0.0, 0.02)
	assert_float(size.size.z).is_between(5.8, 6.4)
	assert_float(size.end.y).is_between(2.5, 2.8)
	for wheel_name in WHEELS:
		assert_object(model.part(wheel_name)).is_not_null()
		assert_object(model.part(wheel_name).mesh).is_same(model.part(VoxTruck.SPARE).mesh)


func test_it_stays_within_its_triangles() -> void:
	assert_int(_model(_values()).triangles()).is_between(3000, TRIANGLE_BUDGET)


func test_the_bed_is_open_from_behind_between_the_benches() -> void:
	var standing := AABB(Vector3(-0.3, TruckParts.BED + 0.05, TruckParts.BED_BACK - 0.5), Vector3(0.6, 1.3, 3.2))
	for box in VoxTruck.collision(_values()):
		assert_bool(box.intersects(standing)).override_failure_message("%s stands in the way" % box).is_false()


func test_what_stops_you_stays_inside_what_you_see() -> void:
	var seen := _model(_values()).bounds().grow(0.03)
	for box in VoxTruck.collision(_values()) + VoxTruck.cloth_boxes():
		assert_bool(seen.encloses(box)).override_failure_message("%s is outside %s" % [box, seen]).is_true()
