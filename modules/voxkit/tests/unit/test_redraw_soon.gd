extends GdUnitTestSuite
## Edits meshed on the mesher threads (`VoxelChunkedMesh.redraw_soon`) end up as what a
## redraw at once would show.

var _limited := false


func before_test() -> void:
	_limited = FrameBudget.limited
	FrameBudget.limited = true


func after_test() -> void:
	FrameBudget.limited = _limited


func _wall() -> VoxelChunkedMesh:
	var model := VoxelModel.new()
	model.setup(Vector3(14, 3, 1), 0.1)
	model.fill_box(Vector3(-7, 0, -0.5), Vector3(7, 3, 0.5), Color(0.7, 0.3, 0.2), 0.0, 1)
	var glass := VoxMaterials.index_of("window_glass")
	model.set_material(glass)
	model.fill_box(Vector3(-2, 1, -0.5), Vector3(-1, 2, 0.5), Color(0.5, 0.6, 0.7), 0.0, 1)
	model.set_clear_materials(PackedInt32Array([glass]))
	var mesh: VoxelChunkedMesh = auto_free(VoxelChunkedMesh.new())
	mesh.layered = true
	mesh.model = model
	add_child(mesh)
	mesh.refresh()
	return mesh


func _wait(mesh: VoxelChunkedMesh) -> void:
	for i in 300:
		if (mesh.get(&"_edited") as Dictionary).is_empty():
			return
		await get_tree().process_frame
	fail("the changed sections were never put up")


func _area(mesh: VoxelChunkedMesh) -> float:
	var sum := 0.0
	for part: MeshInstance3D in mesh.find_children("Section*", "", true, false) + mesh.find_children("Glass*", "", true, false):
		var arrays := (part.mesh as ArrayMesh).surface_get_arrays(0)
		var at: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for i in range(0, index.size(), 3):
			sum += (at[index[i + 1]] - at[index[i]]).cross(at[index[i + 2]] - at[index[i]]).length() / 2.0
	return sum


func _hole(x: float, r2: int, mesh: VoxelChunkedMesh) -> void:
	assert_bool(mesh.model.apply_edits(VoxelModel.edit_cut_sphere(mesh.model.cell_of(Vector3(x, 1.5, 0.0)), r2))).is_true()


func test_a_hole_shows_as_it_would_at_once() -> void:
	var soon := _wall()
	var at_once := _wall()
	for mesh: VoxelChunkedMesh in [soon, at_once]:
		_hole(-1.4, 60, mesh)
	soon.redraw_soon()
	at_once.refresh()
	assert_int((soon.get(&"_edited") as Dictionary).size()).is_greater(0)
	await _wait(soon)
	assert_float(_area(soon)).is_equal_approx(_area(at_once), 0.01)


func test_a_second_hole_before_the_first_is_drawn_leaves_both() -> void:
	var soon := _wall()
	var at_once := _wall()
	# In one section, so the second has to take the place of the first one's job.
	for x: float in [-1.4, -3.4]:
		_hole(x, 40, soon)
		soon.redraw_soon()
		_hole(x, 40, at_once)
	at_once.refresh()
	await _wait(soon)
	assert_float(_area(soon)).is_equal_approx(_area(at_once), 0.01)


func test_a_wall_that_goes_before_its_hole_is_drawn_leaves_no_jobs() -> void:
	var before := VoxelGround.mesh_jobs()
	var mesh := _wall()
	_hole(0.0, 40, mesh)
	mesh.redraw_soon()
	mesh.free()
	assert_int(VoxelGround.mesh_jobs()).is_equal(before)


func test_a_redraw_at_once_is_not_undone_by_an_older_job() -> void:
	var soon := _wall()
	var at_once := _wall()
	_hole(-1.4, 40, soon)
	soon.redraw_soon()
	for mesh: VoxelChunkedMesh in [soon, at_once]:
		_hole(-1.4, 90, mesh)
		mesh.refresh()
	await _wait(soon)
	assert_float(_area(soon)).is_equal_approx(_area(at_once), 0.01)


func test_a_hole_still_being_drawn_comes_up_when_something_else_is_redrawn() -> void:
	var soon := _wall()
	var at_once := _wall()
	_hole(-1.4, 40, soon)
	soon.redraw_soon()
	soon.refresh()
	_hole(-1.4, 40, at_once)
	at_once.refresh()
	await _wait(soon)
	assert_float(_area(soon)).is_equal_approx(_area(at_once), 0.01)


func test_holes_drawn_either_way_in_turn_all_stay() -> void:
	var mixed := _wall()
	var at_once := _wall()
	for x: float in [-1.4, -3.4, -5.4]:
		_hole(x, 40, at_once)
	at_once.refresh()
	_hole(-1.4, 40, mixed)
	mixed.refresh()
	_hole(-3.4, 40, mixed)
	mixed.redraw_soon()
	await _wait(mixed)
	_hole(-5.4, 40, mixed)
	mixed.refresh()
	assert_float(_area(mixed)).is_equal_approx(_area(at_once), 0.01)


func _undrawn() -> VoxelChunkedMesh:
	var mesh: VoxelChunkedMesh = auto_free(VoxelChunkedMesh.new())
	mesh.layered = true
	mesh.editable = true
	mesh.model = _wall().model.copy_box(Vector3(-7, 0, -0.5), Vector3(7, 3, 0.5))["model"]
	add_child(mesh)
	return mesh


func test_a_model_never_drawn_comes_up_whole() -> void:
	var soon := _undrawn()
	var at_once := _undrawn()
	soon.draw_soon()
	at_once.refresh()
	assert_bool(soon.is_up()).is_false()
	assert_bool(soon.is_drawing()).is_false()
	await _wait(soon)
	assert_bool(soon.is_up()).is_true()
	assert_float(_area(soon)).is_equal_approx(_area(at_once), 0.01)


func test_what_stood_there_stays_until_what_replaces_it_is_up() -> void:
	var wall := _wall()
	var whole := _area(wall)
	var piece := _undrawn()
	piece.draw_soon()
	piece.set_process(false)
	_hole(-1.4, 60, wall)
	wall.redraw_after([piece] as Array[VoxelChunkedMesh])
	for i in 30:
		await get_tree().process_frame
	assert_float(_area(wall)).is_equal_approx(whole, 0.001)
	piece.set_process(true)
	await _wait(wall)
	assert_bool(piece.is_up()).is_true()
	assert_float(_area(wall)).is_not_equal(whole)


func test_the_stand_in_goes_with_what_was_lost() -> void:
	var wall := _wall()
	var arrays := wall.model.mesh_arrays()
	wall.show_far(arrays, [], arrays)
	_hole(-1.4, 60, wall)
	wall.redraw_soon()
	await _wait(wall)
	assert_int((wall.get(&"_far") as Array).size()).is_greater(0)
	var gone := _undrawn()
	_hole(-3.4, 60, wall)
	wall.redraw_after([gone] as Array[VoxelChunkedMesh])
	gone.free()
	await _wait(wall)
	assert_int((wall.get(&"_far") as Array).size()).is_equal(0)
