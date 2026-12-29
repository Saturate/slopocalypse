class_name ProgressPlate
extends Control
## Client only: a line over the crosshair with a bar under it for something that takes a while
## (treating a wound, eating), and short notes in the same place.

const BAR := Vector2(260, 6)
## From the middle of the screen: over the crosshair, clear of the gun and the prompts.
const LINE_Y := -190.0
const PAD := Vector2(16, 8)
const NOTE_SECONDS := 2.0

var _line: Label
var _seconds := 0.0
var _left := 0.0
var _note_left := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_line = UiText.label("", 18, UiPalette.TEXT)
	_line.theme_type_variation = &"HudLabel"
	_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_line.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	_line.anchor_right = 1.0
	_line.offset_top = LINE_Y
	_line.offset_bottom = LINE_Y + 26.0
	add_child(_line)


func is_running() -> bool:
	return _seconds > 0.0


func begin(text: String, seconds: float) -> void:
	_line.text = text
	_seconds = seconds
	_left = seconds
	queue_redraw()


## Ends what was running, if anything was; `note` says how it went.
func finish(note := "") -> void:
	if not is_running():
		return
	_seconds = 0.0
	_note_left = 0.0
	if not note.is_empty():
		say(note)
	queue_redraw()


func say(text: String) -> void:
	if is_running():
		return
	_line.text = text
	_note_left = NOTE_SECONDS


func _process(delta: float) -> void:
	_left = maxf(0.0, _left - delta)
	_note_left -= delta
	_line.visible = is_running() or _note_left > 0.0
	if is_running():
		queue_redraw()


func _draw() -> void:
	if not is_running():
		return
	var bar := Rect2(Vector2(size.x * 0.5 - BAR.x * 0.5, size.y * 0.5 + LINE_Y + 32.0), BAR)
	var plate := Rect2(bar.position - Vector2(0, 32), Vector2(BAR.x, BAR.y + 32))
	var wide := maxf(0.0, _line.get_minimum_size().x - BAR.x) * 0.5
	draw_rect(plate.grow_individual(PAD.x + wide, PAD.y, PAD.x + wide, PAD.y), ConditionIcons.PLATE)
	draw_rect(bar.grow(1.0), Color(0, 0, 0, 0.5))
	draw_rect(Rect2(bar.position, Vector2(BAR.x * (1.0 - _left / _seconds), BAR.y)), UiPalette.ACCENT)
