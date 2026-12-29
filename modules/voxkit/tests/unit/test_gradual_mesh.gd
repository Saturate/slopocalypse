extends GdUnitTestSuite
## A model drawn a section at a time ends up drawn whole, also when it is edited half way.

var _before: bool


func before_test() -> void:
	_before = FrameBudget.limited
	FrameBudget.limited = true


func after_test() -> void:
	FrameBudget.limited = _before


func _drawn(model: VoxelModel) -> VoxelChunkedMesh:
	var mesh: VoxelChunkedMesh = auto_free(VoxelChunkedMesh.new())
	mesh.model = model
	add_child(mesh)
	return mesh


func _long_wall() -> VoxelModel:
	var model := VoxGenerator.new_model()
	model.setup(Vector3(25.6, 1.6, 1.6), 0.1)
	model.fill_box(Vector3(-12.8, 0, -0.8), Vector3(12.8, 1.6, 0.8), Color.RED, 0.0, 1)
	return model


func test_it_is_whole_after_a_few_frames() -> void:
	var mesh := _drawn(_long_wall())
	mesh.refresh_gradually()
	assert_int(mesh.part_count()).is_equal(0)
	for i in 20:
		await get_tree().process_frame
	assert_int(mesh.part_count()).is_equal(4)
	assert_bool(mesh.is_processing()).is_false()


func test_a_refresh_draws_all_that_is_left() -> void:
	var mesh := _drawn(_long_wall())
	mesh.refresh_gradually()
	mesh.refresh()
	assert_int(mesh.part_count()).is_equal(4)
	assert_bool(mesh.is_processing()).is_false()
