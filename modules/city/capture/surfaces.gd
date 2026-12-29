extends Node3D
## Capture setup (--frames 240 --sheet 6): one apartment block from the street, close to the
## wall, then through holes blown in it, each first in plain colours and then with its surfaces drawn.

const EVERY := 40
## Only this step, for one large picture; -1 shows each in turn.
static var only := int(OS.get_environment("SURF_STEP")) if OS.has_environment("SURF_STEP") else -1
const VIEWS := [
	[Vector3(9.0, 1.7, -17.0), Vector3(1.0, 6.0, -5.0)],
	[Vector3(3.2, 1.7, -8.6), Vector3(0.6, 2.4, -5.0)],
	[Vector3(6.6, 2.2, -10.4), Vector3(5.6, 1.9, 0.0)],
]

var _camera := Camera3D.new()
var _building := CityBuilding.new()
var _ticks := 0


func _ready() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.55, 0.68, 0.85)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.76, 0.72, 0.69)
	env.environment.ambient_light_energy = 0.6
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment.ssao_enabled = true
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38.0, 148.0, 0.0)
	sun.light_energy = 1.5
	sun.light_color = Color(1.0, 0.95, 0.86)
	sun.shadow_enabled = true
	add_child(sun)
	var ground := MeshInstance3D.new()
	ground.mesh = PlaneMesh.new()
	(ground.mesh as PlaneMesh).size = Vector2(200.0, 200.0)
	var asphalt := StandardMaterial3D.new()
	asphalt.albedo_color = Color(0.3, 0.3, 0.31)
	ground.material_override = asphalt
	add_child(ground)
	_building.params = VoxCatalog.by_name("VoxApartment").with_defaults({"walls": 1, "interior": 2, "roof": 0, "seed": 4})
	add_child(_building)
	var blast: Dictionary = (Data.load_json("res://modules/city/data/city.json") as Dictionary)["blast"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var wall := Vector3(6.0, 2.0, -float(_building.plan()["depth"]) / 2.0)
	_building.apply_edits(BuildingBlast.edits(_building, wall, 3.0, blast, rng), _building.bounds())
	VoxelChunkedMesh.finish_all()
	add_child(_camera)
	_camera.fov = 60.0
	_camera.make_current()


func _process(_delta: float) -> void:
	var step := only if only >= 0 else mini(_ticks / EVERY, VIEWS.size() * 2 - 1)
	var view: Array = VIEWS[step / 2]
	_camera.global_position = view[0]
	_camera.look_at(view[1])
	VoxelChunkedMesh.surface_material().set_shader_parameter("detail", float(step % 2))
	_ticks += 1
