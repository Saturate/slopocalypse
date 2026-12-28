extends Node3D
## Capture setup (#631): one view at rising wetness, a cell each, plus a full-size PNG of each
## beside the sheet. `--scene=` picks the view (SCENES), `--wet=0,0.5,1` the wetness. With
## `--weather=heavy_rain` puts that weather over it, and `--strike=400` stops the moment lightning strikes that many
## metres ahead (`--turn=` degrees to the side, `--look-up=` tilts the camera). With
## `--measure` it also logs what wet ground and its reflections cost in GPU time over dry,
## toggled in one run (needs `--driver vulkan` on macOS). It ends itself:
##   node tools/capture.ts --setup res://modules/weather/capture/wet_street.gd
##     --out screenshots/wet-night.png --frames 100000 -- --scene=night

const WORLD := "res://modules/world/scenes/world.tscn"
const CITY := "res://modules/city/city_module.gd"
const LIGHTS := "res://modules/lights/lights_module.gd"
const WEATHER := "res://modules/weather/weather_module.gd"
const SCENES := {
	"noon": {"hour": 13.0, "view": "street"},
	"dusk": {"hour": 19.1, "view": "street"},
	"night": {"hour": 23.0, "view": "street"},
	"passage": {"hour": 13.0, "view": "passage"},
	"country": {"hour": 18.0, "view": "country"},
	"water": {"hour": 13.0, "view": "water"},
}
const LOAD_FRAMES := 90
const SETTLE_FRAMES := 60
const COLUMNS := 2
const CELL := Vector2i(960, 540)
const ROUNDS := 9
const MEASURED_FRAMES := 24

var _camera := Camera3D.new()
var _weather: Node
var _environment: Environment
var _clock: WeatherClock
var _held := false


func _ready() -> void:
	var scene: Dictionary = SCENES[_option("scene", "night")]
	var world: Node3D = await VoxelWorld.add_and_wait(self, WORLD)
	var terrain := world.get_node("Terrain") as VoxelWorld
	_environment = (world.get_node("Environment") as WorldEnvironment).environment
	var clock := DayClock.from_data()
	clock.set_hour(float(scene["hour"]))
	var lighting := DayLighting.new()
	add_child(lighting)
	lighting.attach(world.get_node("Sun") as DirectionalLight3D, _environment)
	_camera.fov = 75.0
	_camera.far = 900.0
	add_child(_camera)
	_camera.current = true
	_camera.add_child(terrain.make_viewer())
	match str(scene["view"]):
		"street":
			_street(_city())
		"passage":
			_passage(_city())
		"country":
			var at := terrain.road_point(14.0) + Vector3.UP * 2.0
			var far := terrain.road_point(90.0)
			_camera.global_position = at
			_camera.look_at(Vector3(far.x, at.y - 1.0, far.z))
		"water":
			_shore(terrain)
	lighting.apply(clock)
	_weather = (load(WEATHER) as GDScript).new()
	add_child(_weather)
	_weather.call(&"_on_world_ready", {})
	# Nothing dries or turns while the pictures are taken.
	_weather.set_process(false)
	_weather.call(&"server_set_weather", _option("weather", "dry"))
	_clock = _weather.call(&"clock")
	EventBus.subscribe(&"weather.flash", func(p: Dictionary) -> void: lighting.flash(clock, p["direction"], p["level"]))
	_camera.rotation_degrees.x += float(_option("look-up", "0"))
	lighting.cloud = _clock.cloud
	lighting.storm = _clock.storm
	lighting.apply(clock)
	(world.get_node("Scenery") as SceneryScatter).update_around([_camera.global_position], INF)
	terrain.update_around([_camera.global_position], INF)
	EventBus.publish(&"daytime.hour", {"hour": clock.hour, "daylight": clock.daylight()})
	await _frames(LOAD_FRAMES)
	await get_tree().physics_frame
	var roofs := _weather.get_node("Roofs") as RoofWatch
	var began := Time.get_ticks_usec()
	roofs.look(_camera.global_position, roofs.cover.heights.size())
	Log.info(&"weather", "%.2f us a ray" % (float(Time.get_ticks_usec() - began) / roofs.cover.heights.size()))
	roofs.upload()
	var out := OS.get_cmdline_user_args()[OS.get_cmdline_user_args().find("--out") + 1]
	var levels := _option("wet", "0,0.5,1").split_floats(",")
	var sheet := Image.create(CELL.x * COLUMNS, CELL.y * ceili(float(levels.size()) / COLUMNS), false, Image.FORMAT_RGBA8)
	for i in levels.size():
		_weather.call(&"server_set_wetness", levels[i])
		await _frames(SETTLE_FRAMES)
		if not _option("strike", "").is_empty():
			_strike(float(_option("strike", "400")))
			await _frames(4)
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		image.convert(Image.FORMAT_RGBA8)
		image.save_png(out.trim_suffix(".png") + "-%d.png" % roundi(levels[i] * 100.0))
		image.resize(CELL.x, CELL.y, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(image, Rect2i(Vector2i.ZERO, CELL), Vector2i((i % COLUMNS) * CELL.x, (i / COLUMNS) * CELL.y))
	sheet.save_png(out)
	if OS.get_cmdline_user_args().has("--measure"):
		await _measure()
	get_tree().quit(0)


## Rain, cloud and wind go on, while the weather itself holds still.
func _process(delta: float) -> void:
	if _clock == null or _held:
		return
	(_weather.get_node("Rain") as RainView).advance(delta, _clock.storm)
	(_weather.get_node("Sky") as SkyView).show_sky(delta, _clock.cloud, _clock.storm, _weather.call(&"_sky_colour"))


func _strike(distance: float) -> void:
	var sky := _weather.get_node("Sky") as SkyView
	var ahead := -_camera.global_basis.z
	var way := Vector3(ahead.x, 0.0, ahead.z).normalized().rotated(Vector3.UP, deg_to_rad(float(_option("turn", "0"))))
	sky.strike({"position": _camera.global_position + way * distance, "bolt": true, "seed": int(_option("seed", "5"))}, false)
	sky.show_sky(float((sky.lightning.config["flash"] as Dictionary)["rise"]), _clock.cloud, _clock.storm, _weather.call(&"_sky_colour"))
	_held = true


func _city() -> CitySite:
	add_child((load(LIGHTS) as GDScript).new())
	var city: Node = (load(CITY) as GDScript).new()
	add_child(city)
	city.call(&"_on_world_ready", {})
	var site: CitySite = city.get(&"site")
	site.build_all()
	return site


func _street(site: CitySite) -> void:
	var street: Rect2 = (site.plan["streets"] as Array)[2]
	_camera.global_position = site.global_transform * Vector3(street.position.x + 2.0, 1.7, street.position.y + 10.0)
	_camera.look_at(site.global_transform * Vector3(street.get_center().x, 1.5, street.end.y - 20.0))


## From the open into a gateway: the floor under the house stays dry.
func _passage(site: CitySite) -> void:
	var passage: Rect2 = (site.plan["passages"] as Array)[0]
	var along := Vector3(0, 0, 1) if passage.size.y > passage.size.x else Vector3(1, 0, 0)
	var middle := Vector3(passage.get_center().x, 0.0, passage.get_center().y)
	var reach := maxf(passage.size.x, passage.size.y) / 2.0 + 4.0
	_camera.global_position = site.global_transform * (middle + along * reach + Vector3.UP * 2.4)
	_camera.look_at(site.global_transform * middle)


## On the bank of the nearest water, looking out over it.
func _shore(terrain: VoxelWorld) -> void:
	var from := terrain.home
	for ring in range(1, 200):
		for step in 24:
			var way := Vector3.RIGHT.rotated(Vector3.UP, TAU * step / 24.0)
			var at := from + way * ring * 12.0
			if terrain.heights.water.body_at(at.x, at.z) < 0:
				continue
			var bank := at
			while terrain.heights.water.body_at(bank.x, bank.z) >= 0:
				bank -= way
			_camera.global_position = Vector3(bank.x, terrain.ground_height(bank.x, bank.z) + 1.8, bank.z)
			_camera.look_at(Vector3(bank.x, _camera.global_position.y - 1.2, bank.z) + way * 6.0)
			return


func _measure() -> void:
	var view := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(view, true)
	# Wetness, reflections, rain, clouds.
	var states := {"dry": [0.0, false, 0.0, false], "clouds": [0.0, false, 0.0, true], "wet, reflections": [1.0, true, 0.0, false], "wet, reflections, rain": [1.0, true, 1.0, false], "all of it": [1.0, true, 1.0, true], "all of it, in a flash": [1.0, true, 1.0, true]}
	var over := {}
	for state: String in states:
		over[state] = []
	for turn in ROUNDS:
		var dry := 0.0
		for state: String in states:
			_clock.rain = states[state][2]
			_weather.call(&"server_set_wetness", states[state][0])
			_environment.ssr_enabled = states[state][1]
			_weather.get_node("Sky").set(&"visible", states[state][3])
			await _frames(MEASURED_FRAMES / 2)
			var sum := 0.0
			for i in MEASURED_FRAMES:
				if "flash" in state:
					# A new level every frame, as in a real one.
					EventBus.publish(&"weather.flash", {"direction": Vector3(0.3, -0.8, 0.5).normalized(), "level": 0.4 + 0.5 * i / MEASURED_FRAMES})
					RenderingServer.global_shader_parameter_set(&"sky_flash", Vector4(_camera.global_position.x, _camera.global_position.z - 300.0, 420.0, 0.4 + 0.5 * i / MEASURED_FRAMES))
				await get_tree().process_frame
				sum += RenderingServer.viewport_get_measured_render_time_gpu(view)
			EventBus.publish(&"weather.flash", {"direction": Vector3.DOWN, "level": 0.0})
			RenderingServer.global_shader_parameter_set(&"sky_flash", Vector4.ZERO)
			var mean := sum / MEASURED_FRAMES
			if state == "dry":
				dry = mean
			(over[state] as Array).append(mean - dry if state != "dry" else mean)
	for state: String in over:
		var all: Array = over[state]
		all.sort()
		Log.info(&"weather", "%s: median %.2f ms GPU%s, middle half %.2f to %.2f" % [state, all[ROUNDS / 2], "" if state == "dry" else " over dry", all[ROUNDS / 4], all[ROUNDS - 1 - ROUNDS / 4]])


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func _option(key: String, fallback: String) -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--%s=" % key):
			return arg.trim_prefix("--%s=" % key)
	return fallback
