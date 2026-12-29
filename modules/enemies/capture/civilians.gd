extends Node3D
## Capture setup (#416): people of the city on paving in the sun. One view every 60 frames: six
## standing, seen from the front and from behind, six more, a row walking past, the same row
## running, two cowering, three close up twice, and a soldier between two of them for contrast.
## `--frames 540 --sheet 9`.

const ENEMIES := "res://modules/enemies/enemies_module.gd"
const WEAPONS := "res://modules/weapons/weapons_module.gd"
const FACTIONS := "res://modules/factions/factions_module.gd"
const STEP := 60
const APART := 1.15

var _ticks := 0
var _camera := Camera3D.new()
var _enemies: Node
var _walkers: Array[PlayerController] = []


func _ready() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.7, 0.5, 0.0)
	sun.light_energy = 1.4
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
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	ground.add_child(shape)
	var shown := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(400.0, 400.0)
	var paving := StandardMaterial3D.new()
	paving.albedo_color = Color(0.45, 0.45, 0.44)
	plane.material = paving
	shown.mesh = plane
	ground.add_child(shown)
	add_child(ground)
	add_child((load(WEAPONS) as GDScript).new())
	add_child((load(FACTIONS) as GDScript).new())
	_enemies = (load(ENEMIES) as GDScript).new()
	add_child(_enemies)
	_camera.fov = 40.0
	add_child(_camera)
	for i in 6:
		_person(Vector3((i - 2.5) * APART, 0.0, 0.0), PI)
	for i in 6:
		_person(Vector3((i - 2.5) * APART, 0.0, 30.0), PI)
	for i in 6:
		_walkers.append(_person(Vector3((i - 2.5) * APART - 3.0, 0.0, 60.0 + (i % 2) * 0.9), -PI / 2.0))
	for i in 2:
		var scared := _person(Vector3((i - 0.5) * 1.6, 0.0, 90.0), PI + i * 0.8)
		scared.intent().crouch = true
	_person(Vector3(-1.3, 0.0, 120.0), PI)
	_still(_enemies.call(&"server_spawn_guard", Vector3(0.0, 0.0, 120.0), PI, [], "regulars"), PI)
	_person(Vector3(1.3, 0.0, 120.0), PI)


func _person(at: Vector3, yaw: float) -> PlayerController:
	return _still(_enemies.call(&"server_spawn_civilian", at, yaw, []), yaw)


## Stands for the picture: no brain walks them off.
func _still(person: PlayerController, yaw: float) -> PlayerController:
	person.get_node("Brain").free()
	var intent := person.intent()
	intent.move = Vector2.ZERO
	intent.look_yaw = yaw
	intent.remote_look = true
	return person


func _process(_delta: float) -> void:
	var view := _ticks / STEP
	match view:
		0: _camera.look_at_from_position(Vector3(0.5, 1.4, 5.6), Vector3(0.0, 0.92, 0.0))
		1: _camera.look_at_from_position(Vector3(-0.5, 1.5, -5.6), Vector3(0.0, 0.92, 0.0))
		2: _camera.look_at_from_position(Vector3(0.5, 1.4, 35.6), Vector3(0.0, 0.92, 30.0))
		3, 4:
			for person in _walkers:
				person.intent().move = Vector2(0.0, 0.45 if view == 3 else 1.0)
				person.intent().sprint = view == 4
			var middle := (_walkers[2].global_position + _walkers[3].global_position) / 2.0
			_camera.look_at_from_position(middle + Vector3(0.8, 0.6, 6.0), middle + Vector3(0.0, 0.0, 0.0))
		6: _camera.look_at_from_position(Vector3(-1.55, 1.62, 1.75), Vector3(-1.75, 1.35, 0.0))
		7: _camera.look_at_from_position(Vector3(1.55, 1.62, 31.75), Vector3(1.75, 1.35, 30.0))
		5: _camera.look_at_from_position(Vector3(0.8, 1.3, 93.2), Vector3(0.0, 0.7, 90.0))
		_: _camera.look_at_from_position(Vector3(0.3, 1.4, 123.8), Vector3(0.0, 0.95, 120.0))
	_ticks += 1
