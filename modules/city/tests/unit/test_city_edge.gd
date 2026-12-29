extends GdUnitTestSuite
## The footway round the city's ring street: all the way round, just outside the city, and open
## where a road comes in.

const SIZE := 159.0


func _length(stretches: Array[Dictionary]) -> float:
	var out := 0.0
	for stretch in stretches:
		var rect: Rect2 = stretch["rect"]
		out += maxf(rect.size.x, rect.size.y)
	return out


func test_it_runs_all_the_way_round_outside_the_city() -> void:
	var stretches := CityEdge.plan(SIZE, func(_at: Vector2) -> bool: return false)
	assert_float(_length(stretches)).is_equal_approx(SIZE * 4.0 + CityEdge.WIDE * 4.0, 0.01)
	var city := Rect2(-SIZE / 2.0, -SIZE / 2.0, SIZE, SIZE)
	for i in stretches.size():
		var rect: Rect2 = stretches[i]["rect"]
		assert_bool(city.grow(-0.001).intersects(rect)).is_false()
		assert_bool(city.grow(CityEdge.WIDE + 0.001).encloses(rect)).is_true()
		for other in i:
			assert_bool((stretches[other]["rect"] as Rect2).grow(-0.001).intersects(rect)).is_false()


func test_it_is_open_where_a_road_comes_in() -> void:
	var is_road := func(at: Vector2) -> bool: return at.y < 0.0 and absf(at.x - 3.0) < 5.0
	var stretches := CityEdge.plan(SIZE, is_road)
	for stretch in stretches:
		var rect: Rect2 = stretch["rect"]
		var spot := rect.position
		while spot.x <= rect.end.x:
			assert_bool(is_road.call(Vector2(spot.x, rect.get_center().y))).is_false()
			spot.x += 0.1
	assert_float(_length(stretches)).is_between(SIZE * 4.0 + CityEdge.WIDE * 4.0 - 12.0, SIZE * 4.0 + CityEdge.WIDE * 4.0 - 9.9)


func test_its_kerb_stones_are_on_the_streets_side() -> void:
	for stretch in CityEdge.plan(20.0, func(_at: Vector2) -> bool: return false):
		var model := CityEdge.build(stretch, 0.15, Color(0.2, 0.2, 0.2), Color(0.9, 0.9, 0.9), 0.3, 0.6, 1)
		var side: Vector2 = stretch["out"]
		var inner := -side * (CityEdge.WIDE / 2.0 - 0.1)
		var outer := side * (CityEdge.WIDE / 2.0 - 0.1)
		assert_float(model.colour_at(Vector3(inner.x, 0.075, inner.y)).r).is_greater(0.7)
		assert_float(model.colour_at(Vector3(outer.x, 0.075, outer.y)).r).is_less(0.4)


func test_hedges_stand_on_the_outer_side_with_room_to_walk_and_to_get_out() -> void:
	var stretches := CityEdge.plan(SIZE, func(_at: Vector2) -> bool: return false)
	var hedges := CityEdge.hedges(stretches, 1)
	assert_int(hedges.size()).is_greater(20)
	var street := Rect2(-SIZE / 2.0, -SIZE / 2.0, SIZE, SIZE).grow(CityEdge.WIDE - CityEdge.HEDGE_DEEP - 0.001)
	var long := 0.0
	for i in hedges.size():
		assert_bool(street.intersects(hedges[i])).is_false()
		assert_bool(stretches.any(func(s: Dictionary) -> bool: return (s["rect"] as Rect2).grow(0.001).encloses(hedges[i]))).is_true()
		for other in i:
			assert_bool(hedges[other].grow(CityEdge.HEDGE_GAP.x / 2.0 - 0.01).intersects(hedges[i])).is_false()
		long += maxf(hedges[i].size.x, hedges[i].size.y)
	assert_float(long / _length(stretches)).is_between(0.5, 0.85)
	assert_array(CityEdge.hedges(stretches, 1)).is_equal(hedges)
