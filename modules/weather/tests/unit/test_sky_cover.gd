extends GdUnitTestSuite
## The map of what has a roof over it follows a point without forgetting what it knows.


func _filled(cover: SkyCover, height: float) -> void:
	for at in cover.next(cover.heights.size()):
		cover.put(at, height)


func test_everything_is_open_until_looked_at() -> void:
	var cover := SkyCover.new(8.0, 0.5)
	cover.move_to(Vector2(3.0, -4.0))
	assert_float(cover.height_over(Vector2(3.0, -4.0))).is_equal(SkyCover.OPEN)


func test_every_cell_is_looked_at_once_before_any_again() -> void:
	var cover := SkyCover.new(8.0, 0.5)
	cover.move_to(Vector2(-3.3, 100.2))
	var seen := {}
	for i in 17:
		for at in cover.next(17):
			seen[at] = true
			assert_vector(cover.cell_middle(at) - cover.centre()).is_between(Vector2(-4.0, -4.0), Vector2(4.0, 4.0))
	assert_int(seen.size()).is_equal(17 * 17)


func test_after_a_jump_the_nearest_are_looked_at_first() -> void:
	var cover := SkyCover.new(8.0, 0.5)
	cover.move_to(Vector2(100.0, 0.0))
	for at in cover.next(25):
		var off := at - cover.middle
		assert_int(maxi(absi(off.x), absi(off.y))).is_less_equal(2)


func test_standing_still_with_everything_known_takes_a_quarter_of_the_work() -> void:
	var cover := SkyCover.new(8.0, 0.5)
	cover.move_to(Vector2.ZERO)
	assert_int(cover.next(32).size()).is_equal(32)
	_filled(cover, 5.0)
	assert_int(cover.next(32).size()).is_equal(8)


func test_running_while_the_map_first_fills_leaves_no_gaps() -> void:
	var cover := SkyCover.new(64.0, 0.5)
	var at := Vector2.ZERO
	for tick in 120:
		at += Vector2(6.0, 2.0) / 60.0
		cover.move_to(at)
		for cell in cover.next(224):
			cover.put(cell, 1.0)
	for i in 1600:
		assert_float(cover.height_over(at + Vector2(i % 40 - 19.5, i / 40 - 19.5) * 0.5)).is_equal(1.0)


func test_a_step_keeps_the_known_and_forgets_only_the_new() -> void:
	var cover := SkyCover.new(8.0, 0.5)
	cover.move_to(Vector2(0.0, 0.0))
	_filled(cover, 5.0)
	cover.move_to(Vector2(1.0, -0.5))
	assert_float(cover.height_over(Vector2(0.0, 0.0))).is_equal(5.0)
	assert_float(cover.height_over(Vector2(4.8, 0.0))).is_equal(SkyCover.OPEN)
	for i in 8:
		for at in cover.next(16):
			cover.put(at, 7.0)
	assert_float(cover.height_over(Vector2(4.8, 0.0))).is_equal(7.0)


## As the game runs it: 60 looks a second at the speed of a car flat out.
func test_the_ground_round_a_fast_car_stays_known_and_the_list_short() -> void:
	var config: Dictionary = (load("res://modules/weather/weather_module.gd") as GDScript).call(&"read_config", "res://modules/weather/data/weather.json")["cover"]
	for way: Vector2 in [Vector2.RIGHT, Vector2(1.0, 1.0).normalized(), Vector2(-0.4, 0.9).normalized()]:
		var cover := SkyCover.new(float(config["size"]), float(config["cell"]))
		var at := Vector2.ZERO
		for tick in 300:
			at += way * 26.0 / 60.0
			cover.move_to(at)
			for cell in cover.next(int(config["rays_per_tick"])):
				cover.put(cell, 1.0)
		var known := 0
		for i in 400:
			if cover.height_over(at + Vector2(i % 20 - 9.5, i / 20 - 9.5)) == 1.0:
				known += 1
		assert_int(known).is_greater_equal(396)
		assert_int((cover.get(&"_new") as Array).size()).is_less_equal(cover.heights.size())


func test_a_jump_forgets_everything() -> void:
	var cover := SkyCover.new(8.0, 0.5)
	cover.move_to(Vector2.ZERO)
	_filled(cover, 5.0)
	cover.move_to(Vector2(500.0, 500.0))
	assert_float(cover.height_over(Vector2(500.0, 500.0))).is_equal(SkyCover.OPEN)


func test_outside_the_square_counts_as_open() -> void:
	var cover := SkyCover.new(8.0, 0.5)
	cover.move_to(Vector2.ZERO)
	_filled(cover, 5.0)
	assert_float(cover.height_over(Vector2(8.0, 0.0))).is_equal(SkyCover.OPEN)
