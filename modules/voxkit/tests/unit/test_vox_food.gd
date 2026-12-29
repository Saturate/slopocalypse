extends GdUnitTestSuite
## Food and drink from the voxel kit (#573).


func _pieces(m: VoxelModel) -> int:
	m.mark_box(Vector3.ONE * -1.0, Vector3.ONE * 1.0, 1)
	return m.components(1).size()


func test_every_item_is_one_piece_with_its_own_model_name() -> void:
	assert_int(VoxFood.MODELS.size()).is_equal(VoxFood.KINDS.size())
	for kind in VoxFood.KINDS.size():
		assert_int(VoxFood.kind_of(VoxFood.MODELS[kind])).is_equal(kind)
		for voxel: float in [0.003, 0.004, 0.005]:
			assert_int(_pieces(VoxFood.new().build({"kind": kind, "voxel": voxel}))).override_failure_message("%s is not in one piece at %s m" % [VoxFood.KINDS[kind], voxel]).is_equal(1)
	assert_int(VoxFood.kind_of("bandage")).is_equal(-1)


func test_what_is_eaten_in_bites_gets_smaller() -> void:
	for model in VoxFood.MODELS:
		var kind := VoxFood.kind_of(model)
		var whole := VoxGenerator.to_mesh(VoxFood.new().build({"kind": kind})).get_aabb().get_volume()
		var last := VoxGenerator.to_mesh(VoxFood.new().build({"kind": kind, "left": 0.25})).get_aabb().get_volume()
		if model in VoxFood.SHRINKS:
			assert_float(last).override_failure_message(model).is_less(whole * 0.8)
		else:
			assert_float(last).override_failure_message(model).is_equal(whole)
