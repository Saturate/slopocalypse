extends Node3D
## Capture setup (#571): the ammo and magazine models, one view every 30 frames, for a
## contact sheet (`--frames 60 --sheet 2`):
## 1. ammo boxes: every calibre in FMJ (back row), then 5.56x45 in each round type (front row)
## 2. magazines: every kind full (back row), the rifle 30 full, half and empty (front row)

const STEP := 30

var _camera := Camera3D.new()
## Per view: where the camera stands and what it looks at.
var _views: Array[Array] = []
var _ticks := 0


func _ready() -> void:
	_light()
	add_child(_camera)
	_camera.current = true
	_camera.fov = 30.0
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(40.0, 40.0)
	ground.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.42, 0.42, 0.4)
	ground.material_override = mat
	add_child(ground)
	# 1. Ammo.
	var ammo := Vector3(0.0, 0.0, 0.0)
	for i in VoxAmmo.CALIBRES.size():
		_place(VoxAmmo.new().build({"calibre": i, "type": 0}), ammo + Vector3((i - 3) * 0.16, 0.0, -0.16))
	for t in VoxAmmo.TYPES.size():
		_place(VoxAmmo.new().build({"calibre": 0, "type": t}), ammo + Vector3((t - 3) * 0.16, 0.0, 0.08))
	_views.append([ammo + Vector3(0.0, 0.75, 1.15), ammo + Vector3(0.0, 0.0, -0.04)])
	# 2. Magazines.
	var mags := Vector3(4.0, 0.0, 0.0)
	for k in VoxMagazine.KINDS.size():
		_place(VoxMagazine.new().build({"kind": k, "fill": 1.0}), mags + Vector3((k - 3.5) * 0.14, 0.0, -0.22))
	# Between the back row's pieces, so none hides another.
	for f in 3:
		_place(VoxMagazine.new().build({"kind": 0, "fill": [1.0, 0.5, 0.0][f]}), mags + Vector3((f - 1) * 0.28 + 0.07, 0.0, 0.16))
	_views.append([mags + Vector3(0.0, 0.55, 1.3), mags + Vector3(0.0, 0.08, -0.03)])
	_show(0)


func _process(_delta: float) -> void:
	_ticks += 1
	# The sheet takes frames 30 and 60: each shows the view that ran up to it.
	_show(clampi(floori(float(_ticks - 1) / STEP), 0, _views.size() - 1))


func _show(view: int) -> void:
	_camera.global_position = _views[view][0]
	_camera.look_at(_views[view][1])


## A model standing at `at`, turned a little so its front and one side show.
func _place(model: VoxelModel, at: Vector3) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.mesh = VoxGenerator.to_mesh(model)
	mesh.material_override = VoxGenerator.material()
	add_child(mesh)
	mesh.global_position = at
	# Models face -Z; the camera looks from +Z, so turn them round to show their fronts.
	mesh.rotation.y = PI + deg_to_rad(-25.0)
	return mesh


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
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	add_child(sun)
