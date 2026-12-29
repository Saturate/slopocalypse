class_name VoxBicycle
extends VoxGenerator
## A city bicycle or a cargo bicycle with a box in front, drawn as bent tubes: voxels as thin
## as a spoke would be too many. Standing on its kickstand or fallen on its side. The front is
## toward +Z, on y 0.

const KINDS: Array[String] = ["City bicycle", "Cargo bicycle"]
const CARGO := 1
const STANCES: Array[String] = ["Standing", "Fallen over"]
const COLOURS: Array[String] = ["Black", "Red", "Green", "Cream", "Blue"]
const PAINT: Array[Color] = [Color(0.06, 0.06, 0.065), Color(0.5, 0.08, 0.06), Color(0.1, 0.24, 0.17), Color(0.74, 0.68, 0.52), Color(0.12, 0.25, 0.42)]
const TYRE := Color(0.08, 0.08, 0.085)
const METAL := Color(0.6, 0.6, 0.59)
const SADDLE := Color(0.2, 0.11, 0.07)
const BOX := Color(0.5, 0.36, 0.21)
const WHEEL := 0.34
const SMALL_WHEEL := 0.25
const SPOKES := 14
## Leaning onto its stand, and lying on a pedal and a handlebar.
const LEAN := 0.13
const LYING := 1.32
## How high the middle of its wheels' track is then: a cargo bicycle rests on its box.
const LYING_HEIGHT: Array[float] = [0.165, 0.2]

var _m: PanelMesh


func title() -> String:
	return "Bicycle"


func params() -> Array[Dictionary]:
	return [
		seed_param(),
		choice("kind", "Kind", KINDS, 0),
		choice("stance", "Stance", STANCES, 0),
		choice("paint", "Paint", COLOURS, 0),
		param("wear", "Wear", 0.0, 1.0, 0.05, 0.35),
		voxel_param(0.03, 0.1, 0.05),
	]


## One low box: a bicycle stops a person's shin, not a round.
static func collision(values: Dictionary) -> Array[AABB]:
	var p := VoxBicycle.new().with_defaults(values)
	var long := 2.4 if int(p["kind"]) == CARGO else 1.75
	if int(p["stance"]) == 1:
		return [AABB(Vector3(-1.05, 0.0, -long / 2.0), Vector3(1.1, 0.3, long))]
	return [AABB(Vector3(-0.3, 0.0, -long / 2.0), Vector3(0.6, 0.95, long))]


func build(values: Dictionary) -> VoxelModel:
	var p := with_defaults(values)
	var box := VoxBicycle.collision(p)[0]
	var m := new_model()
	m.setup(Vector3(absf(box.position.x) * 2.0 + 0.2, box.size.y + 0.2, box.size.z + 0.2), p["voxel"])
	m.set_material(VoxMaterials.index_of("sheet_metal"))
	m.fill_box(box.position, box.end, PAINT[int(p["paint"])], 0.05, int(p["seed"]))
	return m


func looks(values: Dictionary) -> PartedModel:
	var p := with_defaults(values)
	p.erase("voxel")
	return PartedModel.of("bicycle %s" % JSON.stringify(p, "", true), VoxBicycle._materials.bind(p), VoxBicycle._make.bind(p))


static func _materials(p: Dictionary) -> Array[Material]:
	var out := ShaderMaterial.new()
	out.shader = load(VoxParkedCar.SURFACE_SHADER)
	out.set_shader_parameter("wear", float(p["wear"]))
	out.set_shader_parameter("seed", fmod(float(p["seed"]), 97.0))
	out.set_shader_parameter("mud_top", 0.05)
	return [out]


static func _make(materials: Array[Material], p: Dictionary) -> Array[Dictionary]:
	return [{"name": &"Bicycle", "at": stance_of(p), "mesh": PartedModel.mesh_from(solid(p), null, Vector3.ZERO, materials[0], null)}]


static func stance_of(p: Dictionary) -> Transform3D:
	if int(p["stance"]) == 1:
		return Transform3D(Basis(Vector3.BACK, LYING), Vector3(0.0, LYING_HEIGHT[int(p["kind"])], 0.0))
	return Transform3D(Basis(Vector3.BACK, LEAN), Vector3.ZERO)


## The bicycle upright, its wheels on y 0.
static func solid(p: Dictionary) -> PanelMesh:
	var maker := VoxBicycle.new()
	maker._m = PanelMesh.new()
	maker._draw(PAINT[int(p["paint"])], int(p["kind"]) == CARGO)
	return maker._m


func _line(points: Array[Vector3], radius: float, sides := 7) -> void:
	_m.tube(PackedVector3Array(points), radius, sides)


func _draw(paint: Color, cargo: bool) -> void:
	var back := Vector3(0.0, WHEEL, -0.52 if not cargo else -0.85)
	var front := Vector3(0.0, WHEEL, 0.55) if not cargo else Vector3(0.0, SMALL_WHEEL, 0.95)
	var crank := back + Vector3(0.0, -0.05, 0.44)
	var seat := crank + Vector3(0.0, 0.5, -0.17)
	var head := Vector3(0.0, 0.88, 0.36) if not cargo else Vector3(0.0, 0.86, 0.12)
	var neck := head + Vector3(0.0, -0.16, 0.05)
	_wheel(back, WHEEL)
	_wheel(front, WHEEL if not cargo else SMALL_WHEEL)
	_m.use(PanelMesh.PAINT, paint)
	_line([crank, seat], 0.016)
	_line([crank, neck], 0.018)
	_line([seat - Vector3(0.0, 0.16, -0.05), head - Vector3(0.0, 0.05, 0.0)], 0.014)
	for side: float in [-1.0, 1.0]:
		var hub := back + Vector3(side * 0.06, 0.0, 0.0)
		_line([crank + Vector3(side * 0.035, 0.0, 0.0), hub], 0.009, 6)
		_line([seat + Vector3(side * 0.02, -0.04, 0.0), hub], 0.008, 6)
	_line([head, neck], 0.02)
	if cargo:
		_line([neck, neck + Vector3(0.0, -0.36, 0.06), Vector3(0.0, 0.2, 0.5), front + Vector3(0.0, 0.32, -0.12)], 0.02)
	var fork_top := neck if not cargo else front + Vector3(0.0, 0.33, -0.1)
	for side: float in [-1.0, 1.0]:
		_m.tube(PanelMesh.bent(PackedVector3Array([fork_top, fork_top + Vector3(side * 0.05, -0.05, 0.02), front + Vector3(side * 0.05, 0.0, 0.0)]), 0.04), 0.01, 6)
	_mudguard(back, WHEEL, paint)
	_mudguard(front, WHEEL if not cargo else SMALL_WHEEL, paint)
	_bars(head)
	_saddle(seat)
	_pedals(crank, back)
	_carrier(back)
	if cargo:
		_box(front)
	# The stand, down on the side it leans to.
	_m.use(PanelMesh.STEEL, METAL)
	_line([back + Vector3(-0.05, -0.06, 0.1), Vector3(-0.17, 0.02, back.z + 0.02)], 0.009, 6)
	# A lamp in front, a reflector behind.
	_m.use(PanelMesh.LAMP, ParkedCarParts.LENS)
	_m.box(head + Vector3(0.0, -0.04, 0.07), Vector3(0.06, 0.06, 0.05), 0.015)
	_m.use(PanelMesh.LAMP, ParkedCarParts.RED)
	_m.box(back + Vector3(0.0, 0.36, -0.2), Vector3(0.06, 0.035, 0.02), 0.006)


func _wheel(hub: Vector3, radius: float) -> void:
	var tyre := PackedVector3Array()
	var rim := PackedVector3Array()
	for i in 30:
		var way := Vector2.from_angle(TAU * i / 30.0)
		tyre.append(hub + Vector3(0.0, way.y, way.x) * (radius - 0.019))
		rim.append(hub + Vector3(0.0, way.y, way.x) * (radius - 0.043))
	_m.use(PanelMesh.RUBBER, TYRE)
	_m.tube(tyre, 0.019, 7, true)
	_m.use(PanelMesh.STEEL, METAL)
	_m.tube(rim, 0.011, 5, true)
	_line([hub - Vector3(0.05, 0.0, 0.0), hub + Vector3(0.05, 0.0, 0.0)], 0.02, 8)
	for i in SPOKES:
		var way := Vector2.from_angle(TAU * i / SPOKES)
		var off := Vector3(0.03 if i % 2 == 0 else -0.03, 0.0, 0.0)
		_line([hub + off, hub + Vector3(0.0, way.y, way.x) * (radius - 0.045)], 0.0022, 3)


func _mudguard(hub: Vector3, radius: float, paint: Color) -> void:
	_m.use(PanelMesh.PAINT, paint)
	var path := PackedVector3Array()
	for i in 15:
		var way := Vector2.from_angle(lerpf(0.35, PI + 0.25, i / 14.0))
		path.append(hub + Vector3(0.0, way.y, -way.x if hub.z > 0.0 else way.x) * (radius + 0.022))
	_m.swept(path, PanelMesh.rectangle(Vector2(-0.027, -0.003), Vector2(0.027, 0.003), 0.002, 1), Vector3.RIGHT, 0.7, 0.3)


## Swept back towards the rider, with grips, and a basket hung on them.
func _bars(head: Vector3) -> void:
	_m.use(PanelMesh.STEEL, METAL)
	var top := head + Vector3(0.0, 0.14, -0.03)
	_line([head, top], 0.013)
	for side: float in [-1.0, 1.0]:
		_m.use(PanelMesh.STEEL, METAL)
		var turn := top + Vector3(side * 0.24, 0.05, 0.03)
		var grip := top + Vector3(side * 0.29, 0.03, -0.2)
		_m.tube(PanelMesh.bent(PackedVector3Array([top, turn, grip]), 0.09), 0.011, 6)
		_m.use(PanelMesh.RUBBER, SADDLE)
		_line([grip.lerp(turn, 0.45), grip], 0.017)


func _saddle(seat: Vector3) -> void:
	_m.use(PanelMesh.STEEL, METAL)
	var top := seat + Vector3(0.0, 0.13, -0.04)
	_line([seat, top], 0.012)
	_m.use(PanelMesh.FABRIC, SADDLE)
	_m.box(top + Vector3(0.0, 0.03, -0.05), Vector3(0.19, 0.055, 0.15), 0.025)
	_m.box(top + Vector3(0.0, 0.03, 0.07), Vector3(0.07, 0.045, 0.16), 0.02)


func _pedals(crank: Vector3, back: Vector3) -> void:
	_m.use(PanelMesh.STEEL, METAL)
	for side: float in [-1.0, 1.0]:
		var foot := crank + Vector3(side * 0.09, side * -0.09, side * 0.13)
		_line([crank + Vector3(side * 0.07, 0.0, 0.0), foot], 0.009, 6)
	_m.use(PanelMesh.RUBBER, TYRE)
	for side: float in [-1.0, 1.0]:
		_m.box(crank + Vector3(side * 0.14, side * -0.09, side * 0.13), Vector3(0.09, 0.022, 0.08), 0.006)
	# A closed chain case, as town bicycles have.
	_m.use(PanelMesh.DARK_METAL, TYRE)
	var middle := crank.lerp(back, 0.5) + Vector3(0.055, 0.0, 0.0)
	var way := (crank - back).normalized()
	_m.box(middle, Vector3(0.02, 0.11, crank.distance_to(back) + 0.14), 0.01, Basis(Quaternion(Vector3.BACK, way)))


func _carrier(back: Vector3) -> void:
	_m.use(PanelMesh.STEEL, METAL)
	var y := back.y + WHEEL + 0.06
	for side: float in [-1.0, 1.0]:
		_line([Vector3(side * 0.055, y, back.z + 0.12), Vector3(side * 0.055, y, back.z - 0.24)], 0.006, 5)
		_line([Vector3(side * 0.055, y, back.z - 0.18), back + Vector3(side * 0.065, 0.0, 0.0)], 0.005, 5)
	for i in 4:
		_line([Vector3(-0.055, y, back.z + 0.1 - i * 0.11), Vector3(0.055, y, back.z + 0.1 - i * 0.11)], 0.005, 5)


## An open wooden box between the bars and the small wheel.
func _box(front: Vector3) -> void:
	_m.use(PanelMesh.WOOD, BOX)
	var from := 0.24
	var to := front.z - 0.18
	var middle := (from + to) / 2.0
	var long := to - from
	_m.box(Vector3(0.0, 0.3, middle), Vector3(0.5, 0.025, long), 0.004)
	for side: float in [-1.0, 1.0]:
		_m.box(Vector3(side * 0.26, 0.5, middle), Vector3(0.018, 0.42, long), 0.004)
		_m.box(Vector3(0.0, 0.5, middle + side * long / 2.0), Vector3(0.53, 0.42 if side < 0.0 else 0.34, 0.018), 0.004)
	_m.use(PanelMesh.STEEL, METAL)
	for side: float in [-1.0, 1.0]:
		_line([Vector3(side * 0.27, 0.715, from), Vector3(side * 0.27, 0.715, to)], 0.008, 5)
