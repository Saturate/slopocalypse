class_name ShotFeedback
extends CanvasLayer
## Client-only HUD for the local shooter: crosshair, hit marker, where hits on you came
## from, and ammo (magazine over its size, a reload bar, amber when running low). Tracers
## and flashes are ShotEffects, for everyone's shots. Never changes game state.
##
## Minimal: no panels. Ammo fades back when the magazine is full and you haven't fired for
## a while. All of it hides while you are dead.

## Hits armour stopped, on them and on you: steel blue against white and red.
const STOPPED_COLOUR := Color(0.66, 0.86, 1.0)
const HIT_MARKER_SECONDS := 0.18
const DAMAGE_ARC_SECONDS := 1.6
## Half the width of a damage arc, in radians.
const DAMAGE_ARC_HALF := 0.35
const DAMAGE_ARC_RADIUS := 150.0
## Magazine at or below this share shows in the warning colour.
const LOW_AMMO_SHARE := 0.3
const QUIET_SECONDS := 4.0
const FADED_ALPHA := 0.5
const FADE_RATE := 3.0
const MARGIN := HudLayout.MARGIN
## How long "NO MAGAZINE" shows after a reload with nothing to load from.
const NO_MAGAZINE_SECONDS := 1.5

var local_player: PlayerController

var _hud := Control.new()
var _magazine := Label.new()
var _size := Label.new()
var _name := Label.new()
var _hit_timer := 0.0
## What armour made of the last hit (HitscanWeapon.ARMOUR_*).
var _hit_armour := 0
## Starts at zero so the readout shows when you spawn, then fades.
var _since_fired := 0.0
var _reload_for := -1.0
var _alpha := 1.0
var _dead := false
## {angle: radians from straight ahead, clockwise; left: seconds}
var _arcs: Array[Dictionary] = []
var _weapon: HitscanWeapon
var _no_magazine_left := 0.0
var _spare := 0
## The calibre `_spare` counts; "" when it needs counting again.
var _spare_calibre := ""


func _ready() -> void:
	layer = UiLayers.HUD
	_hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.draw.connect(_draw_hud)
	add_child(_hud)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	column.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	column.grow_vertical = Control.GROW_DIRECTION_BEGIN
	column.offset_right = -MARGIN.x
	column.offset_bottom = -MARGIN.y + 10
	column.add_theme_constant_override(&"separation", -8)
	_hud.add_child(column)
	_name.theme_type_variation = &"HudLabel"
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	column.add_child(_name)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override(&"separation", 6)
	column.add_child(row)
	_magazine.theme_type_variation = &"HudNumber"
	row.add_child(_magazine)
	_size.theme_type_variation = &"HudLabel"
	_size.size_flags_vertical = Control.SIZE_SHRINK_END
	row.add_child(_size)
	for l: Label in [_name, _magazine, _size]:
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	EventBus.subscribe(&"weapon.fired", _on_fired)
	EventBus.subscribe(&"weapon.landed", _on_landed)
	EventBus.subscribe(&"player.died", _on_died)
	EventBus.subscribe(&"player.respawned", _on_respawned)
	EventBus.subscribe(&"weapons.no_magazine_shown", _on_no_magazine)
	EventBus.subscribe(&"inventory.changed", _on_inventory_changed)


func _exit_tree() -> void:
	EventBus.unsubscribe(&"weapon.fired", _on_fired)
	EventBus.unsubscribe(&"weapon.landed", _on_landed)
	EventBus.unsubscribe(&"player.died", _on_died)
	EventBus.unsubscribe(&"player.respawned", _on_respawned)
	EventBus.unsubscribe(&"weapons.no_magazine_shown", _on_no_magazine)
	EventBus.unsubscribe(&"inventory.changed", _on_inventory_changed)


func _process(delta: float) -> void:
	var prof := Prof.start()
	_process_tick(delta)
	Prof.stop(&"weapons/shot_feedback:frame", prof)


func _process_tick(delta: float) -> void:
	_hit_timer = maxf(_hit_timer - delta, 0.0)
	_since_fired += delta
	for i in range(_arcs.size() - 1, -1, -1):
		_arcs[i]["left"] = float(_arcs[i]["left"]) - delta
		if float(_arcs[i]["left"]) <= 0.0:
			_arcs.remove_at(i)
	# Follow the drawn gun: a swap replaces it, switching changes it.
	_weapon = _carried()
	_hud.visible = not _dead
	var full := true
	if _weapon != null:
		var size := magazine_size()
		var left := _weapon.ammo()
		full = left >= size and not _weapon.is_reloading()
		_reload_for = (_reload_for + delta if _reload_for >= 0.0 else 0.0) if _weapon.is_reloading() else -1.0
		_magazine.text = "%02d" % left
		_size.text = "/ %d" % size
		_no_magazine_left = maxf(_no_magazine_left - delta, 0.0)
		_name.text = _readout_name()
	for l: Label in [_name, _magazine, _size]:
		l.visible = _weapon != null
	var target := 1.0 if not full or _since_fired < QUIET_SECONDS else FADED_ALPHA
	_alpha = lerpf(_alpha, target, 1.0 - exp(-FADE_RATE * delta))
	HudLayout.fade(_magazine, UiPalette.WARN if is_low() else UiPalette.TEXT, _alpha)
	HudLayout.fade(_name, UiPalette.TEXT, _alpha)
	HudLayout.fade(_size, UiPalette.TEXT, _alpha)
	_hud.queue_redraw()


## The line over the count: "NO MAGAZINE" just after a reload had nothing to load from,
## else the calibre and the rounds of it carried ("5.56x45  +45"), or the gun's name for one
## without a calibre.
func _readout_name() -> String:
	if _no_magazine_left > 0.0:
		return "NO MAGAZINE"
	if _weapon.calibre.is_empty():
		return _weapon.weapon_id.capitalize()
	if _spare_calibre != _weapon.calibre:
		_spare_calibre = _weapon.calibre
		var inventory := get_tree().get_first_node_in_group(&"inventory_api")
		_spare = int(inventory.call(&"carried_rounds", _weapon.calibre)) if inventory != null else 0
	return "%s  +%d" % [_weapon.calibre, _spare]


## The carried count is worked out again only when the gear changes, not every frame.
func _on_inventory_changed(_p: Dictionary) -> void:
	_spare_calibre = ""


func _on_no_magazine(_p: Dictionary) -> void:
	_no_magazine_left = NO_MAGAZINE_SECONDS


func magazine_size() -> int:
	if _weapon == null:
		return 0
	return int(_weapon.stats.get("magazine", 0))


func is_low() -> bool:
	var size := magazine_size()
	return _weapon != null and size > 0 and float(_weapon.ammo()) <= float(size) * LOW_AMMO_SHARE


## Damage arcs showing now, for tests.
func arcs() -> Array[Dictionary]:
	return _arcs


func _carried() -> HitscanWeapon:
	if local_player == null:
		return null
	for child in local_player.get_node("Head/Camera").get_children():
		if child is HitscanWeapon and (child as HitscanWeapon).active and not child.is_queued_for_deletion():
			return child
	return null


func _on_fired(p: Dictionary) -> void:
	if local_player != null and p.get("holder") == local_player:
		_weapon = p["weapon"]
		_since_fired = 0.0


func _on_landed(p: Dictionary) -> void:
	if local_player == null:
		return
	if p.get("holder") == local_player:
		if float(p["damage"]) > 0.0:
			_hit_timer = HIT_MARKER_SECONDS
			_hit_armour = int(p.get("armour", 0))
	elif p.get("target") == local_player and float(p.get("damage", 0.0)) > 0.0:
		_arcs.append({"angle": angle_to(p.get("from", local_player.global_position)), "left": DAMAGE_ARC_SECONDS, "armour": int(p.get("armour", 0))})


## Where `from` is around the player, in radians clockwise from straight ahead.
func angle_to(from: Vector3) -> float:
	var local := local_player.global_basis.inverse() * (from - local_player.global_position)
	return atan2(local.x, -local.z)


func _on_died(p: Dictionary) -> void:
	if p.get("player") == local_player:
		_dead = true
		_arcs.clear()


func _on_respawned(p: Dictionary) -> void:
	if p.get("player") == local_player:
		_dead = false


## The arc towards who hit you: red, blue in three pieces when your armour held, red with a
## blue rim when it was there and the round got through.
func _draw_hurt_arc(c: Vector2, middle: float, fade: float, armour: int) -> void:
	var from := middle - DAMAGE_ARC_HALF
	if armour == HitscanWeapon.ARMOUR_STOPPED:
		var piece := DAMAGE_ARC_HALF * 2.0 / 3.0
		for i in 3:
			var start := from + piece * (i + 0.12)
			var end := from + piece * (i + 0.88)
			_hud.draw_arc(c, DAMAGE_ARC_RADIUS, start, end, 10, Color(0, 0, 0, 0.5 * fade), 16.0)
			_hud.draw_arc(c, DAMAGE_ARC_RADIUS, start, end, 10, Color(STOPPED_COLOUR, fade), 10.0)
		return
	_hud.draw_arc(c, DAMAGE_ARC_RADIUS, from, middle + DAMAGE_ARC_HALF, 24, Color(0, 0, 0, 0.5 * fade), 16.0)
	_hud.draw_arc(c, DAMAGE_ARC_RADIUS, from, middle + DAMAGE_ARC_HALF, 24, Color(UiPalette.BAD, fade), 10.0)
	if armour == HitscanWeapon.ARMOUR_THROUGH:
		_hud.draw_arc(c, DAMAGE_ARC_RADIUS + 11.0, from, middle + DAMAGE_ARC_HALF, 24, Color(STOPPED_COLOUR, fade), 4.0)


func _draw_hud() -> void:
	var c := _hud.size / 2.0
	for arc: Dictionary in _arcs:
		var a := -PI / 2.0 + float(arc["angle"])
		var fade := float(arc["left"]) / DAMAGE_ARC_SECONDS
		_draw_hurt_arc(c, a, fade, int(arc["armour"]))
	if _reload_for >= 0.0 and _weapon != null:
		var share := clampf(_reload_for / maxf(float(_weapon.stats.get("reload_seconds", 1.0)) * (local_player.limits.handling if local_player != null else 1.0), 0.01), 0.0, 1.0)
		# Loading a round at a time, the bar is how full the cylinder is.
		if _weapon.round_by_round:
			share = clampf(float(_weapon.ammo()) / maxf(float(magazine_size()), 1.0), 0.0, 1.0)
		var bar := Rect2(c + Vector2(-40, 34), Vector2(80, 4))
		_hud.draw_rect(Rect2(bar.position + Vector2(0, 1), bar.size), Color(0, 0, 0, 0.5))
		_hud.draw_rect(bar, Color(1, 1, 1, 0.2))
		_hud.draw_rect(Rect2(bar.position, Vector2(bar.size.x * share, bar.size.y)), UiPalette.ACCENT)
	# Looking through the sight, the sight is the crosshair.
	var aiming := local_player != null and local_player.intent().aim
	var white := Color(1, 1, 1, 0.95)
	var shadow := Color(0, 0, 0, 0.6)
	# No crosshair on a ladder either: the gun is down and can't fire there.
	if not aiming and not (local_player != null and local_player.climbing):
		for d: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
			# Dark underlay keeps the crosshair readable against bright sky.
			_hud.draw_line(c + d * 5.0, c + d * 12.0, shadow, 4.0)
			_hud.draw_line(c + d * 5.0, c + d * 12.0, white, 2.0)
	if _hit_timer > 0.0:
		var a := _hit_timer / HIT_MARKER_SECONDS
		for d: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			var n := d.normalized()
			_hud.draw_line(c + n * 12.0, c + n * 24.0, Color(0, 0, 0, 0.6 * a), 6.0)
			_hud.draw_line(c + n * 12.0, c + n * 24.0, Color(STOPPED_COLOUR if _hit_armour == HitscanWeapon.ARMOUR_STOPPED else Color.WHITE, a), 3.0)
			if _hit_armour != 0:
				# A bar across each arm's end: there is armour there. Blue: it held.
				var across := n.orthogonal() * 8.0
				_hud.draw_line(c + n * 24.0 - across, c + n * 24.0 + across, Color(0, 0, 0, 0.6 * a), 6.0)
				_hud.draw_line(c + n * 24.0 - across, c + n * 24.0 + across, Color(STOPPED_COLOUR if _hit_armour == HitscanWeapon.ARMOUR_STOPPED else Color.WHITE, a), 3.0)
