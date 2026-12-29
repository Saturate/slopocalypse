extends Node3D
## Capture setup: the car on plain ground under a sun and a sky, without the world, seen from
## the front quarter, the side, the back quarter, the driver's door, a wheel close up and
## above (--frames 120 --sheet 6). `YARD_SHOT=<n>` keeps one view for a large picture (from 0),
## `YARD_CARS=<n>` parks a row, for what several cost to draw.

const CAR := "res://modules/car/scenes/box_car.tscn"
const FRAMES_PER_SHOT := 20
## Camera spots in the car's frame (nose +Z), where each looks, and the lens.
const SHOTS := [
	[Vector3(3.6, 1.7, 4.4), Vector3(0.0, 0.75, 0.1), 42.0],
	[Vector3(6.4, 1.3, 0.0), Vector3(0.0, 0.85, 0.0), 42.0],
	[Vector3(-3.6, 1.9, -4.5), Vector3(0.0, 0.75, -0.1), 42.0],
	[Vector3(2.7, 1.75, 1.0), Vector3(0.2, 1.05, 0.0), 55.0],
	[Vector3(2.0, 0.65, 2.3), Vector3(0.85, 0.42, 1.35), 40.0],
	[Vector3(1.6, 4.6, -3.6), Vector3(0.0, 0.7, -0.2), 45.0],
	[Vector3(0.36, 1.5, -0.1), Vector3(0.1, 1.1, 3.0), 75.0],
	[Vector3(0.6, 0.95, 4.2), Vector3(0.0, 0.8, 0.0), 40.0],
]
const SPACING := 3.4
## The sun stands behind the camera's shoulder in the views from behind.
const SUN := Vector3(-42.0, 62.0, 0.0)
const SUN_BEHIND := Vector3(-42.0, 230.0, 0.0)

var _sun := DirectionalLight3D.new()

var _camera := Camera3D.new()
var _ticks := 0


func _ready() -> void:
	_surroundings()
	var count := int(OS.get_environment("YARD_CARS")) if OS.has_environment("YARD_CARS") else 1
	for i in count:
		var car: CarController = (load(CAR) as PackedScene).instantiate()
		car.freeze = true
		add_child(car)
		var looks := car.get_node("Looks") as Node3D
		car.position = Vector3(-SPACING * i, -looks.position.y, 0.0)
		# Frozen, its wheels stay at their mounts; put them on the ground as when it is driven.
		for wheel: Node in car.get_children():
			if wheel is VehicleWheel3D:
				var mount := wheel as VehicleWheel3D
				mount.position.y = looks.position.y + mount.wheel_radius
	add_child(_camera)
	_camera.make_current()


func _surroundings() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var look := ProceduralSkyMaterial.new()
	look.sky_top_color = Color(0.25, 0.42, 0.7)
	look.sky_horizon_color = Color(0.72, 0.78, 0.84)
	look.ground_horizon_color = Color(0.5, 0.5, 0.47)
	look.ground_bottom_color = Color(0.24, 0.23, 0.2)
	sky.sky_material = look
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_energy = 0.8
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.ssao_enabled = true
	env.environment = e
	add_child(env)
	_sun.light_energy = 1.4
	_sun.light_color = Color(1.0, 0.95, 0.86)
	_sun.shadow_enabled = true
	_sun.directional_shadow_max_distance = 40.0
	add_child(_sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(200.0, 200.0)
	ground.mesh = plane
	var dirt := StandardMaterial3D.new()
	dirt.albedo_color = Color(0.36, 0.34, 0.3)
	dirt.roughness = 1.0
	ground.material_override = dirt
	add_child(ground)
	get_viewport().msaa_3d = Viewport.MSAA_4X


func _process(_delta: float) -> void:
	var step := int(OS.get_environment("YARD_SHOT")) if OS.has_environment("YARD_SHOT") else _ticks / FRAMES_PER_SHOT
	var shot: Array = SHOTS[mini(step, SHOTS.size() - 1)]
	_camera.fov = shot[2]
	_camera.position = shot[0]
	_camera.look_at(shot[1])
	_sun.rotation_degrees = SUN_BEHIND if _camera.position.z < -1.0 else SUN
	_ticks += 1
	if _ticks == FRAMES_PER_SHOT / 2:
		var view := get_viewport().get_viewport_rid()
		print("yard: %d triangles in view, %d draws, shadows %d triangles, %d draws" % [
			RenderingServer.viewport_get_render_info(view, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME),
			RenderingServer.viewport_get_render_info(view, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME),
			RenderingServer.viewport_get_render_info(view, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME),
			RenderingServer.viewport_get_render_info(view, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)])
