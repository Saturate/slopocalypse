extends GdUnitTestSuite
## Bicycles and the small things of a lived-in town (#693): each builds in every shape it comes
## in, whole inside its size, and a fallen bicycle lies on the ground.


func test_every_small_thing_builds_within_its_size() -> void:
	var gen := VoxTownLife.new()
	for kind in VoxTownLife.KINDS.size():
		for pose in VoxTownLife.POSES.size():
			for voxel: float in [0.01, 0.04]:
				var values := {"kind": float(kind), "pose": float(pose), "voxel": voxel}
				var name := "%s, voxel %s" % [VoxTownLife.KINDS[kind], voxel]
				var model := gen.build(values)
				assert_int(model.voxel_count()).override_failure_message(name + " is empty").is_greater(0)
				assert_float(model.voxel_size()).override_failure_message(name + " hit the grid's cap").is_equal_approx(voxel, 0.0001)


func test_the_washing_line_has_no_gaps() -> void:
	for voxel: float in [0.01, 0.02, 0.04]:
		var model := VoxTownLife.new().build({"kind": float(VoxTownLife.WASHING), "voxel": voxel})
		var half := VoxTownLife.SIZES[VoxTownLife.WASHING].x / 2.0
		var x := -half + voxel
		while x < half - voxel:
			var column: Dictionary = model.copy_box(Vector3(x - voxel, 0.9, -0.1), Vector3(x + voxel, 1.3, 0.1))
			assert_int((column["model"] as VoxelModel).voxel_count()).override_failure_message("a gap at %.2f, voxel %s" % [x, voxel]).is_greater(0)
			x += voxel * 2.0


func test_every_street_name_can_be_written_and_fits_its_sign() -> void:
	for text in VoxTownLife.NAMES:
		var dots := -1
		for letter in text:
			assert_bool(VoxTownLife.GLYPHS.has(letter)).override_failure_message("no letter %s" % letter).is_true()
			dots += ((VoxTownLife.GLYPHS[letter] as Array)[0] as String).length() + 1
		assert_float(dots * VoxTownLife.DOT).is_less(VoxTownLife.SIZES[VoxTownLife.NAME_SIGN].x - 0.08)


func test_a_pigeon_with_its_wings_out_is_wider() -> void:
	var gen := VoxTownLife.new()
	var side_box := [Vector3(0.15, 0.0, -0.3), Vector3(0.4, 0.4, 0.3)]
	var counts: Array[int] = []
	for pose in 2:
		var part: Dictionary = gen.build({"kind": float(VoxTownLife.PIGEON), "pose": float(pose)}).copy_box(side_box[0], side_box[1])
		counts.append((part["model"] as VoxelModel).voxel_count())
	assert_int(counts[0]).is_equal(0)
	assert_int(counts[1]).is_greater(0)


func test_bicycles_stand_on_their_wheels_or_lie_on_the_ground() -> void:
	for kind in VoxBicycle.KINDS.size():
		for stance in VoxBicycle.STANCES.size():
			var values := VoxBicycle.new().with_defaults({"kind": float(kind), "stance": float(stance)})
			var at := VoxBicycle.stance_of(values)
			var lowest := INF
			var highest := -INF
			for p in VoxBicycle.solid(values).points:
				var y := (at * p).y
				lowest = minf(lowest, y)
				highest = maxf(highest, y)
			var name := "%s, %s: from %.3f to %.3f" % [VoxBicycle.KINDS[kind], VoxBicycle.STANCES[stance], lowest, highest]
			assert_float(lowest).override_failure_message(name).is_equal_approx(0.0, 0.04)
			assert_float(highest).override_failure_message(name).is_between(0.95 if stance == 0 else 0.3, 1.25 if stance == 0 else 0.8)
