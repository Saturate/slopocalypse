extends GdUnitTestSuite
## The map of what has a roof over it follows a point without forgetting what it knows.


func _filled(cover: SkyCover, height: float) -> void:
	for at in cover.next(cover.heights.size()):
		cover.put(at, height)


func test_everything_is_open_until_looked_at() -> void:
	var cover := SkyCover.new(8.0, 0.5)
	cover.move_to(Vector2(3.0, -4.0))
	assert_float(cover.height_over(Vector2(3.0, -4.0))).is_equal(SkyCover.OPEN)


func test_every_cell_is_asked_about_once_before_any_again() -> void:
	var cover := SkyCover.new(8.0, 0.5)
	cover.move_to(Vector2(-3.3, 100.2))
	var seen := {}
	for i in 16:
		for at in cover.next(16):
			seen[at] = true
	assert_int(seen.size()).is_equal(256)


func test_a_step_keeps_the_known_and_asks_only_about_the_new() -> void:
	var cover := SkyCover.new(8.0, 0.5)
	cover.move_to(Vector2(0.0, 0.0))
	_filled(cover, 5.0)
	cover.move_to(Vector2(1.0, -0.5))
	assert_float(cover.height_over(Vector2(0.0, 0.0))).is_equal(5.0)
	assert_float(cover.height_over(Vector2(4.8, 0.0))).is_equal(SkyCover.OPEN)
	var strips := 2 * 15 + 16
	for at in cover.next(strips):
		assert_float(cover.height_over(cover.cell_middle(at))).is_equal(SkyCover.OPEN)
		cover.put(at, 7.0)
	assert_float(cover.height_over(Vector2(4.8, 0.0))).is_equal(7.0)
	assert_float(cover.height_over(Vector2(0.0, 0.0))).is_equal(5.0)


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
