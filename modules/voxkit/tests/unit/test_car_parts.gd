extends GdUnitTestSuite
## The car is made of named parts at the size its parameters give, light enough to draw, and
## the same for the same seed.

## One car with its five wheels, seen from close by.
const TRIANGLE_BUDGET := 42000
const WHEELS: Array[StringName] = [&"WheelFL", &"WheelFR", &"WheelRL", &"WheelRR"]


func _values(extra := {}) -> Dictionary:
	return VoxCar.new().with_defaults(extra)


func _bounds(m: PanelMesh) -> AABB:
	var out := AABB(m.points[0], Vector3.ZERO)
	for p in m.points:
		out = out.expand(p)
	return out


func _model(values: Dictionary) -> PartedModel:
	var model: PartedModel = auto_free(VoxCar.new().looks(values))
	add_child(model)
	model.show_now()
	return model


func test_every_part_is_there_by_name() -> void:
	var names: Array = CarParts.build(_values()).map(func(p: Dictionary) -> StringName: return p["name"])
	assert_array(names).contains_exactly(CarParts.NAMES)
	for p in CarParts.build(_values()):
		assert_bool((p["solid"] as PanelMesh).is_empty()).override_failure_message("%s is empty" % p["name"]).is_false()


func test_a_car_without_a_rack_has_every_other_part() -> void:
	var names: Array = CarParts.build(_values({"rack": 0})).map(func(p: Dictionary) -> StringName: return p["name"])
	assert_bool(names.has(&"RoofRack")).is_false()
	assert_int(names.size()).is_equal(CarParts.NAMES.size() - 1)


func test_the_body_is_as_long_and_wide_as_asked() -> void:
	for size: Vector2 in [Vector2(4.2, 1.9), Vector2(4.8, 2.15)]:
		for p in CarParts.build(_values({"length": size.x, "width": size.y})):
			if p["name"] != &"Cab" and p["name"] != &"Bonnet":
				continue
			var box := _bounds(p["solid"])
			assert_float(box.size.x).override_failure_message("%s at %s is %s wide" % [p["name"], size, box.size.x]).is_less_equal(size.y + 0.01)
			assert_float(box.end.z).is_less_equal(size.x / 2.0 + 0.01)
			assert_float(box.position.z).is_greater_equal(-size.x / 2.0 - 0.01)
		var tub := _bounds(CarParts.build(_values({"length": size.x, "width": size.y}))[0]["solid"])
		assert_float(tub.size.z).is_equal_approx(size.x, 0.25)


func test_a_wheel_is_round_on_its_axle_at_the_radius_given() -> void:
	for size: Vector2 in [Vector2(0.38, 0.3), Vector2(0.45, 0.32)]:
		var box := _bounds(CarWheel.solid(size.x, size.y))
		assert_float(box.size.x).is_equal_approx(size.y, 0.01)
		assert_vector(box.get_center()).is_equal_approx(Vector3.ZERO, Vector3.ONE * 0.006)
		for across: float in [box.size.y, box.size.z]:
			assert_float(across).is_equal_approx(size.x * 2.0, 0.012)


func test_the_wheels_stand_on_the_ground_where_the_axles_are() -> void:
	var values := _values()
	var model := _model(values)
	for wheel_name in WHEELS:
		var wheel := model.part(wheel_name)
		assert_object(wheel).is_not_null()
		assert_float(absf(wheel.position.x)).is_equal_approx(float(values["wheel_x"]), 0.001)
		assert_float(absf(wheel.position.z)).is_equal_approx(float(values["wheel_z"]), 0.001)
		assert_float(wheel.position.y).is_equal_approx(float(values["wheel_radius"]), 0.001)
	assert_float(model.part(&"WheelFL").position.x).is_greater(0.0)
	assert_float(model.part(&"WheelFL").position.z).is_greater(0.0)


func test_all_wheels_share_one_mesh_so_they_draw_together() -> void:
	var model := _model(_values())
	for wheel_name in WHEELS:
		assert_object(model.part(wheel_name).mesh).is_same(model.part(VoxCar.WHEEL_PART).mesh)


func test_a_car_stays_within_its_triangles() -> void:
	assert_int(_model(_values()).triangles()).is_between(3000, TRIANGLE_BUDGET)


func test_the_same_seed_gives_the_same_mesh() -> void:
	var a := CarParts.build(_values({"seed": 5}))
	var b := CarParts.build(_values({"seed": 5}))
	for i in a.size():
		for kind: String in ["solid", "glass"]:
			assert_bool((a[i][kind] as PanelMesh).points == (b[i][kind] as PanelMesh).points).is_true()
			assert_bool((a[i][kind] as PanelMesh).colours == (b[i][kind] as PanelMesh).colours).is_true()


func test_every_surface_has_sound_numbers_at_the_ends_of_the_sliders() -> void:
	for end: String in ["min", "max", "default"]:
		var values := {}
		for spec in VoxCar.new().params():
			values[spec["key"]] = spec[end]
		for p in CarParts.build(values):
			var m: PanelMesh = p["solid"]
			for i in m.points.size():
				if not m.points[i].is_finite() or not is_equal_approx(m.normals[i].length(), 1.0):
					fail("%s at %s: point %s, normal %s" % [p["name"], end, m.points[i], m.normals[i]])
					return


func test_two_copies_share_their_meshes_and_the_last_one_out_frees_them() -> void:
	var before := PartedModel.made_count()
	var first: PartedModel = VoxCar.new().looks({"seed": 77})
	var second: PartedModel = VoxCar.new().looks({"seed": 77})
	for model: PartedModel in [first, second]:
		add_child(model)
		model.show_now()
	assert_int(PartedModel.made_count()).is_equal(before + 1)
	assert_object(first.part(&"Bonnet").mesh).is_same(second.part(&"Bonnet").mesh)
	first.free()
	assert_int(PartedModel.made_count()).is_equal(before + 1)
	second.free()
	assert_int(PartedModel.made_count()).is_equal(before)
