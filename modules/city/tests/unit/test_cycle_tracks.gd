extends GdUnitTestSuite
## Avenues have a cycle track along each side: beside the pavement, wide enough, clear of the
## crossings, with room for cars both ways, and one blue crossing in each junction.

const LEAST_WIDTH := 2.0
const LANE := 3.0
const PARKED := 2.1

var _plan: Dictionary
var _cfg: Dictionary


func before() -> void:
	_cfg = Data.load_json("res://modules/city/data/city.json")
	_plan = CityLayout.make(_cfg, 2601)


func test_every_avenue_side_has_a_track_beside_the_pavement() -> void:
	var tracks: Array = _plan["cycle"]["tracks"]
	# Four avenues, three stretches each, both sides.
	assert_int(tracks.size()).is_equal(24)
	for track: Dictionary in tracks:
		var rect: Rect2 = track["rect"]
		assert_float(minf(rect.size.x, rect.size.y)).is_greater_equal(LEAST_WIDTH)
		var beside := rect.grow(0.02)
		assert_bool((_plan["blocks"] as Array).any(func(b: Rect2) -> bool: return b.intersects(beside))).is_true()
		assert_bool((_plan["blocks"] as Array).any(func(b: Rect2) -> bool: return b.intersects(rect.grow(-0.01)))).is_false()
		# The road is on the other side from the pavement.
		var toward := rect.get_center() + (track["out"] as Vector2) * 3.0
		assert_bool((_plan["blocks"] as Array).any(func(b: Rect2) -> bool: return b.has_point(toward))).is_false()


func test_tracks_end_before_the_crossings() -> void:
	for track: Dictionary in _plan["cycle"]["tracks"]:
		for crossing: Rect2 in _plan["crossings"]:
			assert_bool(crossing.intersects(track["rect"])).is_false()


func test_cars_still_fit_both_ways_past_parked_ones() -> void:
	var left := float(_cfg["avenue_width"]) - 2.0 * (float(_cfg["cycle_track"]) + PARKED)
	assert_float(left).is_greater_equal(LANE * 2.0 - 0.21)


func test_one_blue_crossing_in_each_junction_of_avenues() -> void:
	var blue: Array = _plan["cycle"]["blue"]
	assert_int(blue.size()).is_equal(4)
	for i in blue.size():
		for k in i:
			assert_bool((blue[i]["rect"] as Rect2).grow(4.0).intersects(blue[k]["rect"])).is_false()


func test_riders_keep_right() -> void:
	# The road is on a rider's left: with it to the west, they ride north.
	assert_vector(CycleTracks._riding(Vector2.LEFT)).is_equal_approx(Vector2.UP, Vector2.ONE * 0.001)


func test_a_bicycle_is_painted_at_both_ends_of_a_track() -> void:
	for wide: float in [2.2, 2.25]:
		var track := {"rect": Rect2(10.0, 10.0, wide, 30.0), "along_x": false, "out": Vector2.LEFT}
		var model := CycleTracks.build(track, CitySite.TRACK, Color(0.3, 0.3, 0.3), Color(0.5, 0.5, 0.5), [])
		var job: int = model.mesh_start()
		while not VoxelModel.mesh_ready(job):
			await get_tree().process_frame
		var drawn: Array = VoxelModel.mesh_take(job)
		var spots: PackedVector3Array = drawn[Mesh.ARRAY_VERTEX]
		var colours: PackedColorArray = drawn[Mesh.ARRAY_COLOR]
		var ends := [false, false]
		for i in spots.size():
			if colours[i].r > 0.7 and absf(absf(spots[i].z) - 12.8) < 0.5:
				ends[0 if spots[i].z < 0.0 else 1] = true
		assert_array(ends).override_failure_message("%.2f m wide: %s" % [wide, ends]).is_equal([true, true])


func test_a_city_without_tracks_has_none() -> void:
	var cfg := _cfg.duplicate(true)
	cfg["cycle_track"] = 0.0
	assert_array(CityLayout.make(cfg, 2601)["cycle"]["tracks"]).is_empty()
