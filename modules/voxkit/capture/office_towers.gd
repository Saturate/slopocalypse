extends Node3D
## Capture setup (--frames 120 --sheet 6): office towers in each face along a street with a
## brick apartment block for scale, from far off and from the pavement, then a podium, a step
## with its roof, and the lobby. The last two, inside, only come with TOWER_VIEW.

const EVERY := 20
## Only this view, for one large picture; -1 shows each in turn.
static var only := int(OS.get_environment("TOWER_VIEW")) if OS.has_environment("TOWER_VIEW") else -1
## Seed added to every tower's, for another set of the same street.
static var reroll := int(OS.get_environment("TOWER_SEED")) if OS.has_environment("TOWER_SEED") else 0
## [values, x of its middle] per building, fronts in line at z = 0.
const STREET := [
	[{"face": 0.0, "floors": 12.0, "seed": 4.0, "top": 1.0, "length": 28.0}, -49.0],
	[{"face": 1.0, "floors": 18.0, "seed": 2.0, "podium": 1.0, "length": 32.0, "depth": 22.0}, -15.0],
	[{"face": 2.0, "floors": 9.0, "seed": 5.0, "length": 26.0}, 18.0],
]
const HOUSE := {"walls": 1.0, "floors": 5.0, "stairwells": 1.0, "roof": 0.0, "interior": 1.0, "seed": 3.0}
const HOUSE_X := 42.0
## Views from outside; those past them are inside.
const OUTSIDE := 6
const VIEWS := [
	[Vector3(48.0, 24.0, -105.0), Vector3(-10.0, 25.0, 8.0), 50.0],
	[Vector3(-86.0, 30.0, 100.0), Vector3(-14.0, 24.0, 8.0), 50.0],
	[Vector3(30.0, 1.7, -27.0), Vector3(-22.0, 19.0, 6.0), 75.0],
	[Vector3(-70.0, 1.7, -22.0), Vector3(-30.0, 14.0, 4.0), 75.0],
	[Vector3(18.0, 1.8, -13.0), Vector3(17.0, 4.2, 6.0), 70.0],
	[Vector3(-78.0, 52.0, -24.0), Vector3(-44.0, 38.0, 9.0), 55.0],
	[Vector3(-37.5, 12.7, 2.0), Vector3(-60.0, 11.6, 9.0), 80.0],
	[Vector3(23.0, 1.9, 1.5), Vector3(14.0, 2.6, 8.0), 80.0],
]

var _camera := Camera3D.new()
var _ticks := 0


func _ready() -> void:
	_light()
	_flat(Vector2(600.0, 600.0), Vector3(0.0, -0.02, 0.0), Color(0.3, 0.3, 0.31))
	_flat(Vector2(150.0, 34.0), Vector3(-6.0, 0.0, 12.0), Color(0.5, 0.49, 0.47))
	for entry: Array in STREET:
		var values := (entry[0] as Dictionary).merged({"seed": float(entry[0]["seed"]) + reroll}, true)
		_put(VoxOffice.new(), values, float(entry[1]))
	_put(VoxApartment.new(), HOUSE, HOUSE_X)
	VoxelChunkedMesh.finish_all()
	add_child(_camera)
	_camera.make_current()


func _put(gen: VoxGenerator, values: Dictionary, x: float) -> void:
	var mesh := VoxelChunkedMesh.new()
	mesh.layered = true
	var model := gen.build(values)
	model.set_clear_materials(PackedInt32Array([VoxMaterials.index_of("window_glass")]))
	mesh.model = model
	var plan: Dictionary = gen.call(&"layout", values)
	mesh.position = Vector3(x, 0.0, float(plan["depth"]) / 2.0)
	add_child(mesh)
	mesh.refresh()


func _flat(size: Vector2, at: Vector3, colour: Color) -> void:
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = size
	ground.mesh = plane
	var paint := StandardMaterial3D.new()
	paint.albedo_color = colour
	ground.material_override = paint
	ground.position = at
	add_child(ground)


func _light() -> void:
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
	sun.directional_shadow_max_distance = 220.0
	add_child(sun)


func _process(_delta: float) -> void:
	var view: Array = VIEWS[only if only >= 0 else mini(_ticks / EVERY, OUTSIDE - 1)]
	_camera.global_position = view[0]
	_camera.look_at(view[1])
	_camera.fov = view[2]
	_ticks += 1
