class_name VoxYardProp
extends VoxGenerator
## What an armed camp puts in its yard (#724): a leaf of a steel gate, a boom barrier, a guard
## hut, a coil of barbed wire for the top of a wall, a generator, tents, a floodlight on a pole,
## a sandbag nest and a painted board with a mark. Wire and canvas are curved parts (YardParts),
## the rest voxels. Each on y 0 (the wire on the top of its wall), centred, its front toward -Z.

const KINDS: Array[String] = ["Gate leaf", "Boom barrier", "Guard hut", "Barbed wire", "Generator", "Large tent", "Small tent", "Floodlight", "Sandbag nest", "Emblem board"]
const GATE := 0
const BOOM := 1
const HUT := 2
const WIRE := 3
const GENERATOR := 4
const LARGE_TENT := 5
const SMALL_TENT := 6
const FLOODLIGHT := 7
const NEST := 8
const EMBLEM := 9
## The marks a flag can carry (core/flag.gdshader), in its order, so a board can match one.
const MARKS: Array[String] = ["Bars", "Chevrons", "Ring"]
const PAINTS: Array[Color] = [Color(0.62, 0.3, 0.06), Color(0.68, 0.55, 0.08), Color(0.5, 0.07, 0.06), Color(0.2, 0.28, 0.5)]
## Width, height and depth of each kind, metres.
const SIZES: Array[Vector3] = [Vector3(4.4, 2.5, 0.3), Vector3(6.4, 1.3, 0.7), Vector3(1.9, 2.7, 1.9), Vector3(3.2, 0.75, 0.75), Vector3(2.1, 1.6, 1.1), Vector3(5.6, 3.0, 7.4), Vector3(2.5, 1.7, 3.2), Vector3(1.3, 6.0, 0.9), Vector3(3.6, 1.0, 2.6), Vector3(1.5, 1.5, 0.12)]
## The voxel of each, as a share of the setting: finer where a shape is round.
const COARSE: Array[float] = [1.0, 1.0, 1.0, 1.0, 0.8, 2.0, 1.5, 1.0, 0.5, 0.6]
## Set as a boom that is up, so a car gets through.
const UP_ANGLE := 1.2

const STEEL := Color(0.36, 0.39, 0.38)
const OLIVE := Color(0.27, 0.31, 0.2)
const DARK := Color(0.12, 0.13, 0.12)
const CANVAS := Color(0.36, 0.38, 0.26)
const RED := Color(0.68, 0.1, 0.08)
const WHITE := Color(0.84, 0.83, 0.78)
const WIRE_GREY := Color(0.52, 0.54, 0.55)
const LAMP := Color(1.0, 0.95, 0.8)
const GLASS := Color(0.2, 0.26, 0.28)
const CONCRETE := Color(0.55, 0.54, 0.51)


func title() -> String:
	return "Yard prop"


func params() -> Array[Dictionary]:
	return [
		seed_param(),
		choice("kind", "Kind", KINDS, GATE),
		choice("open", "Boom", ["Down", "Up"] as Array[String], 0),
		choice("mark", "Mark (board)", MARKS, 0),
		choice("paint", "Paint (board)", ["Amber", "Yellow", "Red", "Blue"] as Array[String], 0),
		voxel_param(0.03, 0.08, 0.05),
	]


## What stops a body, in the model's own space. A tent and the hut can be walked into; the
## wire is out of reach on its wall.
static func collision(values: Dictionary) -> Array[AABB]:
	var p := VoxYardProp.new().with_defaults(values)
	var kind := int(p["kind"])
	var s := SIZES[kind]
	var half := s / 2.0
	match kind:
		GATE:
			return [AABB(Vector3(-half.x, 0.0, -0.08), Vector3(s.x, s.y, 0.16))]
		BOOM:
			var post := AABB(Vector3(-half.x, 0.0, -0.25), Vector3(0.7, 1.2, 0.5))
			if int(p["open"]) == 1:
				return [post]
			return [post, AABB(Vector3(-half.x, 0.85, -0.08), Vector3(s.x, 0.2, 0.16))]
		HUT:
			var w := 0.12
			var out: Array[AABB] = [AABB(Vector3(-half.x, 0.0, -half.z), Vector3(s.x, 1.05, w)), AABB(Vector3(-half.x, 2.4, -half.z), Vector3(s.x, 0.2, s.z))]
			for side: float in [-half.x, half.x - w]:
				out.append(AABB(Vector3(side, 0.0, -half.z), Vector3(w, 1.05, s.z)))
				out.append(AABB(Vector3(side, 0.0, half.z - w), Vector3(w, 2.4, w)))
				out.append(AABB(Vector3(side, 0.0, -half.z), Vector3(w, 2.4, w)))
			return out
		WIRE, EMBLEM:
			return []
		GENERATOR:
			return [AABB(Vector3(-half.x, 0.0, -half.z), Vector3(s.x, 1.25, s.z))]
		LARGE_TENT:
			return [AABB(Vector3(-half.x + 0.6, 0.0, 0.2 - half.z), Vector3(0.1, 1.5, s.z - 0.4)), AABB(Vector3(half.x - 0.7, 0.0, 0.2 - half.z), Vector3(0.1, 1.5, s.z - 0.4)), AABB(Vector3(-half.x + 0.6, 0.0, half.z - 0.3), Vector3(s.x - 1.2, 2.4, 0.1))]
		SMALL_TENT:
			return [AABB(Vector3(-half.x + 0.3, 0.0, -half.z + 0.2), Vector3(0.3, 0.9, s.z - 0.4)), AABB(Vector3(half.x - 0.6, 0.0, -half.z + 0.2), Vector3(0.3, 0.9, s.z - 0.4)), AABB(Vector3(-half.x + 0.4, 0.0, half.z - 0.3), Vector3(s.x - 0.8, 1.3, 0.1))]
		FLOODLIGHT:
			return [AABB(Vector3(-0.35, 0.0, -0.35), Vector3(0.7, 0.35, 0.7)), AABB(Vector3(-0.06, 0.0, -0.06), Vector3(0.12, s.y, 0.12))]
	# A nest: open at the back.
	return [AABB(Vector3(-half.x, 0.0, -half.z), Vector3(s.x, 0.9, 0.5)), AABB(Vector3(-half.x, 0.0, -half.z), Vector3(0.5, 0.9, s.z)), AABB(Vector3(half.x - 0.5, 0.0, -half.z), Vector3(0.5, 0.9, s.z))]


func build(values: Dictionary) -> VoxelModel:
	var p := with_defaults(values)
	var kind := int(p["kind"])
	var v: float = float(p["voxel"]) * COARSE[kind]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(p["seed"]), "yard", kind])
	var m := new_model()
	var room := SIZES[kind] + Vector3(0.4, 0.2, 0.4) + Vector3.ONE * v * 2.0
	if kind == BOOM and int(p["open"]) == 1:
		room.y = 6.6
	m.setup(room, v)
	match kind:
		GATE:
			_gate(m, v)
		BOOM:
			_boom(m, v, int(p["open"]) == 1)
		HUT:
			_hut(m, v)
		GENERATOR:
			_generator(m, v)
		WIRE, LARGE_TENT, SMALL_TENT:
			# Drawn by `looks`; what is left is where it stands.
			var s := SIZES[kind]
			m.fill_box(Vector3(-s.x / 2.0, 0.0, -s.z / 2.0), Vector3(s.x / 2.0, s.y, s.z / 2.0), CANVAS, 0.05, 1)
		FLOODLIGHT:
			_floodlight(m, v)
		NEST:
			_nest(m, rng)
		EMBLEM:
			_emblem(m, v, int(p["mark"]), PAINTS[int(p["paint"])])
	return m


func looks(values: Dictionary) -> PartedModel:
	var p := with_defaults(values)
	if not int(p["kind"]) in [WIRE, LARGE_TENT, SMALL_TENT]:
		return null
	var of_one := {"kind": p["kind"], "seed": p["seed"]}
	return PartedModel.of("yard prop %s" % JSON.stringify(of_one, "", true), VoxYardProp._materials.bind(of_one), VoxYardProp._make.bind(of_one))


static func _materials(p: Dictionary) -> Array[Material]:
	var out := ShaderMaterial.new()
	out.shader = load(VoxParkedCar.SURFACE_SHADER)
	out.set_shader_parameter("wear", 0.3)
	out.set_shader_parameter("seed", fmod(float(p["seed"]), 97.0))
	out.set_shader_parameter("mud_top", 0.0 if int(p["kind"]) == WIRE else 0.3)
	return [out]


static func _make(materials: Array[Material], p: Dictionary) -> Array[Dictionary]:
	return [{"name": &"Prop", "at": Transform3D.IDENTITY, "mesh": PartedModel.mesh_from(solid(int(p["kind"]), int(p["seed"])), null, Vector3.ZERO, materials[0], null)}]


static func solid(kind: int, seed: int) -> PanelMesh:
	var s := SIZES[kind]
	match kind:
		LARGE_TENT:
			return YardParts.tent(Vector2(s.x / 2.0 - 0.6, s.z / 2.0 - 0.2), 1.5, 2.8, CANVAS)
		SMALL_TENT:
			return YardParts.tent(Vector2(s.x / 2.0 - 0.25, s.z / 2.0 - 0.2), 0.0, 1.55, CANVAS)
	return YardParts.wire(s.x, WIRE_GREY, seed)


static func _metal(m: VoxelModel) -> void:
	m.set_material(VoxMaterials.index_of("sheet_metal"))


## A tube frame, sheet steel below and upright bars above, with a cross brace.
func _gate(m: VoxelModel, v: float) -> void:
	_metal(m)
	var half := SIZES[GATE].x / 2.0
	var top := 2.35
	var r := maxf(0.05, v)
	m.fill_box(Vector3(-half + r, 0.35, -v * 0.5), Vector3(half - r, 1.25, v * 0.5), OLIVE, 0.05, 1)
	var x := -half + 0.24
	while x < half - 0.1:
		m.fill_box(Vector3(x, 1.25, -v * 0.5), Vector3(x + v, top, v * 0.5), STEEL, 0.05, 2)
		x += 0.24
	for y: float in [0.3, 1.28, top]:
		m.fill_capsule(Vector3(-half + r, y, 0.0), Vector3(half - r, y, 0.0), r, r, STEEL.darkened(0.15), 0.05, 3)
	for side: float in [-half + r, 0.0, half - r]:
		m.fill_capsule(Vector3(side, 0.15, 0.0), Vector3(side, top, 0.0), r, r, STEEL.darkened(0.15), 0.05, 3)
	m.fill_box(Vector3(half - 0.75, 1.0, -0.1), Vector3(half - 0.45, 1.5, 0.1), DARK, 0.03, 4)
	# A warning plate on the sheet.
	m.fill_box(Vector3(-1.4, 0.6, -v * 1.6), Vector3(-0.6, 1.05, -v * 0.5), WHITE, 0.04, 5)
	m.paint_box(Vector3(-1.4, 0.6, -v * 3.0), Vector3(-0.6, 0.72, 0.0), RED, 0.04, 5)
	m.paint_box(Vector3(-1.4, 0.93, -v * 3.0), Vector3(-0.6, 1.05, 0.0), RED, 0.04, 5)


## A drive box with a counterweight, and a long striped pole that lies across or stands up.
func _boom(m: VoxelModel, v: float, up: bool) -> void:
	_metal(m)
	var left := -SIZES[BOOM].x / 2.0
	m.fill_box(Vector3(left, 0.0, -0.3), Vector3(left + 0.7, 0.1, 0.3), CONCRETE, 0.05, 1)
	m.fill_box(Vector3(left + 0.15, 0.1, -0.2), Vector3(left + 0.55, 1.1, 0.2), OLIVE, 0.05, 2)
	m.fill_box(Vector3(left + 0.12, 1.1, -0.23), Vector3(left + 0.58, 1.16, 0.23), OLIVE.darkened(0.25), 0.05, 2)
	var hinge := Vector3(left + 0.35, 0.95, -0.26)
	var way := Vector3(cos(UP_ANGLE), sin(UP_ANGLE), 0.0) if up else Vector3.RIGHT
	var long := 5.9 if not up else 5.6
	var r := maxf(0.06, v)
	var t := 0.0
	while t < long:
		var colour := RED if int(t / 0.6) % 2 == 0 else WHITE
		m.fill_capsule(hinge + way * t, hinge + way * minf(t + 0.6, long), r, r, colour, 0.04, 3)
		t += 0.6
	m.fill_box(hinge - way * 0.35 - Vector3(0.14, 0.14, 0.06), hinge - way * 0.35 + Vector3(0.14, 0.14, 0.06), DARK, 0.04, 4)
	if not up:
		var rest := Vector3(left + 5.95, 0.0, -0.26)
		m.fill_capsule(rest, rest + Vector3.UP * 0.86, r, r, STEEL, 0.05, 5)


## Sheet steel to the sill, windows on three sides, open behind, a flat roof that hangs over.
func _hut(m: VoxelModel, v: float) -> void:
	var half := SIZES[HUT].x / 2.0
	var post := maxf(0.1, v * 2.0)
	_metal(m)
	m.fill_box(Vector3(-half, 0.0, -half), Vector3(half, 0.06, half), CONCRETE, 0.05, 1)
	for x: float in [-half, half - post]:
		for z: float in [-half, half - post]:
			m.fill_box(Vector3(x, 0.0, z), Vector3(x + post, 2.4, z + post), OLIVE.darkened(0.2), 0.05, 2)
	m.fill_box(Vector3(-half, 0.06, -half), Vector3(half, 1.05, -half + v), OLIVE, 0.06, 3)
	for x: float in [-half, half - v]:
		m.fill_box(Vector3(x, 0.06, -half), Vector3(x + v, 1.05, half), OLIVE, 0.06, 3)
	m.fill_box(Vector3(-half - 0.05, 1.05, -half - 0.05), Vector3(half + 0.05, 1.05 + v, -half + 0.2), OLIVE.lightened(0.15), 0.04, 4)
	m.fill_box(Vector3(-half, 2.05, -half), Vector3(half, 2.4, -half + v), OLIVE, 0.06, 3)
	for x: float in [-half, half - v]:
		m.fill_box(Vector3(x, 2.05, -half), Vector3(x + v, 2.4, half), OLIVE, 0.06, 3)
	m.fill_box(Vector3(-half - 0.15, 2.4, -half - 0.2), Vector3(half + 0.15, 2.4 + maxf(0.1, v * 2.0), half + 0.15), DARK.lightened(0.12), 0.05, 5)
	# The stripes every checkpoint has, on the front under the sill.
	for i in ceili(half * 2.0 / v):
		for k in ceili(0.3 / v):
			var stripe := RED if fposmod((i + k) * v, 0.5) < 0.25 else WHITE
			m.paint_box(Vector3(-half + i * v, 0.6 + k * v, -half - v * 0.5), Vector3(-half + (i + 0.98) * v, 0.6 + (k + 0.98) * v, -half + v * 0.9), stripe, 0.03, 6)
	m.fill_box(Vector3(-0.35, 0.8, -half + 0.12), Vector3(0.35, 0.8 + v, -half + 0.5), OLIVE.lightened(0.1), 0.05, 7)


## A set on skids: a louvred housing, a control panel with lamps, an exhaust, and its cable.
func _generator(m: VoxelModel, v: float) -> void:
	_metal(m)
	var half := SIZES[GENERATOR].x / 2.0 - 0.1
	for z: float in [-0.36, 0.28]:
		m.fill_box(Vector3(-half - 0.08, 0.0, z), Vector3(half + 0.08, 0.1, z + 0.09), DARK, 0.04, 1)
	m.fill_box(Vector3(-half, 0.12, -0.42), Vector3(half, 1.1, 0.42), OLIVE, 0.05, 2)
	m.fill_box(Vector3(-half - 0.03, 1.1, -0.46), Vector3(half + 0.03, 1.17, 0.46), OLIVE.darkened(0.2), 0.05, 2)
	var y := 0.35
	while y < 0.95:
		m.paint_box(Vector3(-0.1, y, -0.6), Vector3(half - 0.12, y + v, -0.42 + v), DARK, 0.03, 3)
		m.paint_box(Vector3(half - v, y, -0.3), Vector3(half + 0.1, y + v, 0.3), DARK, 0.03, 3)
		y += v * 2.0
	m.fill_box(Vector3(-half + 0.12, 0.55, -0.42 - v), Vector3(-0.3, 0.98, -0.42), STEEL, 0.04, 4)
	for i in 3:
		m.fill_box(Vector3(-half + 0.2 + i * 0.14, 0.84, -0.42 - v * 2.0), Vector3(-half + 0.2 + i * 0.14 + v, 0.84 + v, -0.42 - v), [RED, LAMP, Color(0.2, 0.7, 0.25)][i], 0.0, 5)
	m.fill_capsule(Vector3(half - 0.35, 1.15, 0.15), Vector3(half - 0.35, 1.5, 0.15), 0.05, 0.05, DARK.lightened(0.1), 0.06, 6)
	m.fill_capsule(Vector3(half - 0.35, 1.5, 0.15), Vector3(half - 0.2, 1.54, 0.15), 0.05, 0.05, DARK.lightened(0.1), 0.06, 6)
	m.fill_capsule(Vector3(-0.35, 1.2, 0.0), Vector3(0.35, 1.2, 0.0), 0.04, 0.04, DARK, 0.04, 7)


## A steel pole in a concrete foot with two lamps on a crossbar, tipped down at the yard.
func _floodlight(m: VoxelModel, v: float) -> void:
	_metal(m)
	var top := SIZES[FLOODLIGHT].y - 0.35
	m.fill_box(Vector3(-0.35, 0.0, -0.35), Vector3(0.35, 0.32, 0.35), CONCRETE, 0.05, 1)
	m.fill_capsule(Vector3(0.0, 0.3, 0.0), Vector3(0.0, top, 0.0), maxf(0.06, v), maxf(0.05, v), STEEL, 0.05, 2)
	m.fill_capsule(Vector3(-0.5, top, 0.0), Vector3(0.5, top, 0.0), v, v, STEEL.darkened(0.2), 0.05, 2)
	for x: float in [-0.36, 0.36]:
		m.fill_box(Vector3(x - 0.24, top - 0.17, -0.3), Vector3(x + 0.24, top + 0.2, -0.06), DARK, 0.04, 3)
		m.paint_box(Vector3(x - 0.19, top - 0.12, -0.4), Vector3(x + 0.19, top + 0.15, -0.3 + v * 0.9), LAMP, 0.02, 4)
	m.fill_box(Vector3(-0.12, 1.2, -0.16), Vector3(0.12, 1.6, -0.04), DARK.lightened(0.1), 0.04, 5)


## Bags round three sides of a hole a man can kneel in, lowest in the middle of the front.
func _nest(m: VoxelModel, rng: RandomNumberGenerator) -> void:
	m.set_material(VoxMaterials.index_of("furniture"))
	var bags := VoxBarricade.new()
	var s := SIZES[NEST]
	var bag := VoxBarricade.BAG
	var path := PackedVector3Array()
	# From the back left round the front to the back right, corners rounded.
	var r := 0.9
	path.append(Vector3(-s.x / 2.0 + 0.24, 0.0, s.z / 2.0 - 0.1))
	for corner in 7:
		var a := PI + PI / 2.0 * corner / 6.0
		path.append(Vector3(-s.x / 2.0 + 0.24 + r + cos(a) * r, 0.0, -s.z / 2.0 + 0.24 + r + sin(a) * r))
	for corner in 7:
		var a := -PI / 2.0 + PI / 2.0 * corner / 6.0
		path.append(Vector3(s.x / 2.0 - 0.24 - r + cos(a) * r, 0.0, -s.z / 2.0 + 0.24 + r + sin(a) * r))
	path.append(Vector3(s.x / 2.0 - 0.24, 0.0, s.z / 2.0 - 0.1))
	var curve := Curve3D.new()
	for at in path:
		curve.add_point(at)
	var length := curve.get_baked_length()
	for course in 6:
		var at := bag.x * (0.25 if course % 2 == 0 else 0.5)
		while at < length - bag.x * 0.2:
			var middle := curve.sample_baked(at)
			var along := (curve.sample_baked(minf(at + 0.1, length)) - curve.sample_baked(maxf(at - 0.1, 0.0))).normalized()
			at += bag.x
			# The slit to fire through, and the ends stepping down.
			if (course == 5 and absf(middle.x) < 0.5) or (course > 3 and middle.z > s.z / 2.0 - 0.7):
				continue
			bags._bag(m, middle + Vector3.UP * (bag.y * (course + 0.5) + 0.01), along.rotated(Vector3.UP, rng.randf_range(-0.06, 0.06)), 1.0, rng)


## A steel plate bolted flat to whatever is behind it, a pale mark on a painted field.
func _emblem(m: VoxelModel, v: float, mark: int, paint: Color) -> void:
	_metal(m)
	var half := SIZES[EMBLEM].x / 2.0
	m.fill_box(Vector3(-half, 0.0, -v), Vector3(half, half * 2.0, 0.0), DARK, 0.04, 1)
	m.fill_box(Vector3(-half + 0.06, 0.06, -v * 2.0), Vector3(half - 0.06, half * 2.0 - 0.06, -v), paint, 0.05, 2)
	var across := ceili((half - 0.1) * 2.0 / v)
	for i in across:
		for k in across:
			var at := Vector2(-half + 0.1 + (i + 0.5) * v, 0.1 + (k + 0.5) * v - half)
			if _marked(at, mark):
				m.paint_box(Vector3(at.x - v * 0.49, at.y + half - v * 0.49, -v * 2.5), Vector3(at.x + v * 0.49, at.y + half + v * 0.49, -v), WHITE, 0.04, 3)


static func _marked(at: Vector2, mark: int) -> bool:
	match mark:
		0:
			return absf(at.x) < 0.5 and (absf(at.y + 0.12) < 0.16 or absf(at.y - 0.3) < 0.08)
		1:
			var rise := at.y + absf(at.x) * 0.8
			return absf(at.x) < 0.52 and (absf(rise - 0.02) < 0.11 or absf(rise - 0.42) < 0.11)
	return at.length() < 0.5 and at.length() > 0.29
