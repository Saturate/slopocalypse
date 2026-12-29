extends GdUnitTestSuite
## Parked cars (#693): every body in every state comes out whole, inside the size it says it
## has and standing on the ground, and what a state takes away is gone.


func _parts(body: int, state: int, seed_value := 1.0) -> Dictionary[StringName, Dictionary]:
	var values := VoxParkedCar.new().with_defaults({"body": float(body), "state": float(state), "seed": seed_value})
	var out: Dictionary[StringName, Dictionary] = {}
	for part in ParkedCarParts.build(values):
		out[part["name"]] = part
	return out


func _bounds(part: Dictionary) -> AABB:
	var solid: PanelMesh = part["solid"]
	var at: Transform3D = part["at"]
	var out := AABB(at * (solid.points[0] - (part["origin"] as Vector3)), Vector3.ZERO)
	for p in solid.points:
		out = out.expand(at * (p - (part["origin"] as Vector3)))
	return out


func test_every_body_fits_its_size_and_stands_on_the_ground() -> void:
	for body in VoxParkedCar.BODIES.size():
		for state in VoxParkedCar.STATES.size():
			var name := "%s, %s" % [VoxParkedCar.BODIES[body], VoxParkedCar.STATES[state]]
			var shape := ParkedCarParts.shape_of(body)
			var parts := _parts(body, state)
			var lowest := INF
			for part: StringName in parts:
				lowest = minf(lowest, _bounds(parts[part]).position.y)
			assert_float(lowest).override_failure_message("%s: lowest point at %.3f" % [name, lowest]).is_equal_approx(0.0, 0.015)
			var whole := _bounds(parts[&"Body"])
			assert_float(whole.size.x).override_failure_message("%s: %s" % [name, whole]).is_between(float(shape["width"]) - 0.05, float(shape["width"]) + 0.15)
			assert_float(whole.size.z).override_failure_message("%s: %s" % [name, whole]).is_between(float(shape["length"]) - 0.05, float(shape["length"]) + 0.35)
			for box in VoxParkedCar.collision({"body": float(body), "state": float(state)}):
				assert_bool(box.has_volume()).is_true()


func test_a_parked_car_has_all_its_glass_and_a_burnt_one_none() -> void:
	for body in VoxParkedCar.BODIES.size():
		for part_name: StringName in [&"Body", &"DoorLeft", &"DoorRight", &"Hatch"]:
			assert_bool((_parts(body, VoxParkedCar.PARKED)[part_name]["glass"] as PanelMesh).is_empty()).override_failure_message("%s %s has no glass" % [VoxParkedCar.BODIES[body], part_name]).is_false()
		var burnt := _parts(body, VoxParkedCar.BURNT)
		for part_name in burnt:
			var glass: PanelMesh = burnt[part_name]["glass"]
			assert_bool(glass == null or glass.is_empty()).is_true()


func test_a_stripped_car_stands_on_bricks_where_two_wheels_were() -> void:
	for seed_value: float in [1.0, 2.0, 3.0, 4.0]:
		var names := _parts(VoxParkedCar.HATCHBACK, VoxParkedCar.STRIPPED, seed_value).keys()
		assert_int(names.filter(func(n: StringName) -> bool: return str(n).begins_with("Wheel")).size()).is_equal(2)
		assert_int(names.filter(func(n: StringName) -> bool: return str(n).begins_with("Bricks")).size()).is_equal(2)


func test_a_light_shell_inside_the_skin_casts_its_shadow() -> void:
	for body in VoxParkedCar.BODIES.size():
		var looks: PartedModel = VoxParkedCar.new().looks({"body": float(body)})
		add_child(looks)
		looks.show_now()
		for seen: StringName in [&"Body", &"Wheels"]:
			assert_int(looks.part(seen).cast_shadow).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		var shade := looks.part(&"Shade")
		assert_int(shade.cast_shadow).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)
		assert_int((shade.mesh as ArrayMesh).surface_get_array_index_len(0) / 3).is_less(400)
		var inside := shade.mesh.get_aabb()
		var skin := looks.part(&"Body").mesh.get_aabb()
		assert_bool(skin.encloses(AABB(Vector3(inside.position.x, skin.position.y, inside.position.z), Vector3(inside.size.x, inside.end.y - skin.position.y, inside.size.z)))).is_true()
		assert_float(inside.get_volume()).is_greater(skin.get_volume() * 0.7)
		looks.free()
