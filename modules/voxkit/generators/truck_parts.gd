class_name TruckParts
extends RefCounted
## The lorry that takes a squad out (docs/decisions/0035): a narrow bonnet between round wings, a
## steel cab, and a bed with benches under canvas on hoops. The same kind of parts as the
## pickup's (CarParts): each closed on its inside, on its own, measured from where it hangs.
##
## Local frame: nose towards +Z, the driver's side (left) at +X, y up from the ground the tyres
## stand on.

const NAMES: Array[StringName] = [&"Chassis", &"Cab", &"Bonnet", &"WingLeft", &"WingRight", &"DoorLeft", &"DoorRight", &"Bumper", &"HeadlightLeft", &"HeadlightRight", &"Bed", &"Tailgate", &"Canvas"]

## Half its width and length, metres, and where the axles are.
const HALF_WIDE := 1.1
const NOSE := 2.98
const TAIL := -3.0
const FRONT_AXLE := 1.95
const REAR_AXLE := -1.75
const WHEEL_X := 0.9
const WHEEL := 0.48
const TYRE := 0.32
## The cab from its back wall to its windscreen, and how high it stands.
const CAB_BACK := 0.42
const CAB_FRONT := 1.42
const CAB_HALF := 1.0
const SKIRT := 0.84
const BELT := 1.5
const ROOF := 2.2
## The bed's boards, the top of its sides and where it ends.
const BED := 1.1
const RAVE := 1.55
const BED_FRONT := 0.1
const BED_BACK := -2.95
const CANVAS_TOP := 2.66
const SIDE_THICK := 0.045
const RAIL := 0.78
const GAP := 0.009
const TAILGATE := HALF_WIDE * 2.0 - 0.1
## How high the bar under the tail is, clear of the tailgate when it hangs.
const TAIL_BAR := 0.53

const FRAME := Color(0.085, 0.085, 0.09)
const TRIM := Color(0.055, 0.055, 0.06)
const INSIDE := Color(0.2, 0.21, 0.17)
const SEAT := Color(0.2, 0.18, 0.14)
const PLANK := Color(0.44, 0.35, 0.24)
const LENS := Color(0.7, 0.72, 0.68)
const RED := Color(0.62, 0.05, 0.04)
const AMBER := Color(0.85, 0.42, 0.05)
const CLOTH := Color(0.43, 0.41, 0.29)
const ROPE := Color(0.6, 0.53, 0.38)
const MARKING := Color(0.86, 0.85, 0.78)
const GLASS := Color(0.12, 0.16, 0.16)
const HOOPS: Array[float] = [-2.88, -1.9, -0.92, 0.04]
## The canvas from the middle of the roof down one side, as (x, y).
const OVER: Array[Vector2] = [Vector2(0.0, CANVAS_TOP), Vector2(0.36, 2.64), Vector2(0.67, 2.57), Vector2(0.88, 2.44), Vector2(1.02, 2.25), Vector2(1.09, 2.02), Vector2(1.115, 1.72), Vector2(1.12, 1.42)]
## Mends in the canvas: how far from the middle of the roof (left is above 0) and z.
const PATCHES: Array[Rect2] = [Rect2(0.95, -1.62, 0.3, 0.36), Rect2(0.5, -0.62, 0.22, 0.26), Rect2(-1.35, -2.5, 0.34, 0.3), Rect2(-0.8, -0.7, 0.24, 0.42)]
## How far the canvas hangs in between two hoops, metres.
const SLACK := 0.045
## The canvas lies flat against the bed's side over this much of its foot.
const LASHED := 0.2
## The round of a wing over its wheel.
const WING := 0.66
const WING_IN := 0.56
const WING_FROM := 0.12
const WING_TO := 2.72
## Seven strokes make a digit: across the top, the middle and the foot, then the uprights.
const STROKES := {0: "TFABCD", 1: "BC", 2: "TBMAF", 3: "TBMCF", 4: "DBMC", 5: "TDMCF", 6: "TDMACF", 7: "TBC", 8: "TMFABCD", 9: "TDBMCF"}

var paint: Color
var cloth: Color
var number := 7
var lit := false

var _glass := PanelMesh.new()
var _arc := PackedFloat32Array()


## The body's parts, [{name, origin, solid, glass}], without wheels.
static func build(values: Dictionary) -> Array[Dictionary]:
	return TruckParts.new(values).parts()


func _init(values: Dictionary) -> void:
	paint = VoxTruck.PAINT[int(values["paint"])]
	cloth = CLOTH
	number = int(values["number"])
	lit = int(values["lamps"]) == 1
	_arc.append(0.0)
	for i in range(1, OVER.size()):
		_arc.append(_arc[i - 1] + OVER[i].distance_to(OVER[i - 1]))


func parts() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	_part(out, &"Chassis", Vector3.ZERO, _chassis)
	_part(out, &"Cab", Vector3.ZERO, _cab)
	_part(out, &"Bonnet", Vector3(0.0, 1.42, CAB_FRONT), _bonnet)
	for side: int in [1, -1]:
		_part(out, &"WingLeft" if side > 0 else &"WingRight", Vector3(side * WING_IN, WHEEL, FRONT_AXLE), _wing.bind(side))
	for side: int in [1, -1]:
		_part(out, &"DoorLeft" if side > 0 else &"DoorRight", Vector3(side * CAB_HALF, 1.2, CAB_FRONT - 0.1), _door.bind(side))
	_part(out, &"Bumper", Vector3(0.0, RAIL, NOSE), _bumper)
	for side: int in [1, -1]:
		_part(out, &"HeadlightLeft" if side > 0 else &"HeadlightRight", headlight_at(side), _headlight.bind(side))
	_part(out, &"Bed", Vector3(0.0, BED, 0.0), _bed)
	_part(out, &"Tailgate", Vector3(0.0, BED, BED_BACK), _tailgate)
	_part(out, &"Canvas", Vector3(0.0, RAVE, 0.0), _canvas)
	return out


func _part(out: Array[Dictionary], part_name: StringName, origin: Vector3, make: Callable) -> void:
	var solid := PanelMesh.new()
	_glass = PanelMesh.new()
	_glass.use(PanelMesh.GLASS, GLASS)
	make.call(solid)
	out.append({"name": part_name, "origin": origin, "solid": solid, "glass": _glass})


# --- Under it ----------------------------------------------------------------------------


func _chassis(m: PanelMesh) -> void:
	m.use(PanelMesh.DARK_METAL, FRAME)
	for side: int in [1, -1]:
		m.box(Vector3(side * 0.42, RAIL, (NOSE + TAIL) / 2.0), Vector3(0.08, 0.16, NOSE - TAIL - 0.2), 0.008)
	for z: float in [2.6, 1.2, 0.25, -0.7, -1.2, -2.3, -2.85]:
		m.box(Vector3(0.0, RAIL, z), Vector3(0.8, 0.09, 0.08), 0.006)
	for z: float in [FRONT_AXLE, REAR_AXLE]:
		_axle(m, z)
	# The shaft from the gearbox to both axles.
	m.use(PanelMesh.STEEL, Color(0.3, 0.29, 0.28))
	m.tube(PackedVector3Array([Vector3(0.0, 0.72, 0.6), Vector3(0.0, WHEEL + 0.04, REAR_AXLE + 0.2)]), 0.035, 8)
	m.tube(PackedVector3Array([Vector3(0.0, 0.72, 0.8), Vector3(0.0, WHEEL + 0.04, FRONT_AXLE - 0.2)]), 0.03, 8)
	m.use(PanelMesh.DARK_METAL, Color(0.14, 0.14, 0.14))
	m.box(Vector3(0.0, 0.76, 0.7), Vector3(0.36, 0.3, 0.5), 0.04)
	m.box(Vector3(0.0, 0.98, FRONT_AXLE + 0.1), Vector3(0.5, 0.5, 0.9), 0.04)
	_fuel_tank(m)
	_tool_box(m)
	_exhaust(m)
	for side: int in [1, -1]:
		_step(m, side)
		_rear_guard(m, side)


## An axle with its gear housing on leaf springs.
func _axle(m: PanelMesh, z: float) -> void:
	m.use(PanelMesh.DARK_METAL, FRAME)
	m.tube(PackedVector3Array([Vector3(-WHEEL_X + 0.1, WHEEL, z), Vector3(WHEEL_X - 0.1, WHEEL, z)]), 0.055, 10)
	m.frame = Transform3D(Basis.IDENTITY, Vector3(0.08, WHEEL + 0.01, z))
	m.turned(PackedVector2Array([Vector2(0.05, -0.16), Vector2(0.13, -0.12), Vector2(0.18, -0.03), Vector2(0.18, 0.03), Vector2(0.13, 0.12), Vector2(0.05, 0.16)]), 14, 0.9)
	m.frame = Transform3D.IDENTITY
	for side: int in [1, -1]:
		var x := side * 0.6
		m.use(PanelMesh.STEEL, Color(0.24, 0.23, 0.22))
		for leaf in 4:
			var half := 0.52 - leaf * 0.11
			var y := WHEEL + 0.15 - leaf * 0.022
			var path := PackedVector3Array()
			for i in 7:
				var t := lerpf(-1.0, 1.0, i / 6.0)
				path.append(Vector3(x, y + 0.13 * t * t * (half / 0.52), z + t * half))
			m.swept(path, PackedVector2Array([Vector2(-0.035, -0.009), Vector2(0.035, -0.009), Vector2(0.035, 0.009), Vector2(-0.035, 0.009)]), Vector3.RIGHT, 0.6, 0.0)
		m.use(PanelMesh.DARK_METAL, FRAME)
		m.box(Vector3(x, WHEEL + 0.09, z), Vector3(0.1, 0.14, 0.13), 0.01)
		for end: float in [-1.0, 1.0]:
			m.box(Vector3(side * 0.53, RAIL - 0.02, z + end * 0.52), Vector3(0.19, 0.1, 0.07), 0.01)


## A drum on two straps under the driver's side of the bed.
func _fuel_tank(m: PanelMesh) -> void:
	var middle := Vector3(0.78, 0.76, -0.42)
	m.frame = Transform3D(Basis(Vector3.UP, PI / 2.0), middle)
	m.use(PanelMesh.PAINT, paint.darkened(0.15))
	m.turned(PackedVector2Array([Vector2(0.001, -0.45), Vector2(0.2, -0.44), Vector2(0.235, -0.41), Vector2(0.235, 0.41), Vector2(0.2, 0.44), Vector2(0.001, 0.45)]), 24, 0.5, 0.6)
	m.use(PanelMesh.STEEL, Color(0.3, 0.29, 0.28))
	for z: float in [-0.25, 0.25]:
		m.turned(PackedVector2Array([Vector2(0.236, z - 0.03), Vector2(0.246, z - 0.028), Vector2(0.246, z + 0.028), Vector2(0.236, z + 0.03)]), 24)
	m.frame = Transform3D.IDENTITY
	m.tube(PackedVector3Array([middle + Vector3(0.14, 0.15, 0.32), middle + Vector3(0.21, 0.25, 0.32)]), 0.045, 12)


func _tool_box(m: PanelMesh) -> void:
	m.use(PanelMesh.PAINT, paint.darkened(0.1))
	m.box(Vector3(-0.84, 0.77, -0.2), Vector3(0.42, 0.4, 0.44), 0.015)
	m.box(Vector3(-1.055, 0.77, -0.2), Vector3(0.015, 0.33, 0.38), 0.005)
	m.use(PanelMesh.STEEL, Color(0.5, 0.49, 0.46))
	m.box(Vector3(-1.067, 0.86, -0.2), Vector3(0.014, 0.05, 0.09), 0.004)
	# Two cans of fuel strapped in beside it.
	for z: float in [-0.56, -0.76]:
		_can(m, Vector3(-0.92, 0.6, z))
	m.use(PanelMesh.DARK_METAL, FRAME)
	m.box(Vector3(-0.9, 0.585, -0.66), Vector3(0.38, 0.03, 0.42), 0.006)
	m.tube(PackedVector3Array([Vector3(-1.09, 0.8, -0.44), Vector3(-1.09, 0.8, -0.88)]), 0.012, 6)
	for z: float in [-0.44, -0.88]:
		m.tube(PackedVector3Array([Vector3(-1.09, 0.8, z), Vector3(-1.08, 0.59, z)]), 0.012, 6)


func _can(m: PanelMesh, foot: Vector3) -> void:
	m.use(PanelMesh.PAINT, Color(0.27, 0.32, 0.18))
	m.box(foot + Vector3(0.0, 0.2, 0.0), Vector3(0.33, 0.38, 0.155), 0.03)
	m.box(foot + Vector3(0.0, 0.2, 0.0), Vector3(0.24, 0.05, 0.168), 0.01, Basis(Vector3.BACK, 0.85))
	m.box(foot + Vector3(0.0, 0.2, 0.0), Vector3(0.24, 0.05, 0.168), 0.01, Basis(Vector3.BACK, -0.85))
	m.tube(PanelMesh.bent(PackedVector3Array([foot + Vector3(-0.06, 0.38, 0.0), foot + Vector3(-0.06, 0.44, 0.0), foot + Vector3(0.09, 0.44, 0.0), foot + Vector3(0.09, 0.38, 0.0)]), 0.02), 0.012, 6)


## Up behind the cab on the far side, under a plate with holes that keeps hands off it.
func _exhaust(m: PanelMesh) -> void:
	var x := -0.86
	var z := 0.27
	m.use(PanelMesh.STEEL, Color(0.36, 0.29, 0.23))
	m.tube(PanelMesh.bent(PackedVector3Array([Vector3(-0.25, 0.7, 1.4), Vector3(-0.5, 0.68, 0.9), Vector3(x, 0.72, z), Vector3(x, 2.32, z), Vector3(x - 0.02, 2.46, z - 0.13)]), 0.12), 0.042, 12)
	m.use(PanelMesh.DARK_METAL, Color(0.12, 0.12, 0.12))
	m.frame = Transform3D(Basis(Vector3.BACK, PI / 2.0), Vector3(x, 1.75, z))
	m.turned(PackedVector2Array([Vector2(0.05, -0.36), Vector2(0.085, -0.34), Vector2(0.085, 0.34), Vector2(0.05, 0.36)]), 16, 0.5, 0.6)
	m.frame = Transform3D.IDENTITY
	# The spare stands beside it; its cradle.
	m.use(PanelMesh.DARK_METAL, FRAME)
	m.box(Vector3(0.12, 0.93, z), Vector3(0.7, 0.05, 0.26), 0.008)
	m.box(Vector3(0.12, 1.42, z - 0.02), Vector3(0.05, 0.98, 0.04), 0.006)


## A plate with a raised grip under the door, on two brackets.
func _step(m: PanelMesh, side: int) -> void:
	m.use(PanelMesh.DARK_METAL, FRAME)
	m.box(Vector3(side * 0.96, 0.58, 0.9), Vector3(0.26, 0.03, 0.7), 0.008)
	for i in 5:
		m.box(Vector3(side * 0.96, 0.6, 0.64 + i * 0.13), Vector3(0.22, 0.012, 0.025), 0.004)
	for z: float in [0.6, 1.2]:
		m.tube(PanelMesh.bent(PackedVector3Array([Vector3(side * 0.44, 0.72, z), Vector3(side * 0.8, 0.72, z), Vector3(side * 0.86, 0.57, z)]), 0.05), 0.018, 6)


## A flat guard over the back wheel with a rubber flap behind it.
func _rear_guard(m: PanelMesh, side: int) -> void:
	m.use(PanelMesh.PAINT, paint.darkened(0.2))
	var path := PanelMesh.bent(PackedVector3Array([Vector3(side * WHEEL_X, 0.72, REAR_AXLE + 0.62), Vector3(side * WHEEL_X, 1.0, REAR_AXLE + 0.42), Vector3(side * WHEEL_X, 1.03, REAR_AXLE - 0.42), Vector3(side * WHEEL_X, 0.76, REAR_AXLE - 0.62)]), 0.16, 5)
	m.swept(path, PackedVector2Array([Vector2(-0.19, -0.005), Vector2(0.19, -0.005), Vector2(0.19, 0.005), Vector2(-0.19, 0.005)]), Vector3.RIGHT, 0.6, 0.4)
	m.use(PanelMesh.RUBBER, TRIM)
	m.box(Vector3(side * WHEEL_X, 0.56, REAR_AXLE - 0.63), Vector3(0.36, 0.44, 0.014), 0.004)


# --- The front ---------------------------------------------------------------------------


func _bumper(m: PanelMesh) -> void:
	m.use(PanelMesh.DARK_METAL, FRAME)
	var bar := PackedVector3Array([Vector3(-1.08, RAIL, NOSE - 0.2), Vector3(-0.88, RAIL, NOSE - 0.03), Vector3(0.88, RAIL, NOSE - 0.03), Vector3(1.08, RAIL, NOSE - 0.2)])
	m.swept(PanelMesh.bent(bar, 0.12, 4), PackedVector2Array([Vector2(-0.12, -0.03), Vector2(0.12, -0.03), Vector2(0.12, 0.03), Vector2(-0.12, 0.03)]), Vector3.UP, 0.6, 0.8)
	# A guard of tube in front of the grille.
	for side: int in [1, -1]:
		m.tube(PanelMesh.bent(PackedVector3Array([Vector3(side * 0.34, RAIL + 0.1, NOSE - 0.02), Vector3(side * 0.34, 1.36, NOSE - 0.05), Vector3(side * 0.3, 1.42, NOSE - 0.16)]), 0.06), 0.026, 10)
		# Hooks for a tow rope.
		m.use(PanelMesh.PAINT, Color(0.62, 0.12, 0.08))
		m.tube(PanelMesh.bent(PackedVector3Array([Vector3(side * 0.6, RAIL + 0.05, NOSE), Vector3(side * 0.6, RAIL + 0.05, NOSE + 0.09), Vector3(side * 0.6, RAIL - 0.05, NOSE + 0.09), Vector3(side * 0.6, RAIL - 0.05, NOSE)]), 0.035), 0.016, 8)
		m.use(PanelMesh.DARK_METAL, FRAME)
	for y: float in [1.06, 1.3]:
		m.tube(PackedVector3Array([Vector3(-0.34, y, NOSE - 0.035), Vector3(0.34, y, NOSE - 0.035)]), 0.02, 8)
	_plate(m, Vector3(0.0, RAIL, NOSE + 0.004), Vector3.BACK)


## Half the bonnet's width at `z`: it narrows to the grille.
func _bonnet_half(z: float) -> float:
	return lerpf(0.76, 0.52, clampf((z - CAB_FRONT) / (NOSE - 0.26 - CAB_FRONT), 0.0, 1.0))


func _bonnet_face(q: Vector2) -> Vector3:
	var t := (q.y - CAB_FRONT) / (NOSE - 0.26 - CAB_FRONT)
	return Vector3(q.x, lerpf(1.46, 1.38, t) + 0.045 - 0.13 * pow(q.x / _bonnet_half(q.y), 2.0), q.y)


## The lid, its sides with their slots, and the grille with the radiator behind it.
func _bonnet(m: PanelMesh) -> void:
	var z0 := CAB_FRONT + 0.02
	var z1 := NOSE - 0.26
	var a := _bonnet_half(z0)
	var b := _bonnet_half(z1)
	var lid := PanelMesh.rounded(PackedVector2Array([Vector2(-a, z0), Vector2(a, z0), Vector2(b, z1), Vector2(-b, z1)]), PackedFloat32Array([0.015, 0.015, 0.06, 0.06]), 4)
	var across: Array[float] = [-0.55, -0.4, -0.25, -0.1, 0.1, 0.25, 0.4, 0.55]
	m.use(PanelMesh.PAINT, paint)
	m.panel(lid, [], PanelMesh.columns(across), _bonnet_face, Vector3.UP, 0.02, 0.04, 0.012)
	# The hinge down the middle and a stiffening ridge either side.
	m.box(_bonnet_face(Vector2(0.0, (z0 + z1) / 2.0)) + Vector3(0.0, 0.006, 0.0), Vector3(0.028, 0.018, z1 - z0 - 0.04), 0.006, Basis(Vector3.RIGHT, 0.064))
	for side: int in [1, -1]:
		_bonnet_side(m, side, z0, z1)
	_grille(m, z1, b)


func _bonnet_side(m: PanelMesh, side: int, z0: float, z1: float) -> void:
	var face := func(q: Vector2) -> Vector3: return Vector3(side * (_bonnet_half(q.x) - 0.012), q.y, q.x)
	var outline := PanelMesh.rounded(PackedVector2Array([Vector2(z0, 0.92), Vector2(z1 - 0.01, 0.92), Vector2(z1 - 0.01, 1.285), Vector2(z0, 1.37)]), PackedFloat32Array([0.015]), 2)
	var slots: Array[PackedVector2Array] = []
	var cuts: Array[float] = []
	for i in 6:
		var z := lerpf(z0 + 0.3, z1 - 0.32, i / 5.0)
		slots.append(PanelMesh.rectangle(Vector2(z - 0.018, 1.06), Vector2(z + 0.018, 1.24), 0.017, 3))
		cuts.append(z)
	m.use(PanelMesh.PAINT, paint)
	m.panel(outline, slots, PanelMesh.columns(cuts), face, Vector3(side, 0.0, 0.0), 0.007, 0.025, 0.01)
	m.use(PanelMesh.DARK_METAL, TRIM)
	m.box(Vector3(side * 0.44, 1.12, (z0 + z1) / 2.0), Vector3(0.02, 0.3, z1 - z0 - 0.2), 0.004)
	# The catch that holds the lid down.
	m.use(PanelMesh.STEEL, Color(0.5, 0.49, 0.46))
	for z: float in [z0 + 0.16, z1 - 0.18]:
		m.box((face.call(Vector2(z, 1.27)) as Vector3) + Vector3(side * 0.012, 0.0, 0.0), Vector3(0.018, 0.09, 0.028), 0.005)


func _grille(m: PanelMesh, z: float, half: float) -> void:
	var face := func(q: Vector2) -> Vector3: return Vector3(q.x, q.y, z + 0.03 - 0.05 * pow(q.x / half, 2.0))
	var outline := PanelMesh.rounded(PackedVector2Array([Vector2(-half, 0.86), Vector2(half, 0.86), Vector2(half, 1.29), Vector2(0.24, 1.405), Vector2(-0.24, 1.405), Vector2(-half, 1.29)]), PackedFloat32Array([0.03, 0.03, 0.09, 0.2, 0.2, 0.09]), 4)
	var bars: Array[PackedVector2Array] = []
	var cuts: Array[float] = []
	for i in 9:
		var x := lerpf(-half + 0.1, half - 0.1, i / 8.0)
		var top := 1.3 - 0.09 * pow(absf(x) / half, 2.0)
		bars.append(PanelMesh.rectangle(Vector2(x - 0.027, 0.94), Vector2(x + 0.027, top), 0.026, 3))
		cuts.append(x)
	m.use(PanelMesh.PAINT, paint)
	m.panel(outline, bars, PanelMesh.columns(cuts), face, Vector3.BACK, 0.01, 0.035, 0.01)
	# Closed below the grille, between the wings.
	m.use(PanelMesh.PAINT, paint.darkened(0.25))
	m.box(Vector3(0.0, 0.78, z - 0.03), Vector3(WING_IN * 2.0 + 0.1, 0.3, 0.02), 0.006)
	m.use(PanelMesh.DARK_METAL, Color(0.05, 0.05, 0.055))
	m.box(Vector3(0.0, 1.1, z - 0.08), Vector3(half * 2.0 - 0.08, 0.44, 0.06), 0.006)


## A round wing over the wheel, its outer edge turned down, and the apron down to the frame.
func _wing(m: PanelMesh, side: int) -> void:
	var wide := HALF_WIDE - WING_IN
	var face := func(q: Vector2) -> Vector3:
		var a := q.y / WING
		var over := q.x / wide
		var r := WING - 0.075 * pow(over, 4.0) + 0.012 * sin(over * PI)
		return Vector3(side * (WING_IN + q.x), WHEEL + r * sin(a), FRONT_AXLE + r * cos(a) * 1.02)
	var from := WING_FROM * WING
	var to := WING_TO * WING
	var bends: Array[float] = []
	for i in range(1, 15):
		bends.append(lerpf(from, to, i / 15.0))
	var cuts := PanelMesh.rows(bends)
	cuts.append_array(PanelMesh.columns([wide * 0.45, wide * 0.7, wide * 0.86] as Array[float]))
	m.use(PanelMesh.PAINT, paint)
	m.panel(PanelMesh.rounded(PackedVector2Array([Vector2(0.0, from), Vector2(wide, from), Vector2(wide, to), Vector2(0.0, to)]), PackedFloat32Array([0.01, 0.12, 0.05, 0.01]), 4), [], cuts, face, Vector3(0.0, 1.0, 0.0), 0.008, 0.02, 0.014)
	m.use(PanelMesh.PAINT, paint.darkened(0.25))
	var apron := PanelMesh.rounded(PackedVector2Array([Vector2(CAB_FRONT + 0.03, 0.8), Vector2(2.52, 0.72), Vector2(2.46, 0.9), Vector2(2.3, 1.05), Vector2(2.12, 1.12), Vector2(CAB_FRONT + 0.03, 1.12)]), PackedFloat32Array([0.02]), 2)
	m.panel(apron, [], [] as Array[Vector3], func(q: Vector2) -> Vector3: return Vector3(side * (WING_IN + 0.02), q.y, q.x), Vector3(side, 0.0, 0.0), 0.004, 0.015, 0.006)
	# Runs down into the step.
	m.use(PanelMesh.DARK_METAL, FRAME)
	m.box(Vector3(side * 0.84, 0.7, CAB_FRONT - 0.1), Vector3(0.44, 0.2, 0.02), 0.005)


## Where the headlight on `side` (1 left, -1 right) is, looking ahead.
static func headlight_at(side: int) -> Vector3:
	return Vector3(side * 0.8, 1.2, FRONT_AXLE + 0.52)


## A lamp of its own on the wing, behind a cage, with a small amber one beside it.
func _headlight(m: PanelMesh, side: int) -> void:
	var at := headlight_at(side)
	var ahead := Transform3D(Basis(Vector3.UP, -PI / 2.0), at)
	m.use(PanelMesh.PAINT, paint)
	m.frame = ahead
	m.turned(PackedVector2Array([Vector2(0.001, -0.13), Vector2(0.06, -0.12), Vector2(0.105, -0.07), Vector2(0.122, 0.0), Vector2(0.122, 0.035), Vector2(0.108, 0.04)]), 24, 0.6, 0.6)
	# A bowl of polished metal with the bulb behind a small lens in its middle.
	# With the bulb on, the whole bowl shines.
	m.use(PanelMesh.LAMP if lit else PanelMesh.MIRROR, Color(0.98, 0.94, 0.82) if lit else Color(0.8, 0.81, 0.8))
	m.turned(PackedVector2Array([Vector2(0.108, 0.036), Vector2(0.09, 0.008), Vector2(0.06, -0.012), Vector2(0.04, -0.018)]), 24, 1.2)
	m.use(PanelMesh.LAMP, LENS)
	m.turned(PackedVector2Array([Vector2(0.055, -0.02), Vector2(0.05, 0.002), Vector2(0.03, 0.016), Vector2(0.001, 0.021)]), 20, 1.2)
	m.frame = Transform3D.IDENTITY
	m.use(PanelMesh.DARK_METAL, FRAME)
	for x: float in [-0.05, 0.05]:
		m.tube(PackedVector3Array([at + Vector3(x, 0.115, 0.035), at + Vector3(x, 0.0, 0.085), at + Vector3(x, -0.115, 0.035)]), 0.006, 5)
	m.tube(PackedVector3Array([at + Vector3(-0.12, 0.0, 0.035), at + Vector3(0.0, 0.0, 0.09), at + Vector3(0.12, 0.0, 0.035)]), 0.006, 5)
	m.box(at + Vector3(0.0, -0.2, -0.06), Vector3(0.06, 0.22, 0.06), 0.01)
	var lamp := at + Vector3(side * 0.19, -0.2, -0.12)
	m.box(lamp, Vector3(0.07, 0.06, 0.08), 0.012)
	m.use(PanelMesh.LAMP, AMBER)
	m.box(lamp + Vector3(0.0, 0.0, 0.045), Vector3(0.055, 0.045, 0.02), 0.008)


# --- The cab -----------------------------------------------------------------------------


## How far out the cab's side is at height `y`: upright to the belt, then leaning in.
static func _cab_out(y: float) -> float:
	return CAB_HALF - 0.015 * pow((y - 1.15) / 0.35, 2.0) * float(y < BELT) - (0.015 + 0.1 * (y - BELT)) * float(y >= BELT)


static func _cab_side(q: Vector2, side: int) -> Vector3:
	return Vector3(side * _cab_out(q.y), q.y, q.x)


static func _screen_line(y: float) -> float:
	return CAB_FRONT - 0.13 * maxf(y - BELT, 0.0)


static func _screen_face(q: Vector2) -> Vector3:
	return Vector3(q.x, q.y, _screen_line(q.y) + 0.004 - 0.02 * pow(q.x / CAB_HALF, 2.0))


static func _door_outline(shrink: float) -> PackedVector2Array:
	var z0 := CAB_BACK + 0.11 + shrink
	var y1 := ROOF - 0.12 - shrink
	return PanelMesh.rounded(PackedVector2Array([
		Vector2(z0, SKIRT + 0.05 + shrink), Vector2(CAB_FRONT - 0.09 - shrink, SKIRT + 0.05 + shrink), Vector2(CAB_FRONT - 0.09 - shrink, BELT),
		Vector2(_screen_line(y1) - 0.085 - shrink, y1), Vector2(z0, y1)]), PackedFloat32Array([0.05, 0.05, 0.2, 0.07, 0.07]), 4)


func _cab(m: PanelMesh) -> void:
	var bends := PanelMesh.rows([1.0, BELT, 1.8] as Array[float])
	var top := ROOF - 0.05
	for side: int in [1, -1]:
		var outline := PanelMesh.rounded(PackedVector2Array([
			Vector2(CAB_BACK, SKIRT), Vector2(CAB_FRONT, SKIRT), Vector2(CAB_FRONT, BELT), Vector2(_screen_line(top), top), Vector2(CAB_BACK, top)]),
			PackedFloat32Array([0.03, 0.03, 0.02, 0.02, 0.03]), 3)
		m.use(PanelMesh.PAINT, paint)
		m.panel(outline, [_door_outline(0.0)], bends, _cab_side.bind(side), Vector3(side, 0.0, 0.0), 0.007, 0.035, 0.01)
		# Drip rail, and the mirror on its arm.
		m.use(PanelMesh.DARK_METAL, TRIM)
		m.tube(PackedVector3Array([Vector3(side * (_cab_out(top) + 0.008), top + 0.012, CAB_BACK + 0.03), Vector3(side * (_cab_out(top) + 0.008), top + 0.012, _screen_line(top) - 0.02)]), 0.01, 6)
		var hold := Vector3(side * (_cab_out(1.7) + 0.0), 1.68, CAB_FRONT - 0.06)
		m.tube(PanelMesh.bent(PackedVector3Array([hold, hold + Vector3(side * 0.2, 0.02, 0.05), hold + Vector3(side * 0.2, 0.32, 0.05), hold + Vector3(-side * 0.02, 0.33, -0.02)]), 0.04), 0.01, 6)
		m.box(hold + Vector3(side * 0.2, 0.17, 0.045), Vector3(0.15, 0.24, 0.025), 0.01)
		m.use(PanelMesh.MIRROR, Color(0.75, 0.78, 0.8))
		m.box(hold + Vector3(side * 0.2, 0.17, 0.03), Vector3(0.13, 0.22, 0.008), 0.003)
	_roof(m, top)
	_screen(m, top)
	_back(m, top)
	# The wall to the engine, the floor and what stands on it.
	m.use(PanelMesh.PAINT, paint)
	m.box(Vector3(0.0, (SKIRT + BELT) / 2.0, CAB_FRONT - 0.012), Vector3(CAB_HALF * 2.0 - 0.04, BELT - SKIRT - 0.01, 0.03), 0.01)
	m.use(PanelMesh.DARK_METAL, INSIDE.darkened(0.4))
	m.box(Vector3(0.0, SKIRT + 0.03, (CAB_BACK + CAB_FRONT) / 2.0), Vector3(CAB_HALF * 2.0 - 0.1, 0.05, CAB_FRONT - CAB_BACK - 0.06), 0.005)
	_inside(m)


func _roof(m: PanelMesh, top: float) -> void:
	var half := _cab_out(top) + 0.012
	var z0 := CAB_BACK - 0.015
	var z1 := _screen_line(top) + 0.05
	var face := func(q: Vector2) -> Vector3:
		var along := (q.y - (z0 + z1) / 2.0) / ((z1 - z0) / 2.0)
		return Vector3(q.x, ROOF + 0.02 - 0.035 * pow(q.x / half, 2.0) - 0.018 * along * along, q.y)
	var cuts := PanelMesh.columns([-0.66, -0.4, -0.14, 0.14, 0.4, 0.66] as Array[float])
	cuts.append_array(PanelMesh.rows([lerpf(z0, z1, 0.3), lerpf(z0, z1, 0.7)] as Array[float]))
	m.use(PanelMesh.PAINT, paint)
	m.panel(PanelMesh.rounded(PackedVector2Array([Vector2(-half, z0), Vector2(half, z0), Vector2(half, z1), Vector2(-half, z1)]), PackedFloat32Array([0.07]), 4), [], cuts, face, Vector3.UP, 0.04, 0.07, 0.01)
	# A net rolled up and strapped down.
	m.use(PanelMesh.FABRIC, CLOTH.darkened(0.25))
	m.tube(PackedVector3Array([Vector3(-0.62, ROOF + 0.1, 0.72), Vector3(-0.3, ROOF + 0.105, 0.73), Vector3(0.05, ROOF + 0.1, 0.715), Vector3(0.4, ROOF + 0.106, 0.73), Vector3(0.64, ROOF + 0.1, 0.72)]), 0.095, 14)
	m.use(PanelMesh.FABRIC, ROPE)
	for x: float in [-0.42, 0.0, 0.42]:
		m.frame = Transform3D(Basis.IDENTITY, Vector3(x, ROOF + 0.104, 0.722))
		m.turned(PackedVector2Array([Vector2(0.095, -0.02), Vector2(0.104, -0.018), Vector2(0.104, 0.018), Vector2(0.095, 0.02)]), 14)
	m.frame = Transform3D.IDENTITY
	m.use(PanelMesh.LAMP, AMBER)
	for x: float in [-0.75, 0.75]:
		m.box(Vector3(x, ROOF + 0.015, z1 - 0.09), Vector3(0.09, 0.035, 0.05), 0.012)


## Two flat panes with a post between them.
func _screen(m: PanelMesh, top: float) -> void:
	var low := CAB_HALF - 0.03
	var high := _cab_out(top) - 0.012
	var outline := PanelMesh.rounded(PackedVector2Array([Vector2(-low, BELT - 0.02), Vector2(low, BELT - 0.02), Vector2(high, top), Vector2(-high, top)]), PackedFloat32Array([0.02]), 2)
	var panes: Array[PackedVector2Array] = []
	for side: int in [1, -1]:
		panes.append(PanelMesh.rounded(PackedVector2Array([Vector2(side * 0.035, BELT + 0.07), Vector2(side * (low - 0.075), BELT + 0.07), Vector2(side * (high - 0.07), top - 0.075), Vector2(side * 0.035, top - 0.075)]), PackedFloat32Array([0.045]), 4))
	var cuts := PanelMesh.columns([-0.48, 0.0, 0.48] as Array[float])
	m.use(PanelMesh.PAINT, paint)
	m.panel(outline, panes, cuts, _screen_face, Vector3.BACK, 0.008, 0.032, 0.01)
	for pane in panes:
		_glaze(m, pane, cuts, _screen_face, Vector3.BACK)
	m.use(PanelMesh.DARK_METAL, TRIM)
	for side: int in [1, -1]:
		var foot := _screen_face(Vector2(side * 0.45, top - 0.05)) + Vector3(0.0, 0.0, 0.018)
		var tip := _screen_face(Vector2(side * 0.3, BELT + 0.2)) + Vector3(0.0, 0.0, 0.014)
		m.tube(PackedVector3Array([foot, tip]), 0.006, 5)
		m.box(tip, Vector3(0.012, 0.3, 0.012), 0.003, Basis(Vector3.BACK, -side * 0.3))


func _glaze(m: PanelMesh, hole: PackedVector2Array, cuts: Array[Vector3], surface: Callable, outward: Vector3) -> void:
	_glass.sheet(hole, cuts, surface, outward, 0.014)
	var seal := PackedVector3Array()
	for q in PanelMesh.close_set(hole, 0.25):
		seal.append((surface.call(q) as Vector3) - PanelMesh.normal_at(surface, q, outward) * 0.008)
	m.use(PanelMesh.RUBBER, TRIM)
	m.tube(seal, 0.0095, 5, true)


func _back(m: PanelMesh, top: float) -> void:
	var face := func(q: Vector2) -> Vector3: return Vector3(q.x, q.y, CAB_BACK + 0.004)
	var low := CAB_HALF - 0.02
	var high := _cab_out(top) - 0.012
	var pane := PanelMesh.rectangle(Vector2(-0.34, 1.62), Vector2(0.34, 1.98), 0.05, 4)
	var cuts := PanelMesh.rows([1.8] as Array[float])
	m.use(PanelMesh.PAINT, paint)
	m.panel(PanelMesh.rounded(PackedVector2Array([Vector2(-low, SKIRT + 0.02), Vector2(low, SKIRT + 0.02), Vector2(low, BELT), Vector2(high, top), Vector2(-high, top), Vector2(-low, BELT)]), PackedFloat32Array([0.02]), 2), [pane], cuts, face, Vector3.FORWARD, 0.008, 0.03, 0.012)
	_glaze(m, pane, cuts, face, Vector3.FORWARD)


func _inside(m: PanelMesh) -> void:
	m.use(PanelMesh.FABRIC, SEAT)
	for x: float in [0.5, -0.42]:
		var wide := 0.52 if x > 0.0 else 0.78
		m.box(Vector3(x, 1.2, 0.76), Vector3(wide, 0.14, 0.46), 0.04)
		m.box(Vector3(x, 1.5, 0.53), Vector3(wide, 0.56, 0.12), 0.04, Basis(Vector3.RIGHT, -0.12))
	m.use(PanelMesh.DARK_METAL, INSIDE)
	m.box(Vector3(0.0, 1.0, 0.72), Vector3(1.7, 0.26, 0.4), 0.02)
	m.box(Vector3(0.0, 1.42, CAB_FRONT - 0.12), Vector3(1.86, 0.2, 0.18), 0.03)
	m.use(PanelMesh.PLASTIC, TRIM)
	var hub := Vector3(0.5, 1.52, 1.1)
	var tilt := Basis(Vector3.RIGHT, -0.75)
	var rim := PackedVector3Array()
	for i in 20:
		var a := TAU * i / 20.0
		rim.append(hub + tilt * Vector3(cos(a) * 0.21, sin(a) * 0.21, 0.0))
	m.tube(rim, 0.014, 6, true)
	for a: float in [0.0, TAU / 3.0, TAU * 2.0 / 3.0]:
		m.tube(PackedVector3Array([hub, hub + tilt * Vector3(sin(a) * 0.21, -cos(a) * 0.21, 0.0)]), 0.011, 5)
	m.tube(PackedVector3Array([hub, Vector3(0.5, 1.2, CAB_FRONT - 0.05)]), 0.022, 8)
	m.tube(PackedVector3Array([Vector3(0.05, 0.9, 1.05), Vector3(0.08, 1.4, 0.95)]), 0.012, 6)


func _door(m: PanelMesh, side: int) -> void:
	var y1 := ROOF - 0.2
	var pane := PanelMesh.rounded(PackedVector2Array([Vector2(CAB_BACK + 0.2, BELT + 0.07), Vector2(CAB_FRONT - 0.18, BELT + 0.07), Vector2(_screen_line(y1) - 0.17, y1), Vector2(CAB_BACK + 0.2, y1)]), PackedFloat32Array([0.05]), 4)
	var cuts := PanelMesh.rows([1.0, BELT, 1.8] as Array[float])
	var face := _cab_side.bind(side)
	var outward := Vector3(side, 0.0, 0.0)
	m.use(PanelMesh.PAINT, paint)
	m.panel(_door_outline(GAP), [pane], cuts, face, outward, 0.007, 0.035, 0.01)
	_glaze(m, pane, cuts, face, outward)
	# Hinges in front, the handle behind.
	m.use(PanelMesh.DARK_METAL, TRIM)
	for y: float in [1.02, 1.4]:
		m.box(Vector3(side * (_cab_out(y) + 0.012), y, CAB_FRONT - 0.11), Vector3(0.024, 0.07, 0.09), 0.006)
	m.tube(PanelMesh.bent(PackedVector3Array([Vector3(side * _cab_out(1.4), 1.4, CAB_BACK + 0.19), Vector3(side * (_cab_out(1.4) + 0.04), 1.4, CAB_BACK + 0.19), Vector3(side * (_cab_out(1.4) + 0.04), 1.4, CAB_BACK + 0.32), Vector3(side * _cab_out(1.4), 1.4, CAB_BACK + 0.32)]), 0.02), 0.01, 6)
	# Its number, stencilled.
	m.use(PanelMesh.PAINT, MARKING)
	for i in 2:
		var digit := number / 10 if i == 0 else number % 10
		# Read from outside: left to right runs to the back on one side and to the front on the other.
		var z := 0.93 + side * (0.1 if i == 0 else -0.1)
		_digit(m, digit, Vector3(side * (_cab_out(1.18) + 0.0015), 1.17, z), Vector3(0.0, 0.0, -side), 0.27, outward)


## A stencilled `digit`, `tall` metres, its middle at `at`, reading along `right`.
func _digit(m: PanelMesh, digit: int, at: Vector3, right: Vector3, tall: float, outward: Vector3) -> void:
	var half := tall * 0.27
	var line := tall * 0.16
	var bridge := tall * 0.035
	for stroke: String in str(STROKES[digit]):
		var middle := Vector2.ZERO
		var size := Vector2(half * 2.0 + line, line)
		match stroke:
			"T": middle = Vector2(0.0, tall / 2.0 - line / 2.0)
			"F": middle = Vector2(0.0, -tall / 2.0 + line / 2.0)
			"M": size.x = half * 2.0 - line * 1.2
			_:
				# From the bar at the end to just short of the middle: the bridge that holds a stencil together.
				size = Vector2(line, tall / 2.0 - line - bridge)
				middle = Vector2(half * (1.0 if stroke in "BC" else -1.0), (bridge + size.y / 2.0) * (1.0 if stroke in "BD" else -1.0))
		var turn := Basis(right, Vector3.UP, outward)
		m.box(at + right * middle.x + Vector3.UP * middle.y, Vector3(size.x, size.y, 0.003), 0.001, turn)


## A number plate facing `outward`.
func _plate(m: PanelMesh, at: Vector3, outward: Vector3) -> void:
	var right := Vector3.UP.cross(outward)
	m.use(PanelMesh.PAINT, Color(0.1, 0.1, 0.1))
	m.box(at, Vector3(0.34, 0.12, 0.008), 0.003, Basis(right, Vector3.UP, outward))
	m.use(PanelMesh.PAINT, MARKING)
	for i in 4:
		_digit(m, (number * 7 + i * 3) % 10, at + outward * 0.005 + right * (i - 1.5) * 0.075, right, 0.085, outward)


# --- The bed -----------------------------------------------------------------------------


func _bed(m: PanelMesh) -> void:
	var middle := (BED_FRONT + BED_BACK) / 2.0
	var long := BED_FRONT - BED_BACK
	m.use(PanelMesh.DARK_METAL, FRAME)
	for i in 7:
		m.box(Vector3(0.0, BED - 0.12, lerpf(BED_BACK + 0.12, BED_FRONT - 0.12, i / 6.0)), Vector3(HALF_WIDE * 2.0 - 0.12, 0.09, 0.07), 0.006)
	for side: int in [1, -1]:
		m.box(Vector3(side * (HALF_WIDE - 0.035), BED - 0.06, middle), Vector3(0.07, 0.1, long), 0.01)
	m.box(Vector3(0.0, BED - 0.06, BED_BACK + 0.03), Vector3(HALF_WIDE * 2.0, 0.12, 0.06), 0.01)
	m.box(Vector3(0.0, BED - 0.05, middle), Vector3(HALF_WIDE * 2.0 - 0.14, 0.012, long - 0.06), 0.002)
	for i in 11:
		m.use(PanelMesh.WOOD, PLANK.darkened(0.13 * float((i * 5) % 3)))
		m.box(Vector3(lerpf(-0.96, 0.96, i / 10.0), BED - 0.02, middle), Vector3(0.184, 0.04, long - 0.06), 0.005)
	for side: int in [1, -1]:
		_rave(m, side, middle, long)
		_bench(m, side, middle, long)
		_tail_lamps(m, side)
	m.use(PanelMesh.PAINT, paint)
	m.box(Vector3(0.0, (BED + RAVE) / 2.0, BED_FRONT - 0.02), Vector3(HALF_WIDE * 2.0 - 0.02, RAVE - BED, 0.04), 0.01)
	# The hoops, standing in sockets along the sides.
	m.use(PanelMesh.STEEL, Color(0.33, 0.34, 0.3))
	for z in HOOPS:
		var path := PackedVector3Array()
		for i in range(OVER.size() - 1, -1, -1):
			path.append(Vector3(-OVER[i].x + 0.05 * signf(OVER[i].x), OVER[i].y - 0.045, z))
		for i in range(1, OVER.size()):
			path.append(Vector3(OVER[i].x - 0.05, OVER[i].y - 0.045, z))
		m.tube(path, 0.018, 7)
	for x: float in [-0.6, 0.0, 0.6]:
		m.tube(PackedVector3Array([Vector3(x, _over(absf(x)).y - 0.06, HOOPS[0]), Vector3(x, _over(absf(x)).y - 0.06, HOOPS[-1])]), 0.013, 6)


## A drop side of pressed steel: ribs down it, hinges at its foot, a rail along the top.
func _rave(m: PanelMesh, side: int, middle: float, long: float) -> void:
	var x := side * (HALF_WIDE - SIDE_THICK / 2.0)
	m.use(PanelMesh.PAINT, paint)
	m.box(Vector3(x, (BED + RAVE) / 2.0, middle), Vector3(SIDE_THICK * 0.55, RAVE - BED - 0.02, long - 0.02), 0.006)
	m.box(Vector3(x, RAVE - 0.03, middle), Vector3(SIDE_THICK + 0.012, 0.06, long), 0.012)
	m.box(Vector3(x, BED + 0.03, middle), Vector3(SIDE_THICK + 0.012, 0.06, long), 0.012)
	for i in 8:
		m.box(Vector3(x, (BED + RAVE) / 2.0, lerpf(BED_BACK + 0.04, BED_FRONT - 0.04, i / 7.0)), Vector3(SIDE_THICK + 0.008, RAVE - BED - 0.08, 0.06), 0.012)
	m.use(PanelMesh.DARK_METAL, TRIM)
	for i in 4:
		m.box(Vector3(side * (HALF_WIDE + 0.006), BED - 0.01, lerpf(BED_BACK + 0.45, BED_FRONT - 0.45, i / 3.0)), Vector3(0.03, 0.12, 0.08), 0.008)
	if side < 0:
		return
	# A spade and a pick handle strapped along the driver's side.
	m.use(PanelMesh.WOOD, PLANK.lightened(0.1))
	m.tube(PackedVector3Array([Vector3(HALF_WIDE + 0.035, 1.34, -2.35), Vector3(HALF_WIDE + 0.035, 1.34, -1.35)]), 0.017, 8)
	m.use(PanelMesh.STEEL, Color(0.42, 0.41, 0.39))
	var blade := PanelMesh.rounded(PackedVector2Array([Vector2(-1.37, 1.25), Vector2(-1.12, 1.26), Vector2(-1.03, 1.34), Vector2(-1.12, 1.42), Vector2(-1.37, 1.43)]), PackedFloat32Array([0.02, 0.05, 0.03, 0.05, 0.02]), 4)
	m.panel(blade, [], PanelMesh.rows([1.34] as Array[float]), func(q: Vector2) -> Vector3: return Vector3(HALF_WIDE + 0.026 + 1.6 * pow(q.y - 1.34, 2.0), q.y, q.x), Vector3.RIGHT, 0.003, 0.006, 0.01)
	m.use(PanelMesh.FABRIC, ROPE.darkened(0.3))
	for z: float in [-2.2, -1.6]:
		m.box(Vector3(HALF_WIDE + 0.03, 1.34, z), Vector3(0.06, 0.07, 0.035), 0.012)


## Slats along the side to sit on, with a rail to lean against.
func _bench(m: PanelMesh, side: int, middle: float, long: float) -> void:
	for i in 3:
		m.use(PanelMesh.WOOD, PLANK.darkened(0.1 * i))
		m.box(Vector3(side * (0.98 - i * 0.135), BED + 0.42, middle), Vector3(0.12, 0.028, long - 0.2), 0.006)
	m.use(PanelMesh.WOOD, PLANK.darkened(0.05))
	m.box(Vector3(side * 1.03, BED + 0.72, middle), Vector3(0.025, 0.12, long - 0.2), 0.006)
	m.use(PanelMesh.DARK_METAL, FRAME)
	for i in 4:
		var z := lerpf(BED_BACK + 0.3, BED_FRONT - 0.3, i / 3.0)
		m.box(Vector3(side * 0.72, BED + 0.2, z), Vector3(0.035, 0.4, 0.035), 0.005)
		m.box(Vector3(side * 0.86, BED + 0.39, z), Vector3(0.34, 0.03, 0.035), 0.005)


## On the bar under the tail, which is also the step up into the bed.
func _tail_lamps(m: PanelMesh, side: int) -> void:
	var at := Vector3(side * 0.84, TAIL_BAR, BED_BACK)
	m.use(PanelMesh.DARK_METAL, FRAME)
	m.box(Vector3(side * 0.52, TAIL_BAR, BED_BACK + 0.02), Vector3(1.04, 0.1, 0.07), 0.012)
	m.box(Vector3(side * 0.42, (TAIL_BAR + RAIL) / 2.0, BED_BACK + 0.06), Vector3(0.07, RAIL - TAIL_BAR + 0.08, 0.05), 0.008)
	m.box(at, Vector3(0.3, 0.12, 0.06), 0.012)
	m.use(PanelMesh.LAMP, RED)
	m.box(at + Vector3(side * 0.06, 0.0, -0.033), Vector3(0.13, 0.09, 0.02), 0.008)
	m.use(PanelMesh.LAMP, AMBER)
	m.box(at + Vector3(-side * 0.07, 0.0, -0.033), Vector3(0.09, 0.09, 0.02), 0.008)


## As wide as the bed, let down on its chains: the way in for whoever rides.
func _tailgate(m: PanelMesh) -> void:
	var z := BED_BACK - 0.035
	var tall := RAVE - BED
	var middle := Vector3(0.0, BED - 0.02 - tall / 2.0, z)
	m.use(PanelMesh.PAINT, paint)
	m.box(middle, Vector3(TAILGATE, tall - 0.02, SIDE_THICK * 0.55), 0.006)
	for y: float in [-tall / 2.0 + 0.04, tall / 2.0 - 0.04]:
		m.box(middle + Vector3(0.0, y, 0.0), Vector3(TAILGATE + 0.02, 0.06, SIDE_THICK + 0.008), 0.012)
	for i in 8:
		m.box(middle + Vector3((i / 7.0 - 0.5) * (TAILGATE - 0.06), 0.0, 0.0), Vector3(0.06, tall - 0.08, SIDE_THICK + 0.004), 0.012)
	m.use(PanelMesh.STEEL, Color(0.45, 0.44, 0.42))
	for side: int in [1, -1]:
		var from := Vector3(side * 1.04, RAVE - 0.06, BED_BACK + 0.02)
		var to := Vector3(side * 0.99, BED - tall + 0.08, z - 0.03)
		var links := PackedVector3Array()
		for i in 9:
			var t := i / 8.0
			links.append(from.lerp(to, t) + Vector3(0.0, -0.05 * sin(t * PI), -0.05 * sin(t * PI)))
		m.tube(links, 0.009, 5)
	_plate(m, Vector3(0.62, BED - 0.27, z - 0.028), Vector3.FORWARD)
	_steps(m, z - 0.05)


## Steps hooked over the edge of the bed for climbing in, leaning out a little at the foot.
func _steps(m: PanelMesh, z: float) -> void:
	var top := Vector3(0.0, BED + 0.02, z)
	var foot := Vector3(0.0, 0.22, z - 0.14)
	m.use(PanelMesh.STEEL, Color(0.5, 0.49, 0.46))
	for side: int in [1, -1]:
		var x := Vector3(side * 0.27, 0.0, 0.0)
		m.tube(PackedVector3Array([top + x + Vector3(0.0, 0.0, 0.14), top + x + Vector3(0.0, 0.02, 0.04), top + x, foot + x]), 0.02, 8)
	for i in 3:
		var at := top.lerp(foot, (i + 0.75) / 2.95)
		m.use(PanelMesh.WOOD, PLANK)
		m.box(at, Vector3(0.52, 0.03, 0.15), 0.008)


# --- The canvas --------------------------------------------------------------------------


## The canvas's line `along` metres down from the middle of its roof, before it sags.
func _over(along: float) -> Vector2:
	var s := clampf(along, 0.0, _arc[-1])
	var i := 0
	while i < _arc.size() - 2 and _arc[i + 1] < s:
		i += 1
	var t := (s - _arc[i]) / (_arc[i + 1] - _arc[i])
	# Mirrored over the middle, so it is flat there.
	var before := OVER[i - 1] if i > 0 else Vector2(-OVER[1].x, OVER[1].y)
	var after := OVER[mini(i + 2, OVER.size() - 1)]
	return OVER[i].cubic_interpolate(OVER[i + 1], before, after, t)


## A point of the canvas: `q` is how far from the middle of the roof it is, across and down, and z.
func _cloth(q: Vector2) -> Vector3:
	var on := _over(absf(q.x))
	var i := 0
	while i < HOOPS.size() - 2 and HOOPS[i + 1] < q.y:
		i += 1
	var t := clampf((q.y - HOOPS[i]) / (HOOPS[i + 1] - HOOPS[i]), 0.0, 1.0)
	# Tied down along its foot, so it can't sag there.
	var free := smoothstep(LASHED, LASHED + 0.35, _arc[-1] - absf(q.x))
	var slack := SLACK * pow(sin(t * PI), 0.8) * free
	var folds := 0.007 * sin(q.x * 7.0 + q.y * 3.1) * sin(q.y * 13.0 + q.x * 2.0) * free
	var middle := Vector2(0.0, 1.9)
	var inwards := (middle - on).normalized() * (slack + folds)
	return Vector3((on.x + inwards.x) * (1.0 if q.x >= 0.0 else -1.0), on.y + inwards.y, q.y)


func _canvas(m: PanelMesh) -> void:
	var foot := _arc[-1]
	var z0 := HOOPS[0] - 0.05
	var z1 := HOOPS[-1] + 0.04
	var along: Array[float] = []
	for i in range(1, 20):
		along.append(lerpf(z0, z1, i / 20.0))
	var across: Array[float] = []
	for i in range(1, 22):
		across.append(lerpf(-foot, foot, i / 22.0))
	var cuts := PanelMesh.rows(along)
	cuts.append_array(PanelMesh.columns(across))
	var sheet := PanelMesh.rectangle(Vector2(-foot, z0), Vector2(foot, z1), 0.03, 2)
	m.use(PanelMesh.FABRIC, cloth)
	m.panel(sheet, [], cuts, _cloth, Vector3.UP, 0.006, 0.012, 0.01)
	_canvas_front(m, z1 - 0.02)
	_canvas_back(m, z0 + 0.03)
	for patch in PATCHES:
		_patch(m, patch)
	# Seams over the hoops, and the rope that ties it down.
	m.use(PanelMesh.FABRIC, cloth.darkened(0.22))
	for z in HOOPS:
		var seam := PackedVector3Array()
		for i in 25:
			seam.append(_cloth(Vector2(lerpf(-foot + 0.02, foot - 0.02, i / 24.0), z)))
		m.tube(seam, 0.012, 5)
	m.use(PanelMesh.FABRIC, ROPE)
	for side: int in [1, -1]:
		var rope := PackedVector3Array()
		for i in 23:
			var z := lerpf(z0 + 0.1, z1 - 0.1, i / 22.0)
			rope.append(Vector3(side * (HALF_WIDE + 0.032), 1.47 if i % 2 == 0 else 1.29, z))
		m.tube(rope, 0.006, 4)


## A mend sewn over a tear, a shade off from the cloth round it.
func _patch(m: PanelMesh, patch: Rect2) -> void:
	var over := func(q: Vector2) -> Vector3:
		var at := _cloth(q)
		return at + (Vector3(at.x, at.y - 1.9, 0.0)).normalized() * 0.006
	var cuts := PanelMesh.rows([patch.get_center().y] as Array[float])
	cuts.append_array(PanelMesh.columns([patch.get_center().x] as Array[float]))
	m.use(PanelMesh.FABRIC, cloth.darkened(0.2) if patch.position.x > 0.0 else cloth.lightened(0.12))
	m.panel(PanelMesh.rectangle(patch.position, patch.end, 0.02, 2), [], cuts, over, Vector3(patch.get_center().x, 1.0, 0.0), 0.002, 0.004, 0.012, false)


func _canvas_front(m: PanelMesh, z: float) -> void:
	var outline := PackedVector2Array()
	# Out to the middle of the cover's own thickness, so no light comes in between them.
	for i in 41:
		var on := _over(absf(lerpf(-_arc[-1], _arc[-1], i / 40.0)))
		outline.append(Vector2((on.x - 0.005) * (-1.0 if i < 20 else 1.0), on.y - 0.005))
	m.use(PanelMesh.FABRIC, cloth.darkened(0.08))
	m.panel(outline, [], PanelMesh.columns([-0.5, 0.0, 0.5] as Array[float]), func(q: Vector2) -> Vector3: return Vector3(q.x, q.y, z), Vector3.BACK, 0.004, 0.01, 0.01)


## The back flap is rolled up under the last hoop and its two sides are tied back.
func _canvas_back(m: PanelMesh, z: float) -> void:
	m.use(PanelMesh.FABRIC, cloth.darkened(0.12))
	var roll := PackedVector3Array()
	for i in 13:
		var x := lerpf(-0.82, 0.82, i / 12.0)
		roll.append(Vector3(x, _over(absf(x)).y - 0.12 - 0.012 * sin(i * 2.1), z))
	m.tube(roll, 0.075, 12)
	m.use(PanelMesh.FABRIC, ROPE)
	for x: float in [-0.5, 0.0, 0.5]:
		m.box(Vector3(x, _over(absf(x)).y - 0.12, z), Vector3(0.03, 0.16, 0.16), 0.03)
	for side: int in [1, -1]:
		m.use(PanelMesh.FABRIC, cloth.darkened(0.06))
		# Gathered at the tie, loose above and below it.
		var edge := PackedVector2Array([Vector2(0.86, 1.46), Vector2(1.11, 1.46), Vector2(1.085, 2.02), Vector2(1.015, 2.25), Vector2(0.87, 2.435), Vector2(0.74, 2.42), Vector2(0.86, 2.1), Vector2(0.97, 1.82)])
		var hung := PackedVector2Array()
		for q in edge:
			hung.append(Vector2(q.x * side, q.y))
		var face := func(q: Vector2) -> Vector3: return Vector3(q.x, q.y, z - 0.02 + 0.01 * sin(q.x * 34.0))
		m.panel(hung, [], PanelMesh.columns([side * 0.88, side * 0.93, side * 0.98, side * 1.03] as Array[float]), face, Vector3.FORWARD, 0.004, 0.012, 0.01)
		m.use(PanelMesh.FABRIC, ROPE)
		m.box(Vector3(side * 1.02, 1.82, z), Vector3(0.14, 0.03, 0.06), 0.012)
