extends GdUnitTestSuite
## Everything that builds the world piece by piece shares one allowance a frame.

var _before: bool


func before_test() -> void:
	_before = FrameBudget.limited
	FrameBudget.limited = true


func after_test() -> void:
	FrameBudget.limited = _before


func test_one_slow_piece_closes_the_frame_for_everyone_and_the_next_opens_again() -> void:
	await get_tree().process_frame
	assert_bool(FrameBudget.open()).is_true()
	OS.delay_msec(FrameBudget.MS + 2)
	assert_bool(FrameBudget.open()).is_false()
	await get_tree().process_frame
	assert_bool(FrameBudget.open()).is_true()


func test_a_process_that_draws_nothing_is_never_held_back() -> void:
	FrameBudget.limited = false
	FrameBudget.open()
	OS.delay_msec(FrameBudget.MS + 2)
	assert_bool(FrameBudget.open()).is_true()
