extends GdUnitTestSuite
## Medical supplies and severed limbs from the voxel kit (#572).


func _pieces(m: VoxelModel) -> int:
	m.mark_box(Vector3.ONE * -1.0, Vector3.ONE * 1.0, 1)
	return m.components(1).size()


## The library's finest, the usual and the coarsest voxels.
func _sizes(gen: VoxGenerator) -> Array[float]:
	for spec in gen.params():
		if spec["key"] == "voxel":
			return [spec["min"], spec["default"], spec["max"]]
	return []


func test_every_supply_is_one_piece_with_its_own_model_name() -> void:
	assert_int(VoxMedical.MODELS.size()).is_equal(VoxMedical.KINDS.size())
	for kind in VoxMedical.KINDS.size():
		assert_int(VoxMedical.kind_of(VoxMedical.MODELS[kind])).is_equal(kind)
		for voxel: float in _sizes(VoxMedical.new()):
			assert_int(_pieces(VoxMedical.new().build({"kind": kind, "voxel": voxel}))).override_failure_message("%s is not in one piece at %s m" % [VoxMedical.KINDS[kind], voxel]).is_equal(1)
	assert_int(VoxMedical.kind_of("medkit")).is_equal(-1)


func test_every_limb_is_one_piece_with_its_own_model_name() -> void:
	for kind in VoxLimb.KINDS.size():
		assert_int(VoxLimb.kind_of(VoxLimb.MODELS[kind])).is_equal(kind)
		for voxel: float in _sizes(VoxLimb.new()):
			assert_int(_pieces(VoxLimb.new().build({"kind": kind, "voxel": voxel}))).override_failure_message("%s is not in one piece at %s m" % [VoxLimb.KINDS[kind], voxel]).is_equal(1)


func test_a_limb_wears_its_owners_cloth() -> void:
	var sleeve := Vector3(0.0, 0.2, -0.04)
	var own := VoxLimb.new().build({"kind": 0}).colour_at(sleeve)
	var soldier := VoxLimb.new().build({"kind": 0, "cloth": 1}).colour_at(sleeve)
	assert_float(own.a).is_greater(0.0)
	assert_float(soldier.g).is_less(own.g * 0.75)
