extends GdUnitTestSuite
## Lightning keeps its distance in time, however the data is set, and a flash never flickers.


func _config() -> Dictionary:
	return (load("res://modules/weather/weather_module.gd") as GDScript).call(&"read_config", "res://modules/weather/data/weather.json")["lightning"]


func _rng() -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	return rng


func test_flashes_never_strobe_whatever_the_data_says() -> void:
	var config := _config().duplicate(true)
	config["seconds"] = [0.01, 0.02]
	var lightning := Lightning.new(config)
	var rng := _rng()
	var since := 0.0
	var count := 0
	for i in 6000:
		since += 0.05
		if not lightning.advance(0.05, 1.0, [Vector3.ZERO], rng).is_empty():
			assert_float(since).is_greater_equal(Lightning.LEAST_GAP - 0.051)
			since = 0.0
			count += 1
	assert_int(count).is_greater(50)


func test_a_flash_goes_up_once_and_then_only_down() -> void:
	var config := _config()
	for look: String in ["flash", "soft"]:
		var rise: float = config[look]["rise"]
		var fade: float = config[look]["fade"]
		var turns := 0
		var before := 0.0
		var rising := true
		for i in 400:
			var level := Lightning.level(i * 0.005, rise, fade)
			if rising and level < before:
				rising = false
				turns += 1
			assert_bool(rising or level <= before).is_true()
			before = level
		assert_int(turns).is_equal(1)
		assert_float(before).is_equal(0.0)
	assert_float(config["soft"]["level"]).is_less(float(config["flash"]["level"]) * 0.5)


func test_strikes_land_within_reach_of_a_player_and_only_in_a_storm() -> void:
	var config := _config()
	var lightning := Lightning.new(config)
	var rng := _rng()
	var players: Array[Vector3] = [Vector3(1000.0, 20.0, 0.0)]
	var bolts := 0
	var all := 0
	for i in 40000:
		assert_bool(lightning.advance(0.1, 0.3, players, rng).is_empty()).is_true() if i < 500 else null
		var strike := lightning.advance(0.1, 1.0, players, rng)
		if strike.is_empty():
			continue
		all += 1
		bolts += 1 if strike["bolt"] else 0
		var away := Vector2(strike["position"].x - 1000.0, strike["position"].z).length()
		assert_float(away).is_between(float(config["distance"][0]) - 0.1, float(config["distance"][1]) + 0.1)
	assert_int(all).is_greater(100)
	assert_int(bolts).is_between(1, all - 1)


func test_no_strikes_without_players() -> void:
	var lightning := Lightning.new(_config())
	var rng := _rng()
	for i in 1000:
		assert_bool(lightning.advance(0.1, 1.0, [], rng).is_empty()).is_true()


func test_a_bolt_reaches_from_the_cloud_to_where_it_struck() -> void:
	for seed_value in 30:
		var pieces := Lightning.pieces(seed_value, 400.0)
		assert_float((pieces[0][0] as Vector3).y).is_equal(400.0)
		var trunk := pieces.filter(func(p: Array) -> bool: return p[2] == 1.0)
		assert_float((trunk[-1][1] as Vector3).length()).is_less(0.01)
		for i in range(1, trunk.size()):
			assert_vector(trunk[i][0]).is_equal(trunk[i - 1][1])


func test_a_strike_asked_for_starts_the_wait_over() -> void:
	var lightning := Lightning.new(_config())
	var rng := _rng()
	assert_bool(lightning.may_strike()).is_true()
	lightning.struck()
	assert_bool(lightning.may_strike()).is_false()
	for i in 28:
		assert_bool(lightning.advance(0.1, 1.0, [Vector3.ZERO], rng).is_empty()).is_true()
	assert_bool(lightning.may_strike()).is_false()
	lightning.advance(0.3, 1.0, [Vector3.ZERO], rng)
	assert_bool(lightning.may_strike()).is_true()
