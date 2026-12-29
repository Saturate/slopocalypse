class_name VoxTruck
extends VoxGenerator
## A lorry with a canvas-covered bed and benches in it, for taking a squad somewhere. Drawn as
## curved parts (TruckParts); its size is fixed, its paint, number and wear are not.
##
## Local frame: nose towards +Z, y up from the ground the tyres stand on.

const PAINTS: Array[String] = ["Olive", "Field grey", "Sand"]
const PAINT := [Color(0.29, 0.32, 0.2), Color(0.34, 0.37, 0.37), Color(0.62, 0.54, 0.38)]
const SPARE := &"SpareWheel"
## How far up its body mud reaches, metres.
const MUD_TOP := 0.75
## How brightly its lamps glow when they are on.
const LAMP_GLOW := 2.2


func title() -> String:
	return "Lorry"


func params() -> Array[Dictionary]:
	return [
		seed_param(),
		choice("paint", "Paint", PAINTS, 0),
		param("number", "Number on its doors", 1.0, 99.0, 1.0, 7.0),
		param("wear", "Rust and mud", 0.0, 1.0, 0.05, 0.4),
		choice("lamps", "Lamps", ["Off", "On"], 0),
		voxel_param(0.06, 0.2, 0.1),
	]


## Its rough shape, for whoever needs it in voxels.
func build(values: Dictionary) -> VoxelModel:
	var p := with_defaults(values)
	var m := new_model()
	m.setup(Vector3(2.6, 3.0, 6.4), p["voxel"])
	var paint: Color = PAINT[int(p["paint"])]
	for box in solid_boxes():
		m.fill_box(box.position, box.end, paint, 0.06, int(p["seed"]))
	for box in cloth_boxes():
		m.fill_box(box.position, box.end, TruckParts.CLOTH, 0.05, int(p["seed"]))
	return m


## What stops people and rounds: bonnet, cab, the bed with its sides, wheels.
static func collision(_values: Dictionary) -> Array[AABB]:
	return solid_boxes()


static func solid_boxes() -> Array[AABB]:
	var wide := TruckParts.HALF_WIDE
	var cab := TruckParts.CAB_HALF
	var back := TruckParts.BED_BACK
	var front := TruckParts.BED_FRONT
	var bed := TruckParts.BED
	var side := TruckParts.SIDE_THICK
	var out: Array[AABB] = [
		_between(Vector3(-0.66, 0.6, TruckParts.CAB_FRONT), Vector3(0.66, 1.42, TruckParts.NOSE - 0.24)),
		_between(Vector3(-wide, 0.85, TruckParts.CAB_FRONT), Vector3(wide, 1.12, TruckParts.FRONT_AXLE + 0.5)),
		_between(Vector3(-wide, 0.66, TruckParts.NOSE - 0.24), Vector3(wide, 0.9, TruckParts.NOSE + 0.03)),
		_between(Vector3(-cab, 0.58, TruckParts.CAB_BACK), Vector3(cab, TruckParts.BELT, TruckParts.CAB_FRONT)),
		_between(Vector3(-cab + 0.04, TruckParts.BELT, TruckParts.CAB_BACK), Vector3(cab - 0.04, TruckParts.ROOF, TruckParts.CAB_FRONT - 0.05)),
		_between(Vector3(-0.5, 0.68, back), Vector3(0.5, bed, TruckParts.CAB_BACK)),
		_between(Vector3(-wide, bed - 0.16, back), Vector3(wide, bed, front)),
		_between(Vector3(-wide, bed, back), Vector3(-wide + side, TruckParts.RAVE, front)),
		_between(Vector3(wide - side, bed, back), Vector3(wide, TruckParts.RAVE, front)),
		_between(Vector3(-wide, bed, front - side), Vector3(wide, TruckParts.RAVE, front)),
		_between(Vector3(-0.4, 0.93, front), Vector3(0.6, 1.9, TruckParts.CAB_BACK)),
		_between(Vector3(-wide, 0.56, -0.9), Vector3(-0.6, 0.98, 0.02)),
		_between(Vector3(0.55, 0.52, -0.87), Vector3(1.02, 0.98, 0.03)),
	]
	var r := TruckParts.WHEEL
	var half := TruckParts.TYRE / 2.0
	for x: float in [-TruckParts.WHEEL_X, TruckParts.WHEEL_X]:
		for z: float in [TruckParts.REAR_AXLE, TruckParts.FRONT_AXLE]:
			for q in VoxCar.ROUND:
				out.append(_between(Vector3(x - half, r - r * q.y, z - r * q.x), Vector3(x + half, r + r * q.y, z + r * q.x)))
	return out


## What only hides whoever is behind it: the canvas's sides, front and roof.
static func cloth_boxes() -> Array[AABB]:
	var back := TruckParts.BED_BACK
	var front := TruckParts.BED_FRONT
	var top := TruckParts.CANVAS_TOP
	return [
		_between(Vector3(-1.12, TruckParts.RAVE, back), Vector3(-1.06, 2.2, front)),
		_between(Vector3(1.06, TruckParts.RAVE, back), Vector3(1.12, 2.2, front)),
		_between(Vector3(-0.8, top - 0.14, back), Vector3(0.8, top, front)),
		_between(Vector3(-1.1, 2.14, back), Vector3(-0.78, top - 0.12, front)),
		_between(Vector3(0.78, 2.14, back), Vector3(1.1, top - 0.12, front)),
		_between(Vector3(-1.06, TruckParts.RAVE, front - 0.06), Vector3(1.06, top - 0.1, front)),
	]


static func _between(low: Vector3, high: Vector3) -> AABB:
	return AABB(low, high - low)


func looks(values: Dictionary) -> PartedModel:
	var p := with_defaults(values)
	p.erase("voxel")
	return PartedModel.of("truck %s" % JSON.stringify(p, "", true), VoxTruck._materials.bind(p), VoxTruck._make_parts.bind(p))


## The body's, the wheels' and the windows', in that order.
static func _materials(p: Dictionary) -> Array[Material]:
	var q := p.merged({"wheel_z": (TruckParts.FRONT_AXLE - TruckParts.REAR_AXLE) / 2.0})
	var body := VoxCar._surface(q, false)
	body.set_shader_parameter("mud_top", MUD_TOP)
	body.set_shader_parameter("lamps", LAMP_GLOW * float(p["lamps"]))
	return [body, VoxCar._surface(q, true), VoxCar._glazing(q)]


## Runs on a worker thread.
static func _make_parts(materials: Array[Material], p: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for part in TruckParts.build(p):
		var origin: Vector3 = part["origin"]
		out.append({"name": part["name"], "at": Transform3D(Basis.IDENTITY, origin), "mesh": PartedModel.mesh_from(part["solid"], part["glass"], origin, materials[0], materials[2])})
	var wheel := PartedModel.mesh_from(CarWheel.solid(TruckParts.WHEEL, TruckParts.TYRE, (PAINT[int(p["paint"])] as Color).darkened(0.12)), null, Vector3.ZERO, materials[1], null)
	# Upright between the cab and the bed.
	out.append({"name": SPARE, "at": Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(0.12, 0.96 + TruckParts.WHEEL, 0.26)), "mesh": wheel})
	for side: float in [1.0, -1.0]:
		for z: float in [TruckParts.FRONT_AXLE, TruckParts.REAR_AXLE]:
			out.append({"name": StringName("Wheel%s%s" % ["F" if z > 0.0 else "R", "L" if side > 0.0 else "R"]), "at": Transform3D(VoxCar.wheel_turn(side), Vector3(side * TruckParts.WHEEL_X, TruckParts.WHEEL, z)), "mesh": wheel})
	return out
