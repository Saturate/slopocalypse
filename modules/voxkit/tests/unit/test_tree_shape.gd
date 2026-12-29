extends GdUnitTestSuite
## Trees grown by TreeShape: every kind draws, the same seed grows the same tree, a cut parts it
## in two that fit, and a felled top dries out until its branches are bare.

const CUT := 1.1


func _points(drawn: Dictionary, part: String) -> PackedVector3Array:
	var arrays: Array = drawn[part]
	return PackedVector3Array() if arrays.is_empty() else arrays[Mesh.ARRAY_VERTEX]


func _triangles(drawn: Dictionary) -> int:
	var out := 0
	for part: String in ["bark", "leaves"]:
		var arrays: Array = drawn[part]
		if not arrays.is_empty():
			out += (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
	return out


func _tops(points: PackedVector3Array) -> float:
	var out := -INF
	for p in points:
		out = maxf(out, p.y)
	return out


func test_every_kind_grows_the_same_tree_from_the_same_seed() -> void:
	for named: String in TreeShape.kinds():
		var one := TreeShape.grow(named, 5, 0.5).whole(false)
		var two := TreeShape.grow(named, 5, 0.5).whole(false)
		assert_int(_points(one, "bark").size()).override_failure_message(named + " has no trunk").is_greater(0)
		assert_bool(_points(one, "bark") == _points(two, "bark") and _points(one, "leaves") == _points(two, "leaves")).override_failure_message(named + " came out different").is_true()


func test_drawing_a_tree_twice_or_far_off_leaves_it_as_it_was() -> void:
	var tree := TreeShape.grow("oak", 5, 0.5)
	var first := _points(tree.whole(false), "leaves")
	tree.whole(true)
	tree.stump(CUT, [])
	assert_bool(_points(tree.whole(false), "leaves") == first).is_true()


func test_a_tree_far_off_has_the_same_outline_for_less_than_half_the_triangles() -> void:
	for named: String in TreeShape.kinds():
		var tree := TreeShape.grow(named, 5, 0.5)
		var near := tree.whole(false)
		var far := tree.whole(true)
		assert_int(_triangles(far)).override_failure_message(named).is_less(_triangles(near) * 0.45)
		var a := _box(near)
		var b := _box(far)
		assert_float((a.size - b.size).length()).override_failure_message("%s: near %s, far %s" % [named, a, b]).is_less(a.size.length() * 0.14)


func _box(drawn: Dictionary) -> AABB:
	var points := _points(drawn, "bark") + _points(drawn, "leaves")
	var out := AABB(points[0], Vector3.ZERO)
	for p in points:
		out = out.expand(p)
	return out


func test_a_stump_stops_at_the_cut_and_the_top_starts_there() -> void:
	for named: String in TreeShape.kinds():
		var tree := TreeShape.grow(named, 5, 0.5)
		var room := TreeShape.SLANT + TreeShape.SPLINTER + 0.1
		var low := INF
		for p in _points(tree.top(CUT, [], 0.0), "bark"):
			low = minf(low, p.y)
		assert_float(low).override_failure_message(named).is_between(CUT - room, CUT)
		if float(tree.kind["first"]) * tree.height > CUT:
			assert_float(_tops(_points(tree.stump(CUT, []), "bark"))).override_failure_message(named).is_between(CUT, CUT + room)


func test_a_bite_goes_into_the_trunk() -> void:
	var tree := TreeShape.grow("oak", 5, 0.5)
	var side := Vector3(tree.trunk * 0.5, 0.8, 0.0)
	var nearest := func(drawn: Dictionary) -> float:
		var out := INF
		for p in _points(drawn, "bark"):
			out = minf(out, p.distance_to(side))
		return out
	assert_float(nearest.call(tree.stump(CUT, [Vector4(side.x, side.y, side.z, 0.22)]))).is_greater(float(nearest.call(tree.stump(CUT, []))) + 0.03)


func test_a_felled_top_loses_its_leaves_as_it_dries_and_keeps_its_branches() -> void:
	for named: String in TreeShape.kinds():
		var tree := TreeShape.grow(named, 5, 0.5)
		if not tree.has_leaves():
			continue
		var fresh := tree.top(CUT, [], 0.0)
		var dry := tree.top(CUT, [], 0.5)
		var bare := tree.top(CUT, [], 1.0)
		assert_int(_points(dry, "leaves").size()).override_failure_message(named).is_less(_points(fresh, "leaves").size())
		assert_int(_points(bare, "leaves").size()).override_failure_message(named).is_equal(0)
		assert_int(_points(bare, "bark").size()).override_failure_message(named).is_equal(_points(fresh, "bark").size())
		var green: Color = (fresh["leaves"][Mesh.ARRAY_COLOR] as PackedColorArray)[-1]
		var brown: Color = (dry["leaves"][Mesh.ARRAY_COLOR] as PackedColorArray)[-1]
		assert_float(brown.g - brown.r).override_failure_message(named + " did not go brown").is_less(green.g - green.r)


func test_a_kind_with_something_missing_grows_as_another_and_keeps_its_place() -> void:
	var given := TreeShape.kinds().duplicate(true)
	var names := given.keys()
	(given[names[0]] as Dictionary).erase("trunk")
	given[names[2]]["sheet"] = "no such leaves"
	Log.begin_capture()
	var kinds := TreeShape.sound(given)
	Log.end_capture()
	assert_array(kinds.keys()).is_equal(names)
	for broken: String in [names[0], names[2]]:
		assert_dict(kinds[broken]).is_equal(given[names[1]])


func test_every_sheet_of_leaves_is_part_leaf_and_part_hole() -> void:
	for named in LeafSheets.NAMES:
		var picture := LeafSheets.picture(named)
		var solid := 0
		for y in LeafSheets.SIDE:
			for x in LeafSheets.SIDE:
				solid += 1 if picture.get_pixel(x, y).a > 0.5 else 0
		assert_float(float(solid) / (LeafSheets.SIDE * LeafSheets.SIDE)).override_failure_message(named).is_between(0.06 if named == "sparse" else 0.25, 0.85)
