extends Node3D
## Capture setup (`--frames 540 --sheet 9`): a soldier close up with a gun in hand (#705): the
## whole body from the front and back, the face, both hands, then walking, crouching and aiming.

const BODY := "res://modules/player/scenes/player_body.tscn"
const SHOT := 60
## [camera, looks at, speed, crouch]
const VIEWS: Array[Array] = [
	[Vector3(-1.3, 1.5, -2.6), Vector3(0.0, 0.95, 0.0), 0.0, 0.0],
	[Vector3(1.5, 1.5, 2.5), Vector3(0.0, 0.95, 0.0), 0.0, 0.0],
	[Vector3(-0.32, 1.7, -0.62), Vector3(0.0, 1.66, 0.0), 0.0, 0.0],
	[Vector3(-0.66, 1.68, 0.02), Vector3(0.0, 1.66, 0.0), 0.0, 0.0],
	[Vector3(-0.75, 1.62, -1.0), Vector3(0.05, 1.36, -0.3), 0.0, 0.0],
	[Vector3(0.85, 1.6, -0.75), Vector3(0.08, 1.36, -0.25), 0.0, 0.0],
	[Vector3(-2.7, 1.2, -0.6), Vector3(0.0, 0.9, 0.0), 4.5, 0.0],
	[Vector3(-1.9, 1.2, -1.8), Vector3(0.0, 0.7, 0.0), 0.0, 1.0],
	[Vector3(-0.5, 0.5, -1.2), Vector3(0.0, 0.25, 0.0), 0.0, 0.0],
]

var _tree: AnimationTree
var _camera := Camera3D.new()
var _ticks := 0


func _ready() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_SKY
	env.environment.sky = Sky.new()
	env.environment.sky.sky_material = ProceduralSkyMaterial.new()
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, 205, 0)
	sun.shadow_enabled = true
	add_child(sun)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(30, 30)
	floor_mesh.mesh = plane
	add_child(floor_mesh)

	var body: Node3D = (load(BODY) as PackedScene).instantiate()
	add_child(body)
	_tree = body.get_node("AnimationTree")
	var gun := GunAssembly.build_model(GunAssembly.build(GunAssembly.default_build()))
	body.get_node("Skeleton/WeaponAttachment/WeaponSocket").add_child(gun)
	_camera.fov = 40.0
	_camera.near = 0.02
	add_child(_camera)


func _process(_delta: float) -> void:
	var view: Array = VIEWS[mini(_ticks / SHOT, VIEWS.size() - 1)]
	_ticks += 1
	_camera.look_at_from_position(view[0], view[1])
	_tree.set(&"parameters/loco/blend_position", view[2])
	_tree.set(&"parameters/crouch/blend_amount", view[3])
