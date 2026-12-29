extends GdUnitTestSuite
## Everything that builds the world piece by piece shares one allowance a frame, in turns.

var _before: bool


func before_test() -> void:
	_before = FrameBudget.limited
	FrameBudget.limited = true
	# Whoever an earlier test left waiting has its turn and loses it.
	for i in 5:
		await get_tree().process_frame
		FrameBudget.open(&"settle")


func after_test() -> void:
	FrameBudget.limited = _before


## Asks, and builds something that takes the whole frame if allowed.
func _slow(who: StringName) -> bool:
	if not FrameBudget.open(who):
		return false
	OS.delay_msec(FrameBudget.MS + 2)
	return true


func test_one_slow_piece_closes_the_frame_for_everyone_and_the_next_opens_again() -> void:
	await get_tree().process_frame
	assert_bool(_slow(&"a")).is_true()
	assert_bool(FrameBudget.open(&"a")).is_false()
	await get_tree().process_frame
	assert_bool(FrameBudget.open(&"a")).is_true()


func test_whoever_asks_first_does_not_keep_the_others_waiting() -> void:
	var built := {&"a": 0, &"b": 0, &"c": 0}
	for i in 9:
		await get_tree().process_frame
		for who: StringName in built:
			if _slow(who):
				built[who] += 1
	assert_dict(built).is_equal({&"a": 3, &"b": 3, &"c": 3})


func test_one_that_has_finished_holds_nobody_up_for_long() -> void:
	await get_tree().process_frame
	_slow(&"a")
	FrameBudget.open(&"done")
	await get_tree().process_frame
	FrameBudget.open(&"a")
	await get_tree().process_frame
	assert_bool(FrameBudget.open(&"a")).is_true()


func test_a_process_that_draws_nothing_is_never_held_back() -> void:
	FrameBudget.limited = false
	_slow(&"a")
	assert_bool(FrameBudget.open(&"b")).is_true()
