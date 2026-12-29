class_name LoadingScreen
extends CanvasLayer
## The full-screen picture with the stage list, the bar and a tip. It goes once the world is
## loaded, everything in it is put up (FrameBudget), the local player has a body in it and a few
## frames have been drawn behind it. When
## the session ends with a reason while it is still up (a failed join), it outlives the
## session's scene and shows the reason with a way back.

signal stage_over(id: StringName)

const PICTURES := "res://modules/loading/pictures"
const MARGIN := 56.0
const PANEL_WIDTH := 520.0
const TIP_WIDTH := 560.0
const LOGO_SIZE := 76
## Room for a stage's tick or arrow, so the labels line up whichever it has.
const MARK_WIDTH := 26.0
const CONNECT := &"connect"
const BUILD := &"build"
## A piece that asks every frame leaves no gap this long.
const QUIET := 2

## loading.json.
var config: Dictionary = {}
var tips: Array = []

var _stage := CONNECT
var _stage_began := Time.get_ticks_msec()
## How long each stage took, for the log.
var _took: PackedStringArray = []
var _loaded := false
var _has_body := false
var _since_loaded := 0.0
## Whether everything stands, or it was waited for long enough.
var _built := false
var _frames_left := 0
var _leaving := false
var _failed := false
## What the menu underneath had focused, to give back.
var _focus_before: Control
var _root: Control
var _where: Label
var _place: Label
var _rows: Dictionary[StringName, Label] = {}
var _ticks: Dictionary[StringName, Label] = {}
var _stages: VBoxContainer
var _reason: Label
var _bar: LoadingBar
var _button: Button


func _ready() -> void:
	layer = UiLayers.LOADING
	process_mode = Node.PROCESS_MODE_ALWAYS
	_frames_left = int(config["settle_frames"])
	FrameBudget.allowance = maxi(FrameBudget.MS, int(config["build_ms"]))
	_build()
	_mark()
	UiStack.push(self)
	add_to_group(&"hidden_from_reports")
	EventBus.subscribe(&"session.loading", _on_loading)
	EventBus.subscribe(&"player.spawned", _on_player_spawned)
	Net.left.connect(_on_left)


func _exit_tree() -> void:
	FrameBudget.allowance = FrameBudget.MS
	UiStack.pop(self)
	EventBus.unsubscribe(&"session.loading", _on_loading)
	EventBus.unsubscribe(&"player.spawned", _on_player_spawned)
	if Net.left.is_connected(_on_left):
		Net.left.disconnect(_on_left)


## The stage it is on now, and those already ticked off (for tests).
func stage() -> StringName:
	return _stage


func done_stages() -> Array[StringName]:
	var out: Array[StringName] = []
	for id: StringName in _rows:
		if _rows[id].get_meta(&"done", false):
			out.append(id)
	return out


## What it says went wrong, or "".
func failure() -> String:
	return _reason.text if _failed else ""


func is_going() -> bool:
	return _leaving


func _process(delta: float) -> void:
	if _failed:
		# Moving out of the session's scene took it off the stack, and the next scene empties it.
		if not UiStack.is_open(self):
			UiStack.push(self)
		# The menu loading underneath takes the focus.
		if not _button.has_focus() and UiStack.is_top(self):
			_focus_before = get_viewport().gui_get_focus_owner()
			_button.grab_focus()
		return
	if _leaving or not _loaded:
		return
	_since_loaded += delta
	if not _built and FrameBudget.quiet_frames() < QUIET:
		_frames_left = int(config["settle_frames"])
		if _since_loaded < float(config["build_wait_seconds"]):
			_enter(BUILD, -1.0)
			return
		Log.warn(&"loading", "still building after %.0f s; showing the world anyway" % _since_loaded)
		_built = true
	if not _has_body and _since_loaded < float(config["body_wait_seconds"]):
		return
	_frames_left -= 1
	if _frames_left <= 0:
		_go()


func _input(event: InputEvent) -> void:
	if not _leaving and UiStack.is_top(self) and UiStack.is_cancel(event):
		get_viewport().set_input_as_handled()
		_on_button()


## A body can arrive before the world does: no key may open a screen nobody can see behind this
## one. The button has had its keys by now.
func _shortcut_input(event: InputEvent) -> void:
	if not _leaving and UiStack.is_top(self) and (event is InputEventKey or event is InputEventJoypadButton):
		get_viewport().set_input_as_handled()


func _on_loading(p: Dictionary) -> void:
	if _failed:
		return
	if str(p.get("text", "")).is_empty():
		_loaded = true
		return
	_place.text = str(p.get("place", _place.text))
	_enter(StringName(str(p.get("stage", ""))), float(p.get("progress", -1.0)))


func _enter(id: StringName, progress: float) -> void:
	_bar.progress = progress
	if _rows.has(id) and id != _stage:
		_clock_stage()
		_stage = id
		_mark()


func _on_player_spawned(p: Dictionary) -> void:
	_has_body = _has_body or bool(p.get("local", false))


## The stages before the current one are ticked, the current one stands out.
func _mark() -> void:
	var before := true
	for id: StringName in _rows:
		var row := _rows[id]
		var now := id == _stage and not _leaving
		if now:
			before = false
		row.set_meta(&"done", before)
		var colour := UiPalette.GOOD if before else (UiPalette.TEXT if now else UiPalette.DIM)
		var tick: Label = _ticks[id]
		tick.text = "✓" if before else ("›" if now else "")
		tick.add_theme_color_override(&"font_color", colour)
		row.add_theme_color_override(&"font_color", colour)


func _clock_stage() -> void:
	var now := Time.get_ticks_msec()
	_took.append("%s %.1f s" % [_stage, float(now - _stage_began) / 1000.0])
	_stage_began = now
	stage_over.emit(_stage)


func _go() -> void:
	_leaving = true
	FrameBudget.allowance = FrameBudget.MS
	_clock_stage()
	Log.info(&"loading", "in the world: %s" % ", ".join(_took))
	_mark()
	_bar.progress = 1.0
	# The mouse and keys are the game's again as it fades.
	UiStack.pop(self)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_button.disabled = true
	var fade := create_tween()
	fade.tween_property(_root, "modulate:a", 0.0, float(config["fade_seconds"]))
	fade.tween_callback(queue_free)


## The session ended while this was up. Without a reason the player chose to leave.
func _on_left(reason: String) -> void:
	if reason.is_empty() or _leaving:
		return
	_failed = true
	# Said here, so the menu need not say it again.
	Net.menu_message = ""
	_where.text = "Could not join"
	_place.visible = false
	_stages.visible = false
	_bar.visible = false
	_reason.text = reason
	_reason.visible = true
	_button.text = "Back to the menu"
	# The scene about to reload takes everything in it along.
	reparent.call_deferred(get_tree().root)


func _on_button() -> void:
	if _failed:
		if is_instance_valid(_focus_before) and _focus_before.is_inside_tree():
			_focus_before.grab_focus()
		queue_free()
	else:
		Net.leave()


func _build() -> void:
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)
	var back := ColorRect.new()
	back.color = UiPalette.BACKGROUND
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(back)
	var picture := pick_picture()
	if picture != null:
		var view := TextureRect.new()
		view.texture = picture
		view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_root.add_child(view)
	_root.add_child(_shade())
	var logo := UiText.label("SLOPOCALYPSE", UiPalette.TITLE, UiPalette.ACCENT)
	logo.theme_type_variation = &"TitleLabel"
	logo.add_theme_font_size_override(&"font_size", LOGO_SIZE)
	logo.position = Vector2(MARGIN, MARGIN * 0.6)
	_root.add_child(logo)
	_root.add_child(_panel())
	_root.add_child(_tip())


## Dark along the bottom, where the text sits, and a little at the top for the logo.
func _shade() -> TextureRect:
	var gradient := Gradient.new()
	gradient.set_color(0, Color(0, 0, 0, 0.55))
	gradient.set_color(1, Color(0, 0, 0, 0.85))
	gradient.add_point(0.25, Color(0, 0, 0, 0.0))
	gradient.add_point(0.55, Color(0, 0, 0, 0.05))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill_from = Vector2(0, 0)
	texture.fill_to = Vector2(0, 1)
	var shade := TextureRect.new()
	shade.texture = texture
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return shade


func _panel() -> Control:
	var panel := PanelContainer.new()
	var plate := SteelPlate.new()
	plate.rivets = true
	plate.content_margin_left = 28
	plate.content_margin_right = 28
	plate.content_margin_top = 20
	plate.content_margin_bottom = 22
	panel.add_theme_stylebox_override(&"panel", plate)
	panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.offset_left = MARGIN
	panel.offset_right = MARGIN + PANEL_WIDTH
	panel.offset_top = -MARGIN
	panel.offset_bottom = -MARGIN
	var col := VBoxContainer.new()
	col.add_theme_constant_override(&"separation", 8)
	panel.add_child(col)
	_where = UiText.label(where(Net.mode, Net.host, Net.port, Net.hosting_port), UiPalette.HEADING, UiPalette.ACCENT)
	col.add_child(_where)
	_place = UiText.label("", UiPalette.HINT, UiPalette.TEXT)
	col.add_child(_place)
	_stages = VBoxContainer.new()
	_stages.add_theme_constant_override(&"separation", 4)
	col.add_child(_stages)
	for entry: Dictionary in config["stages"]:
		var id := StringName(str(entry["id"]))
		var line := HBoxContainer.new()
		line.add_theme_constant_override(&"separation", 0)
		_ticks[id] = UiText.label("", UiPalette.BODY, UiPalette.TEXT)
		_ticks[id].custom_minimum_size.x = MARK_WIDTH
		line.add_child(_ticks[id])
		_rows[id] = UiText.label(str(entry["label"]), UiPalette.BODY, UiPalette.TEXT)
		line.add_child(_rows[id])
		_stages.add_child(line)
	_reason = UiText.label("", UiPalette.BODY, UiPalette.TEXT)
	_reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reason.visible = false
	col.add_child(_reason)
	_bar = LoadingBar.new()
	_bar.stripe_seconds = float(config["stripe_seconds"])
	_bar.custom_minimum_size = Vector2(0, 10)
	col.add_child(_spaced(_bar))
	_button = Button.new()
	_button.text = "Cancel"
	_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_button.pressed.connect(_on_button)
	col.add_child(_button)
	return panel


## `bar` with a little air over and under it, gone when the bar is.
func _spaced(bar: Control) -> MarginContainer:
	var air := MarginContainer.new()
	air.add_theme_constant_override(&"margin_top", 8)
	air.add_theme_constant_override(&"margin_bottom", 6)
	air.add_child(bar)
	return air


func _tip() -> Control:
	var tip := UiText.label("" if tips.is_empty() else "Tip: %s" % tips.pick_random(), UiPalette.BODY, UiPalette.TEXT)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tip.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	tip.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	tip.grow_vertical = Control.GROW_DIRECTION_BEGIN
	tip.offset_left = -MARGIN - TIP_WIDTH
	tip.offset_right = -MARGIN
	tip.offset_top = -MARGIN
	tip.offset_bottom = -MARGIN
	return tip


## Whose world this is, for the heading.
static func where(mode: Net.Mode, host: String, port: int, hosting: int) -> String:
	if hosting > 0:
		return "Hosting on port %d" % hosting
	return "Solo" if mode == Net.Mode.SOLO else "%s:%d" % [host, port]


## One of the pictures at random, or null when there are none.
static func pick_picture() -> Texture2D:
	var found: Array[String] = []
	for file in ResourceLoader.list_directory(PICTURES):
		if file.ends_with(".png"):
			found.append(PICTURES.path_join(file))
	return load(found.pick_random()) as Texture2D if not found.is_empty() else null
