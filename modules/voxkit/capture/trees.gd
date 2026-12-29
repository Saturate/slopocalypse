extends Node3D
## Every kind of tree, two of each, near by and as drawn far off.

const TILES := 6
var _camera := Camera3D.new()
var _frame := 0
var _every := 20


func _ready() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, 40, 0)
	sun.shadow_enabled = true
	sun.light_energy = 1.5
	sun.directional_shadow_max_distance = 120.0
	add_child(sun)
	var sky := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = ProceduralSkyMaterial.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.ssao_enabled = true
	sky.environment = env
	add_child(sky)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(300, 300)
	var grass := StandardMaterial3D.new()
	grass.albedo_color = Color(0.3, 0.36, 0.17)
	plane.material = grass
	ground.mesh = plane
	add_child(ground)
	var x := 0.0
	for named: String in TreeShape.kinds():
		for k in 2:
			var began := Time.get_ticks_usec()
			var tree := TreeShape.grow(named, 11 + k * 7, 0.3 + 0.5 * k)
			var near := tree.whole(false)
			var took := Time.get_ticks_usec() - began
			var far := tree.whole(true)
			_stand(TreeLook.mesh(near), Vector3(x + k * 9.0, 0, -k * 5.0))
			_stand(TreeLook.mesh(far), Vector3(x + k * 9.0, 0, -46.0 - k * 5.0))
			print("%s %.1f m: near %d + %d triangles in %.1f ms, far %d + %d" % [named, tree.height, _count(near["bark"]), _count(near["leaves"]), took / 1000.0, _count(far["bark"]), _count(far["leaves"])])
		x += 19.0
	var cut := TreeShape.grow("oak", 11, 0.3)
	_stand(TreeLook.felled(cut.stump(1.1, [Vector4(0.35, 1.0, 0.0, 0.22)]), ["bark"]), Vector3(-14, 0, 6))
	var top := _stand(TreeLook.felled(cut.top(1.1, [Vector4(0.35, 1.0, 0.0, 0.22)], 0.0), ["bark", "leaves"]), Vector3(-14.5, 0.4, 7))
	top.rotation = Vector3(0, 0, PI * 0.47)
	add_child(_camera)
	_camera.fov = 55.0
	_place(0)


func _count(arrays: Array) -> int:
	return 0 if arrays.is_empty() else (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3


func _stand(mesh: Mesh, at: Vector3) -> MeshInstance3D:
	var one := MeshInstance3D.new()
	one.mesh = mesh
	one.position = at
	add_child(one)
	return one


func _process(_delta: float) -> void:
	_frame += 1
	if _frame % _every == 0:
		_place(_frame / _every)


func _place(tile: int) -> void:
	var spots: Array = [
		[Vector3(23, 5, 24), Vector3(23, 5.5, 0)], [Vector3(80, 5, 24), Vector3(80, 5.5, 0)], [Vector3(3, 1.7, 9), Vector3(2, 5, 0)],
		[Vector3(50, 9, 34), Vector3(50, 3, -40)], [Vector3(-13, 2.2, 11.5), Vector3(-14.5, 0.8, 6)], [Vector3(57, 1.7, 7), Vector3(59, 5, 0)],
	]
	var spot: Array = spots[tile % spots.size()]
	_camera.look_at_from_position(spot[0], spot[1])
