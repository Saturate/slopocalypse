extends Node3D
## Capture setup: the barricades as the game draws them, in the sun. Sandbags, then boards on a
## wall, tyres and a road barrier, and the roof lookout. `--frames 240 --sheet 4`.

const STEP := 60
const VIEWS: Array[Array] = [
	[Vector3(1.4, 1.7, -3.9), Vector3(0.0, 0.4, 0.0)],
	[Vector3(-1.2, 1.7, -23.6), Vector3(0.0, 1.0, -20.0)],
	[Vector3(2.4, 1.9, -44.6), Vector3(0.0, 0.5, -40.0)],
	[Vector3(2.4, 2.6, -64.6), Vector3(0.0, 1.1, -60.0)],
]

var _ticks := 0
var _camera := Camera3D.new()


func _ready() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.85, 2.5, 0.0)
	sun.light_energy = 1.5
	sun.shadow_enabled = true
	add_child(sun)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_SKY
	world.environment.sky = Sky.new()
	world.environment.sky.sky_material = ProceduralSkyMaterial.new()
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	world.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	add_child(world)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(400.0, 600.0)
	var paving := StandardMaterial3D.new()
	paving.albedo_color = Color(0.42, 0.42, 0.41)
	paving.roughness = 0.9
	plane.material = paving
	ground.mesh = plane
	add_child(ground)
	add_child(_camera)
	_camera.fov = 50.0
	_stand("VoxBarricade", {"kind": 0.0, "seed": 2.0}, Vector3(-1.5, 0.0, 0.0), 0.0)
	_stand("VoxBarricade", {"kind": 1.0, "seed": 3.0}, Vector3(1.4, 0.0, 0.2), 0.0)
	var wall := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(8.0, 3.2, 0.3)
	var plaster := StandardMaterial3D.new()
	plaster.albedo_color = Color(0.72, 0.68, 0.58)
	box.material = plaster
	wall.mesh = box
	wall.position = Vector3(0.0, 1.6, -19.85)
	add_child(wall)
	_stand("VoxBarricade", {"kind": 2.0, "seed": 4.0}, Vector3(1.6, 0.9, -20.0), 0.0)
	_stand("VoxBarricade", {"kind": 2.0, "slit": 1.0, "seed": 5.0}, Vector3(-0.1, 0.9, -20.0), 0.0)
	_stand("VoxBarricade", {"kind": 3.0, "seed": 6.0}, Vector3(-1.8, 0.0, -20.0), 0.0)
	_stand("VoxBarricade", {"kind": 4.0, "seed": 7.0}, Vector3(1.4, 0.0, -40.0), 0.0)
	_stand("VoxBarricade", {"kind": 5.0, "seed": 8.0}, Vector3(-1.4, 0.0, -40.0), 0.15)
	_stand("VoxBarricade", {"kind": 6.0, "seed": 9.0}, Vector3(0.0, 0.0, -60.0), 0.0)


func _stand(generator: String, params: Dictionary, at: Vector3, turn: float) -> void:
	var piece := VoxPiece.new()
	piece.generator = generator
	piece.params = params
	piece.position = at
	piece.rotation.y = turn
	add_child(piece)


func _process(_delta: float) -> void:
	var view: Array = VIEWS[mini(_ticks / STEP, VIEWS.size() - 1)]
	_camera.look_at_from_position(view[0], view[1])
	_ticks += 1
