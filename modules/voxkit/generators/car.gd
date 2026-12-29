class_name VoxCar
extends VoxGenerator
## A homemade-looking utility car: a boxy cab-forward pickup with a hood, a glassed cab,
## an open bed, chunky bumpers, a roof rack and a spare wheel, weathered with rust and mud.
##
## What you see is `looks()`: curved panels in separate parts (CarParts, CarWheel). A parked one
## stops you with the boxes of `collision()`. The voxels `build()` makes, without wheels, are for
## the city block editor and the asset library's GPU voxels.
##
## Local frame: nose towards +Z (cars drive along +Z), x across, y up from the ground the
## tyres stand on. Wheel arches are cut where `wheel_x`/`wheel_z` say.

const PAINTS: Array[String] = ["Rust red", "Army green", "Faded blue", "Sand", "Primer grey"]
const PAINT := [Color(0.55, 0.2, 0.13), Color(0.3, 0.36, 0.22), Color(0.3, 0.42, 0.52), Color(0.72, 0.62, 0.42), Color(0.5, 0.5, 0.48)]
const FRAME := Color(0.16, 0.16, 0.17)
const BUMPER := Color(0.22, 0.22, 0.23)
const GLASS := Color(0.42, 0.5, 0.55)
const HEADLIGHT := Color(0.95, 0.92, 0.75)
const TAILLIGHT := Color(0.75, 0.1, 0.08)
const GRILLE := Color(0.12, 0.12, 0.13)
const RUST := Color(0.42, 0.24, 0.12)
const MUD := Color(0.36, 0.29, 0.2)
const SEAT := Color(0.2, 0.17, 0.14)
const TYRE := Color(0.1, 0.1, 0.1)
const RIM := Color(0.55, 0.55, 0.53)
## Body bottom above the ground, and the tops of the body sides and the cab.
const SILL := 0.45
const BELT := 1.12
const ROOF := 1.86
const VOXEL := 0.08
## How many boxes the slope of the cab is made of, and the half sizes (in radii) of three
## crossed boxes that fill a wheel.
const CAB_STEPS := 4
const ROUND: Array[Vector2] = [Vector2(0.96, 0.4), Vector2(0.74, 0.74), Vector2(0.4, 0.96)]
const SURFACE_SHADER := "res://modules/voxkit/shaders/vehicle_surface.gdshader"
const GLASS_SHADER := "res://modules/voxkit/shaders/vehicle_glass.gdshader"


func title() -> String:
	return "Car"


func params() -> Array[Dictionary]:
	return [
		seed_param(),
		choice("paint", "Paint", PAINTS, 0),
		param("length", "Length (m)", 3.4, 5.0, 0.1, 4.2),
		param("width", "Width (m)", 1.6, 2.2, 0.05, 1.9),
		param("wheel_x", "Wheel track / 2 (m)", 0.6, 1.0, 0.01, 0.85),
		param("wheel_z", "Wheelbase / 2 (m)", 0.9, 1.8, 0.01, 1.35),
		param("wheel_radius", "Wheel radius (m)", 0.28, 0.5, 0.01, 0.38),
		param("wheel_width", "Wheel width (m)", 0.2, 0.4, 0.01, 0.3),
		param("wear", "Rust and mud", 0.0, 1.0, 0.05, 0.5),
		choice("rack", "Roof rack", ["No", "Yes"], 1),
	]


func build(values: Dictionary) -> VoxelModel:
	var p := with_defaults(values)
	p["voxel"] = float(p.get("voxel", VOXEL))
	var seed := int(p["seed"])
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var l: float = p["length"]
	var w: float = p["width"]
	var v: float = p["voxel"]
	var paint: Color = PAINT[int(p["paint"])]
	var hl := l / 2.0
	var hw := w / 2.0
	var m := new_model()
	m.setup(Vector3(w + 0.6, ROOF + 0.5, l + 0.4), v)
	# Ladder frame, then the body tub with the arches cut out of it.
	m.fill_box(Vector3(-hw + 0.25, SILL - 0.1, -hl + 0.2), Vector3(hw - 0.25, SILL + 0.05, hl - 0.2), FRAME, 0.05, seed)
	m.fill_box(Vector3(-hw, SILL, -hl + 0.1), Vector3(hw, BELT, hl - 0.15), paint, 0.06, seed + 1)
	var front := cab_front(p)
	var back := cab_back(p)
	_hood(m, p, paint, front, hl, seed)
	_cab(m, p, paint, back, front, seed)
	_bed(m, p, paint, -hl + 0.1, back, seed)
	_arches(m, p)
	_bumpers(m, p, seed)
	_lights(m, p)
	if int(p["rack"]) == 1:
		_rack(m, p, back, front, seed)
	_wear(m, p, rng)
	return m


## Where the cab begins and ends along the car.
static func cab_front(p: Dictionary) -> float:
	return float(p["length"]) / 2.0 - 1.25


static func cab_back(p: Dictionary) -> float:
	return cab_front(p) - 1.55


## The hood slopes down a little towards the grille.
func _hood(m: VoxelModel, p: Dictionary, paint: Color, z0: float, hl: float, seed: int) -> void:
	var hw := float(p["width"]) / 2.0 - 0.04
	var v: float = p["voxel"]
	var z := z0
	while z < hl - 0.15:
		var drop := (z - z0) / (hl - z0) * 0.12
		m.fill_box(Vector3(-hw, BELT - 0.02, z), Vector3(hw, BELT + 0.1 - drop, z + v), paint, 0.05, seed + 2)
		z += v
	# A bulge down the middle and seams either side of it.
	m.fill_box(Vector3(-0.3, BELT + 0.06, z0 + 0.1), Vector3(0.3, BELT + 0.14, hl - 0.4), paint.darkened(0.06), 0.05, seed + 3)
	for side: float in [-1.0, 1.0]:
		m.paint_box(Vector3(side * hw - 0.03, SILL + 0.1, z0), Vector3(side * hw + 0.03, BELT + 0.12, z0 + v), FRAME, 0.0, 0)


## Pillars, roof and glass all round, a door seam and handle each side, and seats inside.
func _cab(m: VoxelModel, p: Dictionary, paint: Color, z0: float, z1: float, seed: int) -> void:
	var hw := float(p["width"]) / 2.0 - 0.06
	var v: float = p["voxel"]
	var t := maxf(v, 0.08)
	m.fill_box(Vector3(-hw, BELT, z0), Vector3(hw, ROOF, z1), paint, 0.06, seed + 4)
	m.carve_box(Vector3(-hw + t, SILL + 0.1, z0 + t), Vector3(hw - t, ROOF - t, z1 - t))
	# A windscreen; the side and rear windows are open (it's that kind of car), so the
	# seats and whoever sits in them show.
	var low := BELT + 0.1
	var high := ROOF - 0.12
	m.fill_box(Vector3(-hw + 0.12, low, z1 - t), Vector3(hw - 0.12, high, z1), GLASS, 0.03, seed + 13)
	m.carve_box(Vector3(-hw + 0.15, low + 0.05, z0 - 0.01), Vector3(hw - 0.15, high, z0 + t + 0.01))
	var mid := (z0 + z1) / 2.0 + 0.1
	for side: float in [-1.0, 1.0]:
		var x0 := minf(side * (hw + 0.01), side * (hw - t - 0.01))
		var x1 := maxf(side * (hw + 0.01), side * (hw - t - 0.01))
		m.carve_box(Vector3(x0, low, mid + 0.08), Vector3(x1, high, z1 - 0.12))
		m.carve_box(Vector3(x0, low, z0 + 0.12), Vector3(x1, high, mid - 0.08))
		# Door seam and handle.
		var sx := side * (float(p["width"]) / 2.0)
		m.paint_box(Vector3(sx - 0.03, SILL + 0.05, mid - 0.05), Vector3(sx + 0.03, BELT + 0.05, mid + 0.03), paint.darkened(0.35), 0.0, 0)
		m.paint_box(Vector3(sx - 0.03, SILL + 0.05, z1 - 0.02), Vector3(sx + 0.03, BELT + 0.05, z1 + 0.05), paint.darkened(0.35), 0.0, 0)
		m.fill_box(Vector3(sx - 0.02 if side < 0.0 else sx, BELT - 0.2, mid + 0.15), Vector3(sx if side < 0.0 else sx + 0.02, BELT - 0.14, mid + 0.35), FRAME, 0.0, 0)
		# Seat: cushion and back.
		var cx := side * hw * 0.48
		m.fill_box(Vector3(cx - 0.25, SILL + 0.25, mid - 0.35), Vector3(cx + 0.25, SILL + 0.42, mid + 0.2), SEAT, 0.08, seed + 5)
		m.fill_box(Vector3(cx - 0.25, SILL + 0.42, mid - 0.45), Vector3(cx + 0.25, BELT + 0.35, mid - 0.32), SEAT, 0.08, seed + 5)
	# Steering wheel on the left (the driver's side: +X, facing +Z).
	m.fill_box(Vector3(hw * 0.48 - 0.18, BELT + 0.02, z1 - 0.45), Vector3(hw * 0.48 + 0.18, BELT + 0.08, z1 - 0.38), FRAME, 0.0, 0)
	m.fill_box(Vector3(-hw + t, SILL + 0.2, z1 - 0.35), Vector3(hw - t, BELT + 0.02, z1 - t), FRAME.lightened(0.1), 0.05, seed + 6)


## An open bed with a tailgate and a spare wheel lying in it.
func _bed(m: VoxelModel, p: Dictionary, paint: Color, z0: float, z1: float, seed: int) -> void:
	var hw := float(p["width"]) / 2.0
	var t := maxf(float(p["voxel"]), 0.08)
	m.carve_box(Vector3(-hw + t, SILL + 0.3, z0 + t), Vector3(hw - t, BELT + 0.01, z1))
	m.fill_box(Vector3(-hw + t, SILL + 0.22, z0 + t), Vector3(hw - t, SILL + 0.3, z1), FRAME.lightened(0.15), 0.08, seed + 7)
	m.paint_box(Vector3(-hw - 0.01, BELT - 0.08, z0 - 0.01), Vector3(hw + 0.01, BELT + 0.01, z0 + t + 0.01), paint.darkened(0.25), 0.05, seed + 8)
	var r := float(p["wheel_radius"]) * 0.95
	var at := Vector3(0.0, SILL + 0.3, (z0 + z1) / 2.0)
	m.fill_cylinder(at, r, 0.22, TYRE, 0.05, seed + 9)
	m.fill_cylinder(at + Vector3(0, 0.22, 0), r * 0.55, 0.02, RIM, 0.05, seed + 9)


## Round arches over each wheel, wide enough for the tyre to steer and bounce.
func _arches(m: VoxelModel, p: Dictionary) -> void:
	var wx: float = p["wheel_x"]
	var wz: float = p["wheel_z"]
	var r := float(p["wheel_radius"]) + 0.1
	var hw := float(p["width"]) / 2.0 + 0.2
	var cy := float(p["wheel_radius"])
	for z: float in [wz, -wz]:
		m.carve_capsule(Vector3(-hw, cy, z), Vector3(-wx + 0.25, cy, z), r, r)
		m.carve_capsule(Vector3(wx - 0.25, cy, z), Vector3(hw, cy, z), r, r)
		# Black inner lining so the arch doesn't show the paint through to the other side.
		for side: float in [-1.0, 1.0]:
			var x := side * (wx - 0.3)
			m.fill_box(Vector3(minf(x, x + side * 0.06), cy, z - r), Vector3(maxf(x, x + side * 0.06), cy + r, z + r), FRAME, 0.0, 0)


func _bumpers(m: VoxelModel, p: Dictionary, seed: int) -> void:
	var hl := float(p["length"]) / 2.0
	var hw := float(p["width"]) / 2.0
	m.fill_box(Vector3(-hw - 0.05, SILL - 0.05, hl - 0.2), Vector3(hw + 0.05, SILL + 0.25, hl + 0.1), BUMPER, 0.06, seed + 10)
	m.fill_box(Vector3(-hw - 0.05, SILL - 0.05, -hl - 0.1), Vector3(hw + 0.05, SILL + 0.2, -hl + 0.15), BUMPER, 0.06, seed + 11)
	# Grille bars between the headlights.
	var x := -hw + 0.4
	while x < hw - 0.4:
		m.fill_box(Vector3(x, SILL + 0.3, hl - 0.16), Vector3(x + 0.05, BELT - 0.05, hl - 0.1), GRILLE, 0.0, 0)
		x += 0.12


func _lights(m: VoxelModel, p: Dictionary) -> void:
	var hl := float(p["length"]) / 2.0
	var hw := float(p["width"]) / 2.0
	for side: float in [-1.0, 1.0]:
		var cx := side * (hw - 0.22)
		m.fill_box(Vector3(cx - 0.12, SILL + 0.38, hl - 0.18), Vector3(cx + 0.12, SILL + 0.62, hl - 0.06), HEADLIGHT, 0.0, 0)
		m.fill_box(Vector3(cx - 0.1, BELT - 0.25, -hl + 0.04), Vector3(cx + 0.1, BELT - 0.08, -hl + 0.12), TAILLIGHT, 0.0, 0)


func _rack(m: VoxelModel, p: Dictionary, z0: float, z1: float, seed: int) -> void:
	var hw := float(p["width"]) / 2.0 - 0.1
	for z: float in [z0 + 0.15, (z0 + z1) / 2.0, z1 - 0.15]:
		m.fill_box(Vector3(-hw, ROOF, z - 0.05), Vector3(hw, ROOF + 0.1, z + 0.05), FRAME, 0.0, 0)
	for side: float in [-1.0, 1.0]:
		m.fill_box(Vector3(side * hw - 0.05, ROOF + 0.1, z0 + 0.1), Vector3(side * hw + 0.05, ROOF + 0.24, z1 - 0.1), FRAME, 0.0, 0)
	# A jerrycan strapped on top.
	m.fill_box(Vector3(-0.5, ROOF + 0.06, z0 + 0.3), Vector3(-0.15, ROOF + 0.4, z0 + 0.55), Color(0.33, 0.4, 0.24), 0.05, seed + 12)


## Rust spots on the paint and mud up the sides from the wheels.
func _wear(m: VoxelModel, p: Dictionary, rng: RandomNumberGenerator) -> void:
	var wear: float = p["wear"]
	if wear <= 0.0:
		return
	var hl := float(p["length"]) / 2.0
	var hw := float(p["width"]) / 2.0
	for i in int(wear * 36.0):
		var at := Vector3(rng.randf_range(-hw, hw), rng.randf_range(SILL, ROOF), rng.randf_range(-hl, hl))
		var r := rng.randf_range(0.12, 0.35)
		m.paint_ellipsoid(at, Vector3(r, r * 0.7, r), RUST, 0.2, i)
	m.paint_box(Vector3(-hw - 0.1, 0.0, -hl - 0.2), Vector3(hw + 0.1, SILL + 0.4 * wear, hl + 0.2), MUD, 0.2, 99)
	# Splashes higher up behind each wheel.
	for z: float in [float(p["wheel_z"]), -float(p["wheel_z"])]:
		for side: float in [-1.0, 1.0]:
			m.paint_ellipsoid(Vector3(side * hw, SILL + 0.3, z - 0.5), Vector3(0.2, 0.35 * wear, 0.5), MUD, 0.25, 98)


## What a parked car stops people, rounds and eyes with, as boxes: the body with its glass, the
## open bed, the bumpers, the load on the rack and all five wheels. Not the mirrors.
static func collision(values: Dictionary) -> Array[AABB]:
	var p := VoxCar.new().with_defaults(values)
	var hl := float(p["length"]) / 2.0
	var hw := float(p["width"]) / 2.0
	var front := cab_front(p)
	var back := cab_back(p)
	var bed := CarParts.BED
	var side := CarParts.BED_SIDE
	var out: Array[AABB] = [
		_between(Vector3(-hw, SILL, front), Vector3(hw, BELT, hl - 0.1)),
		_between(Vector3(-hw, SILL, back), Vector3(hw, BELT, front)),
		_between(Vector3(-hw, SILL, -hl + 0.05), Vector3(hw, bed, back)),
		_between(Vector3(-hw, bed, -hl + 0.05), Vector3(hw, BELT, -hl + 0.05 + side)),
		_between(Vector3(-hw, bed, -hl + 0.05), Vector3(-hw + side, BELT, back)),
		_between(Vector3(hw - side, bed, -hl + 0.05), Vector3(hw, BELT, back)),
		_between(Vector3(-hw - 0.045, SILL - 0.045, hl - 0.1), Vector3(hw + 0.045, SILL + 0.18, hl + 0.06)),
		_between(Vector3(-hw - 0.045, SILL - 0.05, -hl - 0.075), Vector3(hw + 0.045, SILL + 0.1, -hl + 0.05)),
	]
	# The cab narrows and its windscreen leans back, in steps.
	for i in CAB_STEPS:
		var low := lerpf(BELT, ROOF, float(i) / CAB_STEPS)
		var high := lerpf(BELT, ROOF, float(i + 1) / CAB_STEPS)
		var middle := (low + high) / 2.0
		var half := CarParts.cab_half_width(hw, middle)
		out.append(_between(Vector3(-half, low, back), Vector3(half, high, CarParts.screen_line(front, middle))))
	if int(p["rack"]) == 1:
		out.append(_between(Vector3(-hw + 0.25, ROOF + 0.07, back + 0.1), Vector3(hw - 0.25, ROOF + 0.24, front - 0.25)))
	var r := float(p["wheel_radius"])
	var half_wide := float(p["wheel_width"]) / 2.0
	for x: float in [-float(p["wheel_x"]), float(p["wheel_x"])]:
		for z: float in [-float(p["wheel_z"]), float(p["wheel_z"])]:
			for q: Vector2 in ROUND:
				out.append(_between(Vector3(x - half_wide, r - r * q.y, z - r * q.x), Vector3(x + half_wide, r + r * q.y, z + r * q.x)))
	var spare := (back - hl + 0.1) / 2.0
	for q: Vector2 in ROUND:
		out.append(_between(Vector3(-r * q.y, bed, spare - r * q.x), Vector3(r * q.y, bed + half_wide * 2.0, spare + r * q.x)))
	return out


static func _between(low: Vector3, high: Vector3) -> AABB:
	return AABB(low, high - low)


## The part a car always has whose mesh is a wheel, for whoever turns the wheels itself.
const WHEEL_PART := &"SpareWheel"


func looks(values: Dictionary) -> PartedModel:
	return car_looks(values, true)


## The car in its parts, `with_wheels` or for a car that hangs its own.
static func car_looks(values: Dictionary, with_wheels: bool) -> PartedModel:
	var p := VoxCar.new().with_defaults(values)
	# Not part of what is seen; the same car must not be made twice over it.
	p.erase("voxel")
	return PartedModel.of("car %s %s" % [with_wheels, JSON.stringify(p, "", true)], VoxCar._materials.bind(p), VoxCar._make_parts.bind(p, with_wheels))


## The body's, the wheels' and the windows', in that order.
static func _materials(p: Dictionary) -> Array[Material]:
	return [_surface(p, false), _surface(p, true), _glazing(p)]


## Runs on a worker thread.
static func _make_parts(materials: Array[Material], p: Dictionary, with_wheels: bool) -> Array[Dictionary]:
	var painted := materials[0]
	var rubber := materials[1]
	var glazed := materials[2]
	var out: Array[Dictionary] = []
	for part in CarParts.build(p):
		var origin: Vector3 = part["origin"]
		out.append({"name": part["name"], "at": Transform3D(Basis.IDENTITY, origin), "mesh": PartedModel.mesh_from(part["solid"], part["glass"], origin, painted, glazed)})
	var width := float(p["wheel_width"])
	# Lying in the middle of the bed, which runs from the cab to the tail.
	var middle := (cab_back(p) - float(p["length"]) / 2.0 + 0.1) / 2.0
	var wheel := PartedModel.mesh_from(CarWheel.solid(float(p["wheel_radius"]), width), null, Vector3.ZERO, rubber, null)
	var bed := Vector3(0.0, CarParts.BED + width / 2.0, middle)
	out.append({"name": WHEEL_PART, "at": Transform3D(Basis(Vector3.BACK, PI / 2.0), bed), "mesh": wheel})
	if with_wheels:
		for side: float in [1.0, -1.0]:
			for end: float in [1.0, -1.0]:
				var at := Vector3(side * float(p["wheel_x"]), float(p["wheel_radius"]), end * float(p["wheel_z"]))
				out.append({"name": StringName("Wheel%s%s" % ["F" if end > 0.0 else "R", "L" if side > 0.0 else "R"]), "at": Transform3D(wheel_turn(side), at), "mesh": wheel})
	return out


## Turns a wheel, made with its face towards +x, to face out on `side` of the car.
static func wheel_turn(side: float) -> Basis:
	return Basis.IDENTITY if side > 0.0 else Basis(Vector3.UP, PI)


static func _glazing(p: Dictionary) -> ShaderMaterial:
	var out := ShaderMaterial.new()
	out.shader = load(GLASS_SHADER)
	for key: String in ["wear", "seed"]:
		out.set_shader_parameter(key, float(p[key]))
	return out


static func _surface(p: Dictionary, is_wheel: bool) -> ShaderMaterial:
	var out := ShaderMaterial.new()
	out.shader = load(SURFACE_SHADER)
	out.set_shader_parameter("wear", float(p["wear"]))
	out.set_shader_parameter("seed", fmod(float(p["seed"]), 97.0))
	out.set_shader_parameter("axle", float(p["wheel_z"]))
	out.set_shader_parameter("mud_top", SILL + 0.35 * float(p["wear"]))
	out.set_shader_parameter("wheel", is_wheel)
	return out
