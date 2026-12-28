class_name BodyFigure
extends Control
## A body seen from the front in seven parts (#572), each showing how it is: sound, hurt,
## destroyed or gone, with small signs for its conditions beside it. As in a mirror turned
## round: the body's right arm is on the left of the picture. State is shown by pattern as well as
## colour: hurt fills from the bottom up to what is left, destroyed is crossed out, gone is a
## dashed outline.

const HEAD := &"head"
const CHEST := &"chest"
const STOMACH := &"stomach"
const LEFT_ARM := &"left_arm"
const RIGHT_ARM := &"right_arm"
const LEFT_LEG := &"left_leg"
const RIGHT_LEG := &"right_leg"
const PARTS: Array[StringName] = [HEAD, CHEST, STOMACH, LEFT_ARM, RIGHT_ARM, LEFT_LEG, RIGHT_LEG]

## The figure's own space: x from -50 to 50 across, y from 0 (crown) to 200 (soles).
const SPACE := Vector2(100.0, 200.0)
## Left out of the middle on both sides of the figure for signs, as a share of its width.
const SIGN_ROOM := 0.32
const SIGN_SIZE := 15.0

const SOUND := Color("7f9a68")
const HURT := Color("e8b23a")
const NEARLY := Color("ea7a35")
const DESTROYED := Color("7c2418")
const EMPTY := Color("2c3027")
const EDGE := Color("14150f")
const LIT := Color("ece6d6")
## Below this share of its health a hurt part turns from yellow to orange.
const NEARLY_BELOW := 0.4

## Part -> {left: 0 to 1, gone: bool, conditions: Array of ConditionIcons ids}. Parts left out
## are sound.
var state: Dictionary = {}:
	set(value):
		state = value
		queue_redraw()
## The part under the pointer or picked, drawn with a light edge; empty for none.
var lit: StringName = &"":
	set(value):
		if value != lit:
			lit = value
			queue_redraw()


func _init() -> void:
	custom_minimum_size = Vector2(150.0, 200.0)


## The part at `point` in this control, or empty.
func part_at(point: Vector2) -> StringName:
	var local := _to_figure().affine_inverse() * point
	for part in PARTS:
		if Geometry2D.is_point_in_polygon(local, outline(part)):
			return part
	return &""


static func colour_for(left: float) -> Color:
	if left <= 0.0:
		return DESTROYED
	if left >= 1.0:
		return SOUND
	return HURT if left >= NEARLY_BELOW else NEARLY


## A part's outline in the figure's space.
static func outline(part: StringName) -> PackedVector2Array:
	match part:
		HEAD:
			return PackedVector2Array([Vector2(-8, 0), Vector2(8, 0), Vector2(12, 5), Vector2(12, 18), Vector2(7, 26), Vector2(7, 31), Vector2(-7, 31), Vector2(-7, 26), Vector2(-12, 18), Vector2(-12, 5)])
		CHEST:
			return PackedVector2Array([Vector2(-10, 33), Vector2(10, 33), Vector2(24, 38), Vector2(22, 68), Vector2(-22, 68), Vector2(-24, 38)])
		STOMACH:
			return PackedVector2Array([Vector2(-21, 70), Vector2(21, 70), Vector2(21, 102), Vector2(-21, 102)])
		RIGHT_ARM:
			return PackedVector2Array([Vector2(-26, 39), Vector2(-24, 62), Vector2(-28, 84), Vector2(-31, 110), Vector2(-41, 110), Vector2(-40, 82), Vector2(-36, 46)])
		RIGHT_LEG:
			return PackedVector2Array([Vector2(-21, 104), Vector2(-1.5, 104), Vector2(-3, 145), Vector2(-5, 188), Vector2(-5, 200), Vector2(-21, 200), Vector2(-20, 188), Vector2(-21, 145)])
		LEFT_ARM, LEFT_LEG:
			var mirrored := PackedVector2Array()
			for point in outline(RIGHT_ARM if part == LEFT_ARM else RIGHT_LEG):
				mirrored.append(Vector2(-point.x, point.y))
			return mirrored
	return PackedVector2Array()


## Where a part's signs start, in the figure's space, and which way more of them go.
static func _signs_at(part: StringName) -> Array[Vector2]:
	match part:
		HEAD:
			return [Vector2(22, 12), Vector2.RIGHT]
		CHEST:
			return [Vector2(0, 59), Vector2.ZERO]
		STOMACH:
			return [Vector2(0, 94), Vector2.ZERO]
		RIGHT_ARM:
			return [Vector2(-50, 58), Vector2.DOWN]
		LEFT_ARM:
			return [Vector2(50, 58), Vector2.DOWN]
		RIGHT_LEG:
			return [Vector2(-32, 132), Vector2.DOWN]
	return [Vector2(32, 132), Vector2.DOWN]


func _to_figure() -> Transform2D:
	var scale_by := minf(size.x / (SPACE.x * (1.0 + SIGN_ROOM)), size.y / (SPACE.y + 4.0))
	return Transform2D(0.0, Vector2.ONE * scale_by, 0.0, Vector2(size.x * 0.5, (size.y - SPACE.y * scale_by) * 0.5))


func _draw() -> void:
	var to := _to_figure()
	var pixel := to.get_scale().x
	for part in PARTS:
		var how: Dictionary = state.get(part, {})
		var points := to * outline(part)
		var closed := points.duplicate()
		closed.append(points[0])
		if bool(how.get("gone", false)):
			for i in points.size():
				draw_dashed_line(points[i], closed[i + 1], UiPalette.DIM, maxf(1.0, pixel), 4.0 * pixel)
		else:
			_draw_part(part, points, closed, clampf(float(how.get("left", 1.0)), 0.0, 1.0), pixel)
		if part == lit:
			draw_polyline(closed, LIT, maxf(2.0, 2.0 * pixel), true)
	for part in PARTS:
		_draw_signs(part, (state.get(part, {}) as Dictionary).get("conditions", []), to, pixel)


func _draw_part(part: StringName, points: PackedVector2Array, closed: PackedVector2Array, left: float, pixel: float) -> void:
	var box := Rect2(points[0], Vector2.ZERO)
	for point in points:
		box = box.expand(point)
	draw_colored_polygon(points, DESTROYED if left <= 0.0 else EMPTY)
	if left > 0.0:
		var level := box.end.y - box.size.y * left
		var filled := PackedVector2Array([Vector2(box.position.x - 1.0, level), Vector2(box.end.x + 1.0, level), box.end + Vector2.ONE, Vector2(box.position.x - 1.0, box.end.y + 1.0)])
		for piece in Geometry2D.intersect_polygons(points, filled):
			draw_colored_polygon(piece, colour_for(left))
	else:
		var reach := maxf(minf(box.size.x, box.size.y) * 0.26, 7.0 * pixel)
		var middle := box.get_center()
		if part == CHEST or part == STOMACH:
			# High up, clear of the signs that stand low on the trunk.
			middle.y = box.position.y + reach + 4.0 * pixel
		for way: Vector2 in [Vector2(1, 1), Vector2(1, -1)]:
			draw_line(middle - way * reach, middle + way * reach, UiPalette.BAD.lightened(0.25), 3.0 * pixel, true)
	draw_polyline(closed, EDGE, maxf(1.0, 1.4 * pixel), true)


func _draw_signs(part: StringName, conditions: Array, to: Transform2D, pixel: float) -> void:
	var place := _signs_at(part)
	for i in conditions.size():
		var at := place[0]
		if place[1] == Vector2.ZERO:
			# On the trunk they stand in a row across it.
			at.x += (i - (conditions.size() - 1) * 0.5) * (SIGN_SIZE + 1.0)
		else:
			at += place[1] * i * (SIGN_SIZE + 1.0)
		ConditionIcons.draw(self, StringName(str(conditions[i])), to * at, SIGN_SIZE * pixel)
