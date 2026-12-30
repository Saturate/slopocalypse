extends Node3D
## Capture setup (#693): the street models as the game draws them, stood on paving in the sun.
## One view every 60 frames: the parked cars from two sides, stripped and burnt out, then the
## street props in use and left behind, bicycles, and the small things close up.
## `--frames 480 --sheet 8`.

const STEP := 60
const VIEWS: Array[Array] = [
	[Vector3(3.6, 2.4, 7.2), Vector3(0.0, 0.5, 0.0)],
	[Vector3(-4.4, 2.3, -7.0), Vector3(0.0, 0.5, 0.0)],
	[Vector3(3.6, 2.6, 27.2), Vector3(0.0, 0.5, 20.0)],
	[Vector3(3.6, 2.6, 47.2), Vector3(0.0, 0.5, 40.0)],
	[Vector3(1.4, 2.7, 69.0), Vector3(0.0, 0.8, 60.5)],
	[Vector3(1.4, 2.7, 89.0), Vector3(0.0, 0.8, 80.5)],
	[Vector3(2.0, 2.0, 105.0), Vector3(0.0, 0.4, 100.0)],
	[Vector3(0.4, 1.3, 123.0), Vector3(0.0, 0.7, 120.0)],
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
	_show()


func _views() -> Array[Array]:
	return VIEWS


func _show() -> void:
	for body in VoxParkedCar.BODIES.size():
		var x := (body - 1) * 3.6
		_stand("VoxParkedCar", {"body": float(body), "paint": float([1, 3, 0][body]), "seed": 3.0 + body}, Vector3(x, 0.0, 0.0), 0.25)
		_stand("VoxParkedCar", {"body": float(body), "paint": float([2, 4, 3][body]), "state": 1.0, "wear": 0.7, "seed": 5.0 + body}, Vector3(x, 0.0, 20.0), 0.25)
		_stand("VoxParkedCar", {"body": float(body), "state": 2.0, "seed": 8.0 + body}, Vector3(x, 0.0, 40.0), 0.25)
	for state in VoxStreetProp.STATES.size():
		for kind in VoxStreetProp.KINDS.size():
			var row := kind / 5
			var at := Vector3((kind % 5 - 2) * 2.9, 0.0, 62.0 - row * 3.6 + state * 20.0)
			_stand("VoxStreetProp", {"kind": float(kind), "state": float(state), "colour": float((kind + state) % 5), "seed": float(kind + 1)}, at, 0.3)

	for i in 4:
		var bicycle := {"kind": float(i / 2), "stance": float(i % 2), "paint": float([0, 1, 2, 3][i]), "seed": float(i)}
		_stand("VoxBicycle", bicycle, Vector3((i - 1.5) * 2.1, 0.0, 100.0), 0.5)
	_stand("VoxTownLife", {"kind": 0.0, "seed": 4.0}, Vector3(0.0, 0.0, 118.6), 0.0)
	_stand("VoxTownLife", {"kind": 1.0, "voxel": 0.01}, Vector3(0.0, 0.42, 119.4), 0.0)
	for i in 4:
		var small := {"kind": float([2, 2, 3, 4][i]), "pose": float(i % 2), "voxel": 0.0125, "seed": 2.0}
		_stand("VoxTownLife", small, Vector3((i - 1.5) * 0.62, 0.5 if i == 1 else 0.0, 120.8), -0.7)


func _stand(generator: String, params: Dictionary, at: Vector3, turn: float) -> void:
	var piece := VoxPiece.new()
	piece.generator = generator
	piece.params = params
	piece.position = at
	piece.rotation.y = turn
	add_child(piece)


func _process(_delta: float) -> void:
	var views := _views()
	var view: Array = views[mini(_ticks / STEP, views.size() - 1)]
	_camera.look_at_from_position(view[0], view[1])
	_ticks += 1
