extends GdUnitTestSuite
## Walking from place to place along the roads: over a track onto the road it joins, by the
## shorter way, and beside the road rather than down its middle.


func _road(points: Array) -> Dictionary:
	return {"points": PackedVector2Array(points)}


func _straight(from: Vector2, to: Vector2) -> Dictionary:
	var points := []
	for i in 11:
		points.append(from.lerp(to, i / 10.0))
	return _road(points)


func test_a_track_leads_onto_the_road_it_meets() -> void:
	var ways := RoadWays.make([_straight(Vector2(0, 0), Vector2(100, 0)), _straight(Vector2(52, 80), Vector2(52, 5))])
	var way := ways.between(Vector2(50, 90), Vector2(110, 0))
	assert_vector(way[0]).is_equal(Vector2(52, 80))
	assert_vector(way[way.size() - 1]).is_equal(Vector2(100, 0))
	for i in range(1, way.size()):
		assert_float(way[i].distance_to(way[i - 1])).is_less(RoadWays.JOINS)


## A city between the ends of two roads: the way goes to the end that can be reached, even with
## the other a little nearer.
func test_it_leads_as_near_as_the_roads_from_there_go() -> void:
	var ways := RoadWays.make([_straight(Vector2(0, 0), Vector2(100, 0)), _straight(Vector2(180, 0), Vector2(300, 0))])
	var way := ways.between(Vector2(0, 5), Vector2(145, 0))
	assert_vector(way[way.size() - 1]).is_equal(Vector2(100, 0))


func test_no_roads_no_way() -> void:
	assert_int(RoadWays.make([]).between(Vector2.ZERO, Vector2.ONE).size()).is_equal(0)


func test_people_keep_to_the_right_of_the_way_they_walk() -> void:
	var east := RoadWays.beside(PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(20, 0)]), 2.0)
	for p in east:
		assert_float(p.y).is_equal_approx(2.0, 0.001)
	var west := RoadWays.beside(PackedVector2Array([Vector2(20, 0), Vector2(0, 0)]), 2.0)
	for p in west:
		assert_float(p.y).is_equal_approx(-2.0, 0.001)


func test_every_base_on_the_shipped_map_has_a_way_to_the_city() -> void:
	WorldMaps.clear()
	assert_bool(WorldMaps.select_default()).is_true()
	var shape := WorldMaps.shape()
	var city := shape.city()
	var bases := shape.sites("base")
	assert_int(bases.size()).is_equal(3)
	for at in bases:
		var way := shape.road_way(at, city["centre"], 2.6)
		assert_int(way.size()).is_greater(1)
		assert_float(way[0].distance_to(at)).is_less(60.0)
		assert_float(way[way.size() - 1].distance_to(city["centre"])).is_less(float(city["size"]) * 0.75)
		for i in range(1, way.size()):
			assert_float(way[i].distance_to(way[i - 1])).is_less(25.0)
	WorldMaps.clear()
