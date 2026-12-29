extends GdUnitTestSuite
## What a building looks like from far off (`VoxelChunkedMesh.show_far`).


func _house() -> VoxelModel:
	var model := VoxelModel.new()
	model.setup(Vector3(12, 3, 3), 0.1)
	model.fill_box(Vector3(-6, 0, -1.5), Vector3(6, 3, 1.5), Color(0.7, 0.3, 0.2), 0.1, 1)
	model.carve_box(Vector3(-5.7, 0.3, -1.2), Vector3(5.7, 2.7, 1.2))
	var glass := VoxMaterials.index_of("window_glass")
	model.set_material(glass)
	model.fill_box(Vector3(-0.5, 1, -1.6), Vector3(0.5, 2, -1.1), Color(0.5, 0.6, 0.7), 0.0, 1)
	model.set_clear_materials(PackedInt32Array([glass]))
	return model


func _drawn(model: VoxelModel) -> VoxelChunkedMesh:
	var mesh: VoxelChunkedMesh = auto_free(VoxelChunkedMesh.new())
	mesh.layered = true
	mesh.model = model
	add_child(mesh)
	mesh.refresh()
	return mesh


func _stand_in(mesh: VoxelChunkedMesh) -> void:
	var arrays: Array[Array] = []
	for job in mesh.model.mesh_far_start():
		while not VoxelModel.mesh_ready(job):
			await get_tree().process_frame
		arrays.append(VoxelModel.mesh_take(job))
	mesh.show_far(arrays[0], arrays[1], arrays[2])


func test_every_section_changes_over_with_the_whole_house() -> void:
	var mesh := _drawn(_house())
	await _stand_in(mesh)
	var far := mesh.get_node("Far") as MeshInstance3D
	assert_float(far.visibility_range_begin).is_equal(VoxelChunkedMesh.far_distance())
	var near := mesh.find_children("Section*", "", true, false) + mesh.find_children("Glass*", "", true, false)
	assert_int(near.size()).is_greater(2)
	for part: MeshInstance3D in near:
		assert_object(part.get_node(part.visibility_parent)).is_same(far)
		assert_int(part.cast_shadow).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)


func test_one_mesh_casts_the_shadow_near_and_far() -> void:
	var mesh := _drawn(_house())
	await _stand_in(mesh)
	var casting := mesh.get_children().filter(func(part: MeshInstance3D) -> bool: return part.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	assert_array(casting).contains_exactly([mesh.get_node("Shadow")])
	assert_str(str((casting[0] as MeshInstance3D).visibility_parent)).is_empty()
	assert_float((casting[0] as MeshInstance3D).visibility_range_begin).is_equal(0.0)


func test_people_show_through_a_window_near_and_far() -> void:
	for glass: ShaderMaterial in [VoxelChunkedMesh.glass_material(), VoxelChunkedMesh.far_glass_material()]:
		assert_str(glass.shader.code).contains("stencil_mode read, compare_not_equal, %d;" % StencilMarks.PERSON)


func test_a_houses_panes_are_solid_before_its_stand_in_takes_over() -> void:
	var mesh := _drawn(_house())
	await _stand_in(mesh)
	var middle := (mesh.get_node("Far") as MeshInstance3D).get_aabb().get_center()
	assert_int(mesh.clear_meshes().size()).is_greater(0)
	for panes in mesh.clear_meshes():
		var look := panes.surface_get_material(0) as ShaderMaterial
		assert_vector(look.get_shader_parameter(&"house") as Vector3).is_equal(middle)
		var solid_by := float(look.get_shader_parameter(&"solid_by"))
		assert_float(solid_by).is_between(1.0, VoxelChunkedMesh.far_distance())
		assert_float(float(look.get_shader_parameter(&"clear_to"))).is_less(solid_by)


func test_glass_without_a_stand_in_stays_clear() -> void:
	var mesh := _drawn(_house())
	assert_int(mesh.clear_meshes().size()).is_greater(0)
	for panes in mesh.clear_meshes():
		assert_object((panes.surface_get_material(0) as ShaderMaterial).get_shader_parameter(&"solid_by")).is_null()


func test_nothing_to_take_ends_quietly() -> void:
	var mesh := _drawn(_house())
	mesh._step_far()
	assert_bool(mesh.is_processing()).is_false()


func test_the_house_drawn_again_keeps_one_stand_in() -> void:
	var mesh := _drawn(_house())
	await _stand_in(mesh)
	await _stand_in(mesh)
	await get_tree().process_frame
	# Walls, panes and shadow.
	assert_int(mesh.get_child_count() - mesh.part_count()).is_equal(3)


func test_a_house_freed_while_its_stand_in_is_meshed_leaves_no_job() -> void:
	var mesh := _drawn(_house())
	mesh._far_jobs = mesh.model.mesh_far_start()
	var jobs := mesh._far_jobs.duplicate()
	remove_child(mesh)
	for job in jobs:
		assert_array(VoxelModel.mesh_take(job)).is_empty()


func test_a_new_model_drops_the_old_ones_stand_in() -> void:
	var mesh := _drawn(_house())
	await _stand_in(mesh)
	mesh.model = _house()
	await get_tree().process_frame
	assert_int(mesh.get_child_count()).is_equal(0)
