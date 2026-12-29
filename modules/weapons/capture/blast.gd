extends Node3D
## Capture setup (#629): one blast at several moments, a cell each, with a full-size PNG of
## each beside the sheet. `--scene=noon` or `night`; `--on=grass` for one
## on open ground from close by, with the crater it digs. It ends itself:
##   node tools/capture.ts --setup res://modules/weapons/capture/blast.gd
##     --out screenshots/blast-night.png --frames 100000 -- --scene=night

const WORLD := "res://modules/world/scenes/world.tscn"
const SMOKE := "res://modules/smoke/smoke_module.gd"
const HOURS := {"noon": 13.0, "dusk": 18.8, "night": 23.0}
## Seconds after the blast.
const MOMENTS: Array[float] = [0.03, 0.1, 0.22, 0.4, 0.8, 2.0, 4.0, 8.0, 12.0]
const LOAD_FRAMES := 120
const COLUMNS := 3
const CELL := Vector2i(640, 360)
const RADIUS := 3.0

var _camera := Camera3D.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	var world: Node3D = await VoxelWorld.add_and_wait(self, WORLD)
	var terrain := world.get_node("Terrain") as VoxelWorld
	var clock := DayClock.from_data()
	clock.set_hour(HOURS[_option("scene", "night")])
	var lighting := DayLighting.new()
	add_child(lighting)
	lighting.attach(world.get_node("Sun") as DirectionalLight3D, (world.get_node("Environment") as WorldEnvironment).environment)
	lighting.apply(clock)
	_camera.fov = 75.0
	_camera.far = 900.0
	add_child(_camera)
	_camera.current = true
	_camera.add_child(terrain.make_viewer())
	var at := terrain.road_point(30.0)
	_camera.global_position = terrain.road_point(16.0) + Vector3.UP * 1.8
	_camera.look_at(at + Vector3.UP * 1.5)
	var on_grass := _option("on", "road") == "grass"
	if on_grass:
		var side := (terrain.road_point(31.0) - at).normalized().cross(Vector3.UP)
		at = _on(terrain, at + side * 22.0)
		_camera.global_position = _on(terrain, at + side.rotated(Vector3.UP, 0.8) * 11.0) + Vector3.UP * 3.4
		_camera.look_at(at + Vector3.UP * 0.6)
	(world.get_node("Scenery") as SceneryScatter).update_around([_camera.global_position], INF)
	terrain.update_around([_camera.global_position], INF)
	add_child(ExplosionEffects.new())
	if ResourceLoader.exists(SMOKE):
		add_child((load(SMOKE) as GDScript).new())
	for i in LOAD_FRAMES:
		await get_tree().process_frame
	EventBus.publish(&"explosion", {"position": at, "radius": RADIUS, "source": null})
	if on_grass:
		terrain.server_dig(at, RADIUS)
	var args := OS.get_cmdline_user_args()
	var out := args[args.find("--out") + 1]
	var sheet := Image.create(CELL.x * COLUMNS, CELL.y * ceili(float(MOMENTS.size()) / COLUMNS), false, Image.FORMAT_RGBA8)
	var gone := 0.0
	for i in MOMENTS.size():
		while gone < MOMENTS[i]:
			await get_tree().process_frame
			gone += get_process_delta_time()
		# Reading the picture back takes long: stop time for it.
		get_tree().paused = true
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		image.convert(Image.FORMAT_RGBA8)
		image.save_png(out.trim_suffix(".png") + "-%d.png" % roundi(gone * 1000.0))
		image.resize(CELL.x, CELL.y, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(image, Rect2i(Vector2i.ZERO, CELL), Vector2i((i % COLUMNS) * CELL.x, (i / COLUMNS) * CELL.y))
		await get_tree().process_frame
		await get_tree().process_frame
		get_tree().paused = false
	sheet.save_png(out)
	get_tree().quit(0)


func _option(key: String, fallback: String) -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--%s=" % key):
			return arg.trim_prefix("--%s=" % key)
	return fallback


func _on(terrain: VoxelWorld, at: Vector3) -> Vector3:
	return Vector3(at.x, terrain.ground_height(at.x, at.z), at.z)
