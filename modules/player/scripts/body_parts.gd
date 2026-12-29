class_name BodyParts
extends RefCounted
## The parts every person has, whatever they wear, drawn with BodyShape (#705): a head with a
## face, hair and headwear, hands with fingers, legs, sleeves and shoes. Sizes fit the body's
## skeleton (05_player_body.gd) and stay inside what armour and helmets are hollowed for.

const THIGH := 0.43
const SHIN := 0.5
## The ankle joint, this far down the shin.
const ANKLE := 0.42
const UPPER_ARM := 0.31
const FOREARM := 0.31
## The ball of the shoulder.
const SHOULDER := 0.057

## The head from under the chin to the crown, in the Head bone's space: height, half width, how
## far the face stands forward and how far the skull goes back.
const SKULL: Array[Vector4] = [
	Vector4(-0.02, 0.036, 0.05, 0.036), Vector4(-0.004, 0.049, 0.076, 0.045), Vector4(0.014, 0.056, 0.085, 0.056),
	Vector4(0.045, 0.063, 0.088, 0.071), Vector4(0.075, 0.07, 0.088, 0.086), Vector4(0.105, 0.0745, 0.088, 0.096),
	Vector4(0.135, 0.077, 0.091, 0.099), Vector4(0.162, 0.0745, 0.086, 0.094), Vector4(0.186, 0.062, 0.071, 0.079),
	Vector4(0.203, 0.041, 0.047, 0.052), Vector4(0.212, 0.014, 0.016, 0.018),
]
## Heights a head has points at: closest together over the mouth, nose and eyes.
const ROWS: Array[float] = [
	-0.02, -0.01, 0.0, 0.01, 0.02, 0.03, 0.037, 0.0415, 0.045, 0.0475, 0.051, 0.056, 0.063, 0.07, 0.076, 0.082, 0.09, 0.098,
	0.105, 0.112, 0.119, 0.126, 0.133, 0.142, 0.152, 0.162, 0.172, 0.182, 0.191, 0.199, 0.206, 0.212,
]
const HEAD_SIDES := 34
## Padding this far inside the clothes is not there.
const BARE := -0.009
## How much closer together the points are over the face than at the back.
const FACE_FIRST := 0.45
const EYE := Vector2(0.031, 0.11)
const EYE_WHITE := Color(0.83, 0.81, 0.77, 0.0)
const IRIS := Color(0.12, 0.09, 0.07, 0.0)
const LIP := Color(0.55, 0.26, 0.22)
## Where hair starts, by the angle from the front (radians) and the height there.
const HAIRLINE: Array[Vector2] = [
	Vector2(0.0, 0.17), Vector2(0.6, 0.166), Vector2(1.0, 0.146), Vector2(1.3, 0.112), Vector2(1.5, 0.088),
	Vector2(1.72, 0.12), Vector2(2.05, 0.07), Vector2(2.5, 0.034), Vector2(3.15, 0.026),
]

var shape: BodyShape

## What makes one face not another: how big the nose, jaw, brow and cheeks are, about 1.
var _nose := 1.0
var _jaw := 1.0
var _brow := 1.0
var _cheek := 1.0
## The rings of the trunk drawn last, for what is laid on it.
var _worn: Array[BodyShape.Ring] = []


static func on(skeleton: Skeleton3D) -> BodyParts:
	var parts := BodyParts.new()
	parts.shape = BodyShape.on(skeleton)
	return parts


static func bare(colour: Color) -> Color:
	return Color(colour, 0.0)


# --- Head --------------------------------------------------------------------------------

## A face of skin, seeded, with brows of `hair`.
func head(skin: Color, hair: Color, seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed, "face"])
	_nose = rng.randf_range(0.65, 1.35)
	_jaw = rng.randf_range(0.89, 1.1)
	_brow = rng.randf_range(0.4, 1.7)
	_cheek = rng.randf_range(0.3, 1.8)
	var tone := bare(skin)
	var grid: Array[PackedVector3Array] = []
	var tints: Array[PackedColorArray] = []
	var riding: Array[BodyShape.Ring] = []
	var rest := shape.rest("Head")
	for y in ROWS:
		var row := PackedVector3Array()
		var tint := PackedColorArray()
		for i in HEAD_SIDES:
			var a := _angle(i)
			var at := surface(a, y)
			row.append(rest * at)
			tint.append(_complexion(tone, a, at))
		grid.append(row)
		tints.append(tint)
		riding.append(_neck_shared(y))
	shape.skin(grid, tints, riding, true)
	shape.lid(grid[-1], rest.basis.y, BodyShape.Ring.new("Head", Vector3.ZERO, Vector2.ONE, tone))
	for side: float in [-1.0, 1.0]:
		var eye := Vector3(side * EYE.x, EYE.y, _face_z(side * EYE.x, EYE.y) + 0.0065)
		shape.ball("Head", Vector3(0.0135, 0.0095, 0.0115), eye, EYE_WHITE, 10, 6)
		shape.ball("Head", Vector3(0.0058, 0.0062, 0.003), eye + Vector3(-side * 0.001, 0.0, -0.0098), IRIS, 8, 4)
		_line(side, [Vector2(0.018, 0.1165), Vector2(0.025, 0.1205), Vector2(0.034, 0.1205), Vector2(0.044, 0.114)], Vector2(0.0034, 0.0036), tone.darkened(0.14), 0.0)
		_line(side, [Vector2(0.013, 0.129), Vector2(0.024, 0.1335), Vector2(0.035, 0.134), Vector2(0.046, 0.127)], Vector2(0.0036, 0.0028), bare(hair.darkened(0.2)), -0.001)
		# An ear: its rim, and the hollow in it a shade darker.
		shape.ball("Head", Vector3(0.0085, 0.029, 0.0165), Vector3(side * 0.0765, 0.1, 0.012), tone.darkened(0.04), 10, 6)
		shape.ball("Head", Vector3(0.004, 0.017, 0.009), Vector3(side * 0.0835, 0.103, 0.01), tone.darkened(0.2), 8, 4)


## Hair or a cap: a skin `thick` over the head above the hairline moved by `lower`, or between
## `from` and `to` when they are given. `clumps` is how uneven it is.
func shell(colour: Color, thick: float, clumps: float, lower := 0.0, from := -1.0, to := 1.0) -> void:
	var grid: Array[PackedVector3Array] = []
	var tints: Array[PackedColorArray] = []
	var riding: Array[BodyShape.Ring] = []
	var rest := shape.rest("Head")
	for y in ROWS:
		var row := PackedVector3Array()
		var tint := PackedColorArray()
		for i in HEAD_SIDES:
			var a := _angle(i)
			var at := surface(a, y)
			var edge := from if from >= 0.0 else hairline(absf(a)) + lower
			var grown := smoothstep(edge - 0.004, edge + 0.008, y) * (1.0 - smoothstep(to - 0.006, to + 0.002, y))
			var out := Vector3(at.x, (at.y - 0.09) * (0.9 if y > 0.15 else 0.15), at.z).normalized()
			var lump := clumps * (sin(a * 9.0 + y * 40.0) * 0.6 + sin(a * 21.0 - y * 90.0) * 0.4)
			row.append(rest * (at + out * lerpf(-0.004, thick + lump, grown)))
			tint.append(Color(colour * (1.0 + lump * 14.0), colour.a if grown > 0.0 else -1.0))
		grid.append(row)
		tints.append(tint)
		riding.append(BodyShape.Ring.new("Head", Vector3.ZERO, Vector2.ONE, colour))
	shape.skin(grid, tints, riding, true)
	if to > ROWS[-1]:
		shape.lid(grid[-1], rest.basis.y, riding[-1])


## Hair that falls behind the ears and down the back of the neck.
func long_hair(colour: Color) -> void:
	var tone := bare(colour)
	var rings: Array[BodyShape.Ring] = [
		BodyShape.Ring.new("Head", Vector3(0, 0.15, 0.035), Vector2(0.084, 0.07), tone),
		BodyShape.Ring.new("Head", Vector3(0, 0.1, 0.045), Vector2(0.09, 0.066), tone).folded(0.004),
		BodyShape.Ring.new("Head", Vector3(0, 0.03, 0.058), Vector2(0.091, 0.055), tone).folded(0.005),
		BodyShape.Ring.new("Head", Vector3(0, -0.04, 0.07), Vector2(0.088, 0.043), tone.darkened(0.06)).with("Chest", 0.3).folded(0.006),
		BodyShape.Ring.new("Head", Vector3(0, -0.095, 0.078), Vector2(0.076, 0.03), tone.darkened(0.1)).with("Chest", 0.6).folded(0.005),
		BodyShape.Ring.new("Head", Vector3(0, -0.115, 0.08), Vector2(0.055, 0.018), tone.darkened(0.14)).with("Chest", 0.7),
	]
	shape.sweep(rings, 20, Vector3.ZERO, 3.0)


## How high hair starts at `angle` from the front.
static func hairline(angle: float) -> float:
	for i in range(1, HAIRLINE.size()):
		if angle <= HAIRLINE[i].x:
			var t := inverse_lerp(HAIRLINE[i - 1].x, HAIRLINE[i].x, angle)
			return lerpf(HAIRLINE[i - 1].y, HAIRLINE[i].y, smoothstep(0.0, 1.0, t))
	return HAIRLINE[-1].y


## A point of the head at `angle` round from the face and height `y`, in the Head bone's space.
func surface(angle: float, y: float) -> Vector3:
	var out := _outline(y)
	var jaw := lerpf(_jaw, 1.0, smoothstep(0.03, 0.1, y))
	var c := cos(angle)
	var s := sin(angle)
	var at := Vector3(signf(s) * pow(absf(s), 0.88) * out.y * jaw, y, -c * (out.z if c > 0.0 else out.w))
	if c > 0.0:
		at.z -= _features(at.x, y) * smoothstep(0.0, 0.5, c)
	return at


func _outline(y: float) -> Vector4:
	for i in range(1, SKULL.size()):
		if y <= SKULL[i].x or i == SKULL.size() - 1:
			var before := SKULL[maxi(i - 2, 0)]
			var after := SKULL[mini(i + 1, SKULL.size() - 1)]
			var t := clampf(inverse_lerp(SKULL[i - 1].x, SKULL[i].x, y), 0.0, 1.0)
			return SKULL[i - 1].cubic_interpolate(SKULL[i], before, after, t)
	return SKULL[0]


## How far the face stands out at `x`, `y` from a smooth egg.
func _features(x: float, y: float) -> float:
	var side := absf(x)
	var out := 0.0
	# The nose: a ridge that rises from between the brows to its tip, and its wings.
	var down := clampf((0.128 - y) / 0.05, 0.0, 1.0)
	var under := smoothstep(0.066, 0.078, y)
	out += _nose * (0.003 + 0.019 * down) * under * _hill(x, 0.0075 + 0.004 * down) * smoothstep(0.14, 0.12, y)
	out += _nose * 0.007 * _hill(side - 0.0115, 0.006) * _hill(y - 0.077, 0.006)
	out -= 0.0105 * _hill(side - EYE.x, 0.0145) * _hill(y - EYE.y, 0.0105)
	out += 0.0045 * _brow * _hill(side - 0.029, 0.02) * _hill(y - 0.131, 0.007)
	out += 0.0045 * _cheek * _hill(side - 0.044, 0.014) * _hill(y - 0.085, 0.013)
	out += 0.0048 * _hill(x, 0.016) * _hill(y - 0.0525, 0.0042)
	out += 0.0055 * _hill(x, 0.0145) * _hill(y - 0.0405, 0.0045)
	out -= 0.0035 * _hill(x, 0.02) * _hill(y - 0.047, 0.0022)
	out -= 0.0025 * _hill(x, 0.02) * _hill(y - 0.03, 0.005)
	out += 0.006 * _hill(x, 0.017) * _hill(y - 0.01, 0.01)
	return out


static func _hill(d: float, wide: float) -> float:
	return exp(-d * d / (wide * wide))


func _complexion(tone: Color, angle: float, at: Vector3) -> Color:
	var c := tone
	if cos(angle) <= 0.0:
		return c
	var side := absf(at.x)
	c = c.lerp(bare(tone * Color(1.06, 0.86, 0.82)), 0.5 * _hill(side - 0.042, 0.018) * _hill(at.y - 0.08, 0.016) + 0.45 * _hill(at.x, 0.012) * _hill(at.y - 0.08, 0.01))
	c = c.lerp(tone.darkened(0.3), 0.55 * _hill(side - EYE.x, 0.016) * _hill(at.y - EYE.y, 0.01))
	var lips := smoothstep(0.024, 0.016, side) * smoothstep(0.036, 0.039, at.y) * smoothstep(0.057, 0.054, at.y)
	c = c.lerp(bare(tone.lerp(LIP, 0.45)), lips)
	c = c.lerp(tone.darkened(0.6), 0.85 * smoothstep(0.026, 0.02, side) * _hill(at.y - 0.047, 0.0018))
	return bare(c)


func _face_z(x: float, y: float) -> float:
	var out := _outline(y)
	var s := pow(clampf(absf(x) / out.y, 0.0, 1.0), 1.0 / 0.88)
	return surface(asin(s) * signf(x), y).z


## A thin line on the face through `points` (x from the middle, y), mirrored by `side`.
func _line(side: float, points: Array, half: Vector2, colour: Color, lift: float) -> void:
	var path := PackedVector3Array()
	for p: Vector2 in points:
		path.append(Vector3(side * p.x, p.y, _face_z(side * p.x, p.y) + lift))
	shape.strand("Head", path, [half * 0.6, half, half, half * 0.5], colour, Vector3.UP, 6)


static func _angle(i: int) -> float:
	var t := 2.0 * i / HEAD_SIDES - 1.0
	return PI * (FACE_FIRST * t + (1.0 - FACE_FIRST) * t * t * t)


## Under the chin the skin goes with the neck too.
static func _neck_shared(y: float) -> BodyShape.Ring:
	var ring := BodyShape.Ring.new("Head", Vector3.ZERO, Vector2.ONE, Color.WHITE)
	return ring.with("Chest", 0.5 * smoothstep(0.0, -0.02, y)) if y < 0.0 else ring


# --- Hands -------------------------------------------------------------------------------

## A hand whose palm faces `palm` with its thumb toward `thumb`, both in the hand bone's space
## (+Y runs from the wrist to the fingers). `curl` 0 is flat, 1 a fist round a grip; `off`
## moves it back from what it holds.
func hand(side: String, colour: Color, palm: Vector3, thumb: Vector3, curl: float, off := 0.0) -> void:
	var bone := "Hand_" + side
	var back := -palm * off
	var tone := colour
	var turned := shape.rest(bone).basis * palm
	var rings: Array[BodyShape.Ring] = []
	for step: Array in [[-0.05, 0.02, 0.026], [-0.02, 0.0185, 0.027], [0.005, 0.019, 0.034], [0.035, 0.0185, 0.041], [0.055, 0.0155, 0.041], [0.064, 0.0105, 0.037]]:
		rings.append(BodyShape.Ring.new(bone, back * smoothstep(-0.05, 0.02, float(step[0])) + Vector3(0.0, step[0], 0.0), Vector2(step[1], step[2]), tone).boxy(2.6))
	rings[0].with("LowerArm_" + side, 0.5)
	shape.sweep(rings, 14, turned)
	var lengths: Array[float] = [0.07, 0.078, 0.073, 0.058]
	for f in 4:
		var bend := lerpf(0.18 + f * 0.05, 0.85, curl)
		var more := lerpf(0.32, 1.35, curl)
		var at := back + Vector3(0.0, 0.056, 0.0) + thumb * (0.0315 - f * 0.0208)
		var path := PackedVector3Array([at - Vector3.UP * 0.012])
		var angle := bend * 0.5
		for part: float in [0.0, 0.42, 0.32, 0.2, 0.06]:
			at += (Vector3.UP * cos(angle) + palm * sin(angle)) * lengths[f] * part
			path.append(at)
			angle += more * (1.0 if part > 0.0 else 0.5)
		shape.strand(bone, path, [Vector2(0.0095, 0.0095), Vector2(0.0105, 0.01), Vector2(0.0098, 0.0095), Vector2(0.0088, 0.0085), Vector2(0.0078, 0.0075), Vector2(0.004, 0.004)], tone.darkened(0.03 * (f % 2)), thumb, 8)
	var root := back + thumb * 0.026 + Vector3.UP * -0.008
	var reach := lerpf(0.012, 0.034, curl)
	shape.strand(bone, PackedVector3Array([
		root, root + thumb * 0.014 + Vector3.UP * 0.022 + palm * reach * 0.35, root + thumb * 0.018 + Vector3.UP * 0.046 + palm * reach * 0.8,
		root + thumb * 0.014 + Vector3.UP * 0.066 + palm * reach * 1.1, root + thumb * 0.012 + Vector3.UP * 0.072 + palm * reach * 1.15,
	]), [Vector2(0.0135, 0.0135), Vector2(0.0125, 0.012), Vector2(0.0108, 0.0105), Vector2(0.009, 0.0085), Vector2(0.004, 0.004)], tone, palm, 8)


## A sleeve from over the shoulder to `cuff` (metres down the forearm); `wide` scales it.
func sleeve(side: String, colour: Color, wide: float, folds: float, cuff := 0.295, widest := 0.2) -> void:
	var up := "UpperArm_" + side
	var low := "LowerArm_" + side
	var r := func(a: float, b: float) -> Vector2: return Vector2(minf(a * wide, widest - folds), minf(b * wide, widest - folds))
	# It starts as a ball round the joint, the same from wherever the arm points, so the arm has
	# its shoulder with it when it comes off.
	var rings: Array[BodyShape.Ring] = []
	for a: float in [-1.35, -1.05, -0.7, -0.35, 0.0]:
		rings.append(BodyShape.Ring.new(up, Vector3(0, sin(a) * SHOULDER, 0), r.call(cos(a) * SHOULDER, cos(a) * SHOULDER), colour))
	rings.append_array([
		BodyShape.Ring.new(up, Vector3(0, 0.055, 0), r.call(0.0565, 0.058), colour).folded(folds * 0.4),
		BodyShape.Ring.new(up, Vector3(0, 0.1, 0), r.call(0.057, 0.059), colour).folded(folds * 0.5),
		BodyShape.Ring.new(up, Vector3(0, 0.15, 0), r.call(0.054, 0.056), colour).folded(folds * 0.6),
		BodyShape.Ring.new(up, Vector3(0, 0.195, 0), r.call(0.051, 0.054), colour).folded(folds * 0.8),
		BodyShape.Ring.new(up, Vector3(0, 0.232, 0), r.call(0.05, 0.053), colour).folded(folds),
		BodyShape.Ring.new(up, Vector3(0, 0.264, 0), r.call(0.0495, 0.052), colour).with(low, 0.15).folded(folds * 0.7),
		BodyShape.Ring.new(up, Vector3(0, 0.298, 0), r.call(0.05, 0.051), colour).with(low, 0.45),
		BodyShape.Ring.new(low, Vector3(0, 0.036, 0), r.call(0.0495, 0.051), colour).with(up, 0.18).folded(folds * 0.7),
		BodyShape.Ring.new(low, Vector3(0, 0.07, 0), r.call(0.048, 0.05), colour).folded(folds),
	] as Array[BodyShape.Ring])
	var y := 0.11
	while y < cuff - 0.03:
		var t := y / FOREARM
		rings.append(BodyShape.Ring.new(low, Vector3(0, y, 0), r.call(lerpf(0.05, 0.036, t), lerpf(0.052, 0.039, t)), colour).folded(folds * lerpf(0.9, 0.5, t)))
		y += 0.04
	rings.append(BodyShape.Ring.new(low, Vector3(0, cuff - 0.024, 0), r.call(0.0375, 0.04), colour))
	rings.append(BodyShape.Ring.new(low, Vector3(0, cuff - 0.022, 0), r.call(0.04, 0.0425), colour.darkened(0.12)))
	rings.append(BodyShape.Ring.new(low, Vector3(0, cuff, 0), r.call(0.0395, 0.042), colour.darkened(0.12)))
	rings.append(BodyShape.Ring.new(low, Vector3(0, cuff + 0.002, 0), r.call(0.033, 0.035), colour.darkened(0.3)))
	shape.sweep(rings, 18, Vector3.ZERO, 1.0 if side == "R" else 4.0)


# --- Legs --------------------------------------------------------------------------------

## A trouser leg from inside the hips to `hem` (metres under the knee, below zero).
func leg(side: String, colour: Color, wide: float, folds: float, hem: float, ankle := 0.053) -> void:
	var up := "UpperLeg_" + side
	var low := "LowerLeg_" + side
	var out := -1.0 if side == "L" else 1.0
	var w := func(a: float, b: float) -> Vector2: return Vector2(a, b) * wide
	var rings: Array[BodyShape.Ring] = [
		BodyShape.Ring.new(up, Vector3(out * -0.022, 0.075, 0), w.call(0.07, 0.085), colour).with("Hips", 0.8),
		BodyShape.Ring.new(up, Vector3(out * -0.018, 0.03, 0.002), w.call(0.077, 0.096), colour).with("Hips", 0.55),
		BodyShape.Ring.new(up, Vector3(out * -0.014, -0.02, 0.003), w.call(0.083, 0.1), colour).with("Hips", 0.28),
		BodyShape.Ring.new(up, Vector3(out * -0.006, -0.065, 0.002), w.call(0.085, 0.099), colour).with("Hips", 0.08).folded(folds * 0.4),
		BodyShape.Ring.new(up, Vector3(0, -0.12, 0), w.call(0.084, 0.095), colour).folded(folds * 0.6),
		BodyShape.Ring.new(up, Vector3(0, -0.18, -0.002), w.call(0.08, 0.089), colour).folded(folds * 0.5),
		BodyShape.Ring.new(up, Vector3(0, -0.24, -0.003), w.call(0.075, 0.082), colour).folded(folds * 0.5),
		BodyShape.Ring.new(up, Vector3(0, -0.3, -0.004), w.call(0.069, 0.075), colour).folded(folds * 0.6),
		BodyShape.Ring.new(up, Vector3(0, -0.345, -0.005), w.call(0.065, 0.07), colour).folded(folds * 0.8),
		BodyShape.Ring.new(up, Vector3(0, -0.382, -0.006), w.call(0.063, 0.068), colour).with(low, 0.18).folded(folds),
		BodyShape.Ring.new(up, Vector3(0, -0.413, -0.007), w.call(0.062, 0.068), colour).with(low, 0.4).folded(folds * 0.8),
		BodyShape.Ring.new(low, Vector3(0, -0.01, -0.006), w.call(0.061, 0.067), colour).with(up, 0.38).folded(folds * 0.8),
		BodyShape.Ring.new(low, Vector3(0, -0.04, -0.002), w.call(0.06, 0.066), colour).with(up, 0.15).folded(folds),
	]
	var y := -0.08
	while y > hem + 0.035:
		var t := clampf(-y / 0.45, 0.0, 1.0)
		var calf := 0.006 * sin(clampf(t * 1.6, 0.0, 1.0) * PI)
		rings.append(BodyShape.Ring.new(low, Vector3(0, y, 0.005 * sin(t * PI)), w.call(lerpf(0.062, ankle, t) + calf * 0.5, lerpf(0.067, ankle + 0.004, t) + calf), colour).folded(folds * lerpf(0.5, 1.0, t)))
		y -= 0.042
	rings.append(BodyShape.Ring.new(low, Vector3(0, hem + 0.022, 0), w.call(ankle + 0.002, ankle + 0.007), colour).folded(folds))
	rings.append(BodyShape.Ring.new(low, Vector3(0, hem, 0), w.call(ankle + 0.001, ankle + 0.006), colour.darkened(0.1)))
	rings.append(BodyShape.Ring.new(low, Vector3(0, hem - 0.002, 0), w.call(ankle * 0.8, ankle * 0.88), colour.darkened(0.4)))
	shape.sweep(rings, 18, Vector3.ZERO, 2.0 if side == "R" else 5.0)


## A shoe, or a boot when `shaft` (metres it reaches up the shin over the ankle) is high.
func shoe(side: String, colour: Color, sole: Color, shaft: float, laces: Color) -> void:
	var low := "LowerLeg_" + side
	var sole_bone := "Foot_" + side
	var floor_y := ANKLE - SHIN
	var foot: Array[BodyShape.Ring] = []
	for step: Array in [
		[0.074, 0.036, 0.022, 0.02], [0.066, 0.042, 0.034, 0.034], [0.045, 0.047, 0.04, 0.043], [0.01, 0.05, 0.041, 0.047],
		[-0.03, 0.048, 0.041, 0.045], [-0.07, 0.041, 0.044, 0.036], [-0.105, 0.035, 0.0465, 0.029], [-0.14, 0.031, 0.044, 0.024],
		[-0.165, 0.028, 0.035, 0.019], [-0.177, 0.024, 0.02, 0.011],
	]:
		foot.append(BodyShape.Ring.new(sole_bone, Vector3(0, floor_y + 0.014 + float(step[1]) * 0.86, step[0]), Vector2(step[2], step[3]), colour).boxy(2.5))
	shape.sweep(foot, 16, Vector3.RIGHT)
	var under: Array[BodyShape.Ring] = []
	for step: Array in [[0.08, 0.026], [0.07, 0.037], [0.04, 0.043], [-0.01, 0.042], [-0.06, 0.045], [-0.105, 0.0495], [-0.145, 0.046], [-0.172, 0.036], [-0.185, 0.02]]:
		under.append(BodyShape.Ring.new(sole_bone, Vector3(0, floor_y + 0.0125, step[0]), Vector2(step[1], 0.0125), sole).boxy(5.0))
	shape.sweep(under, 12, Vector3.RIGHT)
	var top := -SHIN + 0.085 + shaft
	var ankle: Array[BodyShape.Ring] = [
		BodyShape.Ring.new(sole_bone, Vector3(0, floor_y + 0.04, 0.014), Vector2(0.039, 0.05), colour),
		BodyShape.Ring.new(sole_bone, Vector3(0, floor_y + 0.066, 0.012), Vector2(0.041, 0.051), colour).with(low, 0.25),
		BodyShape.Ring.new(low, Vector3(0, -ANKLE + 0.012, 0.008), Vector2(0.042, 0.05), colour).with(sole_bone, 0.35),
		BodyShape.Ring.new(low, Vector3(0, lerpf(-ANKLE + 0.012, top, 0.5), 0.006), Vector2(0.044, 0.049), colour).folded(0.002),
		BodyShape.Ring.new(low, Vector3(0, top - 0.012, 0.004), Vector2(0.046, 0.051), colour),
		BodyShape.Ring.new(low, Vector3(0, top - 0.01, 0.004), Vector2(0.0485, 0.0535), colour.darkened(0.15)),
		BodyShape.Ring.new(low, Vector3(0, top, 0.004), Vector2(0.048, 0.053), colour.darkened(0.15)),
	]
	shape.sweep(ankle, 16)
	for i in 4:
		var z := -0.036 - i * 0.02
		var y := floor_y + 0.0925 - i * 0.0085
		shape.strand(sole_bone, PackedVector3Array([Vector3(-0.022, y - 0.007, z), Vector3(0, y, z), Vector3(0.022, y - 0.007, z)]), [Vector2(0.0028, 0.0028)], laces, Vector3.FORWARD, 6)


# --- Trunk -------------------------------------------------------------------------------

## The hips of a pair of trousers, up to the belt.
func seat(colour: Color, wide: float, folds: float) -> void:
	shape.sweep([
		BodyShape.Ring.new("Hips", Vector3(0, -0.145, 0.0), Vector2(0.06, 0.05) * wide, colour).boxy(2.4),
		BodyShape.Ring.new("Hips", Vector3(0, -0.125, 0.0), Vector2(0.115, 0.08) * wide, colour).boxy(2.4),
		BodyShape.Ring.new("Hips", Vector3(0, -0.085, 0.004), Vector2(0.155, 0.102) * wide, colour).boxy(2.4).folded(folds),
		BodyShape.Ring.new("Hips", Vector3(0, -0.035, 0.006), Vector2(0.166, 0.11) * wide, colour).boxy(2.4).folded(folds * 0.6),
		BodyShape.Ring.new("Hips", Vector3(0, 0.02, 0.003), Vector2(0.162, 0.106) * wide, colour).boxy(2.4),
		BodyShape.Ring.new("Hips", Vector3(0, 0.07, 0.0), Vector2(0.153, 0.1) * wide, colour).boxy(2.4).with("Spine", 0.2),
		BodyShape.Ring.new("Hips", Vector3(0, 0.1, 0.0), Vector2(0.14, 0.09) * wide, colour).boxy(2.4).with("Spine", 0.4),
	] as Array[BodyShape.Ring], 24)


## What is worn on the trunk, from `hem` (metres from the Hips bone) over the shoulders to the
## base of the neck. `chest` and `waist` widen it there; `quilt` is how far padded rows bulge,
## `sleeves` the colour of the shoulders when they are not the trunk's.
func trunk(colour: Color, chest: float, waist: float, folds: float, hem: float, quilt := 0.0, sleeves := Color.TRANSPARENT) -> void:
	var rings: Array[BodyShape.Ring] = [
		BodyShape.Ring.new("Hips", Vector3(0, hem, 0), Vector2(0.163, 0.109) * waist, colour.darkened(0.12)).boxy(2.5),
		BodyShape.Ring.new("Hips", Vector3(0, hem + 0.018, 0), Vector2(0.165, 0.111) * waist, colour.darkened(0.12)).boxy(2.5),
		BodyShape.Ring.new("Hips", Vector3(0, hem + 0.02, 0), Vector2(0.164, 0.11) * waist, colour).boxy(2.5).folded(folds * 0.5),
	]
	var y := hem + 0.055
	while y < 0.075:
		rings.append(BodyShape.Ring.new("Hips", Vector3(0, y, 0), Vector2(0.162, 0.108) * waist, colour).boxy(2.5).with("Spine", 0.4 * smoothstep(-0.02, 0.09, y)).folded(folds))
		y += 0.04
	rings.append_array([
		BodyShape.Ring.new("Spine", Vector3(0, -0.005, 0), Vector2(0.153, 0.103) * waist, colour).boxy(2.5).with("Hips", 0.4).folded(folds),
		BodyShape.Ring.new("Spine", Vector3(0, 0.035, 0), Vector2(0.15, 0.101) * waist, colour).boxy(2.5).with("Hips", 0.18).folded(folds),
		BodyShape.Ring.new("Spine", Vector3(0, 0.075, 0), Vector2(0.152, 0.102) * lerpf(waist, chest, 0.35), colour).boxy(2.5).folded(folds),
		BodyShape.Ring.new("Spine", Vector3(0, 0.115, 0), Vector2(0.158, 0.105) * lerpf(waist, chest, 0.6), colour).boxy(2.5).with("Chest", 0.15).folded(folds * 0.8),
		BodyShape.Ring.new("Spine", Vector3(0, 0.155, 0), Vector2(0.165, 0.109) * lerpf(waist, chest, 0.8), colour).boxy(2.5).with("Chest", 0.35).folded(folds * 0.6),
		BodyShape.Ring.new("Chest", Vector3(0, -0.005, 0), Vector2(0.171, 0.113) * chest, colour).boxy(2.5).with("Spine", 0.35).folded(folds * 0.4),
		BodyShape.Ring.new("Chest", Vector3(0, 0.04, -0.002), Vector2(0.176, 0.116) * chest, colour).boxy(2.5).with("Spine", 0.12).folded(folds * 0.3),
		BodyShape.Ring.new("Chest", Vector3(0, 0.085, -0.002), Vector2(0.179, 0.115) * chest, colour).boxy(2.5).folded(folds * 0.3),
		BodyShape.Ring.new("Chest", Vector3(0, 0.12, 0.0), Vector2(0.18, 0.108) * chest, colour).boxy(2.4).folded(folds * 0.3),
		BodyShape.Ring.new("Chest", Vector3(0, 0.153, 0.003), Vector2(0.178, 0.099) * chest, colour).boxy(2.3),
		BodyShape.Ring.new("Chest", Vector3(0, 0.18, 0.006), Vector2(0.165, 0.086) * lerpf(chest, 1.0, 0.4), colour).boxy(2.2),
		BodyShape.Ring.new("Chest", Vector3(0, 0.2, 0.008), Vector2(0.138, 0.075), colour).boxy(2.1),
		BodyShape.Ring.new("Chest", Vector3(0, 0.216, 0.009), Vector2(0.102, 0.066), colour),
		BodyShape.Ring.new("Chest", Vector3(0, 0.23, 0.01), Vector2(0.07, 0.06), colour),
	] as Array[BodyShape.Ring])
	if quilt > 0.0:
		rings = _quilted(rings, quilt)
	_worn = rings.duplicate()
	rings.push_front(BodyShape.Ring.new("Hips", Vector3(0, hem + 0.004, 0), Vector2(0.15, 0.098) * waist, colour.darkened(0.45)).boxy(2.5))
	shape.sweep(rings, 28)
	_shoulders(colour if sleeves == Color.TRANSPARENT else sleeves, lerpf(1.0, chest, 0.4))


## The shoulders grow out of the trunk and end in a ball round the joint, which the sleeve comes
## out of whichever way the arm points.
func _shoulders(colour: Color, wide: float) -> void:
	var into_chest := shape.rest("Chest").affine_inverse()
	for side: String in ["L", "R"]:
		var joint := into_chest * shape.rest("UpperArm_" + side).origin
		var out := signf(joint.x)
		var inside := Vector3(out * 0.06, 0.11, 0.0)
		var rings: Array[BodyShape.Ring] = []
		for step: Vector3 in [Vector3(0.0, 0.056, 0.0), Vector3(0.25, 0.07, 0.0), Vector3(0.5, 0.068, 0.2), Vector3(0.75, 0.062, 0.55), Vector3(1.0, SHOULDER, 0.9)]:
			rings.append(BodyShape.Ring.new("Chest", inside.lerp(joint + Vector3.DOWN * 0.004, step.x), Vector2(step.y, step.y * 0.97) * wide, colour).with("Shoulders", step.z))
		for a: float in [0.35, 0.7, 1.05, 1.35]:
			rings.append(BodyShape.Ring.new("Chest", joint + Vector3(out * sin(a) * SHOULDER, -0.004, 0.0), Vector2.ONE * SHOULDER * cos(a) * wide, colour).with("Shoulders", 0.9))
		shape.sweep(rings, 18, Vector3.BACK)


## The same rings closer together, bulging in rows between the seams.
static func _quilted(rings: Array[BodyShape.Ring], bulge: float) -> Array[BodyShape.Ring]:
	const ROW := 0.078
	const STEPS := 3
	var out: Array[BodyShape.Ring] = [rings[0], rings[1], rings[2]]
	var along := 0.0
	for k in range(3, rings.size()):
		var from := rings[k - 1]
		var to := rings[k]
		var gap := 0.04 if from.bone != to.bone else absf(to.at.y - from.at.y)
		for step in STEPS:
			var t := (step + 1.0) / STEPS
			var ring := BodyShape.Ring.new(to.bone, to.at - Vector3.UP * gap * (1.0 - t), from.half.lerp(to.half, t), to.colour).boxy(to.square).with(to.other, to.share)
			along += gap / STEPS
			var puff := sqrt(absf(sin(along / ROW * PI)))
			if k < rings.size() - 3:
				ring.half += Vector2.ONE * bulge * (puff - 0.4)
				ring.colour = Color(ring.colour * lerpf(0.72, 1.05, puff), ring.colour.a)
			out.append(ring)
	return out


## The trunk's ring at `height` (metres over the ground, as the body rests), between the two
## nearest: what lies on the clothes is placed with it and moves with the same bones.
func _worn_at(height: float) -> BodyShape.Ring:
	for k in range(1, _worn.size()):
		var a := shape.rest(_worn[k - 1].bone) * _worn[k - 1].at
		var b := shape.rest(_worn[k].bone) * _worn[k].at
		if height <= b.y or k == _worn.size() - 1:
			var t := clampf(inverse_lerp(a.y, b.y, height), 0.0, 1.0)
			var near := _worn[k] if t > 0.5 else _worn[k - 1]
			var at := a.lerp(b, t)
			at.y = height
			return BodyShape.Ring.new(near.bone, shape.rest(near.bone).affine_inverse() * at, _worn[k - 1].half.lerp(_worn[k].half, t), near.colour).boxy(near.square).with(near.other, near.share).folded(maxf(_worn[k - 1].folds, _worn[k].folds))
	return _worn[-1]


## Padding over the clothes, a loop of `sides` points at each of `heights` (metres over the
## ground). `thick` takes a point on the clothes and gives how far the padding stands off it
## there; under `BARE` there is none. `tint` takes the same point and gives its colour, and
## `inside` how many metres it is inside the padding's outline: points just outside are moved
## onto it, so its edge is a line and not steps. With `lined` it can be seen from inside too, for
## when nobody is in it.
func padding(heights: PackedFloat32Array, sides: int, thick: Callable, tint: Callable, inside: Callable, lined := false) -> void:
	var clothes: Array[PackedVector3Array] = []
	var riding: Array[BodyShape.Ring] = []
	for height in heights:
		var ring := _worn_at(height)
		var middle := shape.rest(ring.bone) * ring.at
		var row := PackedVector3Array()
		for i in sides:
			var a := TAU * i / sides
			var power := 2.0 / ring.square
			row.append(middle + Vector3(signf(cos(a)) * pow(absf(cos(a)), power) * ring.half.x, 0.0, signf(sin(a)) * pow(absf(sin(a)), power) * ring.half.y))
		clothes.append(row)
		riding.append(ring)
	var grid: Array[PackedVector3Array] = []
	var tints: Array[PackedColorArray] = []
	for k in clothes.size():
		var up := clothes[mini(k + 1, clothes.size() - 1)]
		var down := clothes[maxi(k - 1, 0)]
		var row := PackedVector3Array()
		var colours := PackedColorArray()
		for i in sides:
			var out := (up[i] - down[i]).cross(clothes[k][(i + 1) % sides] - clothes[k][(i + sides - 1) % sides]).normalized()
			var at := _onto_edge(clothes[k][i], out, inside)
			var off := float(thick.call(at))
			row.append(at + out * off)
			var colour: Color = tint.call(at)
			colours.append(Color(colour, 0.0 if off > BARE else -1.0))
		grid.append(row)
		tints.append(colours)
	shape.skin(grid, tints, riding, true, true)
	if lined:
		for row in tints:
			for i in row.size():
				row[i] = Color(row[i].darkened(0.35), row[i].a)
		shape.skin(grid, tints, riding, false, true)


## `at` moved along the clothes (which face `out`) onto the outline when it is close to it.
static func _onto_edge(at: Vector3, out: Vector3, inside: Callable) -> Vector3:
	const NEAR := 0.022
	# From inside too, or the edge weaves in and out between the points either side of it.
	const JUST_IN := 0.006
	const STEP := 0.001
	var short := float(inside.call(at))
	if short > JUST_IN or short < -NEAR:
		return at
	var uphill := Vector3(float(inside.call(at + Vector3.RIGHT * STEP)) - short, float(inside.call(at + Vector3.UP * STEP)) - short, 0.0) / STEP
	uphill -= out * uphill.dot(out)
	var steep := uphill.length_squared()
	return at if steep < 0.05 else at + (uphill * -short / steep).limit_length(NEAR)


## A stiff plate over the clothes between two heights, `half` a Callable that takes a height and
## gives how far it reaches sideways. It bends round the trunk and stands from `base` metres off
## the clothes to `base + thick`, with a rounded edge; `tint` takes a height and gives its colour.
func plate(from: float, to: float, half: Callable, base: float, thick: float, tint: Callable, behind := false) -> void:
	const ACROSS := 14
	const ROW := 0.009
	const RIM: Array[Vector2] = [Vector2(0.0, 0.0), Vector2(0.002, 0.65), Vector2(0.007, 1.0)]
	var heights: Array[Vector2] = []
	for step in RIM:
		heights.append(Vector2(from + step.x, step.y))
	var y := from + RIM[-1].x + ROW
	while y < to - RIM[-1].x - ROW * 0.5:
		heights.append(Vector2(y, 1.0))
		y += ROW
	for k in range(RIM.size() - 1, -1, -1):
		heights.append(Vector2(to - RIM[k].x, RIM[k].y))
	var grid: Array[PackedVector3Array] = []
	var tints: Array[PackedColorArray] = []
	var riding: Array[BodyShape.Ring] = []
	for height in heights:
		var ring := _worn_at(height.x)
		var middle := shape.rest(ring.bone) * ring.at
		var reach := float(half.call(height.x))
		var across: Array[Vector2] = []
		for step in RIM:
			across.append(Vector2(-reach + step.x, step.y))
		for i in range(1, ACROSS):
			across.append(Vector2(lerpf(-reach + RIM[-1].x, reach - RIM[-1].x, i / float(ACROSS)), 1.0))
		for k in range(RIM.size() - 1, -1, -1):
			across.append(Vector2(reach - RIM[k].x, RIM[k].y))
		var row := PackedVector3Array()
		var colours := PackedColorArray()
		var colour: Color = tint.call(height.x)
		for spot in across:
			var x := -spot.x if behind else spot.x
			var out := ring.half + Vector2.ONE * (base + thick * minf(height.y, spot.y) + ring.folds)
			var z := out.y * pow(1.0 - pow(minf(absf(x) / out.x, 0.98), ring.square), 1.0 / ring.square)
			row.append(middle + Vector3(x, 0.0, z if behind else -z))
			colours.append(Color(colour.darkened(0.25 * (1.0 - minf(height.y, spot.y))), 0.0))
		grid.append(row)
		tints.append(colours)
		riding.append(ring)
	shape.sheet(grid, tints, riding)


## A flat strip lying on the clothes through `points` (x from the middle, height over the
## ground), `half` its half width at each point; on the back when `behind`.
func strip(points: PackedVector2Array, half: PackedFloat32Array, colour: Color, thick := 0.004, behind := false) -> void:
	var rings: Array[BodyShape.Ring] = []
	for i in points.size():
		rings.append(_laid(points[i].x, points[i].y, Vector2(half[mini(i, half.size() - 1)], thick), colour, behind))
	shape.sweep(rings, 8, Vector3.RIGHT)


## A strap `half` wide over the shoulder at `x`, from `front` metres over the ground in front to
## `back` behind.
func strap(x: float, half: float, front: float, back: float, colour: Color, thick := 0.005) -> void:
	const TOP := 1.47
	const STEPS := 6
	var rings: Array[BodyShape.Ring] = []
	for k in STEPS + 1:
		rings.append(_laid(x, lerpf(front, TOP, k / float(STEPS)), Vector2(half, thick), colour, false))
	var before := rings[-1].at
	var over := _laid(x, TOP, Vector2(half, thick), colour, true)
	var ridge := TOP
	while ridge < 1.53 and _worn_at(ridge).half.x > absf(x) + half * 0.5:
		ridge += 0.004
	var rise := ridge - TOP + thick
	for t: float in [0.12, 0.3, 0.5, 0.7, 0.88]:
		rings.append(BodyShape.Ring.new("Chest", before.lerp(over.at, t) + Vector3.UP * rise * sqrt(sin(t * PI)), Vector2(half, thick), colour).boxy(4.0))
	for k in STEPS + 1:
		rings.append(_laid(x, lerpf(TOP, back, k / float(STEPS)), Vector2(half, thick), colour, true))
	shape.sweep(rings, 8, Vector3.RIGHT)


## A band round the clothes at `height`, `high` metres high, standing `out` off them.
func hoop(height: float, high: float, colour: Color, out := 0.004) -> void:
	var rings: Array[BodyShape.Ring] = []
	for step: Vector2 in [Vector2(-0.5, 0.2), Vector2(-0.45, 1.0), Vector2(0.45, 1.0), Vector2(0.5, 0.2)]:
		var ring := _worn_at(height + high * step.x)
		ring.half += Vector2.ONE * (out * step.y + ring.folds)
		ring.folds = 0.0
		ring.colour = colour
		rings.append(ring)
	shape.sweep(rings, 28)


func _laid(x: float, height: float, half: Vector2, colour: Color, behind: bool) -> BodyShape.Ring:
	var ring := _worn_at(height)
	var part := 1.0 - pow(minf(absf(x) / ring.half.x, 0.98), ring.square)
	# Over the ridges of the folds, not through them.
	var out := ring.half.y * pow(part, 1.0 / ring.square) + ring.folds + half.y * 0.5
	var at := ring.at + Vector3(x, 0.0, out if behind else -out)
	return BodyShape.Ring.new(ring.bone, at, half, colour).boxy(4.0).with(ring.other, ring.share)


## The neck, from inside the collar up under the chin.
func neck(skin: Color) -> void:
	var tone := bare(skin)
	shape.sweep([
		BodyShape.Ring.new("Chest", Vector3(0, 0.18, 0.01), Vector2(0.07, 0.062), tone),
		BodyShape.Ring.new("Chest", Vector3(0, 0.215, 0.012), Vector2(0.057, 0.056), tone),
		BodyShape.Ring.new("Chest", Vector3(0, 0.245, 0.012), Vector2(0.051, 0.053), tone).with("Head", 0.3),
		BodyShape.Ring.new("Chest", Vector3(0, 0.28, 0.01), Vector2(0.05, 0.053), tone.darkened(0.06)).with("Head", 0.65),
		BodyShape.Ring.new("Head", Vector3(0, 0.045, 0.012), Vector2(0.048, 0.05), tone.darkened(0.06)),
	] as Array[BodyShape.Ring], 16)


## A collar standing round the neck, from `from` to `to` in the Chest bone's space.
func collar(colour: Color, half: Vector2, from: float, to: float) -> void:
	shape.sweep([
		BodyShape.Ring.new("Chest", Vector3(0, from, 0.008), half * 1.06, colour),
		BodyShape.Ring.new("Chest", Vector3(0, lerpf(from, to, 0.5), 0.009), half * 1.02, colour),
		BodyShape.Ring.new("Chest", Vector3(0, to - 0.004, 0.01), half, colour),
		BodyShape.Ring.new("Chest", Vector3(0, to, 0.01), half * 0.95, colour.darkened(0.08)),
		BodyShape.Ring.new("Chest", Vector3(0, to - 0.012, 0.01), half * 0.84, colour.darkened(0.3)),
	] as Array[BodyShape.Ring], 18)


## A belt or band round the trunk at `y` on `bone`, `high` metres high.
func band(bone: String, colour: Color, half: Vector2, y: float, high: float, square := 2.5, sides := 28) -> void:
	shape.sweep([
		BodyShape.Ring.new(bone, Vector3(0, y - high / 2.0, 0), half * 0.96, colour).boxy(square),
		BodyShape.Ring.new(bone, Vector3(0, y - high / 2.0 + 0.003, 0), half, colour).boxy(square),
		BodyShape.Ring.new(bone, Vector3(0, y + high / 2.0 - 0.003, 0), half, colour).boxy(square),
		BodyShape.Ring.new(bone, Vector3(0, y + high / 2.0, 0), half * 0.96, colour).boxy(square),
	] as Array[BodyShape.Ring], sides)
