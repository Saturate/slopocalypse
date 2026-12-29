extends GdUnitTestSuite
## Barricades (#702): each kind builds at both ends of its settings, whole inside its size, and
## what covers an opening covers it.


func _made(values: Dictionary) -> VoxelModel:
	return VoxBarricade.new().build(values)


func test_every_kind_builds_at_its_smallest_and_largest() -> void:
	for kind in VoxBarricade.KINDS.size():
		for voxel: float in [0.02, 0.06]:
			for big in 2:
				var values := {"kind": float(kind), "voxel": voxel, "width": [0.7, 1.6][big], "height": [0.8, 1.6][big]}
				var name := "%s, voxel %s" % [VoxBarricade.KINDS[kind], voxel]
				var model := _made(values)
				assert_int(model.voxel_count()).override_failure_message(name + " is empty").is_greater(0)
				assert_float(model.voxel_size()).override_failure_message(name + " hit the grid's cap").is_equal_approx(voxel, 0.0001)


func _open_share(slit: float, lo: float, hi: float) -> float:
	var model := _made({"kind": float(VoxBarricade.WINDOW_BOARDS), "slit": slit, "seed": 4.0})
	var open := 0
	var all := 0
	var y := lo
	while y < hi:
		var x := -0.55
		while x < 0.55:
			all += 1
			if (model.copy_box(Vector3(x - 0.02, y - 0.02, -0.2), Vector3(x + 0.02, y + 0.02, 0.05)).get("model") as VoxelModel) == null or (model.copy_box(Vector3(x - 0.02, y - 0.02, -0.2), Vector3(x + 0.02, y + 0.02, 0.05))["model"] as VoxelModel).voxel_count() == 0:
				open += 1
			x += 0.1
		y += 0.05
	return float(open) / all


func test_boards_cover_most_of_a_window() -> void:
	assert_float(_open_share(0.0, 0.1, 1.3)).is_less(0.3)


func test_a_slit_is_left_at_eye_height() -> void:
	assert_float(_open_share(1.0, 0.7, 1.05)).is_greater(_open_share(0.0, 0.7, 1.05) + 0.2)


func test_boards_stop_a_body_no_wider_than_their_opening() -> void:
	var boxes := VoxBarricade.collision({"kind": float(VoxBarricade.WINDOW_BOARDS), "width": 0.8, "height": 1.0})
	assert_array(boxes).has_size(1)
	assert_vector(boxes[0].size).is_equal_approx(Vector3(0.8, 1.0, 0.08), Vector3.ONE * 0.001)


func test_a_lookout_has_a_deck_to_stand_on() -> void:
	var boxes := VoxBarricade.collision({"kind": float(VoxBarricade.LOOKOUT)})
	assert_float(boxes[0].end.y).is_equal_approx(VoxBarricade.DECK, 0.001)
