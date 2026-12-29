extends GdUnitTestSuite
## The server's pigeons: what sends a flock up, and where it comes down.

const CONFIG := "res://modules/street_life/data/street_life.json"

var _cfg: Dictionary


func before_test() -> void:
	_cfg = (Data.load_json(CONFIG) as Dictionary)["flocks"]
	_cfg["count"] = 1.0


func _ground(at: Vector3) -> Dictionary:
	return {"from": at, "to": at, "reach": 2.0}


## One flock at the origin, with somewhere to go.
func _one() -> Flocks:
	var flocks := Flocks.new(_cfg, 1)
	flocks.set_perches([_ground(Vector3.ZERO)] as Array[Dictionary], [] as Array[Dictionary])
	flocks.set_perches([_ground(Vector3.ZERO), _ground(Vector3(40, 0, 0))] as Array[Dictionary], [] as Array[Dictionary])
	return flocks


func test_someone_walking_gets_closer_than_someone_running() -> void:
	var flocks := _one()
	var walk := float(_cfg["near_walk"])
	var run := float(_cfg["near_run"])
	assert_array(flocks.disturbed([{"at": Vector3(walk + 0.5, 0, 0), "speed": 1.5}])).is_empty()
	assert_array(flocks.disturbed([{"at": Vector3(walk - 0.5, 0, 0), "speed": 1.5}])).contains_exactly([0])
	assert_array(flocks.disturbed([{"at": Vector3(run + 0.5, 0, 0), "speed": 6.0}])).is_empty()
	assert_array(flocks.disturbed([{"at": Vector3(run - 0.5, 0, 0), "speed": 6.0}])).contains_exactly([0])


func test_a_shot_in_range_sends_it_up_and_one_beyond_does_not() -> void:
	var flocks := _one()
	var hears := float(_cfg["noise_range"])
	assert_array(flocks.startled(Vector3(0, 0, hears + 1.0))).is_empty()
	assert_array(flocks.startled(Vector3(0, 0, hears - 1.0))).contains_exactly([0])


func test_a_flock_in_the_air_is_left_alone_until_it_is_down() -> void:
	var flocks := _one()
	var flight := flocks.fly(0)
	assert_vector(flight["from"]["from"]).is_equal(Vector3.ZERO)
	assert_vector(flight["to"]["from"]).is_equal(Vector3(40, 0, 0))
	assert_array(flocks.startled(Vector3(40, 0, 0))).is_empty()
	flocks.advance(float(_cfg["flight_seconds"]) + 0.1)
	assert_array(flocks.startled(Vector3(40, 0, 0))).contains_exactly([0])


func test_two_flocks_never_sit_in_the_same_place() -> void:
	_cfg["count"] = 3.0
	var flocks := Flocks.new(_cfg, 1)
	var open: Array[Dictionary] = []
	for i in 5:
		open.append(_ground(Vector3(i * 30.0, 0, 0)))
	flocks.set_perches(open, [] as Array[Dictionary])
	assert_int(flocks.flocks.size()).is_equal(3)
	for turn in 40:
		flocks.fly(turn % 3)
		var at := flocks.flocks.map(func(f: Dictionary) -> Vector3: return f["perch"]["from"])
		assert_bool(at[0] == at[1] or at[1] == at[2] or at[0] == at[2]).is_false()


func test_a_flock_whose_roof_is_gone_has_to_leave() -> void:
	_cfg["roof_share"] = 1.0
	var flocks := _one()
	var roof: Dictionary = {"from": Vector3(20, 15, -30), "to": Vector3(35, 15, -30), "reach": 0.0}
	flocks.set_perches([_ground(Vector3.ZERO), _ground(Vector3(60, 0, 0))] as Array[Dictionary], [roof] as Array[Dictionary])
	assert_dict(flocks.fly(0)["to"]).is_equal(roof)
	assert_array(flocks.homeless()).is_empty()
	flocks.set_perches([_ground(Vector3.ZERO), _ground(Vector3(60, 0, 0))] as Array[Dictionary], [] as Array[Dictionary])
	assert_array(flocks.homeless()).contains_exactly([0])


func test_someone_at_either_end_of_a_ridge_is_near_it() -> void:
	var ridge := {"from": Vector3.ZERO, "to": Vector3(20, 0, 0), "reach": 0.0}
	assert_float(Flocks.distance_to(ridge, Vector3(20, 0, 3))).is_equal_approx(3.0, 0.001)
	assert_float(Flocks.distance_to(ridge, Vector3(10, 4, 0))).is_equal_approx(4.0, 0.001)
