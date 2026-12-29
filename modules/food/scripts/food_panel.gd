class_name FoodPanel
extends HBoxContainer
## Client only: how much energy and water you have left, under your gear in the inventory.

const BAR := Vector2(110, 10)

## The food module.
var module: Node

var _bars: Dictionary[String, ProgressBar] = {}
var _numbers: Dictionary[String, Label] = {}


func _ready() -> void:
	add_theme_constant_override("separation", 10)
	_add("energy", "Energy", ConditionIcons.FOOD)
	_add("hydration", "Water", ConditionIcons.WATER)


func _add(need: String, label: String, colour: Color) -> void:
	add_child(UiText.label(label, 15, UiPalette.TEXT))
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = BAR
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fill := StyleBoxFlat.new()
	fill.bg_color = colour
	bar.add_theme_stylebox_override("fill", fill)
	var back := StyleBoxFlat.new()
	back.bg_color = UiPalette.STEEL_SUNK
	bar.add_theme_stylebox_override("background", back)
	add_child(bar)
	_bars[need] = bar
	var number := UiText.label("", 15, UiPalette.TEXT)
	number.custom_minimum_size.x = 40.0
	add_child(number)
	_numbers[need] = number


func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	var needs: Dictionary = module.call(&"needs_of_me")
	for need: String in _bars:
		var left := float(needs.get(need, FoodRules.FULL))
		_bars[need].value = left
		_numbers[need].text = "%d" % int(left)
		_numbers[need].modulate = UiPalette.BAD if FoodRules.is_low({need: left}, need, module.get(&"config")) else Color.WHITE
