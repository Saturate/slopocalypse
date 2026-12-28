extends GdUnitTestSuite
## Cloud closes before rain falls, rain soaks, dry spells dry, and the server's choices follow
## the data.


func _clock() -> WeatherClock:
	var config: Dictionary = (load("res://modules/weather/weather_module.gd") as GDScript).call(&"read_config", "res://modules/weather/data/weather.json")
	var clock := WeatherClock.new(config)
	clock.turn("dry", true)
	return clock


func _run(clock: WeatherClock, seconds: float) -> void:
	for i in int(seconds * 4.0):
		clock.advance(0.25)


func test_no_rain_falls_from_a_clear_sky() -> void:
	var clock := _clock()
	clock.turn("heavy_rain")
	while clock.rain == 0.0:
		assert_float(clock.cloud).is_less(1.0)
		clock.advance(0.25)
	assert_float(clock.cloud).is_greater_equal(float(clock.pace["rain_cloud"]))
	clock.turn("dry")
	_run(clock, 600.0)
	assert_float(clock.rain).is_equal(0.0)
	assert_float(clock.cloud).is_equal(0.0)


func test_heavy_rain_soaks_and_light_rain_only_dampens() -> void:
	var clock := _clock()
	clock.turn("light_rain", true)
	_run(clock, 900.0)
	assert_float(clock.wetness).is_between(0.4, 0.8)
	clock.turn("heavy_rain", true)
	_run(clock, 300.0)
	assert_float(clock.wetness).is_equal(1.0)


func test_the_ground_stays_wet_a_while_after_the_rain() -> void:
	var clock := _clock()
	clock.wetness = 1.0
	_run(clock, 60.0)
	assert_float(clock.wetness).is_greater(0.7)
	_run(clock, float(clock.pace["dry_seconds"]))
	assert_float(clock.wetness).is_equal(0.0)


func test_what_comes_next_is_always_one_the_data_allows() -> void:
	var clock := _clock()
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var seen := {}
	for i in 300:
		var before := clock.kind
		clock.left = 0.0
		assert_bool(clock.choose(rng)).is_true()
		assert_bool(((clock.kinds[before] as Dictionary)["next"] as Dictionary).has(clock.kind)).is_true()
		var minutes: Array = (clock.kinds[clock.kind] as Dictionary)["minutes"]
		assert_float(clock.left).is_between(float(minutes[0]) * 60.0, float(minutes[1]) * 60.0)
		assert_bool(clock.choose(rng)).is_false()
		seen[clock.kind] = true
	assert_int(seen.size()).is_equal(clock.kinds.size())


func test_a_client_takes_the_servers_state_and_runs_the_same() -> void:
	var server := _clock()
	server.turn("heavy_rain")
	_run(server, 70.0)
	var client := _clock()
	client.take(server.state())
	_run(server, 20.0)
	_run(client, 20.0)
	assert_array(client.state()).is_equal(server.state())


func test_nonsense_from_a_server_is_ignored() -> void:
	var clock := _clock()
	for bad: Array in [[], ["frogs", 1.0, 1.0, 1.0, 1.0], ["dry", "a", 1.0, 1.0, 1.0], ["dry", NAN, 1.0, 1.0, 1.0], ["dry", 1.0, 1.0, 1.0]]:
		clock.take(bad)
		assert_array(clock.state()).is_equal(["dry", 0.0, 0.0, 0.0, 0.0])
