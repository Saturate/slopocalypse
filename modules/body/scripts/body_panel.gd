class_name BodyPanel
extends VBoxContainer
## Client only: the body beside your gear in the inventory. Click a part to pick it for the next
## medical item, or drop the item on it; the buttons switch between you and teammates in reach.

const FIGURE := Vector2(260, 400)

## The body module.
var module: Node

var _figure: BodyFigure
var _title: Label
var _people: HBoxContainer
var _about: Label
var _hover := &""
var _shown_people: Array[int] = []


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	_title = UiText.label("", 24, UiPalette.ACCENT)
	add_child(_title)
	visibility_changed.connect(_on_shown)
	_people = HBoxContainer.new()
	add_child(_people)
	_figure = BodyFigure.new()
	_figure.custom_minimum_size = FIGURE
	_figure.mouse_filter = Control.MOUSE_FILTER_STOP
	_figure.gui_input.connect(_on_figure_input)
	_figure.mouse_exited.connect(func() -> void: _hover = &"")
	add_child(_figure)
	_about = UiText.label("", 15, UiPalette.TEXT)
	_about.custom_minimum_size = Vector2(FIGURE.x, 66)
	_about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_about)


## Opens on the hurt teammate beside you, as the prompt offered; otherwise on yourself.
func _on_shown() -> void:
	if is_visible_in_tree():
		module.set(&"picked_peer", module.call(&"hurt_in_reach"))
		module.set(&"picked_part", "")


## The part under `global`, or "".
func part_under(global: Vector2) -> StringName:
	return _figure.part_at(_figure.get_global_transform().affine_inverse() * global) if is_visible_in_tree() else &""


func over_figure(global: Vector2) -> bool:
	return is_visible_in_tree() and _figure.get_global_rect().has_point(global)


func _on_figure_input(event: InputEvent) -> void:
	if event is InputEventMouse:
		_hover = _figure.part_at((event as InputEventMouse).position)
	if event is InputEventMouseButton and event.is_pressed() and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var part := str(_hover)
		module.set(&"picked_part", "" if part == str(module.get(&"picked_part")) else part)


func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	_list_people()
	var whose: int = module.call(&"picked_or_me")
	_title.text = "YOUR BODY" if whose == multiplayer.get_unique_id() else "%s'S BODY" % str(module.call(&"name_of", whose)).to_upper()
	var body: Dictionary = module.call(&"body_of", module.call(&"picked_or_me"))
	if body.is_empty():
		return
	var cfg: Dictionary = module.get(&"config")
	_figure.state = BodyScreen.figure_state(body, cfg)
	_figure.lit = StringName(str(module.get(&"picked_part")))
	var part := _hover if _hover != &"" else _figure.lit
	_about.text = BodyScreen.describe(body, str(part), cfg) if part != &"" else BodyScreen.summary(body)


## A button for you and one for each teammate in reach, when there are any.
func _list_people() -> void:
	var people: Array[int] = module.call(&"people_in_reach")
	var picked: int = module.call(&"picked_or_me")
	if not picked in people:
		module.set(&"picked_peer", 0)
		picked = module.call(&"picked_or_me")
	if people != _shown_people:
		_shown_people = people
		for child in _people.get_children():
			child.queue_free()
		for peer in people:
			var button := Button.new()
			button.text = str(module.call(&"name_of", peer))
			button.toggle_mode = true
			button.focus_mode = Control.FOCUS_NONE
			button.set_meta(&"peer", peer)
			button.pressed.connect(func() -> void:
				module.set(&"picked_peer", peer)
				module.set(&"picked_part", ""))
			_people.add_child(button)
	for child in _people.get_children():
		(child as Button).set_pressed_no_signal(int(child.get_meta(&"peer")) == picked)
	_people.visible = people.size() > 1
