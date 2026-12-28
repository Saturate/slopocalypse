extends Node3D
## Capture setup (#624): one fixed scene under each lighting look in turn, as a sheet with a
## cell per look, plus a full-size PNG of each beside it. `--scene=` picks the scene (SCENES),
## `--looks=a,b` the looks and their order (all of them otherwise). It ends itself:
##   node tools/capture.ts --setup res://modules/daytime/capture/looks.gd
##     --out screenshots/looks-noon.png --frames 100000 -- --scene=noon

const WORLD := "res://modules/world/scenes/world.tscn"
const CITY := "res://modules/city/city_module.gd"
const LIGHTS := "res://modules/lights/lights_module.gd"
const WEAPONS := "res://modules/weapons/weapons_module.gd"
const SMOKE := "res://modules/smoke/smoke_module.gd"
## The hour, and where the camera stands.
const SCENES := {
	"noon": {"hour": 13.0, "view": "grassland"},
	"away": {"hour": 13.0, "view": "grassland", "turn": 150.0},
	"golden": {"hour": 18.0, "view": "grassland"},
	"inside": {"hour": 13.0, "view": "flat"},
	"street": {"hour": 13.0, "view": "street"},
	"dusk": {"hour": 19.1, "view": "street"},
	"night": {"hour": 23.0, "view": "street"},
	"blast": {"hour": 18.0, "view": "blast"},
	"blast-noon": {"hour": 13.0, "view": "blast"},
	"blast-night": {"hour": 23.0, "view": "blast"},
}
const LOAD_FRAMES := 90
## Bounce light and the fog build up over many frames.
const SETTLE_FRAMES := 60
const BLAST_FRAMES := 9
const COLUMNS := 2
const CELL := Vector2i(960, 540)

var _camera := Camera3D.new()
var _lighting := DayLighting.new()
var _clock: DayClock
var _world: Node3D
var _terrain: VoxelWorld
var _blast_at := Vector3.ZERO


func _ready() -> void:
	var scene := _option("scene", "noon")
	var looks := _option("looks", ",".join(LightLook.names())).split(",")
	if not SCENES.has(scene):
		push_error("no scene called '%s'; known: %s" % [scene, ", ".join(SCENES.keys())])
		get_tree().quit(1)
		return
	var setup: Dictionary = SCENES[scene]
	_world = await VoxelWorld.add_and_wait(self, WORLD)
	_terrain = _world.get_node("Terrain") as VoxelWorld
	_clock = DayClock.from_data()
	_clock.set_hour(float(setup["hour"]))
	add_child(_lighting)
	_lighting.attach(_world.get_node("Sun") as DirectionalLight3D, (_world.get_node("Environment") as WorldEnvironment).environment)
	_camera.fov = 75.0
	_camera.far = 900.0
	add_child(_camera)
	_camera.current = true
	_lighting.apply(_clock)
	_camera.add_child(_terrain.make_viewer())
	match str(setup["view"]):
		"grassland", "blast":
			_grassland(float(setup.get("turn", 0.0)))
		"street":
			_street(_city())
		"flat":
			_flat(_city())
	(_world.get_node("Scenery") as SceneryScatter).update_around([_camera.global_position], INF)
	_terrain.update_around([_camera.global_position], INF)
	await _frames(LOAD_FRAMES)
	var shots: Array[Image] = []
	for look in looks:
		_lighting.use(LightLook.named(look))
		_lighting.apply(_clock)
		EventBus.publish(&"daytime.hour", {"hour": _clock.hour, "daylight": _clock.daylight()})
		await _frames(SETTLE_FRAMES)
		if str(setup["view"]) == "blast":
			await _blast()
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		image.convert(Image.FORMAT_RGBA8)
		image.save_png(_out().trim_suffix(".png") + "-%s.png" % look)
		shots.append(image)
	_save(shots)
	get_tree().quit(0)


func _grassland(turn: float) -> void:
	var at := _terrain.road_point(14.0) + Vector3.UP * 2.2
	var far := _terrain.road_point(90.0)
	_camera.global_position = at
	_camera.look_at(Vector3(far.x, at.y + 1.0, far.z))
	_camera.rotate_y(deg_to_rad(turn))
	_blast_at = _terrain.road_point(30.0)


func _city() -> Node3D:
	add_child((load(LIGHTS) as GDScript).new())
	var city: Node = (load(CITY) as GDScript).new()
	add_child(city)
	city.call(&"_on_world_ready", {})
	var site: Node3D = city.get(&"site")
	site.call(&"build_all")
	return site


func _street(site: Node3D) -> void:
	var street: Rect2 = ((site.get(&"plan") as Dictionary)["streets"] as Array)[2]
	_camera.global_position = site.global_transform * Vector3(street.position.x + 2.0, 1.7, street.position.y + 10.0)
	_camera.look_at(site.global_transform * Vector3(street.get_center().x, 3.0, street.end.y - 20.0))


## The biggest room one floor up with a window toward the sun and no neighbour against it, seen from its far corner.
func _flat(site: Node3D) -> void:
	var toward_sun := (_world.get_node("Sun") as Node3D).global_basis.z
	var best := -INF
	for block: Node3D in site.get(&"buildings"):
		var plan: Dictionary = block.call(&"plan")
		var out_z := float(plan["depth"]) / 2.0 - float(plan["wall"])
		for room: Dictionary in ((plan["flat_plans"] as Array)[0] as Dictionary)["rooms"]:
			var r: Rect2 = room["rect"]
			for side: float in [-1.0, 1.0]:
				var edge := r.end.y if side > 0.0 else -r.position.y
				if edge < out_z - 0.3:
					continue
				var params: Dictionary = block.get(&"params")
				if side > 0.0 and absf(r.get_center().x) + r.size.x / 2.0 > float(plan["length"]) / 2.0 - float(params.get("covered_width", 0.0)):
					continue
				var score := (block.global_basis.z * side).dot(toward_sun) * 100.0 + r.get_area()
				if score <= best:
					continue
				best = score
				var eye := float((plan["levels"] as Array)[1]) + 1.65
				var far_z := r.position.y + 0.5 if side > 0.0 else r.end.y - 0.5
				_camera.global_position = block.global_transform * Vector3(r.position.x + 0.5, eye, far_z)
				_camera.look_at(block.global_transform * Vector3(r.get_center().x + r.size.x * 0.15, eye - 0.4, side * out_z))


## A blast on the road, with the last look's smoke gone.
func _blast() -> void:
	var effects: Array[Node] = []
	for path: String in [WEAPONS, SMOKE]:
		if ResourceLoader.exists(path):
			var module: Node = (load(path) as GDScript).new()
			add_child(module)
			effects.append(module)
	await _frames(2)
	Net.server_broadcast(&"explosion", {"position": _blast_at, "radius": 3.0, "source": null})
	await _frames(BLAST_FRAMES)
	for module in effects:
		get_tree().create_timer(0.2).timeout.connect(module.queue_free)


func _save(shots: Array[Image]) -> void:
	var rows := ceili(float(shots.size()) / COLUMNS)
	var sheet := Image.create(CELL.x * COLUMNS, CELL.y * rows, false, Image.FORMAT_RGBA8)
	for i in shots.size():
		shots[i].resize(CELL.x, CELL.y, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(shots[i], Rect2i(Vector2i.ZERO, CELL), Vector2i((i % COLUMNS) * CELL.x, (i / COLUMNS) * CELL.y))
	sheet.save_png(_out())


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func _out() -> String:
	var args := OS.get_cmdline_user_args()
	return args[args.find("--out") + 1]


func _option(key: String, fallback: String) -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--%s=" % key):
			return arg.trim_prefix("--%s=" % key)
	return fallback
