class_name CarParts
extends RefCounted
## The homemade pickup as curved parts (docs/decisions/0035): panels with rolled edges and
## gaps between them, turned lamps, bent tubes. Each part stands on its own with its inside
## closed, measured from where it hangs or sits, so any of them can be left off or moved.
##
## Local frame as VoxCar's: nose towards +Z, the driver's side (left) at +X, y up from the
## ground the tyres stand on. Sizes follow the same parameters; the sill, belt and roof
## heights are VoxCar's, which the car's collision is built from.

const NAMES: Array[StringName] = [&"Tub", &"Cab", &"Bonnet", &"DoorLeft", &"DoorRight", &"Tailgate", &"BumperFront", &"BumperRear", &"RoofRack", &"HeadlightLeft", &"HeadlightRight", &"TaillightLeft", &"TaillightRight"]

const SILL := VoxCar.SILL
const BELT := VoxCar.BELT
const ROOF := VoxCar.ROOF
## Between two panels.
const GAP := 0.009
const FRAME := Color(0.085, 0.085, 0.09)
const TRIM := Color(0.055, 0.055, 0.06)
const INSIDE := Color(0.17, 0.155, 0.14)
const SEAT := Color(0.25, 0.17, 0.11)
const PLANK := Color(0.42, 0.33, 0.23)
const BARE := Color(0.66, 0.66, 0.65)
const GLASS := Color(0.12, 0.16, 0.16)
const LENS := Color(0.93, 0.93, 0.88)
const RED := Color(0.62, 0.05, 0.04)
const AMBER := Color(0.85, 0.42, 0.05)
const JERRYCAN := Color(0.27, 0.32, 0.18)
## Lowest edge of the side panels, above the sill rail.
const SKIRT := SILL + 0.07
## Where the bed's boards lie.
const BED := SILL + 0.27
## How thick the bed's sides and the tailgate are.
const BED_SIDE := 0.05
const HEADLIGHT := 0.105
## An arch is this much wider than its wheel all round, and stands this far above it: a wheel
## pushed up to the end of its springs, turned as far as it goes, stays clear of the edge.
const ARCH_ROOM := 0.11
const ARCH_LIFT := 0.12
## The most an arch leaves of the panel above it.
const ARCH_BELOW_BELT := 0.1
const ARCH_STEPS := 28
## How long a bumper's swept-back ends are, and how far back the front one's go.
const BUMPER_END := 0.3
const BUMPER_SWEEP := 0.13

var hw: float
var hl: float
var wheel_x: float
var wheel_z: float
var radius: float
var tyre: float
## Radius of the wheel arches, and the height of the middle they are drawn round.
var arch: float
var arch_y: float
## Front and back of the cab, as the collision's cab box has them.
var cab_front: float
var cab_back: float
var door_front: float
var door_back: float
var paint: Color
var odd_paint: Color
var odd_door: int
var nose_drop: float

var _rack := true
var _glass := PanelMesh.new()


## The body's parts, [{name, origin, solid, glass}], without wheels.
static func build(values: Dictionary) -> Array[Dictionary]:
	return CarParts.new(values).parts()


func _init(values: Dictionary) -> void:
	hw = float(values["width"]) / 2.0
	hl = float(values["length"]) / 2.0
	wheel_x = values["wheel_x"]
	wheel_z = values["wheel_z"]
	radius = values["wheel_radius"]
	tyre = values["wheel_width"]
	arch = minf(radius + ARCH_ROOM, BELT - ARCH_BELOW_BELT - radius)
	arch_y = radius + clampf(BELT - ARCH_BELOW_BELT - radius - arch, 0.0, ARCH_LIFT)
	cab_front = VoxCar.cab_front(values)
	cab_back = VoxCar.cab_back(values)
	door_front = minf(cab_front - 0.06, wheel_z - arch - 0.09)
	door_back = cab_back + 0.13
	paint = VoxCar.PAINT[int(values["paint"])]
	nose_drop = minf(0.1, (BELT - arch_y - arch) * 0.75)
	# Homemade: one door came off another car.
	var rng := RandomNumberGenerator.new()
	rng.seed = int(values["seed"])
	odd_door = rng.randi_range(-1, 1)
	odd_paint = VoxCar.PAINT[(int(values["paint"]) + rng.randi_range(1, VoxCar.PAINT.size() - 1)) % VoxCar.PAINT.size()]
	_rack = int(values["rack"]) == 1


func parts() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	_part(out, &"Tub", Vector3.ZERO, _tub)
	_part(out, &"Cab", Vector3.ZERO, _cab)
	_part(out, &"Bonnet", Vector3(0.0, BELT + 0.04, cab_front + 0.18), _bonnet)
	for side: int in [1, -1]:
		_part(out, &"DoorLeft" if side > 0 else &"DoorRight", Vector3(side * hw, 0.8, door_front), _door.bind(side))
	_part(out, &"Tailgate", Vector3(0.0, SKIRT + 0.08, -hl + 0.07), _tailgate)
	_part(out, &"BumperFront", Vector3(0.0, SILL + 0.1, hl), _bumper_front)
	_part(out, &"BumperRear", Vector3(0.0, SILL + 0.05, -hl), _bumper_rear)
	if _rack:
		_part(out, &"RoofRack", Vector3(0.0, ROOF, (cab_front + cab_back) / 2.0), _roof_rack)
	for side: int in [1, -1]:
		var at := _headlight_at(side)
		_part(out, &"HeadlightLeft" if side > 0 else &"HeadlightRight", at, _headlight.bind(at))
	for side: int in [1, -1]:
		var at := Vector3(side * (hw - 0.095), BELT - 0.2, -hl + 0.045)
		_part(out, &"TaillightLeft" if side > 0 else &"TaillightRight", at, _taillight.bind(at))
	return out


func _part(out: Array[Dictionary], part_name: StringName, origin: Vector3, make: Callable) -> void:
	var solid := PanelMesh.new()
	_glass = PanelMesh.new()
	_glass.use(PanelMesh.GLASS, GLASS)
	make.call(solid)
	out.append({"name": part_name, "origin": origin, "solid": solid, "glass": _glass})


# --- The skin the side panels, doors and cab are cut from -------------------------------------


## How far out the side is at height `y` of its outline, before the nose narrows it.
func _side_out(y: float) -> float:
	if y > BELT:
		return cab_half_width(hw, y)
	return _wing_out(y)


## Half the cab's width at height `y`: it leans in, a little more towards the roof.
static func cab_half_width(half: float, y: float) -> float:
	var up := y - BELT
	return half - 0.075 - up * 0.13 - up * up * 0.1


func _wing_out(y: float) -> float:
	var out := hw
	if y < 0.8:
		out -= 0.045 * pow((0.8 - y) / 0.35, 2.0)
	else:
		out -= 0.018 * pow((y - 0.8) / 0.3, 2.0)
	if y > BELT - 0.085:
		out -= 0.056 * pow((y - BELT + 0.085) / 0.085, 2.0)
	return out


## The side of the car at `q` (z, height), cab and all.
func _side(q: Vector2, side: int) -> Vector3:
	return _wing(q, side) if q.y <= BELT else Vector3(side * _side_out(q.y), q.y, q.x)


## The side below the belt; the shoulder drops and closes in towards the nose. It runs on a
## little above the belt, so an edge along it knows which way the shoulder slopes.
func _wing(q: Vector2, side: int) -> Vector3:
	var ahead := clampf((q.x - cab_front) / (hl - cab_front), 0.0, 1.0)
	var out := _wing_out(q.y) - 0.05 * ahead * ahead
	out -= 0.02 * pow(clampf((-q.x - hl + 0.6) / 0.6, 0.0, 1.0), 2.0)
	return Vector3(side * out, q.y - _drop(q.x) * smoothstep(_level_to(q.x), BELT, q.y), q.x)


## Below this height at `z` a wing's drop leaves it where it is, so the arch stays round: just
## over the arch, and lower away from it, where there is more panel to take up the slope.
func _level_to(z: float) -> float:
	return arch_y + arch + 0.02 - pow(z - wheel_z, 2.0) / (2.0 * arch)


## How far the wings and the bonnet between them have come down at `z` along the car.
func _drop(z: float) -> float:
	var ahead := clampf((z - cab_front) / (hl - cab_front), 0.0, 1.0)
	return nose_drop * pow(ahead, 1.4) + 0.025 * pow(ahead, 6.0)


func _side_cuts(top: float) -> Array[Vector3]:
	var at: Array[float] = []
	for y: float in [0.57, 0.66, 0.8, 0.94, BELT - 0.085, BELT - 0.055, BELT - 0.03, BELT - 0.001, BELT + 0.003, 1.42, 1.68]:
		if y < top:
			at.append(y)
	return PanelMesh.rows(at)


## A lower side panel from `z0` to `z1` with the arch of the wheel at `at` cut out of it.
func _quarter(m: PanelMesh, side: int, z0: float, z1: float, at: float, depth: float) -> void:
	var half := minf(arch, (z1 - z0) / 2.0 - 0.06)
	var middle := clampf(at, z0 + 0.05 + half, z1 - 0.05 - half)
	# The shortest cars leave a stub too small for an arch to reach above the skirt.
	var arched := half > absf(SKIRT - arch_y) + 0.03
	var outline := PackedVector2Array([Vector2(z0, SKIRT)])
	if arched:
		var low := asin(clampf((SKIRT - arch_y) / half, -1.0, 1.0))
		for i in ARCH_STEPS + 1:
			var a := lerpf(PI - low, low, float(i) / ARCH_STEPS)
			outline.append(Vector2(middle, arch_y) + Vector2(cos(a), sin(a)) * half)
	outline.append_array([Vector2(z1, SKIRT), Vector2(z1, BELT), Vector2(z0, BELT)])
	var cuts := _side_cuts(BELT)
	cuts.append_array(PanelMesh.columns([z0 + (z1 - z0) * 0.25, middle, z0 + (z1 - z0) * 0.75, z1 - 0.12] as Array[float]))
	m.use(PanelMesh.PAINT, paint)
	m.panel(outline, [], cuts, _wing.bind(side), Vector3(side, 0.0, 0.0), 0.009, depth, 0.02)
	if arched:
		_arch_trim(m, side, middle, half)


## The lip bolted round an arch to cover the wider tyres, and the liner under it.
func _arch_trim(m: PanelMesh, side: int, at: float, half: float) -> void:
	var out := Vector3(side, 0.0, 0.0)
	var from := hw - 0.05
	var reach := maxf(wheel_x + tyre / 2.0 + 0.025 - from, 0.06)
	var path := PackedVector3Array()
	var low := asin(clampf((SKIRT - 0.03 - arch_y) / half, -1.0, 1.0))
	for i in ARCH_STEPS + 1:
		var a := lerpf(low, PI - low, float(i) / ARCH_STEPS)
		path.append(Vector3(side * from, arch_y + sin(a) * (half - 0.004), at + cos(a) * (half - 0.004)))
	# Which way is out from the arch depends on the side the path is seen from.
	var up := 1.0 if (path[1] - path[0]).cross(out).dot(path[0] - Vector3(path[0].x, arch_y, at)) > 0.0 else -1.0
	m.use(PanelMesh.PLASTIC, TRIM)
	var profile := PackedVector2Array([Vector2(0.0, 0.0), Vector2(reach - 0.006, -0.004), Vector2(reach, 0.002), Vector2(reach, 0.016), Vector2(reach - 0.012, 0.03), Vector2(0.066, 0.058), Vector2(0.0, 0.062)])
	for i in profile.size():
		profile[i].y *= up
	m.swept(path, profile, out, 0.7, 0.0)
	m.use(PanelMesh.STEEL, BARE)
	for i in 7:
		var a := lerpf(low + 0.12, PI - low - 0.12, i / 6.0)
		m.bolt(Vector3(side * (from + 0.062), arch_y + sin(a) * (half + 0.046), at + cos(a) * (half + 0.046)), Vector3(side * 0.8, sin(a) * 0.6, cos(a) * 0.6), 0.008)
	var inner := _well_inside()
	m.use(PanelMesh.DARK_METAL, TRIM)
	m.frame = Transform3D(Basis.IDENTITY, Vector3(0.0, arch_y, at))
	var deep := half + 0.015
	# Ends level with the panels' lower edge on both sides.
	var round_to := acos(clampf((SKIRT - 0.02 - arch_y) / deep, -1.0, 1.0))
	var well := PackedVector2Array([Vector2(deep, side * inner), Vector2(deep, side * (hw - 0.03))])
	for turned_in: bool in [false, true]:
		var profile_in := well.duplicate()
		if turned_in == (side > 0):
			profile_in.reverse()
		m.turned(profile_in, 16, 0.6, 0.0, -round_to, round_to * 2.0)
	for facing: int in [1, -1]:
		m.fan(Vector3(side * inner, 0.0, 0.0), Vector3(facing, 0.0, 0.0), deep, 16, -round_to, round_to * 2.0)
	m.frame = Transform3D.IDENTITY


# --- Parts ----------------------------------------------------------------------------------


## Everything the rest hangs on: frame rails, floor, engine bay, wings, bed sides and nose.
func _tub(m: PanelMesh) -> void:
	var nose := hl - 0.125
	var tail := -hl + 0.1
	for side: int in [1, -1]:
		_quarter(m, side, door_front + GAP, nose, wheel_z, 0.016)
		# Closes the space between the front flare's end and the bumper.
		var flare := wheel_z + arch + 0.03
		if nose - 0.04 - flare > 0.01:
			m.use(PanelMesh.PLASTIC, TRIM)
			m.box(Vector3(side * (hw - 0.062), SKIRT, (flare + nose - 0.04) / 2.0), Vector3(0.11, 0.07, nose - 0.04 - flare), 0.008)
		_quarter(m, side, tail, cab_back - GAP, -wheel_z, BED_SIDE - 0.005)
		# Sill rail under the door, and a step made of tube outside it.
		var from := door_front + 0.01
		var to := cab_back + 0.01
		m.use(PanelMesh.PAINT, paint.darkened(0.12))
		m.box(Vector3(side * (hw - 0.085), SKIRT - 0.045, (from + to) / 2.0), Vector3(0.09, 0.075, from - to), 0.018)
		var step_in := hw - 0.1
		var step_out := hw + 0.035
		var y := SILL - 0.045
		m.use(PanelMesh.DARK_METAL, FRAME)
		m.tube(PanelMesh.bent(PackedVector3Array([Vector3(side * step_in, y, from - 0.1), Vector3(side * step_out, y, from - 0.2), Vector3(side * step_out, y, to + 0.12), Vector3(side * step_in, y, to + 0.02)]), 0.07), 0.026, 10)
		m.tube(PackedVector3Array([Vector3(side * step_in, y, (from + to) / 2.0), Vector3(side * step_out, y, (from + to) / 2.0)]), 0.02, 6)
		# The rail along the top of the bed, on its stakes.
		var rail_z0 := tail + 0.05
		var rail_z1 := cab_back - 0.06
		var rail_x := side * (_side_out(BELT) - 0.022)
		m.tube(PanelMesh.bent(PackedVector3Array([Vector3(rail_x, BELT - 0.03, rail_z0), Vector3(rail_x, BELT + 0.07, rail_z0 + 0.03), Vector3(rail_x, BELT + 0.07, rail_z1 - 0.03), Vector3(rail_x, BELT - 0.03, rail_z1)]), 0.05), 0.017, 8)
		# The post the tail lamp sits on.
		m.use(PanelMesh.PAINT, paint)
		m.box(Vector3(side * (hw - 0.1), (SKIRT + BELT) / 2.0 - 0.01, tail - 0.005), Vector3(0.125, BELT - SKIRT - 0.05, 0.08), 0.014)
		# Frame rails.
		m.use(PanelMesh.DARK_METAL, FRAME)
		m.box(Vector3(side * 0.36, SILL - 0.05, 0.0), Vector3(0.08, 0.11, hl * 2.0 - 0.3), 0.008)
	m.use(PanelMesh.DARK_METAL, FRAME)
	for z: float in [hl - 0.3, cab_front, cab_back, -wheel_z, -hl + 0.25]:
		m.box(Vector3(0.0, SILL - 0.05, z), Vector3(0.7, 0.07, 0.07), 0.006)
	# Cab floor and the wall to the engine.
	m.use(PanelMesh.DARK_METAL, INSIDE.darkened(0.3))
	m.box(Vector3(0.0, SKIRT - 0.03, (door_front + cab_back) / 2.0), Vector3(hw * 2.0 - 0.22, 0.05, door_front - cab_back + 0.1), 0.005)
	m.box(Vector3(0.0, (SKIRT + BELT) / 2.0 - 0.02, door_front + 0.07), Vector3(hw * 2.0 - 0.14, BELT - SKIRT, 0.04), 0.005)
	_engine(m)
	_bed(m)
	_nose(m)
	# Exhaust out behind the back wheel.
	m.use(PanelMesh.STEEL, Color(0.38, 0.3, 0.24))
	m.tube(PanelMesh.bent(PackedVector3Array([Vector3(-0.22, SILL - 0.1, 0.4), Vector3(-0.22, SILL - 0.1, -hl + 0.55), Vector3(-0.45, SILL - 0.13, -hl + 0.3), Vector3(-0.5, SILL - 0.13, -hl - 0.03)]), 0.12), 0.028, 10)


## What shows through the grille and the arches, and once the bonnet is off.
func _engine(m: PanelMesh) -> void:
	var front := hl - 0.215
	var back := door_front + 0.12
	m.use(PanelMesh.DARK_METAL, Color(0.06, 0.06, 0.065))
	m.box(Vector3(0.0, 0.8, front), Vector3(hw * 2.0 - 0.18, 0.5, 0.05), 0.006)
	m.use(PanelMesh.DARK_METAL, Color(0.14, 0.14, 0.14))
	m.box(Vector3(0.0, 0.68, (front + back) / 2.0 - 0.03), Vector3(0.42, 0.42, front - back - 0.2), 0.03)
	m.use(PanelMesh.PAINT, Color(0.42, 0.1, 0.07))
	m.box(Vector3(0.0, 0.93, (front + back) / 2.0 - 0.03), Vector3(0.26, 0.08, front - back - 0.3), 0.025)


func _bed(m: PanelMesh) -> void:
	var z0 := -hl + 0.13
	var z1 := cab_back - 0.02
	var well := _well_inside()
	_boards(m, -well, well, z0, z1, 7)
	# The wheels come up through the rest of it, so there are only corners left there.
	var clear := arch + 0.02
	for side: int in [1, -1]:
		for corner: Vector2 in [Vector2(z0, -wheel_z - clear), Vector2(-wheel_z + clear, z1)]:
			if corner.y - corner.x > 0.03:
				_boards(m, minf(side * well, side * (hw - 0.065)), maxf(side * well, side * (hw - 0.065)), corner.x, corner.y, 2)


## Planks along the bed on a sheet of steel.
func _boards(m: PanelMesh, x0: float, x1: float, z0: float, z1: float, count: int) -> void:
	var middle := (z0 + z1) / 2.0
	m.use(PanelMesh.DARK_METAL, FRAME)
	m.box(Vector3((x0 + x1) / 2.0, BED - 0.055, middle), Vector3(x1 - x0, 0.05, z1 - z0), 0.005)
	var wide := (x1 - x0) / count
	for i in count:
		m.use(PanelMesh.WOOD, PLANK.darkened(0.12 * float((i * 5) % 3)))
		m.box(Vector3(x0 + wide * (i + 0.5), BED - 0.015, middle), Vector3(wide - 0.007, 0.03, z1 - z0), 0.004)


## How far in from the car's side a wheel's well reaches, measured from the middle of the car.
func _well_inside() -> float:
	return maxf(wheel_x - tyre / 2.0 - 0.22, 0.2)


## The front between the wings: round holes for the lamps and an opening with bars for air.
func _nose(m: PanelMesh) -> void:
	var top := _nose_top()
	# As wide as the wings leave room for at each height.
	var right := PackedVector2Array()
	for y: float in [SKIRT + 0.02, 0.66, 0.8, top - 0.06, top]:
		right.append(Vector2(_wing(Vector2(hl - 0.13, y), 1).x - GAP - 0.004, y))
	var outline := right.duplicate()
	for i in range(right.size() - 1, -1, -1):
		outline.append(Vector2(-right[i].x, right[i].y))
	var holes: Array[PackedVector2Array] = []
	for side: int in [1, -1]:
		var at := _headlight_at(side)
		holes.append(PanelMesh.circle(Vector2(at.x, at.y), HEADLIGHT + 0.004, 24))
	var grille := maxf(_headlight_at(1).x - HEADLIGHT - 0.055, 0.15)
	holes.append(PanelMesh.rectangle(Vector2(-grille, 0.71), Vector2(grille, top - 0.055), 0.03))
	var cuts := PanelMesh.rows([_headlight_at(1).y] as Array[float])
	cuts.append_array(PanelMesh.columns([-grille * 0.5, 0.0, grille * 0.5] as Array[float]))
	m.use(PanelMesh.PAINT, paint)
	m.panel(PanelMesh.rounded(outline, PackedFloat32Array([0.02, 0.1, 0.1, 0.05, 0.03, 0.03, 0.05, 0.1, 0.1, 0.02]), 2), holes, cuts, _nose_face, Vector3.BACK, 0.012, 0.05, 0.015)
	m.use(PanelMesh.DARK_METAL, FRAME)
	var bars := 11
	for i in bars:
		var x := lerpf(-grille, grille, (i + 0.5) / bars)
		var z := _nose_face(Vector2(x, 0.8)).z - 0.022
		m.box(Vector3(x, (0.7 + top - 0.045) / 2.0, z), Vector3(0.02, top - 0.045 - 0.7, 0.03), 0.006)
	m.tube(PackedVector3Array([Vector3(-grille, 0.8, hl - 0.135), Vector3(grille, 0.8, hl - 0.135)]), 0.009, 6)


func _nose_top() -> float:
	return BELT - _drop(hl - 0.13) - 0.016


func _nose_face(q: Vector2) -> Vector3:
	return Vector3(q.x, q.y, hl - 0.085 - 0.05 * pow(q.x / hw, 2.0) - 0.05 * (q.y - 0.7))


func _headlight_at(side: int) -> Vector3:
	var q := Vector2(side * (hw - 0.235), 0.825)
	return _nose_face(q)


## Roof, pillars, windscreen and back wall, with the seats, dash and steering wheel inside.
func _cab(m: PanelMesh) -> void:
	var low := _screen_line(BELT + 0.012)
	var high := _screen_line(ROOF - 0.055)
	var door_top := ROOF - 0.112
	var lean := _screen_line(door_top) - 0.08
	for side: int in [1, -1]:
		var post := PanelMesh.rounded(PackedVector2Array([
			Vector2(cab_back + 0.012, SKIRT), Vector2(door_back - GAP, SKIRT), Vector2(door_back - GAP + 0.01, door_top + GAP),
			Vector2(lean + GAP, door_top + GAP), Vector2(door_front + GAP, BELT + 0.012),
			Vector2(low, BELT + 0.012), Vector2(high, ROOF - 0.055), Vector2(cab_back + 0.06, ROOF - 0.055), Vector2(cab_back + 0.012, BELT)]),
			PackedFloat32Array([0.01, 0.01, 0.085, 0.1, 0.02, 0.012, 0.02, 0.04, 0.2]), 4)
		var cuts := _side_cuts(ROOF)
		m.use(PanelMesh.PAINT, paint)
		m.panel(post, [], cuts, _side.bind(side), Vector3(side, 0.0, 0.0), 0.007, 0.035, 0.009)
		# Drip rail along the edge of the roof.
		var gutter := PackedVector3Array()
		for i in 5:
			gutter.append(_side(Vector2(lerpf(cab_back + 0.07, high - 0.01, i / 4.0), ROOF - 0.05), side) + Vector3(side * 0.004, 0.0, 0.0))
		m.use(PanelMesh.PLASTIC, TRIM)
		m.tube(gutter, 0.009, 6)
	var eave := _side_out(ROOF - 0.055) + 0.004
	var roof := PanelMesh.rounded(PackedVector2Array([Vector2(-eave, cab_back + 0.035), Vector2(eave, cab_back + 0.035), Vector2(eave, high + 0.03), Vector2(-eave, high + 0.03)]), PackedFloat32Array([0.06]), 4)
	var ribs: Array[float] = []
	for x: float in [-0.55, -0.35, -0.12, 0.12, 0.35, 0.55]:
		ribs.append(x * eave / 0.75)
	var over := PanelMesh.columns(ribs)
	over.append_array(PanelMesh.rows([lerpf(cab_back, high, 0.25), lerpf(cab_back, high, 0.5), lerpf(cab_back, high, 0.75)] as Array[float]))
	m.use(PanelMesh.PAINT, paint)
	m.panel(roof, [], over, _roof_face.bind(eave), Vector3.UP, 0.045, 0.062, 0.01)
	_windscreen(m)
	_back_wall(m)
	_cowl(m)
	_inside(m)


func _roof_face(q: Vector2, eave: float) -> Vector3:
	var along := clampf((q.y - (cab_front + cab_back) / 2.0) / 0.7, -1.2, 1.2)
	return Vector3(q.x, ROOF + 0.012 - 0.026 * pow(q.x / eave, 2.0) - 0.014 * along * along, q.y)


## How far forward the windscreen is at height `y`.
func _screen_line(y: float) -> float:
	return screen_line(cab_front, y)


static func screen_line(front: float, y: float) -> float:
	return front + 0.15 - (y - BELT) * 0.6


## A point of the windscreen: `q` is across and height; it bows out in the middle.
func _screen_face(q: Vector2) -> Vector3:
	return Vector3(q.x, q.y, _screen_line(q.y) + 0.012 - 0.05 * pow(q.x / hw, 2.0) + 0.02)


func _windscreen(m: PanelMesh) -> void:
	var y0 := BELT + 0.0
	var y1 := ROOF - 0.05
	var x0 := _side_out(BELT + 0.01) - 0.006
	var x1 := _side_out(y1) - 0.006
	var bend: Array[float] = [-0.55 * hw, -0.28 * hw, 0.0, 0.28 * hw, 0.55 * hw]
	var hole := PanelMesh.rounded(PackedVector2Array([Vector2(-x0 + 0.075, y0 + 0.075), Vector2(x0 - 0.075, y0 + 0.075), Vector2(x1 - 0.055, y1 - 0.045), Vector2(-x1 + 0.055, y1 - 0.045)]), PackedFloat32Array([0.05]), 4)
	var outline := PanelMesh.rounded(PackedVector2Array([Vector2(-x0, y0), Vector2(x0, y0), Vector2(x1, y1), Vector2(-x1, y1)]), PackedFloat32Array([0.02]), 2)
	m.use(PanelMesh.PAINT, paint)
	m.panel(outline, [hole], PanelMesh.columns(bend), _screen_face, Vector3(0.0, 0.5, 1.0), 0.008, 0.03, 0.01)
	_glaze(m, hole, PanelMesh.columns(bend), _screen_face, Vector3(0.0, 0.5, 1.0))
	# Wipers, parked.
	m.use(PanelMesh.DARK_METAL, TRIM)
	for x: float in [0.12, -0.5]:
		var foot := _screen_face(Vector2(x * hw, y0 + 0.035)) + Vector3(0.0, 0.008, 0.012)
		var tip := _screen_face(Vector2((x + 0.48) * hw, y0 + 0.115)) + Vector3(0.0, 0.006, 0.01)
		m.tube(PackedVector3Array([foot, foot.lerp(tip, 0.5) + Vector3(0.0, 0.012, 0.012), tip]), 0.006, 5)
		var blade := (tip - foot).normalized() * 0.2
		m.box(tip - blade * 0.1, Vector3(0.36, 0.012, 0.012), 0.003, Basis(Quaternion(Vector3.RIGHT, (tip - foot).normalized())))


## Glass in `hole`, with the rubber seal that holds it.
func _glaze(m: PanelMesh, hole: PackedVector2Array, cuts: Array[Vector3], surface: Callable, outward: Vector3) -> void:
	_glass.sheet(hole, cuts, surface, outward, 0.014)
	var seal := PackedVector3Array()
	for q in PanelMesh.close_set(hole, 0.2):
		seal.append((surface.call(q) as Vector3) - PanelMesh.normal_at(surface, q, outward) * 0.008)
	m.use(PanelMesh.RUBBER, TRIM)
	m.tube(seal, 0.0095, 5, true)


func _back_wall(m: PanelMesh) -> void:
	var y1 := ROOF - 0.05
	var face := func(q: Vector2) -> Vector3:
		return Vector3(q.x, q.y, cab_back + 0.004 + 0.07 * maxf(q.y - BELT, 0.0) + 0.012 * pow(q.x / hw, 2.0))
	var x0 := _side_out(0.9) - 0.03
	var x1 := _side_out(y1) - 0.006
	var xb := _side_out(BELT) - 0.006
	var outline := PanelMesh.rounded(PackedVector2Array([Vector2(-x0, SKIRT + 0.03), Vector2(x0, SKIRT + 0.03), Vector2(x0, BELT - 0.07), Vector2(xb, BELT + 0.01), Vector2(x1, y1), Vector2(-x1, y1), Vector2(-xb, BELT + 0.01), Vector2(-x0, BELT - 0.07)]), PackedFloat32Array([0.02]), 2)
	var hole := PanelMesh.rounded(PackedVector2Array([Vector2(-xb + 0.13, BELT + 0.1), Vector2(xb - 0.13, BELT + 0.1), Vector2(x1 - 0.1, y1 - 0.09), Vector2(-x1 + 0.1, y1 - 0.09)]), PackedFloat32Array([0.06]), 4)
	var cuts := PanelMesh.rows([BELT, 1.42] as Array[float])
	m.use(PanelMesh.PAINT, paint)
	m.panel(outline, [hole], cuts, face, Vector3.FORWARD, 0.008, 0.03, 0.012)
	_glaze(m, hole, PanelMesh.rows([1.42] as Array[float]), face, Vector3.FORWARD)


## The strip between bonnet and windscreen, with its air slots.
func _cowl(m: PanelMesh) -> void:
	var z := cab_front + 0.115
	m.use(PanelMesh.PLASTIC, TRIM)
	m.box(Vector3(0.0, BELT - 0.01, z), Vector3(_side_out(BELT) * 2.0 - 0.03, 0.05, 0.12), 0.012)


func _inside(m: PanelMesh) -> void:
	var middle := hw * 0.46
	m.use(PanelMesh.PLASTIC, INSIDE.darkened(0.45))
	var dash_z := cab_front - 0.12
	var wide := _side_out(BELT) * 2.0 - 0.1
	m.swept(PackedVector3Array([Vector3(-wide / 2.0, 0.96, dash_z), Vector3(wide / 2.0, 0.96, dash_z)]), PackedVector2Array([Vector2(-0.12, 0.2), Vector2(-0.14, -0.06), Vector2(0.02, -0.14), Vector2(0.11, -0.13), Vector2(0.155, -0.08), Vector2(0.15, 0.2)]), Vector3.UP, 0.7, 0.0)
	# Dials behind the wheel.
	m.use(PanelMesh.STEEL, Color(0.8, 0.8, 0.76))
	for x: float in [-0.065, 0.065]:
		m.frame = Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(middle + x, 1.04, dash_z - 0.143))
		m.turned(PackedVector2Array([Vector2(0.045, 0.0), Vector2(0.045, 0.012), Vector2(0.038, 0.014), Vector2(0.036, 0.004), Vector2(0.0, 0.004)]), 14, 0.5)
	m.frame = Transform3D.IDENTITY
	for side: int in [1, -1]:
		m.use(PanelMesh.FABRIC, SEAT)
		var x := side * middle
		m.box(Vector3(x, 0.7, door_back + 0.44), Vector3(0.48, 0.15, 0.5), 0.045, Basis(Vector3.RIGHT, -0.08))
		m.box(Vector3(x, 1.03, door_back + 0.16), Vector3(0.46, 0.6, 0.13), 0.05, Basis(Vector3.RIGHT, -0.17))
		m.box(Vector3(x, 1.41, door_back + 0.09), Vector3(0.25, 0.15, 0.09), 0.035, Basis(Vector3.RIGHT, -0.17))
		m.use(PanelMesh.DARK_METAL, FRAME)
		m.box(Vector3(x, 0.58, door_back + 0.44), Vector3(0.36, 0.1, 0.42), 0.01)
	# Steering wheel on the left, tilted towards the driver, on its column.
	var hub := Vector3(middle, 1.09, dash_z - 0.27)
	m.frame = Transform3D(Basis(Vector3.RIGHT, -1.12), hub)
	m.use(PanelMesh.RUBBER, TRIM)
	var ring := PackedVector3Array()
	for i in 20:
		ring.append(Vector3(cos(TAU * i / 20.0), 0.0, sin(TAU * i / 20.0)) * 0.175)
	m.tube(ring, 0.014, 6, true)
	m.use(PanelMesh.STEEL, BARE.darkened(0.2))
	for a: float in [0.0, PI * 0.5, PI]:
		m.box(Vector3(cos(a), -0.06, sin(a)) * 0.09, Vector3(0.17, 0.006, 0.026), 0.002, Basis(Vector3.UP, -a))
	m.use(PanelMesh.PLASTIC, TRIM)
	m.box(Vector3(0.0, 0.0, 0.0), Vector3(0.07, 0.03, 0.07), 0.012)
	m.frame = Transform3D.IDENTITY
	m.tube(PackedVector3Array([hub, Vector3(middle, 0.98, dash_z)]), 0.02, 8)
	m.use(PanelMesh.DARK_METAL, FRAME)
	m.tube(PackedVector3Array([Vector3(0.0, SKIRT, cab_front - 0.42), Vector3(0.0, 0.86, cab_front - 0.5)]), 0.01, 6)
	m.use(PanelMesh.PLASTIC, TRIM)
	m.box(Vector3(0.0, 0.88, cab_front - 0.505), Vector3(0.045, 0.05, 0.045), 0.018)


func _bonnet_face(q: Vector2) -> Vector3:
	var back := cab_front + 0.18
	var ahead := clampf((q.y - back) / (hl - 0.1 - back), 0.0, 1.0)
	var y := BELT + 0.055 - _drop(q.y)
	y -= 0.028 * pow(q.x / hw, 2.0)
	# A raised middle for the engine under it, running out before the front edge.
	y += 0.026 * smoothstep(0.37, 0.29, absf(q.x)) * smoothstep(1.0, 0.8, ahead)
	return Vector3(q.x, y, q.y)


func _bonnet(m: PanelMesh) -> void:
	var back := cab_front + 0.18
	var front := hl - 0.1
	var wide := _side_out(BELT) - 0.022
	var tip := wide - 0.043
	var outline := PanelMesh.rounded(PackedVector2Array([Vector2(-wide, back), Vector2(wide, back), Vector2(lerpf(wide, tip, 0.4), lerpf(back, front, 0.6)), Vector2(tip, front), Vector2(-tip, front), Vector2(-lerpf(wide, tip, 0.4), lerpf(back, front, 0.6))]), PackedFloat32Array([0.02, 0.02, 0.4, 0.07, 0.07, 0.4]), 4)
	var cuts := PanelMesh.columns([-0.62 * hw / 0.95, -0.37, -0.33, -0.29, -0.12, 0.12, 0.29, 0.33, 0.37, 0.62 * hw / 0.95] as Array[float])
	cuts.append_array(PanelMesh.rows([lerpf(back, front, 0.25), lerpf(back, front, 0.5), lerpf(back, front, 0.7), lerpf(back, front, 0.8), lerpf(back, front, 0.9)] as Array[float]))
	m.use(PanelMesh.PAINT, paint)
	m.panel(outline, [], cuts, _bonnet_face, Vector3.UP, 0.028, 0.055, 0.014)
	# Louvres let the heat out either side of the middle.
	for side: int in [1, -1]:
		for i in 5:
			var at := _bonnet_face(Vector2(side * 0.52 * hw / 0.95, lerpf(back, front, 0.22 + i * 0.09)))
			m.use(PanelMesh.PAINT, paint)
			m.box(at + Vector3(0.0, 0.002, 0.0), Vector3(0.17, 0.02, 0.034), 0.006, Basis(Vector3.RIGHT, -0.2))
			m.use(PanelMesh.PLASTIC, TRIM)
			m.box(at + Vector3(0.0, 0.004, -0.022), Vector3(0.155, 0.012, 0.014), 0.002)
		# Rubber catches hold it down at the front.
		var catch_at := _bonnet_face(Vector2(side * 0.6 * hw, front - 0.045))
		m.use(PanelMesh.RUBBER, TRIM)
		m.box(catch_at + Vector3(0.0, 0.004, 0.012), Vector3(0.035, 0.022, 0.08), 0.007, Basis(Vector3.RIGHT, 0.5))


func _door(m: PanelMesh, side: int) -> void:
	var top := ROOF - 0.112
	var lean := _screen_line(top) - 0.08
	var skin := paint if side != odd_door else odd_paint
	var outline := PanelMesh.rounded(PackedVector2Array([Vector2(door_back, SKIRT), Vector2(door_front, SKIRT), Vector2(door_front, BELT + 0.012), Vector2(lean, top), Vector2(door_back + 0.01, top)]), PackedFloat32Array([0.04, 0.04, 0.03, 0.09, 0.08]), 4)
	var hole := PanelMesh.rounded(PackedVector2Array([Vector2(door_back + 0.062, BELT + 0.035), Vector2(door_front - 0.075, BELT + 0.035), Vector2(lean - 0.045, top - 0.052), Vector2(door_back + 0.068, top - 0.052)]), PackedFloat32Array([0.035, 0.05, 0.07, 0.05]), 4)
	var skin_face := _side.bind(side)
	var out := Vector3(side, 0.0, 0.0)
	m.use(PanelMesh.PAINT, skin)
	m.panel(outline, [hole], _side_cuts(top), skin_face, out, 0.008, 0.04, 0.012)
	_glaze(m, hole, PanelMesh.rows([1.42] as Array[float]), skin_face, out)
	# A pressed panel's worth of card on the inside, handle and hinges outside.
	m.use(PanelMesh.PLASTIC, INSIDE)
	m.box(Vector3(side * (hw - 0.085), 0.82, (door_front + door_back) / 2.0), Vector3(0.03, 0.42, door_front - door_back - 0.16), 0.01)
	m.use(PanelMesh.DARK_METAL, TRIM)
	var grip := skin_face.call(Vector2(door_back + 0.15, BELT - 0.17)) as Vector3
	m.box(grip - out * 0.004, Vector3(0.012, 0.06, 0.17), 0.005)
	m.box(grip + out * 0.018, Vector3(0.018, 0.026, 0.14), 0.007)
	for z: float in [-0.055, 0.055]:
		m.box(grip + out * 0.006 + Vector3(0.0, 0.0, z), Vector3(0.024, 0.024, 0.024), 0.005)
	for y: float in [0.66, 0.96]:
		var hinge := skin_face.call(Vector2(door_front + 0.004, y)) as Vector3
		m.use(PanelMesh.PAINT, skin.darkened(0.15))
		m.box(hinge + out * 0.006 + Vector3(0.0, 0.0, -0.035), Vector3(0.014, 0.05, 0.075), 0.005)
		m.use(PanelMesh.STEEL, BARE.darkened(0.3))
		m.tube(PackedVector3Array([hinge + out * 0.013 + Vector3(0.0, -0.036, 0.0), hinge + out * 0.013 + Vector3(0.0, 0.036, 0.0)]), 0.009, 8)
	# Mirror on a bent arm.
	var foot := skin_face.call(Vector2(door_front - 0.035, BELT - 0.05)) as Vector3
	var head := foot + Vector3(side * 0.17, 0.2, 0.03)
	m.use(PanelMesh.DARK_METAL, TRIM)
	m.tube(PanelMesh.bent(PackedVector3Array([foot, foot + Vector3(side * 0.13, 0.03, 0.02), head]), 0.06), 0.009, 6)
	m.use(PanelMesh.PLASTIC, TRIM)
	var turn := Basis(Vector3.UP, side * -0.12)
	m.box(head, Vector3(0.14, 0.2, 0.045), 0.02, turn)
	m.use(PanelMesh.MIRROR, Color(0.8, 0.83, 0.85))
	m.box(head + turn * Vector3(0.0, 0.0, -0.0225), Vector3(0.112, 0.17, 0.004), 0.001, turn)


func _tailgate_face(q: Vector2) -> Vector3:
	# Two pressed ribs stiffen it, short of its ends.
	var ribs := 0.0
	for y: float in [0.76, 0.96]:
		ribs += smoothstep(0.055, 0.035, absf(q.y - y))
	ribs *= smoothstep(hw - 0.24, hw - 0.27, absf(q.x))
	return Vector3(q.x, q.y, -hl + 0.075 - 0.02 * ribs)


func _tailgate(m: PanelMesh) -> void:
	var wide := hw - 0.17
	var outline := PanelMesh.rectangle(Vector2(-wide, SKIRT + 0.06), Vector2(wide, BELT - 0.02), 0.018, 2)
	var lines: Array[float] = []
	for y: float in [0.76, 0.96]:
		lines.append_array([y - 0.055, y - 0.035, y + 0.035, y + 0.055])
	var cuts := PanelMesh.rows(lines)
	cuts.append_array(PanelMesh.columns([-hw + 0.24, -hw + 0.27, hw - 0.27, hw - 0.24] as Array[float]))
	m.use(PanelMesh.PAINT, paint)
	m.panel(outline, [], cuts, _tailgate_face, Vector3.FORWARD, 0.009, 0.045, 0.012)
	m.use(PanelMesh.DARK_METAL, TRIM)
	m.box(Vector3(0.0, BELT - 0.075, -hl + 0.07), Vector3(0.2, 0.06, 0.014), 0.005)
	m.box(Vector3(0.0, BELT - 0.07, -hl + 0.055), Vector3(0.14, 0.022, 0.018), 0.006)
	for side: int in [1, -1]:
		m.tube(PackedVector3Array([Vector3(side * (wide - 0.12), SKIRT + 0.06, -hl + 0.068), Vector3(side * (wide - 0.02), SKIRT + 0.06, -hl + 0.068)]), 0.016, 8)


## A bumper of folded plate: across at `z`, its ends swept back by `back`.
func _plate_bumper(m: PanelMesh, z: float, back: float, low: float, high: float, thick: float) -> void:
	var wide := hw + 0.045
	var way := signf(z)
	var path := PanelMesh.bent(PackedVector3Array([Vector3(-wide, 0.0, z - way * back), Vector3(-wide + BUMPER_END, 0.0, z), Vector3(wide - BUMPER_END, 0.0, z), Vector3(wide, 0.0, z - way * back)]), 0.1, 4)
	var profile := PackedVector2Array([Vector2(low, thick), Vector2(low, 0.025), Vector2(low + 0.035, 0.0), Vector2(high - 0.045, 0.0), Vector2(high, 0.04), Vector2(high, thick)])
	if way > 0.0:
		for i in profile.size():
			profile[i].y = -profile[i].y
	m.use(PanelMesh.DARK_METAL, FRAME.lightened(0.06))
	m.swept(path, profile, Vector3.UP, 0.4)


func _bumper_front(m: PanelMesh) -> void:
	var low := SILL - 0.045
	var high := SILL + 0.18
	_plate_bumper(m, hl + 0.06, BUMPER_SWEEP, low, high, 0.13)
	# A hoop of tube over the grille.
	m.use(PanelMesh.DARK_METAL, FRAME)
	var x := maxf(hw - 0.42, 0.3)
	var z := hl + 0.02
	m.tube(PanelMesh.bent(PackedVector3Array([Vector3(-x, high - 0.03, z), Vector3(-x, 0.99, z - 0.02), Vector3(x, 0.99, z - 0.02), Vector3(x, high - 0.03, z)]), 0.12, 6), 0.024, 10)
	m.tube(PackedVector3Array([Vector3(-x, 0.8, z - 0.01), Vector3(x, 0.8, z - 0.01)]), 0.016, 8)
	for side: int in [1, -1]:
		# Tow hooks, turn lamps and the bolts that hold it on.
		m.use(PanelMesh.STEEL, Color(0.55, 0.2, 0.1))
		m.tube(PanelMesh.bent(PackedVector3Array([Vector3(side * 0.3, 0.47, hl + 0.05), Vector3(side * 0.3, 0.47, hl + 0.12), Vector3(side * 0.38, 0.47, hl + 0.12), Vector3(side * 0.38, 0.47, hl + 0.05)]), 0.035, 3), 0.011, 6)
		m.use(PanelMesh.LAMP, AMBER)
		m.box(Vector3(side * (hw - 0.13), high - 0.105, hl + 0.06 - BUMPER_SWEEP * 0.42), Vector3(0.13, 0.05, 0.03), 0.01, Basis(Vector3.UP, side * atan(BUMPER_SWEEP / BUMPER_END)))
		m.use(PanelMesh.STEEL, BARE)
		for y: float in [low + 0.075, high - 0.09]:
			m.bolt(Vector3(side * 0.5, y, hl + 0.06), Vector3.BACK, 0.013)


func _bumper_rear(m: PanelMesh) -> void:
	var low := SILL - 0.05
	var high := SILL + 0.1
	_plate_bumper(m, -hl - 0.075, 0.1, low, high, 0.17)
	m.use(PanelMesh.STEEL, BARE)
	for side: int in [1, -1]:
		m.bolt(Vector3(side * 0.45, (low + high) / 2.0, -hl - 0.075), Vector3.FORWARD, 0.013)
	# Hitch.
	m.box(Vector3(0.0, low + 0.004, -hl - 0.12), Vector3(0.08, 0.02, 0.14), 0.005)
	m.frame = Transform3D(Basis(Vector3.BACK, PI / 2.0), Vector3(0.0, low + 0.012, -hl - 0.15))
	m.turned(PackedVector2Array([Vector2(0.012, 0.0), Vector2(0.012, 0.025), Vector2(0.024, 0.036), Vector2(0.028, 0.05), Vector2(0.02, 0.068), Vector2(0.0, 0.075)]), 10, 1.2)
	m.frame = Transform3D.IDENTITY
	# Number plate, hung crooked.
	m.use(PanelMesh.PAINT, Color(0.72, 0.68, 0.5))
	m.box(Vector3(-0.28, (low + high) / 2.0, -hl - 0.08), Vector3(0.3, 0.09, 0.008), 0.002, Basis(Vector3.BACK, 0.05))


func _headlight(m: PanelMesh, at: Vector3) -> void:
	m.frame = Transform3D(Basis(Vector3.UP, -PI / 2.0), at)
	var r := HEADLIGHT
	m.use(PanelMesh.STEEL, Color(0.75, 0.75, 0.74))
	m.turned(PackedVector2Array([Vector2(r + 0.012, -0.012), Vector2(r + 0.012, 0.008), Vector2(r + 0.004, 0.018), Vector2(r - 0.008, 0.016), Vector2(r - 0.012, 0.004)]), 24, 0.7, 0.8)
	m.use(PanelMesh.MIRROR, Color(0.9, 0.9, 0.88))
	m.turned(PackedVector2Array([Vector2(r - 0.01, 0.004), Vector2(r * 0.75, -0.025), Vector2(r * 0.45, -0.042), Vector2(0.0, -0.05)]), 20, 1.0)
	m.use(PanelMesh.LAMP, LENS)
	m.turned(PackedVector2Array([Vector2(0.016, -0.05), Vector2(0.016, -0.012), Vector2(0.0, -0.004)]), 10, 0.7)
	_glass.frame = m.frame
	_glass.turned(PackedVector2Array([Vector2(r - 0.008, 0.008), Vector2(r * 0.7, 0.022), Vector2(r * 0.35, 0.03), Vector2(0.0, 0.032)]), 20, 1.0)
	m.frame = Transform3D.IDENTITY


func _taillight(m: PanelMesh, at: Vector3) -> void:
	m.use(PanelMesh.PLASTIC, TRIM)
	m.box(at + Vector3(0.0, 0.0, 0.006), Vector3(0.096, 0.25, 0.03), 0.01)
	var y := at.y + 0.115
	for lens: Array in [[RED, 0.11], [AMBER, 0.055], [LENS, 0.05]]:
		m.use(PanelMesh.LAMP, lens[0])
		var tall := float(lens[1])
		m.box(Vector3(at.x, y - tall / 2.0, at.z - 0.01), Vector3(0.08, tall - 0.006, 0.026), 0.009)
		y -= tall


func _roof_rack(m: PanelMesh) -> void:
	var x := _side_out(ROOF - 0.055) - 0.03
	var z0 := cab_back + 0.1
	var z1 := _screen_line(ROOF - 0.055) - 0.05
	var y := ROOF + 0.085
	m.use(PanelMesh.DARK_METAL, FRAME)
	for tier: Vector2 in [Vector2(0.0, 0.016), Vector2(0.13, 0.014)]:
		m.tube(PanelMesh.bent(PackedVector3Array([Vector3(-x, y + tier.x, z0), Vector3(x, y + tier.x, z0), Vector3(x, y + tier.x, z1), Vector3(-x, y + tier.x, z1)]), 0.09, 4, true), tier.y, 8, true)
	for i in 5:
		var z := lerpf(z0, z1, (i + 0.5) / 5.0)
		m.tube(PackedVector3Array([Vector3(-x, y, z), Vector3(x, y, z)]), 0.011, 6)
	for side: int in [1, -1]:
		for i in 4:
			var z := lerpf(z0 + 0.1, z1 - 0.1, i / 3.0)
			m.tube(PackedVector3Array([Vector3(side * x, y, z), Vector3(side * x, y + 0.13, z)]), 0.009, 6)
		for z: float in [z0 + 0.14, z1 - 0.14]:
			var foot := _side(Vector2(z, ROOF - 0.06), side)
			m.tube(PackedVector3Array([Vector3(side * x, y, z), Vector3(foot.x + side * 0.012, ROOF - 0.03, z), foot + Vector3(side * 0.01, -0.012, 0.0)]), 0.012, 6)
	for i in 4:
		var bar := lerpf(-x + 0.2, x - 0.2, i / 3.0)
		m.tube(PackedVector3Array([Vector3(bar, y, z1), Vector3(bar, y + 0.13, z1)]), 0.009, 6)
	# Two work lamps on the front rail.
	for side: int in [1, -1]:
		var at := Vector3(side * x * 0.42, y + 0.075, z1 + 0.05)
		m.frame = Transform3D(Basis(Vector3.UP, -PI / 2.0), at)
		m.use(PanelMesh.PLASTIC, TRIM)
		m.turned(PackedVector2Array([Vector2(0.0, -0.06), Vector2(0.035, -0.055), Vector2(0.066, -0.01), Vector2(0.07, 0.022), Vector2(0.062, 0.026), Vector2(0.06, 0.016)]), 18, 0.7)
		m.use(PanelMesh.LAMP, LENS)
		m.turned(PackedVector2Array([Vector2(0.061, 0.016), Vector2(0.035, 0.024), Vector2(0.0, 0.027)]), 18, 1.0)
		m.frame = Transform3D.IDENTITY
	_jerrycan(m, Vector3(-x * 0.5, y + 0.19, lerpf(z0, z1, 0.3)))
	# A tarp rolled up beside it, held by two straps.
	var roll := Vector3(x * 0.42, y + 0.095, lerpf(z0, z1, 0.45))
	m.use(PanelMesh.FABRIC, Color(0.35, 0.33, 0.24))
	m.frame = Transform3D(Basis(Vector3.UP, PI / 2.0 - 0.06), roll)
	m.turned(PackedVector2Array([Vector2(0.0, -0.36), Vector2(0.03, -0.365), Vector2(0.075, -0.35), Vector2(0.086, -0.32), Vector2(0.083, 0.0), Vector2(0.086, 0.32), Vector2(0.075, 0.35), Vector2(0.03, 0.365), Vector2(0.0, 0.36)]), 14, 1.0)
	m.use(PanelMesh.RUBBER, TRIM)
	for along: float in [-0.2, 0.2]:
		m.turned(PackedVector2Array([Vector2(0.08, along - 0.018), Vector2(0.09, along - 0.016), Vector2(0.09, along + 0.016), Vector2(0.08, along + 0.018)]), 14, 0.5)
	m.frame = Transform3D.IDENTITY


func _jerrycan(m: PanelMesh, at: Vector3) -> void:
	m.use(PanelMesh.PAINT, JERRYCAN)
	m.box(at, Vector3(0.34, 0.37, 0.15), 0.028)
	for face: float in [-1.0, 1.0]:
		for lean: float in [-0.82, 0.82]:
			m.box(at + Vector3(0.0, -0.01, face * 0.075), Vector3(0.33, 0.022, 0.012), 0.005, Basis(Vector3.BACK, lean))
	for z: float in [-0.045, 0.0, 0.045]:
		m.tube(PanelMesh.bent(PackedVector3Array([at + Vector3(-0.08, 0.17, z), at + Vector3(-0.07, 0.225, z), at + Vector3(0.05, 0.225, z), at + Vector3(0.06, 0.17, z)]), 0.02, 2), 0.009, 5)
	m.box(at + Vector3(0.125, 0.2, 0.0), Vector3(0.05, 0.04, 0.05), 0.01, Basis(Vector3.BACK, -0.5))
