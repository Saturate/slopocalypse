class_name BodyHud
extends CanvasLayer
## Client only, local player: signs for what is wrong with you beside the health bar, dark edges
## while in pain, a bar while a treatment runs, and a sign over teammates who need help.

const SIGN := 28.0
const SIGN_GAP := 6.0
## Right of the health bar.
const LEFT := HudLayout.MARGIN.x + 214.0
const MARKER := 24.0
## Metres over the capsule; a crawler's head is lower than their capsule.
const MARKER_STANDING := 0.45
const MARKER_LYING := 0.1
const MARKER_RANGE := 60.0
const PAIN_ALPHA := 0.55
const FADE_RATE := 3.0
## What this calls itself on the shared ProgressPlate.
const TREATING := &"treating"

## The body module.
var module: Node
var player: PlayerController

var _canvas: Control
var _edges: GradientTexture2D
var _pain := 0.0


func _ready() -> void:
	layer = UiLayers.HUD
	_canvas = Control.new()
	_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw)
	add_child(_canvas)
	var fade := Gradient.new()
	fade.set_color(0, Color(0.0, 0.0, 0.0, 0.0))
	fade.set_color(1, Color(0.0, 0.0, 0.0, 1.0))
	fade.set_offset(0, 0.45)
	_edges = GradientTexture2D.new()
	_edges.gradient = fade
	_edges.fill = GradientTexture2D.FILL_RADIAL
	_edges.fill_from = Vector2(0.5, 0.5)
	_edges.fill_to = Vector2(1.05, 1.05)
	EventBus.subscribe(&"body.treating", _on_treating)


func _exit_tree() -> void:
	EventBus.unsubscribe(&"body.treating", _on_treating)
	PromptStack.of(get_tree()).clear_line(&"treat")


## In a car the player, and this with them, stops; the prompt belongs to the scene and would stay.
func _notification(what: int) -> void:
	if what == NOTIFICATION_DISABLED:
		PromptStack.of(get_tree()).clear_line(&"treat")


func _on_treating(news: Dictionary) -> void:
	if news.has("refused"):
		ProgressPlate.of(player).say("%s: %s" % [_item_name(str(news["item"])), news["refused"]])
		return
	if float(news["seconds"]) > 0.0:
		var part: String = BodyScreen.NAMES[str(news["part"])]
		var me := int(player.get_meta(&"peer_id", 1))
		var patient := int(news.get("patient", me))
		var whose := ("your %s  ·  keep still" if patient == me else str(module.call(&"name_of", patient)).replace("%", "") + "'s %s  ·  keep still") % part.to_lower()
		if patient == me and int(news["medic"]) != me:
			whose = "%s is treating your %s" % [module.call(&"name_of", int(news["medic"])), part.to_lower()]
		ProgressPlate.of(player).begin(TREATING, "%s: %s" % [_item_name(str(news["item"])), whose], float(news["seconds"]))
	else:
		ProgressPlate.of(player).finish(TREATING, "" if bool(news["done"]) else "Stopped")


func _item_name(item: String) -> String:
	var inventory := get_tree().get_first_node_in_group(&"inventory_api")
	return str((inventory.call(&"item_info", item) as Dictionary).get("name", item)) if inventory != null else item


func _process(delta: float) -> void:
	var prof := Prof.start()
	var body: Dictionary = module.call(&"body_of", int(player.get_meta(&"peer_id", 1)))
	var hurting := not body.is_empty() and not _dead() and BodyRules.in_pain(body)
	_pain = lerpf(_pain, 1.0 if hurting else 0.0, 1.0 - exp(-FADE_RATE * delta))
	var mate: int = module.call(&"hurt_in_reach") if not ProgressPlate.of(player).is_running(TREATING) and not _dead() else 0
	if mate != 0:
		PromptStack.of(get_tree()).set_line(&"treat", &"inventory", "Treat %s" % module.call(&"name_of", mate), 1)
	else:
		PromptStack.of(get_tree()).clear_line(&"treat")
	_canvas.queue_redraw()
	Prof.stop(&"body/hud:frame", prof)


func _dead() -> bool:
	return bool(player.get_meta(&"dead", false))


func _draw() -> void:
	var size := _canvas.size
	if _pain > 0.01:
		_canvas.draw_texture_rect(_edges, Rect2(Vector2.ZERO, size), false, Color(1, 1, 1, _pain * PAIN_ALPHA))
	if _dead():
		return
	var body: Dictionary = module.call(&"body_of", int(player.get_meta(&"peer_id", 1)))
	if not body.is_empty():
		var at := Vector2(LEFT + SIGN * 0.5, size.y - HudLayout.MARGIN.y - SIGN * 0.5)
		for sign in BodyScreen.all_signs(body):
			ConditionIcons.draw(_canvas, sign, at, SIGN)
			at.x += SIGN + SIGN_GAP
	_draw_teammates()


func _draw_teammates() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	for node in get_tree().get_nodes_in_group(&"players"):
		var mate := node as PlayerController
		if mate == null or mate == player or not bool(module.call(&"is_about", mate)):
			continue
		var body: Dictionary = module.call(&"body_of", int(mate.get_meta(&"peer_id", 0)))
		var above := mate.global_position + Vector3.UP * (mate.height() + (MARKER_LYING if mate.limits.crawling else MARKER_STANDING))
		if body.is_empty() or camera.is_position_behind(above) or camera.global_position.distance_to(above) > MARKER_RANGE:
			continue
		var signs := BodyScreen.all_signs(body)
		if not signs.is_empty():
			ConditionIcons.draw(_canvas, signs[0], camera.unproject_position(above), MARKER)
