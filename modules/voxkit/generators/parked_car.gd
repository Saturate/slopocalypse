class_name VoxParkedCar
extends VoxGenerator
## An ordinary car left at the kerb, drawn as curved panels like the player's pickup
## (docs/decisions/0035): a small hatchback, an estate or a van. `state` is how long it has
## stood: parked, stripped (wheels gone and on bricks, glass out, a door and the bonnet open)
## or burnt out. Nose toward +Z, standing on y 0.

const BODIES: Array[String] = ["Hatchback", "Estate", "Van"]
const HATCHBACK := 0
const ESTATE := 1
const VAN := 2
const STATES: Array[String] = ["Parked", "Stripped", "Burnt out"]
const PARKED := 0
const STRIPPED := 1
const BURNT := 2
const COLOURS: Array[String] = ["White", "Red", "Blue", "Sand", "Dark grey"]
const PAINT: Array[Color] = [Color(0.8, 0.79, 0.75), Color(0.52, 0.09, 0.07), Color(0.13, 0.25, 0.42), Color(0.62, 0.53, 0.36), Color(0.17, 0.18, 0.2)]
const CHARRED := Color(0.13, 0.09, 0.075)
const SURFACE_SHADER := "res://modules/voxkit/shaders/vehicle_surface.gdshader"
const GLASS_SHADER := "res://modules/voxkit/shaders/vehicle_glass.gdshader"


func title() -> String:
	return "Parked car"


func params() -> Array[Dictionary]:
	return [
		seed_param(),
		choice("body", "Body", BODIES, HATCHBACK),
		choice("state", "State", STATES, PARKED),
		choice("paint", "Paint", COLOURS, 0),
		param("wear", "Wear", 0.0, 1.0, 0.05, 0.3),
		voxel_param(0.05, 0.15, 0.08),
	]


## The body up to the windows, and the cabin over it.
static func collision(values: Dictionary) -> Array[AABB]:
	var p := VoxParkedCar.new().with_defaults(values)
	var shape := ParkedCarParts.shape_of(int(p["body"]))
	var down := ParkedCarParts.drop(p)
	var wide: float = shape["width"]
	var long: float = shape["length"]
	var belt: float = shape["belt"]
	var cabin: Vector2 = shape["cabin"]
	return [
		AABB(Vector3(-wide / 2.0, 0.0, -long / 2.0), Vector3(wide, belt - down, long)),
		AABB(Vector3(-wide / 2.0 + 0.1, belt - down, cabin.x), Vector3(wide - 0.2, float(shape["height"]) - belt, cabin.y - cabin.x)),
	]


## Its rough shape in voxels, for whoever breaks it or needs it without a picture.
func build(values: Dictionary) -> VoxelModel:
	var p := with_defaults(values)
	var boxes := VoxParkedCar.collision(p)
	var whole := boxes[0].merge(boxes[1])
	var m := new_model()
	m.setup(whole.size + Vector3.ONE * float(p["voxel"]) * 2.0, p["voxel"])
	m.set_material(VoxMaterials.index_of("sheet_metal"))
	for box in boxes:
		m.fill_box(box.position, box.end, ParkedCarParts.paint_of(p), 0.05, int(p["seed"]))
	return m


func looks(values: Dictionary) -> PartedModel:
	var p := with_defaults(values)
	p.erase("voxel")
	return PartedModel.of("parked car %s" % JSON.stringify(p, "", true), VoxParkedCar._materials.bind(p), VoxParkedCar._make.bind(p))


## The body's, the wheels', the windows' and the shadow's.
static func _materials(p: Dictionary) -> Array[Material]:
	var worn := 1.0 if int(p["state"]) == BURNT else float(p["wear"])
	var out: Array[Material] = []
	for is_wheel: bool in [false, true]:
		var solid := ShaderMaterial.new()
		solid.shader = load(SURFACE_SHADER)
		solid.set_shader_parameter("wear", worn)
		solid.set_shader_parameter("seed", fmod(float(p["seed"]), 97.0))
		solid.set_shader_parameter("axle", ParkedCarParts.shape_of(int(p["body"]))["axle"])
		solid.set_shader_parameter("mud_top", 0.3 + 0.3 * worn)
		solid.set_shader_parameter("wheel", is_wheel)
		out.append(solid)
	var glass := ShaderMaterial.new()
	glass.shader = load(GLASS_SHADER)
	glass.set_shader_parameter("wear", worn)
	glass.set_shader_parameter("seed", fmod(float(p["seed"]), 97.0))
	out.append(glass)
	out.append(StandardMaterial3D.new())
	return out


## Runs on a worker thread.
static func _make(materials: Array[Material], p: Dictionary) -> Array[Dictionary]:
	# In two meshes, not a dozen: streets are full of these and nobody opens their doors. A
	# rough shell inside casts the shadow, as it is drawn again for every shadow pass.
	var body := PanelMesh.new()
	var glass := PanelMesh.new()
	var wheels := PanelMesh.new()
	for part in ParkedCarParts.build(p):
		var at: Transform3D = (part["at"] as Transform3D) * Transform3D(Basis.IDENTITY, -(part["origin"] as Vector3))
		if bool(part["wheel"]):
			wheels.append(part["solid"], at)
			continue
		body.append(part["solid"], at)
		glass.append(part["glass"], at)
	return [
		{"name": &"Body", "at": Transform3D.IDENTITY, "mesh": PartedModel.mesh_from(body, glass, Vector3.ZERO, materials[0], materials[2]), "cast": GeometryInstance3D.SHADOW_CASTING_SETTING_OFF},
		{"name": &"Wheels", "at": Transform3D.IDENTITY, "mesh": PartedModel.mesh_from(wheels, null, Vector3.ZERO, materials[1], null), "cast": GeometryInstance3D.SHADOW_CASTING_SETTING_OFF},
		{"name": &"Shade", "at": Transform3D.IDENTITY, "mesh": PartedModel.mesh_from(ParkedCarParts.shade(p), null, Vector3.ZERO, materials[3], null), "cast": GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY},
	]
