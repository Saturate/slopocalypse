class_name VoxBarricade
extends VoxGenerator
## What people put up to hold a place: sandbags in courses, straight or round a corner, planks
## nailed over a window or a door, a heap of tyres, a striped road barrier, and a deck that
## straddles a roof ridge for a lookout. Each on y 0, centred, the side it guards toward -Z.
## Boards lie flat against z 0, so they go straight on a wall's face.

const KINDS: Array[String] = ["Sandbags", "Sandbag corner", "Window boards", "Door boards", "Tyres", "Road barrier", "Roof lookout"]
const SANDBAGS := 0
const CORNER := 1
const WINDOW_BOARDS := 2
const DOOR_BOARDS := 3
const TYRES := 4
const BARRIER := 5
const LOOKOUT := 6
## Width, height and depth of each kind, metres; the window boards' opening is a setting.
const SIZES: Array[Vector3] = [Vector3(2.4, 1.05, 0.5), Vector3(1.9, 1.05, 1.9), Vector3(1.6, 1.6, 0.16), Vector3(1.5, 2.3, 0.16), Vector3(1.9, 1.1, 1.3), Vector3(2.4, 1.1, 0.6), Vector3(2.0, 2.4, 2.0)]
const BAG := Vector3(0.48, 0.15, 0.27)
## Close to one another: bags in many browns read as a stack of firewood.
const BURLAP: Array[Color] = [Color(0.62, 0.57, 0.43), Color(0.59, 0.545, 0.42), Color(0.645, 0.59, 0.455), Color(0.585, 0.55, 0.425)]
const WOOD: Array[Color] = [Color(0.5, 0.38, 0.25), Color(0.44, 0.34, 0.23), Color(0.57, 0.45, 0.3), Color(0.4, 0.36, 0.3)]
const NAIL := Color(0.2, 0.19, 0.19)
const RUBBER := Color(0.085, 0.085, 0.09)
const RED := Color(0.68, 0.1, 0.08)
const WHITE := Color(0.84, 0.83, 0.78)
const LAMP := Color(0.95, 0.55, 0.08)
const STEEL := Color(0.4, 0.42, 0.43)
const TARP := Color(0.25, 0.32, 0.24)
## How thick a plank is and how high the lookout's deck and rail stand over the ridge.
const PLANK := 0.035
const DOORWAY := Vector2(1.1, 2.1)
const DECK := 1.0
const RAIL := 0.85


func title() -> String:
	return "Barricade"


func params() -> Array[Dictionary]:
	return [
		seed_param(),
		choice("kind", "Kind", KINDS, SANDBAGS),
		param("width", "Opening width (boards)", 0.7, 1.6, 0.05, 1.2),
		param("height", "Opening height (boards)", 0.8, 1.6, 0.05, 1.4),
		param("slit", "Gap to look out of (window)", 0.0, 1.0, 1.0, 0.0),
		voxel_param(0.02, 0.06, 0.03),
	]


## What stops a body, in the model's own space.
static func collision(values: Dictionary) -> Array[AABB]:
	var p := VoxBarricade.new().with_defaults(values)
	var kind := int(p["kind"])
	var s := SIZES[kind]
	match kind:
		WINDOW_BOARDS:
			return [AABB(Vector3(-float(p["width"]) / 2.0, 0.0, -0.08), Vector3(p["width"], p["height"], 0.08))]
		DOOR_BOARDS:
			return [AABB(Vector3(-DOORWAY.x / 2.0, 0.0, -0.08), Vector3(DOORWAY.x, DOORWAY.y, 0.08))]
		CORNER:
			return [AABB(Vector3(-s.x / 2.0, 0.0, -s.z / 2.0), Vector3(s.x, s.y, 0.45)), AABB(Vector3(-s.x / 2.0, 0.0, -s.z / 2.0), Vector3(0.45, s.y, s.z))]
		LOOKOUT:
			return [AABB(Vector3(-s.x / 2.0, DECK - 0.06, -s.z / 2.0), Vector3(s.x, 0.06, s.z)), AABB(Vector3(-s.x / 2.0, DECK, -s.z / 2.0), Vector3(s.x, RAIL, 0.08))]
	return [AABB(Vector3(-s.x / 2.0, 0.0, -s.z / 2.0), s)]


func build(values: Dictionary) -> VoxelModel:
	var p := with_defaults(values)
	var kind := int(p["kind"])
	var v: float = p["voxel"]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(p["seed"]), kind])
	var m := new_model()
	m.setup(SIZES[kind] + Vector3(0.3, 0.2, 0.3) + Vector3.ONE * v * 2.0, v)
	match kind:
		SANDBAGS:
			_row(m, Vector3(-SIZES[kind].x / 2.0, 0.0, 0.0), Vector3.RIGHT, SIZES[kind].x, 0.0, rng)
		CORNER:
			var s := SIZES[kind]
			_row(m, Vector3(-s.x / 2.0, 0.0, -s.z / 2.0 + 0.22), Vector3.RIGHT, s.x, 0.0, rng)
			_row(m, Vector3(-s.x / 2.0 + 0.22, 0.0, -s.z / 2.0 + 0.3), Vector3.BACK, s.z - 0.3, 0.5, rng)
		WINDOW_BOARDS:
			_boards(m, Vector2(p["width"], p["height"]), float(p["slit"]) > 0.5, v, rng)
		DOOR_BOARDS:
			_boards(m, DOORWAY, false, v, rng)
		TYRES:
			_tyres(m, rng)
		BARRIER:
			_barrier(m, v)
		LOOKOUT:
			_lookout(m, v, rng)
	return m


## Courses of filled bags from `from` along `along`, each course half a bag on from the one
## under it, the top one with a bag or two gone.
func _row(m: VoxelModel, from: Vector3, along: Vector3, length: float, shift: float, rng: RandomNumberGenerator) -> void:
	m.set_material(VoxMaterials.index_of("furniture"))
	var courses := int(SIZES[SANDBAGS].y / BAG.y)
	var across := Vector3(along.z, 0.0, along.x)
	for course in courses:
		var at := 0.0
		var first := 0.55 if fposmod(course + shift * 2.0, 2.0) >= 1.0 else 1.0
		while at < length - BAG.x * 0.3:
			var long := minf(first, (length - at) / BAG.x)
			var here := at + BAG.x * long / 2.0
			at += BAG.x * long
			first = 1.0
			if course == courses - 1 and rng.randf() < 0.35:
				continue
			var middle := from + along * here + across * rng.randf_range(-0.025, 0.025) + Vector3.UP * (BAG.y * (course + 0.5) + 0.01)
			_bag(m, middle, along.rotated(Vector3.UP, rng.randf_range(-0.07, 0.07)), long, rng)


## One bag lying along `along`: flat where bags press on it, round at the ends and sides,
## tied at one end, sagging a little in the middle. `long` is its length in whole bags.
func _bag(m: VoxelModel, middle: Vector3, along: Vector3, long: float, rng: RandomNumberGenerator) -> void:
	var colour := BURLAP[rng.randi() % BURLAP.size()] * rng.randf_range(0.95, 1.04)
	var across := Vector3(along.z, 0.0, -along.x)
	var seed := rng.randi()
	# Slices along the bag, each a flat-bottomed oval, so it has the corners a filled bag has.
	var slices := 9
	for i in slices:
		var t := (i + 0.5) / slices * 2.0 - 1.0
		var full := pow(1.0 - pow(absf(t), 3.0), 0.5)
		var at := middle + along * t * BAG.x * 0.47 * long + Vector3.DOWN * 0.012 * (1.0 - t * t)
		var half := BAG.z * 0.5 * (0.72 + 0.28 * full) - BAG.y * 0.45
		var thick := BAG.y * (0.2 + 0.31 * full)
		m.fill_capsule(at - across * half, at + across * half, thick, thick, colour, 0.06, seed)
		m.fill_capsule(at - across * half * 0.5, at + across * half * 0.5, thick * 1.04, thick * 1.04, colour, 0.06, seed)
	var end := middle + along * BAG.x * 0.47 * long * (1.0 if rng.randf() < 0.5 else -1.0)
	m.paint_ellipsoid(end, Vector3(0.03, BAG.y * 0.5, BAG.z * 0.5), colour.darkened(0.12), 0.05, 3)


## Planks nailed across an opening `size` wide and high, none quite level, with two uprights
## behind; `slit` leaves out the one at eye height.
func _boards(m: VoxelModel, size: Vector2, slit: bool, v: float, rng: RandomNumberGenerator) -> void:
	m.set_material(VoxMaterials.index_of("wood"))
	var thick := maxf(PLANK, v)
	var y := 0.02
	var wood := rng.randi() % WOOD.size()
	var out := 0
	while y < size.y - 0.08:
		var wide := rng.randf_range(0.15, 0.21)
		var eye := absf((y + wide / 2.0) / size.y - 0.62) < 0.09
		if not (slit and eye):
			var tilt := rng.randf_range(-0.02, 0.02) * size.x
			var half := size.x / 2.0 + rng.randf_range(0.04, 0.13)
			_plank(m, Vector3(-half, y - tilt / 2.0, 0.0), Vector3(half, y + tilt / 2.0, 0.0), wide, thick, -thick - out * v, v, wood, rng)
			# Never two alike side by side, and every other one a little further out.
			wood = (wood + 1 + rng.randi() % (WOOD.size() - 1)) % WOOD.size()
			out = 1 - out
		y += wide + rng.randf_range(0.045, 0.08)
	# One nailed over the rest the other way, as an afterthought.
	_plank(m, Vector3(-size.x / 2.0 - 0.05, size.y * 0.12, 0.0), Vector3(size.x / 2.0 + 0.05, size.y * 0.74, 0.0), 0.16, thick, -thick * 2.0 - v, v, wood, rng)


## A plank from `a` to `b` (its lower edge), `wide` up and `thick` deep from `z`.
func _plank(m: VoxelModel, a: Vector3, b: Vector3, wide: float, thick: float, z: float, v: float, wood: int, rng: RandomNumberGenerator) -> void:
	var colour := WOOD[wood] * rng.randf_range(0.94, 1.06)
	var seed := rng.randi()
	var steps := ceili((b.x - a.x) / v)
	for i in steps:
		var x := a.x + i * v
		var y := lerpf(a.y, b.y, (i + 0.5) / steps)
		m.fill_box(Vector3(x, y, z), Vector3(x + v * 1.01, y + wide, z + thick), colour, 0.05, seed)
	for end: float in [0.05, 0.95]:
		var at := a.lerp(b, end)
		for up: float in [0.25, 0.75]:
			m.paint_box(Vector3(at.x, at.y + wide * up, z - v), Vector3(at.x + v * 1.5, at.y + wide * up + v * 1.5, z + v * 0.5), NAIL, 0.0, 0)


## Two stacks and one tyre leaning on them.
func _tyres(m: VoxelModel, rng: RandomNumberGenerator) -> void:
	m.set_material(VoxMaterials.index_of("furniture"))
	for stack: Array in [[Vector3(-0.42, 0.0, 0.1), 5], [Vector3(0.36, 0.0, -0.14), 3]]:
		for i: int in stack[1]:
			var at: Vector3 = (stack[0] as Vector3) + Vector3(rng.randf_range(-0.04, 0.04), 0.1 + i * 0.2, rng.randf_range(-0.04, 0.04))
			_tyre(m, at, Basis.IDENTITY, rng)
	_tyre(m, Vector3(0.1, 0.33, -0.46), Basis(Vector3.RIGHT, -1.15), rng)


## A ring of rubber round `turned`'s up, its tread a shade darker.
func _tyre(m: VoxelModel, at: Vector3, turned: Basis, rng: RandomNumberGenerator) -> void:
	var colour := RUBBER.lightened(rng.randf_range(0.0, 0.07))
	var parts := 18
	for i in parts:
		var a := TAU * i / parts
		var b := TAU * (i + 1) / parts
		var from := at + turned * Vector3(cos(a), 0.0, sin(a)) * 0.24
		var to := at + turned * Vector3(cos(b), 0.0, sin(b)) * 0.24
		m.fill_capsule(from, to, 0.095, 0.095, colour, 0.08, 5)
		if i % 2 == 0:
			m.paint_ellipsoid(at + turned * Vector3(cos(a), 0.0, sin(a)) * 0.33, Vector3(0.03, 0.08, 0.03), colour.darkened(0.45), 0.0, 0)


## Two striped boards on A-shaped steel legs with an orange lamp on top.
func _barrier(m: VoxelModel, v: float) -> void:
	var half := SIZES[BARRIER].x / 2.0
	m.set_material(VoxMaterials.index_of("sheet_metal"))
	for side: float in [-1.0, 1.0]:
		var x := side * (half - 0.3)
		for z: float in [-0.26, 0.26]:
			m.fill_capsule(Vector3(x, 0.02, z), Vector3(x, 0.92, z * 0.12), maxf(0.022, v * 0.75), maxf(0.022, v * 0.75), STEEL, 0.05, 1)
		m.fill_box(Vector3(x - 0.02, 0.2, -0.22), Vector3(x + 0.02, 0.2 + maxf(0.03, v), 0.22), STEEL.darkened(0.2), 0.05, 1)
	m.set_material(VoxMaterials.index_of("furniture"))
	for y: float in [0.42, 0.72]:
		m.fill_box(Vector3(-half, y, -0.09), Vector3(half, y + 0.2, -0.09 + maxf(0.035, v)), WHITE, 0.04, 2)
		for i in ceili(half * 2.0 / v):
			for k in ceili(0.2 / v):
				if fposmod((i + k) * v, 0.4) < 0.2:
					var at := Vector2(-half + i * v, y + k * v)
					m.paint_box(Vector3(at.x, at.y, -0.2), Vector3(at.x + v * 0.98, at.y + v * 0.98, 0.0), RED, 0.05, 3)
	m.set_material(VoxMaterials.index_of("sheet_metal"))
	for side: float in [-1.0, 1.0]:
		m.fill_cylinder(Vector3(side * (half - 0.3), 0.93, -0.05), 0.05, 0.05, STEEL.darkened(0.4), 0.0, 4)
		m.fill_ellipsoid(Vector3(side * (half - 0.3), 1.03, -0.05), Vector3(0.065, 0.075, 0.05), LAMP, 0.05, 4)


## A plank deck on four legs that reach down past it into the roof's slopes, a rail of planks
## on three sides hung with a tarpaulin in front, a ladder up its +X side, and a few sandbags on the guarded side.
func _lookout(m: VoxelModel, v: float, rng: RandomNumberGenerator) -> void:
	var half := SIZES[LOOKOUT].x / 2.0
	m.set_material(VoxMaterials.index_of("wood"))
	var leg := maxf(0.045, v)
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			var at := Vector3(x * (half - leg), 0.0, z * (half - leg))
			m.fill_box(at + Vector3(-leg, 0.0, -leg), at + Vector3(leg, DECK + RAIL, leg), WOOD[1], 0.06, 1)
	m.fill_capsule(Vector3(leg - half, 0.15, -half + 0.1), Vector3(leg - half, DECK - 0.1, half - 0.1), 0.05, 0.05, WOOD[3], 0.06, 2)
	var z := -half
	while z < half:
		var wide := minf(0.17, half - z)
		m.fill_box(Vector3(-half, DECK - maxf(0.05, v), z), Vector3(half, DECK, z + wide - 0.012), WOOD[rng.randi() % WOOD.size()], 0.05, rng.randi())
		z += 0.17
	for y: float in [0.42, RAIL - 0.12]:
		m.fill_box(Vector3(-half, DECK + y, -half - PLANK), Vector3(half, DECK + y + 0.12, -half + v), WOOD[0], 0.05, 4)
		for x: float in [-1.0, 1.0]:
			var out := x * half
			m.fill_box(Vector3(minf(out, out - x * maxf(PLANK, v)), DECK + y, -half), Vector3(maxf(out, out - x * maxf(PLANK, v)), DECK + y + 0.12, half), WOOD[2], 0.05, 5)
	# The ladder, and the way in through the rail over it.
	m.carve_box(Vector3(half - 0.2, DECK + 0.01, 0.12), Vector3(half + 0.1, DECK + RAIL + 0.1, 0.66))
	for z_at: float in [0.14, 0.62]:
		m.fill_box(Vector3(half + 0.01, 0.0, z_at - leg * 0.6), Vector3(half + 0.01 + leg, DECK + 0.5, z_at + leg * 0.6), WOOD[2], 0.05, 7)
	for i in 5:
		m.fill_box(Vector3(half + 0.01, 0.14 + i * 0.21, 0.14), Vector3(half + 0.01 + leg, 0.14 + i * 0.21 + leg, 0.62), WOOD[1], 0.05, 7)
	m.set_material(VoxMaterials.index_of("furniture"))
	# The tarpaulin hangs in folds from the top rail.
	for i in ceili(half * 2.0 / v):
		var x := -half + i * v
		var fold := 0.03 * sin(x * 13.0)
		m.fill_box(Vector3(x, DECK + 0.06, -half - PLANK - v + fold - 0.03), Vector3(x + v * 1.01, DECK + RAIL + 0.01, -half - PLANK + fold - 0.03), TARP.darkened(0.12 * (0.5 + 0.5 * sin(x * 13.0))), 0.04, 6)
	for i in 3:
		_bag(m, Vector3(-0.55 + i * 0.5, DECK + BAG.y / 2.0, -half + 0.24), Vector3.RIGHT, 1.0, rng)
	for i in 2:
		_bag(m, Vector3(-0.3 + i * 0.5, DECK + BAG.y * 1.5, -half + 0.24), Vector3.RIGHT, 1.0, rng)
