extends GdUnitTestSuite
## Pictures on the bare ends of houses: painted on, not built out, on both ends, the right way
## round from outside, and only where there are no windows.


func _house(more: Dictionary) -> VoxelModel:
	var p := {"floors": 4.0, "stairwells": 1.0, "depth": 10.0, "walls": 2.0, "interior": 0.0, "seed": 5.0}
	p.merge(more, true)
	return VoxApartment.new().build(p)


## How many of the picture's colours show on the end looking along `side`.
func _colours(m: VoxelModel, picture: int, side: float) -> int:
	var seen: Dictionary[int, bool] = {}
	var wall: Color = VoxApartment.WALL_COLOURS[2]
	var x := side * (m.collision_boxes(PackedInt32Array())[0] as AABB).size.x
	for box: AABB in m.collision_boxes(PackedInt32Array()):
		x = side * maxf(absf(x), box.end.x)
	for y in range(3, 14):
		for z in range(-8, 9):
			for back: float in [0.05, 0.2, 0.35]:
				var c := m.colour_at(Vector3(x - side * back, y * 0.9, z * 0.5))
				for i in GablePaint.PALETTES[picture].size():
					var want: Color = (GablePaint.PALETTES[picture][i] as Color).lerp(wall, GablePaint.FADED)
					if absf(c.r - want.r) + absf(c.g - want.g) + absf(c.b - want.b) < 0.09:
						seen[i] = true
	return seen.size()


func test_each_picture_shows_on_both_ends() -> void:
	for picture: int in [GablePaint.SUN, GablePaint.BICYCLE, GablePaint.ARCHES]:
		var m := _house({"gable": float(picture)})
		for side: float in [-1.0, 1.0]:
			assert_int(_colours(m, picture, side)).override_failure_message("%s on side %d" % [GablePaint.PICTURES[picture], side]).is_greater(1)


func test_it_is_paint_and_adds_nothing_to_the_wall() -> void:
	var plain := _house({})
	var painted := _house({"gable": float(GablePaint.SUN)})
	assert_int(painted.collision_boxes(PackedInt32Array()).size()).is_equal(plain.collision_boxes(PackedInt32Array()).size())


func test_the_bicycle_has_two_wheels_and_faces_right() -> void:
	var size := Vector2(9.0, 10.0)
	var axle := maxf(size.y * 0.36, size.x * 0.26)
	for hub: float in [-1.0, 1.0]:
		assert_int(GablePaint.at(GablePaint.BICYCLE, Vector2(hub * size.x * 0.24, axle + size.x * 0.185), size)).is_equal(1)
	# Handlebars ahead of the front of the frame, nothing as high behind the saddle.
	assert_int(GablePaint.at(GablePaint.BICYCLE, Vector2(size.x * 0.2, axle + size.x * 0.358), size)).is_equal(1)
	assert_int(GablePaint.at(GablePaint.BICYCLE, Vector2(-size.x * 0.2, axle + size.x * 0.358), size)).is_equal(0)
