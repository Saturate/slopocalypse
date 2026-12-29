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


func test_the_one_nearest_the_camera_is_drawn_first() -> void:
	var camera: Camera3D = auto_free(Camera3D.new())
	add_child(camera)
	camera.current = true
	var far := _drawn(_long_wall())
	far.position.z = -100.0
	var near := _drawn(_long_wall())
	near.position.z = -5.0
	var order: Array[String] = []
	far.drawn.connect(func() -> void: order.append("far"))
	near.drawn.connect(func() -> void: order.append("near"))
	far.refresh_gradually()
	near.refresh_gradually()
	for i in 30:
		await get_tree().process_frame
	assert_array(order).is_equal(["near", "far"])


func test_one_freed_half_way_holds_nothing_up() -> void:
	var gone := _drawn(_long_wall())
	gone.refresh_gradually()
	var other := _drawn(_long_wall())
	other.refresh_gradually()
	gone.queue_free()
	for i in 20:
		await get_tree().process_frame
	assert_int(other.part_count()).is_equal(4)


func test_finish_all_leaves_nothing_drawing() -> void:
	var mesh := _drawn(_long_wall())
	mesh.refresh_gradually()
	VoxelChunkedMesh.finish_all()
	assert_int(mesh.part_count()).is_equal(4)
	assert_bool(mesh.is_drawing()).is_false()


func test_a_wall_shot_while_it_goes_up_ends_up_with_the_hole_in_it() -> void:
	var model := _long_wall()
	var mesh: VoxelChunkedMesh = auto_free(VoxelChunkedMesh.new())
	mesh.editable = true
	mesh.model = model
	add_child(mesh)
	mesh.refresh_gradually()
	mesh._rebuild(func() -> Dictionary: return model.remesh_some(1))
	var before := mesh.part_count()
	# The end that is drawn already goes, and with it the far end that is not.
	model.carve_box(Vector3(-13, -1, -1), Vector3(-11.2, 2, 1))
	model.carve_box(Vector3(11.2, -1, -1), Vector3(13, 2, 1))
	mesh.redraw()
	assert_int(mesh.part_count()).is_equal(before)
	for i in 40:
		await get_tree().process_frame
	assert_bool(mesh.is_drawing()).is_false()
	assert_int(mesh.part_count()).is_equal(14)
