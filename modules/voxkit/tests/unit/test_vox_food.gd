extends GdUnitTestSuite
## Food and drink from the voxel kit (#573).


func _pieces(m: VoxelModel) -> int:
	m.mark_box(Vector3.ONE * -1.0, Vector3.ONE * 1.0, 1)
	return m.components(1).size()


func test_every_item_is_one_piece_with_its_own_model_name() -> void:
	assert_int(VoxFood.MODELS.size()).is_equal(VoxFood.KINDS.size())
	for kind in VoxFood.KINDS.size():
		assert_int(VoxFood.kind_of(VoxFood.MODELS[kind])).is_equal(kind)
		for voxel: float in [0.002, 0.003, 0.004]:
			assert_int(_pieces(VoxFood.new().build({"kind": kind, "voxel": voxel}))).override_failure_message("%s is not in one piece at %s m" % [VoxFood.KINDS[kind], voxel]).is_equal(1)
	assert_int(VoxFood.kind_of("bandage")).is_equal(-1)


## The colour of what is seen from the front at (x, y); no alpha where nothing is.
func _seen(m: VoxelModel, x: float, y: float) -> Color:
	var z := -0.1
	while z < 0.1:
		var c := m.colour_at(Vector3(x, y, z))
		if c.a > 0.0:
			return c
		z += 0.002
	return Color.TRANSPARENT


func _outline(model: String, left: float) -> int:
	var m := VoxFood.new().build({"kind": VoxFood.kind_of(model), "left": left})
	var cells := 0
	for i in 80:
		for j in 80:
			if _seen(m, -0.158 + i * 0.004, 0.002 + j * 0.004).a > 0.0:
				cells += 1
	return cells


func test_what_is_eaten_in_bites_shows_less_from_the_front() -> void:
	for model in VoxFood.SHRINKS:
		var whole := _outline(model, 1.0)
		var half := _outline(model, 0.5)
		assert_int(half).override_failure_message("%s: %d of %d at half" % [model, half, whole]).is_less(int(whole * 0.93))
		assert_int(_outline(model, 0.25)).override_failure_message(model).is_less(int(half * 0.96))


func test_what_is_eaten_in_bites_stays_in_one_piece() -> void:
	for model in VoxFood.SHRINKS:
		for left: float in [0.2, 0.33, 0.5, 0.75]:
			assert_int(_pieces(VoxFood.new().build({"kind": VoxFood.kind_of(model), "left": left}))).override_failure_message("%s at %s" % [model, left]).is_equal(1)


func test_every_dot_of_every_name_is_seen_from_the_front() -> void:
	var named := 0
	for voxel: float in [0.003, 0.004]:
		for kind in VoxFood.KINDS.size():
			var food := VoxFood.new()
			var m := food.build({"kind": kind, "voxel": voxel})
			for word in food.lettering:
				named += 1
				var text := str(word["text"])
				var dot := float(word["dot"])
				var ink: Color = word["colour"]
				var lost := 0
				for at in VoxFood.lettered(text):
					var c := _seen(m, -(float(word["from"]) + (at.x + 0.5) * dot), float(word["foot"]) + (at.y + 0.5) * dot)
					if c.a == 0.0 or absf(c.r - ink.r) + absf(c.g - ink.g) + absf(c.b - ink.b) > 0.05:
						lost += 1
				assert_int(lost).override_failure_message("%s: %d dots of %s are hidden at %s m" % [VoxFood.KINDS[kind], lost, text, voxel]).is_equal(0)
	assert_int(named).is_greater(30)
