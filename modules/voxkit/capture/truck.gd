extends Node3D
## Capture setup (#712): the lorry that takes a squad out, beside the pickup, stood on paving in
## the sun. One view every 60 frames: both together, its front, its open back, its side, from
## above, the cab, the bed from inside, the other two paints, and both from 60 m. `--frames 540 --sheet 9`.

const STEP := 60
const VIEWS: Array[Array] = [
	[Vector3(5.6, 2.2, 8.2), Vector3(-1.2, 1.1, 0.0)],
	[Vector3(3.4, 1.7, 6.6), Vector3(0.2, 1.3, 0.6)],
	[Vector3(-3.2, 2.0, -7.4), Vector3(0.0, 1.4, -1.0)],
	[Vector3(8.4, 1.6, 0.0), Vector3(0.0, 1.35, 0.0)],
	[Vector3(4.6, 6.4, 4.4), Vector3(0.0, 1.0, 0.0)],
	[Vector3(2.7, 1.8, 3.4), Vector3(0.6, 1.4, 1.2)],
	[Vector3(0.25, 2.25, -4.9), Vector3(0.0, 1.6, 0.0)],
	[Vector3(6.4, 2.3, 28.6), Vector3(0.0, 1.1, 20.0)],
	[Vector3(60.0, 1.7, 104.0), Vector3(0.0, 1.2, 104.0)],
]

var _ticks := 0
var _camera := Camera3D.new()


func _ready() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.85, 0.6, 0.0)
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
	_stand("VoxTruck", {"seed": 7.0}, Vector3.ZERO, 0.0)
	_stand("VoxCar", {"seed": 7.0, "paint": 1.0}, Vector3(-4.0, 0.0, 0.0), 0.0)
	_stand("VoxTruck", {"seed": 3.0, "paint": 1.0, "number": 24.0, "wear": 0.15}, Vector3(1.8, 0.0, 20.0), 0.2)
	_stand("VoxTruck", {"seed": 9.0, "paint": 2.0, "number": 58.0, "wear": 0.8}, Vector3(-2.2, 0.0, 20.0), 0.2)
	_stand("VoxTruck", {"seed": 7.0}, Vector3(0.0, 0.0, 100.0), 0.0)
	_stand("VoxCar", {"seed": 7.0, "paint": 1.0}, Vector3(0.0, 0.0, 109.0), 0.0)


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
