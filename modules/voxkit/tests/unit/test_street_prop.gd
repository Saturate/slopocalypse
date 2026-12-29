extends GdUnitTestSuite
## Street props (#693): every kind in both states builds whole, on the ground, inside the size
## it says it has, with collision that sits on what is drawn.

var _gen := VoxStreetProp.new()


func test_every_kind_builds_on_the_ground_with_boxes_that_fit_it() -> void:
	for kind in VoxStreetProp.KINDS.size():
		for state in VoxStreetProp.STATES.size():
			for voxel: float in [0.02, 0.06]:
				var values := {"kind": float(kind), "state": float(state), "voxel": voxel, "wear": 1.0}
				var name := "%s, %s, voxel %s" % [VoxStreetProp.KINDS[kind], VoxStreetProp.STATES[state], voxel]
				var model := _gen.build(values)
				assert_float(model.voxel_size()).override_failure_message(name + " hit the grid's cap").is_equal_approx(voxel, 0.0001)
				var size := VoxStreetProp.SIZES[kind]
				var foot: Dictionary = model.copy_box(Vector3(-size.x, 0.0, -size.z), Vector3(size.x, voxel * 1.5, size.z))
				assert_int((foot["model"] as VoxelModel).voxel_count()).override_failure_message(name + " stands on nothing").is_greater(0)
				for box in VoxStreetProp.collision(values):
					assert_bool(box.has_volume()).override_failure_message("%s: empty box" % name).is_true()
					var inside: Dictionary = model.copy_box(box.position, box.end)
					assert_int((inside["model"] as VoxelModel).voxel_count()).override_failure_message("%s: nothing drawn in %s" % [name, box]).is_greater(0)
					assert_float(box.end.y).is_less_equal(size.y + 0.001)


func test_the_same_seed_makes_the_same_prop() -> void:
	for kind in VoxStreetProp.KINDS.size():
		var values := {"kind": float(kind), "state": 1.0, "seed": 5.0}
		assert_int(_gen.build(values).voxel_count()).is_equal(_gen.build(values).voxel_count())


func test_a_shelter_has_panes_that_break_as_glass() -> void:
	var size := VoxStreetProp.SIZES[VoxStreetProp.BUS_SHELTER]
	var glass := VoxMaterials.index_of("window_glass")
	var whole := _gen.build({"kind": float(VoxStreetProp.BUS_SHELTER)}).count_material(-size, size * 1.1, glass)
	var broken := _gen.build({"kind": float(VoxStreetProp.BUS_SHELTER), "state": 1.0}).count_material(-size, size * 1.1, glass)
	assert_int(broken).is_greater(0)
	assert_int(whole).is_greater(broken)
