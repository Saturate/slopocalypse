extends GdUnitTestSuite
## The bottom-left HUD stacks instead of overlapping (#620): key rows sit above the health
## number, each row above the last, at any window size the stretch gives the base layout.
## A faded readout dims its digits but keeps their dark outline (#621).

const ACTION := &"test_hud_layout_action"
const BASE := Vector2(1600, 900)

var _screen: Control


func before_test() -> void:
	InputMap.add_action(ACTION)
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_H
	InputMap.action_add_event(ACTION, ev)
	_screen = auto_free(Control.new())
	_screen.size = BASE
	add_child(_screen)


func after_test() -> void:
	InputMap.erase_action(ACTION)


func _row(index: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_child(KeyHint.new(ACTION, "Medkit x1"))
	_screen.add_child(row)
	HudLayout.place_key_row(row, index)
	return row


func test_key_rows_stand_above_the_health_number_and_each_other() -> void:
	var first := _row(0)
	var second := _row(1)
	await get_tree().process_frame
	await get_tree().process_frame
	var health_top := BASE.y - HudLayout.HEALTH_TOP
	assert_float(first.get_rect().end.y).is_less_equal(health_top)
	assert_float(second.get_rect().end.y).is_less_equal(first.get_rect().position.y)
	# Still at the left edge and on the screen.
	assert_float(first.get_rect().position.x).is_equal(HudLayout.ROW_LEFT)
	assert_float(second.get_rect().position.y).is_greater(BASE.y / 2.0)


func test_a_row_keeps_its_bottom_when_its_text_grows() -> void:
	var row := _row(0)
	await get_tree().process_frame
	var bottom := row.get_rect().end.y
	(row.get_child(0) as KeyHint).text = "Medkit x12 and a much longer line"
	await get_tree().process_frame
	await get_tree().process_frame
	assert_float(row.get_rect().end.y).is_equal_approx(bottom, 0.5)


func test_fading_dims_the_digits_and_keeps_the_outline() -> void:
	var label: Label = auto_free(Label.new())
	label.theme_type_variation = &"HudNumber"
	HudLayout.fade(label, UiPalette.TEXT, 0.5)
	var fill := label.get_theme_color(&"font_color")
	assert_float(label.modulate.a).is_equal(1.0)
	# Darker but solid: a see-through fill would mix with the outline into grey.
	assert_float(fill.a).is_equal(1.0)
	assert_float(fill.v).is_less(UiPalette.TEXT.v * 0.85)
	assert_float(fill.v).is_greater(UiPalette.TEXT.v * 0.55)
	assert_float(label.get_theme_color(&"font_outline_color").a).is_greater(0.8)
	HudLayout.fade(label, UiPalette.TEXT, 1.0)
	assert_object(label.get_theme_color(&"font_color")).is_equal(UiPalette.TEXT)
