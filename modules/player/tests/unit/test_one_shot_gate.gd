extends GdUnitTestSuite
## The key that closes a screen must not also reach the player (#597): F closes the loot
## screen, and the same press used to come through as an interact and open it again.


func test_a_key_held_while_a_screen_closes_is_ignored_until_released() -> void:
	var gate := OneShotGate.new()
	gate.blocked()
	# The tick after the screen closed: F is still down and reads as just pressed.
	assert_bool(gate.allows(&"interact", true)).is_false()
	assert_bool(gate.allows(&"interact", true)).is_false()
	# Released, then pressed again: that is a new press.
	gate.allows(&"interact", false)
	assert_bool(gate.allows(&"interact", true)).is_true()


func test_other_keys_still_work_after_a_screen_closes() -> void:
	var gate := OneShotGate.new()
	gate.blocked()
	# Every one-shot is asked each tick; reload's key was up when the screen closed.
	gate.allows(&"interact", true)
	gate.allows(&"reload", false)
	assert_bool(gate.allows(&"reload", true)).is_true()


func test_nothing_is_held_back_without_a_screen() -> void:
	var gate := OneShotGate.new()
	assert_bool(gate.allows(&"interact", true)).is_true()
	assert_bool(gate.allows(&"interact", true)).is_true()


func test_a_tap_shorter_than_a_tick_still_fires() -> void:
	# Pressed and released between two ticks: the key reads up but was just pressed.
	var gate := OneShotGate.new()
	assert_bool(gate.allows(&"reload", false)).is_true()
	gate.blocked()
	assert_bool(gate.allows(&"reload", false)).is_true()


func test_a_second_screen_closing_holds_the_key_again() -> void:
	var gate := OneShotGate.new()
	gate.blocked()
	gate.allows(&"interact", true)
	gate.allows(&"interact", false)
	assert_bool(gate.allows(&"interact", true)).is_true()
	gate.blocked()
	assert_bool(gate.allows(&"interact", true)).is_false()
