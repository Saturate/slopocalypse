extends Node3D
## Capture (#564): every round box, laid out by calibre (rows) and round type (columns), in
## one view, so the lid's band (the round type) reads on each box.

var _camera := Camera3D.new()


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
	# The 15 round boxes: each calibre's rows, its round types left to right.
	var boxes: Array[Vector2i] = [
		Vector2i(0, 0), Vector2i(0, 1), Vector2i(0, 2), Vector2i(0, 3),
		Vector2i(1, 0), Vector2i(1, 1), Vector2i(1, 2),
		Vector2i(2, 0), Vector2i(2, 1), Vector2i(2, 4),
		Vector2i(3, 0), Vector2i(3, 1),
		Vector2i(4, 6),
		Vector2i(5, 0), Vector2i(5, 5),
	]
	var col := 0
	var row := 0
	for c in boxes:
		_place(VoxAmmo.new().build({"calibre": c.x, "type": c.y}), Vector3(col * 0.24, 0.0, -row * 0.24))
		col += 1
		if col > 3:
			col = 0
			row += 1
	_camera.global_position = Vector3(0.36, 1.0, 1.5)
	_camera.look_at(Vector3(0.36, 0.0, -0.36))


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
