class_name ProgressPlate
extends Control
## Client only: a line over the crosshair with a bar under it for something that takes a while
## (treating a wound, eating), and short notes in the same place. One per player, shared by the
## modules that need it, so two of them never write over each other.

const LAYER := ^"ProgressPlateLayer"
const BAR := Vector2(260, 6)
## From the middle of the screen: over the crosshair, clear of the gun and the prompts.
const LINE_Y := -190.0
const PAD := Vector2(16, 8)
const NOTE_SECONDS := 2.0

var player: Node

var _line: Label
var _text := ""
var _note := ""
var _owner := &""
var _seconds := 0.0
var _left := 0.0
var _note_left := 0.0


## The plate of `whose`, made the first time. It keeps going while they sit in a car, which
## stops everything else under the player.
static func of(whose: Node) -> ProgressPlate:
	var layer := whose.get_node_or_null(LAYER)
	if layer != null:
		return layer.get_child(0) as ProgressPlate
	var made := CanvasLayer.new()
	made.name = String(LAYER)
	made.layer = UiLayers.HUD
	made.process_mode = Node.PROCESS_MODE_ALWAYS
	var plate := ProgressPlate.new()
	plate.player = whose
	made.add_child(plate)
	whose.add_child(made)
	return plate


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


## Whether `by` has something running.
func is_running(by: StringName) -> bool:
	return _seconds > 0.0 and _owner == by


## What the line says now, or "".
func shown() -> String:
	return _note if _note_left > 0.0 else (_text if _seconds > 0.0 else "")


## Starts a bar for `by`, in place of whatever ran before.
func begin(by: StringName, text: String, seconds: float) -> void:
	_owner = by
	_text = text
	_seconds = seconds
	_left = seconds
	_note_left = 0.0


## Ends what `by` had running, if it still is; `note` says how it went.
func finish(by: StringName, note := "") -> void:
	if not is_running(by):
		return
	_seconds = 0.0
	_note_left = 0.0
	if not note.is_empty():
		say(note)


## A short note; what is running comes back after it.
func say(note: String) -> void:
	_note = note
	_note_left = NOTE_SECONDS


func _process(delta: float) -> void:
	_left = maxf(0.0, _left - delta)
	_note_left = maxf(0.0, _note_left - delta)
	visible = not shown().is_empty() and not bool(player.get_meta(&"dead", false))
	if visible:
		_line.text = shown()
		queue_redraw()


func _draw() -> void:
	if _seconds <= 0.0:
		return
	var bar := Rect2(Vector2(size.x * 0.5 - BAR.x * 0.5, size.y * 0.5 + LINE_Y + 32.0), BAR)
	var plate := Rect2(bar.position - Vector2(0, 32), Vector2(BAR.x, BAR.y + 32))
	var wide := maxf(0.0, _line.get_minimum_size().x - BAR.x) * 0.5
	draw_rect(plate.grow_individual(PAD.x + wide, PAD.y, PAD.x + wide, PAD.y), ConditionIcons.PLATE)
	draw_rect(bar.grow(1.0), Color(0, 0, 0, 0.5))
	draw_rect(Rect2(bar.position, Vector2(BAR.x * (1.0 - _left / _seconds), BAR.y)), UiPalette.ACCENT)
