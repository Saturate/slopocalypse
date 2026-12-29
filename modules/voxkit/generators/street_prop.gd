class_name VoxStreetProp
extends VoxGenerator
## What stands on pavements and squares, one kind at a time. Each stands on y 0, centred, its
## front toward +Z (the street, for a shelter). `wear` is rust, dents and grime; `state` picks
## between two looks where a kind has them: a bin overflowing, a parasol folded, a stall shut.

const KINDS: Array[String] = ["Litter bin", "Wheeled bin", "Skip", "Bench", "Cycle rack", "Bus shelter", "Traffic light", "Parking sign", "Cafe table", "Market stall"]
const LITTER_BIN := 0
const WHEELED_BIN := 1
const SKIP := 2
const BENCH := 3
const CYCLE_RACK := 4
const BUS_SHELTER := 5
const TRAFFIC_LIGHT := 6
const PARKING_SIGN := 7
const CAFE_TABLE := 8
const MARKET_STALL := 9
const STATES: Array[String] = ["In use", "Left behind"]
const COLOURS: Array[String] = ["Dark green", "Red", "Blue", "Mustard", "Graphite"]
const PAINT: Array[Color] = [Color(0.13, 0.27, 0.2), Color(0.6, 0.15, 0.12), Color(0.17, 0.31, 0.48), Color(0.74, 0.55, 0.16), Color(0.2, 0.21, 0.22)]

## Width, height and depth of each kind, metres.
const SIZES: Array[Vector3] = [
	Vector3(0.5, 0.95, 0.5), Vector3(0.6, 1.1, 0.75), Vector3(3.2, 1.3, 1.7), Vector3(1.8, 0.86, 0.66), Vector3(2.6, 0.8, 0.5),
	Vector3(3.8, 2.45, 1.4), Vector3(0.36, 3.4, 0.5), Vector3(0.62, 2.7, 0.12), Vector3(2.0, 2.45, 2.0), Vector3(2.8, 2.7, 1.9),
]
const STEEL := Color(0.46, 0.48, 0.49)
const DARK := Color(0.12, 0.125, 0.13)
const SLAT := Color(0.5, 0.35, 0.2)
const PLASTIC := Color(0.2, 0.22, 0.2)
const RUST := Color(0.44, 0.25, 0.13)
const PANE := Color(0.62, 0.72, 0.74)
const PAPER := Color(0.86, 0.84, 0.78)
const BAG := Color(0.1, 0.1, 0.11)
const CANVAS := Color(0.88, 0.85, 0.77)
const SIGN_BLUE := Color(0.1, 0.27, 0.6)
const FRUIT: Array[Color] = [Color(0.72, 0.16, 0.1), Color(0.86, 0.5, 0.12), Color(0.45, 0.58, 0.2)]
const LAMPS: Array[Color] = [Color(0.2, 0.05, 0.045), Color(0.2, 0.15, 0.05), Color(0.05, 0.15, 0.1)]
const RUBBLE: Array[Color] = [Color(0.55, 0.53, 0.5), Color(0.56, 0.33, 0.24), Color(0.5, 0.38, 0.24)]
## A parasol's canvas reaches this far from its pole.
const PARASOL := 0.95
const TABLE_TOP := 0.72
const SEAT := 0.45
## Most places are air: this many are tried for a prop's few spots of rust.
const RUST_TRIES := 400


func title() -> String:
	return "Street prop"


func params() -> Array[Dictionary]:
	return [
		seed_param(),
		choice("kind", "Kind", KINDS, LITTER_BIN),
		choice("state", "State", STATES, 0),
		choice("colour", "Colour", COLOURS, 0),
		param("wear", "Wear", 0.0, 1.0, 0.05, 0.35),
		voxel_param(0.02, 0.06, 0.03),
	]


## Collision boxes (model space): what stops a person, so not awnings and parasols overhead.
static func collision(values: Dictionary) -> Array[AABB]:
	var kind := int(VoxStreetProp.new().with_defaults(values)["kind"])
	var s := SIZES[kind]
	match kind:
		BENCH:
			return [_centred(s.x, 0.0, SEAT, s.z), AABB(Vector3(-s.x / 2.0, SEAT, -s.z / 2.0), Vector3(s.x, s.y - SEAT, 0.12))]
		BUS_SHELTER:
			return [
				AABB(Vector3(-s.x / 2.0, 0.0, -s.z / 2.0), Vector3(s.x, s.y, 0.08)),
				AABB(Vector3(-s.x / 2.0, 0.0, -s.z / 2.0), Vector3(0.08, s.y, s.z * 0.75)),
				AABB(Vector3(s.x / 2.0 - 0.08, 0.0, -s.z / 2.0), Vector3(0.08, s.y, s.z * 0.75)),
				AABB(Vector3(-s.x / 2.0, s.y - 0.12, -s.z / 2.0), Vector3(s.x, 0.12, s.z)),
				AABB(Vector3(-0.9, 0.0, -s.z / 2.0 + 0.1), Vector3(1.8, SEAT, 0.36)),
			]
		TRAFFIC_LIGHT:
			return [_centred(0.14, 0.0, 2.3, 0.14), _centred(0.32, 2.3, s.y, 0.3)]
		PARKING_SIGN:
			return [_centred(0.08, 0.0, s.y, 0.08)]
		CAFE_TABLE:
			return [_centred(0.7, 0.0, TABLE_TOP, 0.7), _at(-0.72, 0.42, SEAT), _at(0.72, 0.42, SEAT)]
		MARKET_STALL:
			return [_centred(s.x - 0.3, 0.0, 0.9, 0.9)]
	return [_centred(s.x, 0.0, s.y, s.z)]


static func _centred(wide: float, low: float, high: float, deep: float) -> AABB:
	return AABB(Vector3(-wide / 2.0, low, -deep / 2.0), Vector3(wide, high - low, deep))


static func _at(x: float, wide: float, high: float) -> AABB:
	return AABB(Vector3(x - wide / 2.0, 0.0, -wide / 2.0), Vector3(wide, high, wide))


func build(values: Dictionary) -> VoxelModel:
	var p := with_defaults(values)
	var kind := int(p["kind"])
	var v: float = p["voxel"]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(p["seed"]), kind])
	var m := new_model()
	m.setup(SIZES[kind] + Vector3(0.24, 0.24, 0.24) + Vector3.ONE * v * 2.0, v)
	var left := int(p["state"]) == 1
	var paint := PAINT[int(p["colour"])]
	match kind:
		LITTER_BIN:
			_litter_bin(m, paint, left, v, rng)
		WHEELED_BIN:
			_wheeled_bin(m, paint, left, v, rng)
		SKIP:
			_skip(m, paint, left, v, rng)
		BENCH:
			_bench(m, paint, left, v)
		CYCLE_RACK:
			_cycle_rack(m, left, v)
		BUS_SHELTER:
			_bus_shelter(m, paint, left, v)
		TRAFFIC_LIGHT:
			_traffic_light(m, left, v)
		PARKING_SIGN:
			_parking_sign(m, left, v)
		CAFE_TABLE:
			_cafe_table(m, paint, left, v)
		MARKET_STALL:
			_market_stall(m, paint, left, v, rng)
	_wear(m, SIZES[kind], float(p["wear"]), rng)
	return m


static func _use(m: VoxelModel, material: String) -> void:
	m.set_material(VoxMaterials.index_of(material))


## Rust, thickest near the ground and only where a spot lies wholly on metal.
func _wear(m: VoxelModel, size: Vector3, wear: float, rng: RandomNumberGenerator) -> void:
	var metal := VoxMaterials.index_of("sheet_metal")
	var left := roundi(wear * 14.0)
	for i in RUST_TRIES:
		if left == 0:
			return
		var up := rng.randf() * rng.randf() * size.y
		var at := Vector3(rng.randf_range(-0.5, 0.5) * size.x, up, rng.randf_range(-0.5, 0.5) * size.z)
		var reach := Vector3(rng.randf_range(0.03, 0.1), rng.randf_range(0.03, 0.16), rng.randf_range(0.03, 0.1))
		var rusting := m.count_material(at - reach, at + reach, metal)
		var other := m.count_material(at - reach, at + reach, VoxMaterials.index_of("wood")) + m.count_material(at - reach, at + reach, VoxMaterials.index_of("furniture")) + m.count_material(at - reach, at + reach, VoxMaterials.index_of("window_glass"))
		if rusting == 0 or other > 0:
			continue
		m.paint_ellipsoid(at, reach, RUST.lerp(DARK, rng.randf() * 0.6), 0.2, i)
		left -= 1


## A round slatted basket on a foot, with a hood over the opening.
func _litter_bin(m: VoxelModel, paint: Color, full: bool, v: float, rng: RandomNumberGenerator) -> void:
	_use(m, "sheet_metal")
	m.fill_cylinder(Vector3.ZERO, 0.12, 0.08, DARK, 0.04, 1)
	m.fill_cylinder(Vector3(0.0, 0.08, 0.0), 0.22, 0.6, paint, 0.05, 2)
	for i in 12:
		var way := Vector2.from_angle(TAU * i / 12.0) * 0.225
		m.paint_box(Vector3(way.x - v * 0.5, 0.12, way.y - v * 0.5), Vector3(way.x + v * 0.5, 0.64, way.y + v * 0.5), paint.darkened(0.45), 0.0, 0)
	m.carve_box(Vector3(-0.14, 0.42, -0.14), Vector3(0.14, 0.7, 0.14))
	m.fill_cylinder(Vector3(0.0, 0.66, 0.0), 0.24, 0.04, STEEL, 0.03, 3)
	m.carve_box(Vector3(-0.14, 0.6, -0.14), Vector3(0.14, 0.72, 0.14))
	for x: float in [-0.2, 0.2]:
		m.fill_box(Vector3(x - v * 0.6, 0.66, -v * 0.6), Vector3(x + v * 0.6, 0.88, v * 0.6), DARK, 0.0, 0)
	m.fill_ellipsoid(Vector3(0.0, 0.88, 0.0), Vector3(0.25, 0.07, 0.25), paint.darkened(0.1), 0.04, 4)
	if full:
		_use(m, "furniture")
		for i in 7:
			var way := Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.02, 0.13)
			m.fill_blob(Vector3(way.x, 0.66 + rng.randf() * 0.08, way.y), Vector3.ONE * rng.randf_range(0.05, 0.08), 0.3, 3.0, PAPER if i % 3 > 0 else BAG, 0.1, i)
		m.fill_blob(Vector3(0.2, 0.05, 0.2), Vector3(0.08, 0.05, 0.07), 0.4, 3.0, PAPER, 0.1, 20)


## A tapered plastic bin on two wheels, its lid shut, or thrown open by what is in it.
func _wheeled_bin(m: VoxelModel, paint: Color, full: bool, v: float, rng: RandomNumberGenerator) -> void:
	_use(m, "furniture")
	var rows := ceili(0.9 / v)
	for i in rows:
		var t := float(i) / rows
		var half := Vector2(lerpf(0.21, 0.28, t), lerpf(0.24, 0.34, t))
		var y := 0.08 + 0.9 * t
		m.fill_box(Vector3(-half.x, y, -half.y), Vector3(half.x, y + v, half.y), PLASTIC, 0.03, i)
	m.fill_box(Vector3(-0.3, 0.9, -0.36), Vector3(0.3, 0.97, 0.36), PLASTIC.darkened(0.15), 0.03, 1)
	m.fill_box(Vector3(-0.22, 0.94, -0.42), Vector3(0.22, 0.98, -0.34), DARK, 0.0, 1)
	for x: float in [-0.25, 0.25]:
		m.fill_box(Vector3(x - 0.03, 0.0, -0.33), Vector3(x + 0.03, 0.2, -0.13), DARK, 0.03, 2)
	m.paint_box(Vector3(-0.1, 0.55, 0.2), Vector3(0.1, 0.72, 0.4), PAPER, 0.05, 3)
	if not full:
		m.fill_box(Vector3(-0.3, 0.97, -0.36), Vector3(0.3, 1.03, 0.37), paint, 0.03, 4)
		m.fill_box(Vector3(-0.2, 1.03, -0.24), Vector3(0.2, 1.06, 0.26), paint.lightened(0.06), 0.03, 4)
		return
	m.fill_box(Vector3(-0.3, 0.5, -0.42), Vector3(0.3, 1.0, -0.36), paint, 0.03, 4)
	for i in 4:
		m.fill_blob(Vector3(rng.randf_range(-0.14, 0.14), 1.0, rng.randf_range(-0.2, 0.2)), Vector3(0.15, 0.12, 0.15), 0.25, 3.0, BAG.lightened(0.05 * i), 0.08, 10 + i)


## A builder's skip: sloping ends, ribs, lifting lugs, half full of rubble or heaped with it.
func _skip(m: VoxelModel, paint: Color, full: bool, v: float, rng: RandomNumberGenerator) -> void:
	_use(m, "sheet_metal")
	var rows := ceili(1.15 / v)
	for i in rows:
		var t := float(i) / rows
		var half := lerpf(1.0, 1.55, t)
		var y := 0.05 + 1.15 * t
		m.fill_box(Vector3(-half, y, -0.8), Vector3(half, y + v, 0.8), paint, 0.05, i)
		if i * v > 0.1:
			var wall := maxf(v * 1.2, 0.04)
			m.carve_box(Vector3(-half + wall, y, -0.8 + wall), Vector3(half - wall, y + v, 0.8 - wall))
	for z: float in [-0.6, 0.6]:
		m.fill_box(Vector3(-0.95, 0.0, z - 0.06), Vector3(0.95, 0.08, z + 0.06), DARK, 0.03, 2)
	for z: float in [-0.82, 0.82]:
		m.fill_box(Vector3(-1.58, 1.14, z - 0.04), Vector3(1.58, 1.22, z + 0.04), paint.darkened(0.2), 0.03, 3)
		for x: float in [-0.75, 0.0, 0.75]:
			m.fill_box(Vector3(x - 0.05, 0.08, z - 0.03), Vector3(x + 0.05, 1.16, z + 0.03), paint.darkened(0.15), 0.03, 4)
		for x: float in [-1.05, 1.05]:
			m.fill_box(Vector3(x - 0.05, 0.9, z - 0.06), Vector3(x + 0.05, 1.0, z + 0.06), STEEL, 0.0, 0)
	for x: float in [-1.55, 1.55]:
		m.fill_box(Vector3(x - 0.04, 1.14, -0.84), Vector3(x + 0.04, 1.22, 0.84), paint.darkened(0.2), 0.03, 3)
	_use(m, "furniture")
	var top := 1.05 if full else 0.8
	for i in 60:
		var y := rng.randf_range(0.15, top)
		var reach := lerpf(0.9, 1.35, y / 1.2) - (0.35 if y > 0.9 else 0.0)
		var at := Vector3(rng.randf_range(-reach, reach), y, rng.randf_range(-0.62, 0.62))
		var half := Vector3(rng.randf_range(0.05, 0.2), rng.randf_range(0.04, 0.1), rng.randf_range(0.05, 0.16))
		m.fill_box(at - half, at + half, RUBBLE[rng.randi() % RUBBLE.size()], 0.12, i)
	m.fill_box(Vector3(-1.0, 0.12, -0.7), Vector3(1.0, top * 0.75, 0.7), RUBBLE[0].darkened(0.2), 0.15, 90)
	if full:
		m.fill_capsule(Vector3(-0.5, 0.7, -0.3), Vector3(0.7, 1.28, 0.4), 0.05, 0.05, SLAT, 0.08, 91)


## Wooden slats on two cast legs; left behind, with two slats gone.
func _bench(m: VoxelModel, paint: Color, broken: bool, v: float) -> void:
	_use(m, "sheet_metal")
	for x: float in [-0.68, 0.68]:
		m.fill_box(Vector3(x - 0.03, 0.0, 0.2), Vector3(x + 0.03, SEAT - 0.04, 0.26), paint, 0.03, 1)
		m.fill_box(Vector3(x - 0.03, 0.0, -0.28), Vector3(x + 0.03, 0.84, -0.22), paint, 0.03, 1)
		m.fill_box(Vector3(x - 0.03, SEAT - 0.09, -0.28), Vector3(x + 0.03, SEAT - 0.04, 0.28), paint, 0.03, 1)
		m.fill_box(Vector3(x - 0.05, 0.0, -0.31), Vector3(x + 0.05, 0.04, 0.29), paint.darkened(0.2), 0.03, 1)
	_use(m, "wood")
	for i in 5:
		if broken and i == 3:
			m.fill_box(Vector3(-0.88, SEAT - 0.04, -0.16 + i * 0.095), Vector3(-0.25, SEAT, -0.09 + i * 0.095), SLAT.darkened(0.1), 0.1, i)
			continue
		m.fill_box(Vector3(-0.88, SEAT - 0.04, -0.2 + i * 0.1), Vector3(0.88, SEAT, -0.13 + i * 0.1), SLAT.darkened(0.03 * (i % 2)), 0.1, i)
	for i in 3:
		if broken and i == 1:
			continue
		m.fill_box(Vector3(-0.88, 0.55 + i * 0.105, -0.22), Vector3(0.88, 0.62 + i * 0.105, -0.22 + maxf(v, 0.035)), SLAT.darkened(0.03 * (i % 2)), 0.1, 10 + i)


## Five steel hoops on two rails; left behind, with one cut off at the foot and one flattened.
func _cycle_rack(m: VoxelModel, bent: bool, v: float) -> void:
	_use(m, "sheet_metal")
	var r := maxf(v * 0.8, 0.022)
	for z: float in [-0.2, 0.2]:
		m.fill_box(Vector3(-1.28, 0.0, z - 0.03), Vector3(1.28, maxf(v, 0.03), z + 0.03), STEEL.darkened(0.25), 0.03, 1)
	for i in 5:
		var foot := -1.12 + i * 0.56
		if bent and i == 1:
			for z: float in [-0.2, 0.2]:
				m.fill_capsule(Vector3(foot, 0.0, z), Vector3(foot, 0.1, z), r, r, RUST, 0.1, i)
			continue
		# How far the hoop's top has been pushed over along the rack.
		var over := 0.38 if bent and i == 3 else 0.0
		var high := 0.4 if over > 0.0 else 0.56
		for z: float in [-0.2, 0.2]:
			m.fill_capsule(Vector3(foot, 0.0, z), Vector3(foot + over * 0.75, high, z), r, r, STEEL, 0.03, i)
		for k in 6:
			var a := PI * k / 6.0
			var b := PI * (k + 1) / 6.0
			m.fill_capsule(_hoop(foot, over, high, a), _hoop(foot, over, high, b), r, r, STEEL, 0.03, i)


static func _hoop(foot: float, over: float, high: float, turn: float) -> Vector3:
	return Vector3(foot + over * (0.75 + 0.25 * sin(turn)), high + sin(turn) * (0.19 if over == 0.0 else 0.09), -cos(turn) * 0.2)


## A roof on four posts with glass at the back and ends, a bench, and a lit poster case at one
## end; left behind, with its end pane gone and the timetable torn.
func _bus_shelter(m: VoxelModel, paint: Color, broken: bool, v: float) -> void:
	var s := SIZES[BUS_SHELTER]
	var half := Vector2(s.x / 2.0, s.z / 2.0)
	var post := maxf(v, 0.035)
	_use(m, "window_glass")
	for i in 3:
		var x0 := -half.x + 0.1 + i * (s.x - 0.2) / 3.0
		if broken and i == 2:
			continue
		m.fill_box(Vector3(x0 + 0.05, 0.25, -half.y + 0.02), Vector3(x0 + (s.x - 0.2) / 3.0 - 0.05, 2.2, -half.y + 0.02 + v), PANE, 0.0, 0)
	if not broken:
		m.fill_box(Vector3(-half.x + 0.02, 0.25, -half.y + 0.1), Vector3(-half.x + 0.02 + v, 2.2, half.y * 0.45), PANE, 0.0, 0)
	_use(m, "sheet_metal")
	for i in 4:
		var x := -half.x + 0.04 + i * (s.x - 0.08) / 3.0
		m.fill_box(Vector3(x - post, 0.0, -half.y), Vector3(x + post, 2.32, -half.y + post * 2.0), DARK, 0.02, 1)
	for y: float in [0.2, 2.2]:
		m.fill_box(Vector3(-half.x, y, -half.y), Vector3(half.x, y + 0.06, -half.y + post * 2.0), DARK, 0.02, 1)
		m.fill_box(Vector3(-half.x, y, -half.y), Vector3(-half.x + post * 2.0, y + 0.06, half.y * 0.5), DARK, 0.02, 1)
	m.fill_box(Vector3(-half.x, 0.0, half.y * 0.5 - post), Vector3(-half.x + post * 2.0, 2.32, half.y * 0.5 + post), DARK, 0.02, 1)
	m.fill_box(Vector3(-half.x - 0.06, 2.3, -half.y - 0.05), Vector3(half.x + 0.06, 2.42, half.y + 0.05), paint, 0.04, 2)
	m.fill_box(Vector3(-half.x, 2.24, half.y - 0.04), Vector3(half.x, 2.44, half.y + 0.06), paint.lightened(0.08), 0.03, 2)
	m.fill_box(Vector3(half.x - 0.14, 0.2, -half.y + 0.05), Vector3(half.x - 0.02, 2.05, half.y * 0.5), DARK, 0.02, 3)
	for x: float in [half.x - 0.16, half.x]:
		m.paint_box(Vector3(x - 0.04, 0.32, -half.y + 0.14), Vector3(x + 0.04, 1.95, half.y * 0.5 - 0.09), Color(0.78, 0.74, 0.64), 0.03, 4)
		m.paint_box(Vector3(x - 0.04, 0.8, -half.y + 0.2), Vector3(x + 0.04, 1.5, half.y * 0.5 - 0.2), paint.lerp(FRUIT[1], 0.5), 0.05, 5)
	_use(m, "wood")
	m.fill_box(Vector3(-0.9, SEAT - 0.06, -half.y + 0.14), Vector3(0.9, SEAT, -half.y + 0.46), SLAT, 0.1, 6)
	_use(m, "sheet_metal")
	for x: float in [-0.7, 0.7]:
		m.fill_box(Vector3(x - 0.03, 0.0, -half.y + 0.26), Vector3(x + 0.03, SEAT - 0.06, -half.y + 0.34), DARK, 0.02, 6)
	m.fill_box(Vector3(-half.x + 0.3, 1.2, -half.y + 0.05), Vector3(-half.x + 0.75, 1.8, -half.y + 0.05 + v * 1.5), PAPER, 0.04, 7)
	for i in 6:
		m.paint_box(Vector3(-half.x + 0.34, 1.26 + i * 0.09, -half.y), Vector3(-half.x + (0.55 if broken and i > 3 else 0.71), 1.26 + i * 0.09 + v * 0.9, -half.y + 0.2), DARK.lightened(0.25), 0.0, 0)


## Three lamps in a hooded box on a pole, dead; left behind, knocked half round with a lens gone.
func _traffic_light(m: VoxelModel, broken: bool, v: float) -> void:
	_use(m, "sheet_metal")
	m.fill_cylinder(Vector3.ZERO, 0.1, 0.18, STEEL.darkened(0.3), 0.03, 1)
	m.fill_cylinder(Vector3(0.0, 0.1, 0.0), 0.05, 2.35, STEEL.darkened(0.1), 0.04, 1)
	var lean := 0.05 if broken else 0.0
	m.fill_box(Vector3(-0.15 + lean, 2.4, -0.1), Vector3(0.15 + lean, 3.34, 0.1), DARK, 0.03, 2)
	for i in 3:
		var at := Vector3(lean, 3.18 - i * 0.31, 0.1)
		m.fill_ellipsoid(at, Vector3(0.105, 0.105, v * 1.2), LAMPS[i] if not (broken and i == 1) else BAG, 0.03, 3 + i)
		m.fill_box(at + Vector3(-0.12, 0.1, 0.0), at + Vector3(0.12, 0.1 + v, 0.15), DARK, 0.0, 0)
		for x: float in [-0.12, 0.12]:
			m.fill_box(at + Vector3(x - v * 0.5, 0.0, 0.0), at + Vector3(x + v * 0.5, 0.11, 0.1), DARK, 0.0, 0)
	m.fill_box(Vector3(-0.07, 1.0, 0.04), Vector3(0.07, 1.25, 0.12), PAINT[3], 0.03, 8)
	m.paint_box(Vector3(-0.03, 1.08, 0.08), Vector3(0.03, 1.14, 0.2), DARK, 0.0, 0)


## A blue square with a white P on a pole, and the small plate under it.
func _parking_sign(m: VoxelModel, bent: bool, v: float) -> void:
	_use(m, "sheet_metal")
	m.fill_capsule(Vector3.ZERO, Vector3(0.0, 2.66, 0.0), 0.032, 0.032, STEEL, 0.03, 1)
	var face := Vector2(0.032, 0.032 + v * 1.4)
	m.fill_box(Vector3(-0.29, 2.05, face.x), Vector3(0.29, 2.63, face.y), PAPER, 0.02, 2)
	m.paint_box(Vector3(-0.26, 2.08, face.x), Vector3(0.26, 2.6, face.y), SIGN_BLUE, 0.03, 3)
	for bar: Rect2 in [Rect2(-0.12, 2.14, 0.08, 0.4), Rect2(-0.12, 2.47, 0.22, 0.07), Rect2(-0.12, 2.29, 0.22, 0.07), Rect2(0.05, 2.32, 0.08, 0.19)]:
		m.paint_box(Vector3(bar.position.x, bar.position.y, face.x), Vector3(bar.end.x, bar.end.y, face.y), PAPER, 0.0, 0)
	if bent:
		m.carve_box(Vector3(0.12, 2.42, 0.0), Vector3(0.4, 2.8, 0.2))
	else:
		m.fill_box(Vector3(-0.29, 1.78, face.x), Vector3(0.29, 1.98, face.y), PAPER, 0.02, 4)
		for y: float in [1.83, 1.9]:
			m.paint_box(Vector3(-0.22, y, face.x), Vector3(0.2, y + v * 0.8, face.y), DARK.lightened(0.2), 0.0, 0)


## A round table with two chairs under a parasol, open over them or folded.
func _cafe_table(m: VoxelModel, paint: Color, folded: bool, v: float) -> void:
	_use(m, "sheet_metal")
	m.fill_cylinder(Vector3.ZERO, 0.24, 0.05, DARK, 0.03, 1)
	m.fill_cylinder(Vector3(0.0, 0.0, 0.0), 0.035, 2.35, PAPER.darkened(0.15), 0.02, 1)
	m.fill_cylinder(Vector3(0.0, TABLE_TOP - 0.04, 0.0), 0.35, 0.04, STEEL.lightened(0.2), 0.03, 2)
	for side: float in [-1.0, 1.0]:
		var x := side * 0.72
		for dx: float in [-0.17, 0.17]:
			for z: float in [-0.17, 0.17]:
				m.fill_box(Vector3(x + dx - v * 0.6, 0.0, z - v * 0.6), Vector3(x + dx + v * 0.6, SEAT, z + v * 0.6), DARK, 0.0, 0)
		m.fill_box(Vector3(x - 0.2, SEAT - 0.04, -0.2), Vector3(x + 0.2, SEAT, 0.2), SLAT, 0.08, 3)
		for z: float in [-0.17, 0.17]:
			m.fill_box(Vector3(x + side * 0.18 - v * 0.6, SEAT, z - v * 0.6), Vector3(x + side * 0.18 + v * 0.6, 0.84, z + v * 0.6), DARK, 0.0, 0)
		for y: float in [0.62, 0.76]:
			m.fill_box(Vector3(x + side * 0.18 - v * 0.6, y, -0.18), Vector3(x + side * 0.18 + v * 0.6, y + 0.06, 0.18), SLAT, 0.08, 4)
	_use(m, "furniture")
	if folded:
		for i in ceili(1.1 / v):
			var y := 1.25 + i * v
			m.fill_cylinder(Vector3(0.0, y, 0.0), lerpf(0.13, 0.05, i * v / 1.1), v, paint if i % 7 > 0 else paint.darkened(0.2), 0.05, i)
		return
	m.fill_cylinder(Vector3(-0.12, TABLE_TOP, 0.1), 0.045, 0.09, PAPER, 0.0, 0)
	m.fill_cylinder(Vector3(0.14, TABLE_TOP, -0.12), 0.045, 0.09, PAPER, 0.0, 0)
	var rows := ceili(0.36 / v)
	for i in rows:
		var r := lerpf(PARASOL, 0.06, float(i) / rows)
		m.fill_cylinder(Vector3(0.0, 1.98 + i * v, 0.0), r, v, paint, 0.04, 5)
		if r > 0.2:
			m.carve_ellipsoid(Vector3(0.0, 1.98 + i * v - v * 0.5, 0.0), Vector3(r - v * 2.4, v * 0.9, r - v * 2.4))
	for i in 8:
		if i % 2 == 0:
			for k in 24:
				var turn := TAU * (i + float(k) / 24.0) / 8.0
				for r in ceili(PARASOL / v):
					var at := Vector2.from_angle(turn) * r * v
					m.paint_box(Vector3(at.x - v, 1.96, at.y - v), Vector3(at.x + v, 2.4, at.y + v), CANVAS, 0.03, 6)


## A table of crates under a striped awning on four poles; left behind, with bare boards and
## the awning's front hanging.
func _market_stall(m: VoxelModel, paint: Color, bare: bool, v: float, rng: RandomNumberGenerator) -> void:
	var s := SIZES[MARKET_STALL]
	var hx := s.x / 2.0 - 0.1
	var hz := s.z / 2.0 - 0.1
	_use(m, "wood")
	for x: float in [-hx, hx]:
		m.fill_capsule(Vector3(x, 0.0, -hz), Vector3(x, 2.55, -hz), 0.035, 0.035, SLAT, 0.08, 1)
		m.fill_capsule(Vector3(x, 0.0, hz), Vector3(x, 2.1, hz), 0.035, 0.035, SLAT, 0.08, 1)
		for z: float in [-0.35, 0.35]:
			m.fill_box(Vector3(x * 0.9 - 0.03, 0.0, z - 0.03), Vector3(x * 0.9 + 0.03, 0.8, z + 0.03), SLAT.darkened(0.15), 0.08, 2)
	m.fill_box(Vector3(-hx + 0.05, 0.8, -0.45), Vector3(hx - 0.05, 0.86, 0.45), SLAT, 0.1, 3)
	_use(m, "furniture")
	m.fill_box(Vector3(-hx + 0.05, 0.3, 0.42), Vector3(hx - 0.05, 0.84, 0.42 + v), paint, 0.05, 4)
	var stripe := 0.28
	var deep := ceili((hz * 2.0 + 0.2) / v)
	for i in deep:
		var t := float(i) / deep
		var y := lerpf(2.58, 2.1, t)
		var z := -hz - 0.05 + t * (hz * 2.0 + 0.2)
		var x := -hx - 0.1
		var k := 0
		while x < hx + 0.1:
			m.fill_box(Vector3(x, y, z), Vector3(minf(x + stripe, hx + 0.1), y + v * 1.3, z + v), paint if k % 2 == 0 else CANVAS, 0.04, 5)
			x += stripe
			k += 1
	var x := -hx - 0.1
	var k := 0
	while x < hx + 0.1:
		var low := 1.93 if not bare else 1.93 - 0.45 * float(k % 3 == 0)
		m.fill_box(Vector3(x, low, hz + 0.11), Vector3(minf(x + stripe, hx + 0.1), 2.13, hz + 0.11 + v), paint if k % 2 == 0 else CANVAS, 0.04, 6)
		x += stripe
		k += 1
	for i in 4:
		var cx := -hx + 0.42 + i * (hx * 2.0 - 0.84) / 3.0
		if bare and i != 1:
			continue
		_use(m, "wood")
		m.fill_box(Vector3(cx - 0.26, 0.86, -0.3), Vector3(cx + 0.26, 1.04, 0.32), SLAT.lightened(0.1), 0.1, 10 + i)
		m.carve_box(Vector3(cx - 0.22, 0.9, -0.26), Vector3(cx + 0.22, 1.1, 0.28))
		if bare:
			continue
		_use(m, "furniture")
		var fruit := FRUIT[i % FRUIT.size()]
		for n in 26:
			m.fill_ellipsoid(Vector3(cx + rng.randf_range(-0.17, 0.17), 0.96 + rng.randf() * 0.09, rng.randf_range(-0.21, 0.23)), Vector3.ONE * 0.05, fruit.darkened(rng.randf() * 0.15), 0.05, n)
