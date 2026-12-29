extends GdUnitTestSuite
## Models that are only wanted as a mesh are meshed on voxkit's own threads.


func _shed() -> VoxelModel:
	return VoxCatalog.by_name("VoxShed").build({"seed": 3})


func _wait_for(job: int) -> void:
	var until := Time.get_ticks_msec() + 10_000
	while not VoxelModel.mesh_ready(job) and Time.get_ticks_msec() < until:
		await get_tree().process_frame


func test_a_thread_makes_the_same_mesh() -> void:
	VoxShading.ensure()
	var wanted := _shed().mesh_arrays()
	assert_array(wanted).is_not_empty()
	var job := _shed().mesh_start()
	await _wait_for(job)
	var got := VoxelModel.mesh_take(job)
	assert_bool(got == wanted).is_true()
	assert_int(VoxelGround.mesh_jobs()).is_equal(0)


func test_an_empty_model_has_nothing_to_mesh() -> void:
	assert_int(VoxelModel.new().mesh_start()).is_equal(0)


func test_shared_pieces_get_one_mesh_between_them() -> void:
	VoxPiece.clear_shared()
	var pieces: Array[VoxPiece] = []
	for i in 2:
		var piece: VoxPiece = auto_free(VoxPiece.new())
		piece.generator = "VoxShed"
		piece.params = {"seed": 3}
		piece.shared = true
		piece.set(&"_visual", true)
		add_child(piece)
		pieces.append(piece)
	var until := Time.get_ticks_msec() + 10_000
	while (pieces[1].get_node_or_null(^"Mesh0") == null or pieces[0].get_node_or_null(^"Mesh0") == null) and Time.get_ticks_msec() < until:
		await get_tree().process_frame
	var first := pieces[0].get_node(^"Mesh0") as MeshInstance3D
	assert_int(first.mesh.get_surface_count()).is_equal(1)
	assert_object((pieces[1].get_node(^"Mesh0") as MeshInstance3D).mesh).is_same(first.mesh)
	VoxPiece.clear_shared()


func test_forgetting_the_shared_meshes_leaves_no_job_behind() -> void:
	VoxPiece.clear_shared()
	var piece: VoxPiece = auto_free(VoxPiece.new())
	piece.generator = "VoxShed"
	piece.params = {"seed": 4}
	piece.shared = true
	piece.set(&"_visual", true)
	add_child(piece)
	assert_int(VoxelGround.mesh_jobs()).is_equal(1)
	VoxPiece.clear_shared()
	assert_int(VoxelGround.mesh_jobs()).is_equal(0)
