extends GdUnitTestSuite
## A squad's errand as a record: out, a stay, and home the same way.

const LINE: Array[Vector3] = [Vector3.ZERO, Vector3(100, 0, 0), Vector3(100, 0, 50)]


func _trip(strength := 4, stay := 60.0) -> SquadTrip:
	return SquadTrip.along_way(PackedVector3Array(LINE), strength, stay)


func test_it_walks_out_stays_and_comes_home() -> void:
	var trip := _trip()
	trip.advance(60.0, 2.0)
	assert_vector(trip.place()).is_equal_approx(Vector3(100, 0, 20), Vector3.ONE * 0.01)
	trip.advance(60.0, 2.0)
	assert_int(trip.leg).is_equal(SquadTrip.Leg.THERE)
	assert_vector(trip.place()).is_equal(LINE[2])
	trip.advance(59.0, 2.0)
	assert_int(trip.leg).is_equal(SquadTrip.Leg.THERE)
	trip.advance(2.0, 2.0)
	assert_int(trip.leg).is_equal(SquadTrip.Leg.HOME)
	trip.advance(50.0, 2.0)
	assert_vector(trip.place()).is_equal_approx(Vector3(50, 0, 0), Vector3.ONE * 0.01)
	assert_bool(trip.over()).is_false()
	trip.advance(30.0, 2.0)
	assert_bool(trip.over()).is_true()


func test_what_lies_ahead_depends_on_which_way_it_goes() -> void:
	var trip := _trip()
	trip.advance(30.0, 2.0)
	assert_array(trip.ahead()).is_equal([LINE[1], LINE[2]])
	trip.advance(100.0, 2.0)
	assert_array(trip.ahead()).is_empty()
	trip.advance(61.0, 2.0)
	trip.advance(30.0, 2.0)
	assert_array(trip.ahead()).is_equal([LINE[0]])


func test_how_far_someone_has_come_is_read_from_where_they_stand() -> void:
	var trip := _trip()
	trip.along = 30.0
	assert_float(trip.metres_at(Vector3(40, 3, 2))).is_equal_approx(40.0, 0.2)
	trip.along = 110.0
	assert_float(trip.metres_at(Vector3(103, 0, 25))).is_equal_approx(125.0, 0.2)


func test_a_way_that_doubles_back_does_not_carry_it_ahead() -> void:
	var trip := SquadTrip.along_way(PackedVector3Array([Vector3.ZERO, Vector3(200, 0, 0), Vector3(200, 0, 6), Vector3(0, 0, 6)]), 4, 60.0)
	trip.along = 50.0
	assert_float(trip.metres_at(Vector3(52, 0, 5))).is_equal_approx(52.0, 0.01)


func test_a_squad_with_nobody_left_is_over() -> void:
	assert_bool(_trip(0).over()).is_true()
