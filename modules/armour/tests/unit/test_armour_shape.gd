extends GdUnitTestSuite
## Vests and helmets are cut to the body they are worn on (#710).

const VEST_MIDDLE := 1.25


func after() -> void:
	ArmourShape.settle()


func _points(mesh: Mesh) -> PackedVector3Array:
	return mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]


## How far out `points` reach along `way` within 2 cm of `height`.
func _reach(points: PackedVector3Array, way: Vector3, height: float) -> float:
	var out := 0.0
	for at in points:
		if absf(at.y - height) < 0.02:
			out = maxf(out, at.dot(way))
	return out


func test_every_piece_the_game_has_is_drawn_worn_and_on_its_own() -> void:
	var data: Dictionary = Data.load_json("res://modules/armour/data/armour.json")
	for item: String in data["items"]:
		assert_bool(ArmourShape.is_vest(item) or ArmourShape.HEADGEAR.has(item)).override_failure_message("nothing draws %s" % item).is_true()
	for item in ArmourShape.VESTS + ArmourShape.HEADGEAR:
		assert_int(_points(ArmourShape.worn(item)).size()).override_failure_message(item).is_greater(0)
		assert_int(_points(ArmourShape.alone(item)).size()).override_failure_message(item).is_greater(0)


func test_heavier_vests_stand_further_off_the_chest() -> void:
	for way: Vector3 in [Vector3.FORWARD, Vector3.BACK]:
		var soft := _reach(_points(ArmourShape.worn("armour_1")), way, VEST_MIDDLE)
		var plates := _reach(_points(ArmourShape.worn("armour_3")), way, VEST_MIDDLE)
		var heavy := _reach(_points(ArmourShape.worn("armour_6")), way, VEST_MIDDLE)
		assert_float(plates).is_greater(soft + 0.01)
		assert_float(heavy).is_greater(plates + 0.01)


func test_the_neck_is_open_from_above() -> void:
	for item in ArmourShape.VESTS:
		var arrays := ArmourShape.worn(item).surface_get_arrays(0)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var corners: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for i in range(0, corners.size(), 3):
			var middle := (points[corners[i]] + points[corners[i + 1]] + points[corners[i + 2]]) / 3.0
			assert_bool(middle.y > 1.4 and Vector2(middle.x, middle.z).length() < 0.055).override_failure_message("%s has a face across the neck at %s" % [item, middle]).is_false()


func test_a_vest_is_carried_by_more_than_one_bone() -> void:
	var bones: PackedInt32Array = ArmourShape.worn("armour_1").surface_get_arrays(0)[Mesh.ARRAY_BONES]
	var used: Dictionary[int, bool] = {}
	for bone in bones:
		used[bone] = true
	assert_int(used.size()).is_greater(1)


func test_an_item_nothing_draws_looks_like_a_cap() -> void:
	assert_object(ArmourShape.worn("armour_from_a_newer_server")).is_same(ArmourShape.worn("cap_soft"))


func test_no_vest_is_wider_than_the_shoulders_leave_room_for() -> void:
	for item in ArmourShape.VESTS:
		assert_float(_reach(_points(ArmourShape.worn(item)), Vector3.RIGHT, VEST_MIDDLE)).override_failure_message(item).is_less(0.24)


func test_nothing_solid_is_before_the_eyes() -> void:
	for item: String in ["cap_soft", "helmet_light", "helmet_heavy"]:
		for at in _points(ArmourShape.alone(item)):
			var before_them := at.z < -0.09 and absf(at.x) < 0.05 and at.y > 0.08 and at.y < 0.125
			assert_bool(before_them).override_failure_message("%s covers the eyes at %s" % [item, at]).is_false()


func test_only_the_heaviest_helmet_has_a_visor() -> void:
	assert_object(ArmourShape.visor("helmet_heavy", true)).is_not_null()
	assert_object(ArmourShape.visor("helmet_light", true)).is_null()


func test_a_vest_on_its_own_stands_on_its_hem() -> void:
	assert_float(ArmourShape.alone("armour_1").get_aabb().position.y).is_between(-0.02, 0.01)
