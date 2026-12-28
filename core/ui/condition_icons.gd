class_name ConditionIcons
extends RefCounted
## Small signs for what is wrong with a body (#572), drawn on any canvas at any size: on the
## HUD, beside a name, on the body figure. Each has its own outline as well as its own colour, so
## they are told apart by colour-blind eyes and at 24 pixels. All sit on the same dark plate.

const LIGHT_BLEEDING := &"light_bleeding"
const HEAVY_BLEEDING := &"heavy_bleeding"
const FRACTURE := &"fracture"
const PAIN := &"pain"
const LOST_LIMB := &"lost_limb"
const LOW_ENERGY := &"low_energy"
const LOW_HYDRATION := &"low_hydration"
const ALL: Array[StringName] = [LIGHT_BLEEDING, HEAVY_BLEEDING, FRACTURE, PAIN, LOST_LIMB, LOW_ENERGY, LOW_HYDRATION]

const BLOOD := Color("ff5a45")
const BONE := Color("f4ead0")
const PAIN_COLOUR := Color("f5c542")
const FOOD := Color("f0a050")
const WATER := Color("6cc4f0")
const PLATE := Color(0.07, 0.08, 0.05, 0.88)


static func colour_of(condition: StringName) -> Color:
	match condition:
		LIGHT_BLEEDING, HEAVY_BLEEDING:
			return BLOOD
		FRACTURE, LOST_LIMB:
			return BONE
		PAIN:
			return PAIN_COLOUR
		LOW_ENERGY:
			return FOOD
		LOW_HYDRATION:
			return WATER
	return Color.TRANSPARENT


## Draws `condition` in a square of `size` pixels round `centre`. Unknown ones draw nothing.
static func draw(canvas: CanvasItem, condition: StringName, centre: Vector2, size: float, alpha := 1.0) -> void:
	var colour := colour_of(condition)
	if colour.a == 0.0:
		return
	colour.a *= alpha
	var plate := PLATE
	plate.a *= alpha
	# Heavy bleeding is the one to act on now: its plate is lit.
	if condition == HEAVY_BLEEDING:
		plate = Color(BONE, alpha)
		colour = Color(BLOOD.darkened(0.25), alpha)
	var half := size * 0.5
	_rounded(canvas, centre, half, plate)
	for shape in shapes(condition):
		var points := PackedVector2Array()
		for point in shape:
			points.append(centre + point * half)
		canvas.draw_colored_polygon(points, colour)
	for line in cuts(condition):
		var points := PackedVector2Array()
		for point in line:
			points.append(centre + point * half)
		canvas.draw_polyline(points, Color(PLATE, alpha), maxf(1.5, size * 0.085))


## Lines drawn into the sign in the plate's colour: a face screwed up in pain. (A lightning bolt
## means energy to most people, and energy has a sign of its own.)
static func cuts(condition: StringName) -> Array[PackedVector2Array]:
	if condition != PAIN:
		return []
	return [
		PackedVector2Array([Vector2(-0.5, -0.38), Vector2(-0.16, -0.18), Vector2(-0.5, 0.02)]),
		PackedVector2Array([Vector2(0.5, -0.38), Vector2(0.16, -0.18), Vector2(0.5, 0.02)]),
		PackedVector2Array([Vector2(-0.42, 0.44), Vector2(-0.21, 0.28), Vector2(0.0, 0.44), Vector2(0.21, 0.28), Vector2(0.42, 0.44)]),
	]


## The sign's outlines, in a square from -1 to 1 with y down.
static func shapes(condition: StringName) -> Array[PackedVector2Array]:
	match condition:
		LIGHT_BLEEDING:
			return [_drop(Vector2(0.0, 0.05), 1.0)]
		HEAVY_BLEEDING:
			return [_drop(Vector2(-0.4, -0.18), 0.76), _drop(Vector2(0.4, 0.24), 0.76)]
		FRACTURE:
			return _broken_bone()
		PAIN:
			return [_circle(Vector2.ZERO, 0.78)]
		LOST_LIMB:
			return _cut_leg()
		LOW_ENERGY:
			return _fork_and_knife()
		LOW_HYDRATION:
			return _bottle()
	return []


static func _drop(middle: Vector2, scale: float) -> PackedVector2Array:
	var out := PackedVector2Array([middle + Vector2(0.0, -0.72) * scale])
	for i in 13:
		var angle := lerpf(-0.45, PI + 0.45, i / 12.0)
		out.append(middle + (Vector2(0.0, 0.2) + Vector2(cos(angle), sin(angle)) * 0.44) * scale)
	return out


## A long bone lying corner to corner, snapped in the middle, the halves out of line.
static func _broken_bone() -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for side: float in [-1.0, 1.0]:
		var turn := Transform2D(-PI / 4.0, Vector2(0.1, 0.1) * side)
		var shaft := PackedVector2Array([Vector2(0.56, -0.15), Vector2(0.56, 0.15), Vector2(0.05, 0.15), Vector2(0.2, 0.0), Vector2(0.08, -0.15)])
		var half := PackedVector2Array()
		for point in shaft:
			half.append(turn * (point * side))
		out.append(half)
		for knob: float in [-0.17, 0.17]:
			out.append(_circle(turn * (Vector2(0.66, knob) * side), 0.2))
	return out


## A leg cut through above the knee, the boot half fallen away from the thigh.
static func _cut_leg() -> Array[PackedVector2Array]:
	return [
		PackedVector2Array([Vector2(-0.5, -0.82), Vector2(0.06, -0.82), Vector2(0.02, -0.34), Vector2(-0.46, -0.12)]),
		PackedVector2Array([Vector2(-0.3, 0.14), Vector2(0.2, -0.1), Vector2(0.2, 0.44), Vector2(0.72, 0.58), Vector2(0.72, 0.82), Vector2(-0.3, 0.82)]),
	]


static func _fork_and_knife() -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = [
		_rect(-0.5, -0.1, -0.26, 0.8),
		_rect(-0.72, -0.26, -0.04, -0.06),
		# The knife: a broad blade curving to its point, on a thinner handle.
		PackedVector2Array([Vector2(0.2, -0.8), Vector2(0.48, -0.62), Vector2(0.64, -0.3), Vector2(0.64, 0.12), Vector2(0.2, 0.12)]),
		_rect(0.2, 0.12, 0.46, 0.8),
	]
	for x: float in [-0.72, -0.46, -0.2]:
		out.append(_rect(x, -0.8, x + 0.16, -0.2))
	return out


static func _bottle() -> Array[PackedVector2Array]:
	return [
		_rect(-0.18, -0.8, 0.18, -0.6),
		PackedVector2Array([Vector2(-0.13, -0.54), Vector2(0.13, -0.54), Vector2(0.38, -0.22), Vector2(0.38, 0.1), Vector2(-0.38, 0.1), Vector2(-0.38, -0.22)]),
		_rect(-0.38, 0.2, 0.38, 0.78),
	]


static func _rect(x0: float, y0: float, x1: float, y1: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)])


static func _circle(middle: Vector2, radius: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in 14:
		out.append(middle + Vector2.from_angle(TAU * i / 14.0) * radius)
	return out


static func _rounded(canvas: CanvasItem, centre: Vector2, half: float, colour: Color) -> void:
	var cut := half * 0.28
	canvas.draw_colored_polygon(PackedVector2Array([
		centre + Vector2(-half + cut, -half), centre + Vector2(half - cut, -half), centre + Vector2(half, -half + cut), centre + Vector2(half, half - cut),
		centre + Vector2(half - cut, half), centre + Vector2(-half + cut, half), centre + Vector2(-half, half - cut), centre + Vector2(-half, -half + cut),
	]), colour)
