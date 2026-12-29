class_name FoodHud
extends CanvasLayer
## Client only, local player: a sign beside the health bar when you run low on food or water, a
## bar while you eat, and a green haze over anyone who has just had the strong stuff.

const SIGN := 28.0
const SIGN_GAP := 6.0
## Right of the health bar, where the body's signs start.
const LEFT := HudLayout.MARGIN.x + 214.0
const STINK := Color("9fd14a")
const STINK_SIZE := 30.0
const STINK_RANGE := 40.0
const STINK_OVER := 0.75
## What this calls itself on the shared ProgressPlate.
const EATING := &"eating"

## The food module.
var module: Node
var player: PlayerController

var _canvas: Control
## Peer -> seconds they still smell.
var _stinking: Dictionary[int, float] = {}


func _ready() -> void:
	layer = UiLayers.HUD
	# A car stops everything under its driver, who still gets thirsty.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_canvas = Control.new()
	_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw)
	add_child(_canvas)
	EventBus.subscribe(&"food.eating", _on_eating)
	EventBus.subscribe(&"food.stink", _on_stink)


func _exit_tree() -> void:
	EventBus.unsubscribe(&"food.eating", _on_eating)
	EventBus.unsubscribe(&"food.stink", _on_stink)


func _on_stink(p: Dictionary) -> void:
	_stinking[int(p["peer"])] = float(p["seconds"])


func _on_eating(news: Dictionary) -> void:
	var plate := ProgressPlate.of(player)
	if news.has("refused"):
		plate.say(str(news["refused"]))
	elif float(news["seconds"]) > 0.0:
		var inventory := get_tree().get_first_node_in_group(&"inventory_api")
		var named := str((inventory.call(&"item_info", str(news["item"])) as Dictionary).get("name", "")) if inventory != null else ""
		plate.begin(EATING, _doing(named, news), float(news["seconds"]))
	else:
		plate.finish(EATING, str(news["note"]))


func _doing(named: String, news: Dictionary) -> String:
	if float(news["assemble"]) > 0.0:
		return "Assembling %s: keep still" % named
	var eating: Dictionary = module.call(&"eating_of", str(news["item"]))
	return ("Drinking: %s" if float(eating["hydration"]) > float(eating["energy"]) else "Eating: %s") % named


func _process(delta: float) -> void:
	var prof := Prof.start()
	for peer: int in _stinking.keys():
		_stinking[peer] -= delta
		if _stinking[peer] <= 0.0:
			_stinking.erase(peer)
	_canvas.queue_redraw()
	Prof.stop(&"food/hud:frame", prof)


func _draw() -> void:
	if bool(player.get_meta(&"dead", false)):
		return
	var needs: Dictionary = module.call(&"needs_of_me")
	if not needs.is_empty():
		var me := int(player.get_meta(&"peer_id", 1))
		var bodies := get_tree().get_first_node_in_group(&"body_api")
		var after: int = bodies.call(&"signs_shown", me) if bodies != null else 0
		var at := Vector2(LEFT + SIGN * 0.5 + after * (SIGN + SIGN_GAP), _canvas.size.y - HudLayout.MARGIN.y - SIGN * 0.5)
		for need: Array in [["energy", ConditionIcons.LOW_ENERGY], ["hydration", ConditionIcons.LOW_HYDRATION]]:
			if FoodRules.is_low(needs, need[0], module.get(&"config")):
				ConditionIcons.draw(_canvas, need[1], at, SIGN)
				if float(needs[need[0]]) <= 0.0:
					_canvas.draw_rect(Rect2(at - Vector2.ONE * SIGN * 0.5, Vector2.ONE * SIGN).grow(2.0), UiPalette.BAD, false, 2.0)
				at.x += SIGN + SIGN_GAP
	_draw_stink()


func _draw_stink() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or _stinking.is_empty():
		return
	for node in get_tree().get_nodes_in_group(&"players"):
		var mate := node as PlayerController
		if mate == null or mate == player or not _stinking.has(int(mate.get_meta(&"peer_id", 0))) or not mate.is_visible_in_tree():
			continue
		var above := mate.global_position + Vector3.UP * (mate.height() + STINK_OVER)
		if camera.is_position_behind(above) or camera.global_position.distance_to(above) > STINK_RANGE:
			continue
		_haze(camera.unproject_position(above), Time.get_ticks_msec() / 1000.0)


## Three wavy lines rising.
func _haze(centre: Vector2, time: float) -> void:
	_canvas.draw_circle(centre, STINK_SIZE * 0.62, ConditionIcons.PLATE)
	for line in 3:
		var points := PackedVector2Array()
		for i in 9:
			var up := i / 8.0
			points.append(centre + Vector2((line - 1) * STINK_SIZE * 0.3 + sin(up * TAU + time * 4.0) * STINK_SIZE * 0.08, STINK_SIZE * (0.4 - up * 0.8)))
		_canvas.draw_polyline(points, STINK, 3.0, true)
