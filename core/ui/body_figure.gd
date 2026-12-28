class_name BodyFigure
extends Control
## A body seen from the front in seven parts (#572), each showing how it is: sound, hurt,
## destroyed or gone, with small signs for its conditions beside it. Seen as
## someone facing you: the body's right arm is on the left of the picture. State is shown by pattern as well as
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
## Extra width for the signs beside the figure, both sides together, as a share of SPACE.
const SIGN_ROOM := 0.32
const SIGN_SIZE := 15.0
## Half the size of the cross over a destroyed part.
const CROSS := 6.5

const SOUND := Color("7f9a68")
const HURT := Color("e8b23a")
const NEARLY := Color("ea7a35")
const DESTROYED := Color("7c2418")
const EMPTY := Color("2c3027")
const EDGE := Color("14150f")
const LIT := Color("ece6d6")
## Below this share of its health a hurt part turns from yellow to orange.
const NEARLY_BELOW := 0.4

## Part -> {left, gone, conditions}, see `set_part`. Parts left out are sound. Assign a whole new
## one or use `set_part`: a change made inside it is not drawn.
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


## How `part` is: `left` is its health as a share (0 to 1) of what a sound part has, not of what
## surgery has left it able to hold; `gone` is a severed limb; `conditions` are ConditionIcons ids.
func set_part(part: StringName, left: float, gone := false, conditions: Array[StringName] = []) -> void:
	state[part] = {"left": left, "gone": gone, "conditions": conditions}
	queue_redraw()


## The part at `point` in this control, or empty.
func part_at(point: Vector2) -> StringName:
	if _scale() <= 0.0:
		return &""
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


## The middles of `count` signs for `part`, in the figure's space.
static func sign_places(part: StringName, count: int) -> Array[Vector2]:
	var place := _signs_at(part)
	var out: Array[Vector2] = []
	for i in count:
		if place[1] == Vector2.ZERO:
			# On the trunk they stand in a row across it.
			out.append(place[0] + Vector2.RIGHT * (i - (count - 1) * 0.5) * (SIGN_SIZE + 1.0))
		else:
			out.append(place[0] + place[1] * i * (SIGN_SIZE + 1.0))
	return out


## The middle of the cross over a destroyed part, in the figure's space.
static func cross_at(part: StringName) -> Vector2:
	var box := _box(outline(part))
	if part == CHEST or part == STOMACH:
		# High up, clear of the signs that stand low on the trunk.
		return Vector2(box.get_center().x, box.position.y + CROSS + 1.5)
	return box.get_center()


static func _box(points: PackedVector2Array) -> Rect2:
	var box := Rect2(points[0], Vector2.ZERO)
	for point in points:
		box = box.expand(point)
	return box


func _scale() -> float:
	return minf(size.x / (SPACE.x * (1.0 + SIGN_ROOM)), size.y / (SPACE.y + 4.0))


func _to_figure() -> Transform2D:
	var scale_by := _scale()
	return Transform2D(0.0, Vector2.ONE * scale_by, 0.0, Vector2(size.x * 0.5, (size.y - SPACE.y * scale_by) * 0.5))


func _draw() -> void:
	if _scale() <= 0.0:
		return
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
			_draw_part(points, to * cross_at(part), clampf(float(how.get("left", 1.0)), 0.0, 1.0), pixel)
			draw_polyline(closed, EDGE, maxf(1.0, 1.4 * pixel), true)
		if part == lit:
			draw_polyline(closed, LIT, maxf(2.0, 2.0 * pixel), true)
	for part in PARTS:
		var signs: Variant = (state.get(part, {}) as Dictionary).get("conditions")
		if signs is Array:
			var places := sign_places(part, (signs as Array).size())
			for i in places.size():
				ConditionIcons.draw(self, StringName(str(signs[i])), to * places[i], SIGN_SIZE * pixel)


func _draw_part(points: PackedVector2Array, cross: Vector2, left: float, pixel: float) -> void:
	draw_colored_polygon(points, DESTROYED if left <= 0.0 else EMPTY)
	if left <= 0.0:
		for way: Vector2 in [Vector2(1, 1), Vector2(1, -1)]:
			var reach := way * CROSS * pixel
			for stroke in Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([cross - reach, cross + reach]), points):
				draw_polyline(stroke, UiPalette.BAD.lightened(0.25), 3.0 * pixel, true)
		return
	# At least a pixel high: a sliver of health still shows, and a thinner shape can't be filled.
	var box := _box(points)
	var level := box.end.y - maxf(box.size.y * left, 1.0)
	var filled := PackedVector2Array([Vector2(box.position.x - 1.0, level), Vector2(box.end.x + 1.0, level), box.end + Vector2.ONE, Vector2(box.position.x - 1.0, box.end.y + 1.0)])
	for piece in Geometry2D.intersect_polygons(points, filled):
		draw_colored_polygon(piece, colour_for(left))
