extends GdUnitTestSuite
## Yard props (#724): every kind builds whole at both ends of the voxel setting, stands on the
## ground, and can be walked into or past where it should.


func _made(values: Dictionary) -> VoxelModel:
	return VoxYardProp.new().build(values)


func test_every_kind_builds_at_its_smallest_and_largest() -> void:
	for kind in VoxYardProp.KINDS.size():
		for voxel: float in [0.03, 0.08]:
			var model := _made({"kind": float(kind), "voxel": voxel})
			var name := "%s, voxel %s" % [VoxYardProp.KINDS[kind], voxel]
			assert_int(model.voxel_count()).override_failure_message(name + " is empty").is_greater(0)
			assert_float(model.voxel_size()).override_failure_message(name + " hit the grid's cap").is_equal_approx(voxel * VoxYardProp.COARSE[kind], 0.0001)


## A man 0.7 m wide and 1.7 m tall at `at`.
func _fits(kind: int, at: Vector3, values := {}) -> bool:
	var man := AABB(at + Vector3(-0.35, 0.1, -0.35), Vector3(0.7, 1.6, 0.7))
	return not VoxYardProp.collision({"kind": float(kind)}.merged(values)).any(func(box: AABB) -> bool: return box.intersects(man))


func test_tents_and_the_hut_can_be_walked_into() -> void:
	for z: float in [-3.6, -2.0, 0.0, 2.0]:
		assert_bool(_fits(VoxYardProp.LARGE_TENT, Vector3(0.0, 0.0, z))).is_true()
	assert_bool(_fits(VoxYardProp.HUT, Vector3(0.0, 0.0, 0.1))).is_true()
	assert_bool(_fits(VoxYardProp.HUT, Vector3(0.0, 0.0, 1.2))).is_true()
	assert_bool(_fits(VoxYardProp.HUT, Vector3(0.0, 0.0, -0.9))).is_false()


func test_a_boom_stops_whoever_comes_until_it_is_up() -> void:
	assert_bool(_fits(VoxYardProp.BOOM, Vector3(1.0, 0.0, 0.0))).is_false()
	assert_bool(_fits(VoxYardProp.BOOM, Vector3(1.0, 0.0, 0.0), {"open": 1.0})).is_true()


func test_what_is_curved_is_drawn_within_its_size() -> void:
	for kind: int in [VoxYardProp.WIRE, VoxYardProp.LARGE_TENT, VoxYardProp.SMALL_TENT, VoxYardProp.NEST]:
		var mesh := VoxYardProp.solid(kind, 1)
		var name := VoxYardProp.KINDS[kind]
		assert_int(mesh.triangles()).override_failure_message(name + " is empty").is_greater(200)
		assert_int(mesh.triangles()).override_failure_message("%s has %d triangles" % [name, mesh.triangles()]).is_less(12000)
		var size := VoxYardProp.SIZES[kind]
		var room := AABB(Vector3(-size.x / 2.0, 0.0, -size.z / 2.0), size).grow(0.12)
		for at in mesh.points:
			assert_bool(room.has_point(at)).override_failure_message("%s reaches out to %s" % [name, at]).is_true()


func test_a_tent_is_open_where_one_walks_in() -> void:
	for at in VoxYardProp.solid(VoxYardProp.LARGE_TENT, 1).points:
		assert_bool(absf(at.x) < 0.6 and at.y > 0.02 and at.y < 1.9 and at.z < 0.0).override_failure_message("something hangs at %s" % at).is_false()


func test_wire_is_as_long_as_its_wall() -> void:
	for long: float in [2.0, 6.4, 8.0]:
		var reach := 0.0
		for at in VoxYardProp.solid(VoxYardProp.WIRE, 1, long).points:
			reach = maxf(reach, absf(at.x))
		assert_float(reach).is_equal_approx(long / 2.0, 0.12)
