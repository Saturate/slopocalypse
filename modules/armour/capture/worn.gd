extends Node3D
## Capture setup (#565): five people in a row wearing nothing, a soft vest, a carrier with a
## light helmet, a heavy carrier with a light helmet, and the heaviest armour with the visor
## helmet, the last three as soldiers. Frames 1 to 60 from the front, then from the side
## (`--frames 120 --sheet 2`). `--dead` drops them as corpses instead;
## `--close` looks at the two in heavy
## armour from above; `--coarse` shows the stand-ins drawn further off.

const ARMOUR := preload("res://modules/armour/armour_module.gd")
const PLAYER := "res://modules/player/scenes/player.tscn"
const WEARS: Array[Dictionary] = [
	{},
	{"armour": "armour_1"},
	{"armour": "armour_3", "helmet": "helmet_light"},
	{"armour": "armour_4", "helmet": "helmet_light"},
	{"armour": "armour_6", "helmet": "helmet_heavy"},
]
const FACTIONS: Array[String] = ["", "", "militia", "scavengers", "regulars"]
const SIDE_FROM := 60

var _camera := Camera3D.new()
var _ticks := 0


func _ready() -> void:
	if OS.get_cmdline_user_args().has("--coarse"):
		WornArmour.fine_within = 0.01
	_light()
	add_child(_camera)
	_camera.current = true
	_camera.fov = 34.0
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40.0, 1.0, 40.0)
	shape.shape = box
	ground.add_child(shape)
	ground.position.y = -0.5
	var floor_mesh := MeshInstance3D.new()
	var slab := BoxMesh.new()
	slab.size = box.size
	floor_mesh.mesh = slab
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.42, 0.42, 0.4)
	floor_mesh.material_override = mat
	ground.add_child(floor_mesh)
	add_child(ground)
	for i in WEARS.size():
		var body: PlayerController = (load(PLAYER) as PackedScene).instantiate()
		body.set_meta(&"peer_id", -100 - i)
		if not FACTIONS[i].is_empty():
			body.set_meta(&"team", "enemies")
			body.set_meta(&"faction", FACTIONS[i])
		PlayerController.hold_still(body)
		add_child(body)
		body.global_position = Vector3((i - 2) * (2.2 if OS.get_cmdline_user_args().has("--dead") else 0.95), 0.0, 0.0)
		body.rotation.y = PI + deg_to_rad(15.0)
		WornArmour.show_on(body, WEARS[i])
		if OS.get_cmdline_user_args().has("--dead"):
			_drop.call_deferred(body)
	_look(Vector3(0.0, 8.0, 5.0) if OS.get_cmdline_user_args().has("--dead") else Vector3(0.0, 1.5, 5.4))


func _drop(body: PlayerController) -> void:
	var corpse := Corpse.from_body(body, Vector3(0.0, 0.0, -2.0))
	if corpse != null:
		WornArmour.show_on_corpse(corpse.skeleton)
		if corpse.skeleton.has_node(WornArmour.PREFIX + "armour"):
			corpse.open_support_arm(ARMOUR.SUPPORT_ARM_OPENS, ARMOUR.SUPPORT_ARM_SLACK)
	body.visible = false


func _close_up() -> void:
	_camera.fov = 14.0
	_camera.global_position = Vector3(3.0, 8.0, 3.0)
	_camera.look_at(Vector3(3.2, 0.0, -1.0))


func _process(_delta: float) -> void:
	_ticks += 1
	if OS.get_cmdline_user_args().has("--close"):
		_close_up()
		return
	if _ticks > SIDE_FROM and not OS.get_cmdline_user_args().has("--dead"):
		_look(Vector3(4.6, 1.7, 3.4))


func _look(from: Vector3) -> void:
	_camera.global_position = from
	_camera.look_at(Vector3(0.0, 0.95, 0.0))


func _light() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.62, 0.7, 0.78)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.7, 0.72, 0.75)
	e.ambient_light_energy = 0.6
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50.0, -30.0, 0.0)
	sun.shadow_enabled = true
	add_child(sun)
