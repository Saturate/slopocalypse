extends Node3D
## Capture setup (#627): a lit window at night with nobody behind it, someone 1 m in and
## someone 3 m in (columns), seen straight on and from 30 degrees along the street (rows).
## People must show as dark shapes; an empty window must be lit from both. It ends itself:
##   node tools/capture.ts --setup res://modules/city/capture/lit_window.gd
##     --out screenshots/lit-window.png --frames 100000

const WORLD := "res://modules/world/scenes/world.tscn"
const CITY := "res://modules/city/city_module.gd"
const BODY := "res://modules/player/scenes/player.tscn"
const HOUR := 21.5
const LOAD_FRAMES := 90
const SETTLE_FRAMES := 30
const AWAY := 7.0
const DEPTHS: Array[float] = [-1.0, 1.0, 3.0]
const ANGLES: Array[float] = [0.0, 30.0]
const CELL := Vector2i(640, 480)

var _camera := Camera3D.new()
var _body: PlayerController


func _ready() -> void:
	var world := await VoxelWorld.add_and_wait(self, WORLD)
	var terrain := world.get_node("Terrain") as VoxelWorld
	var clock := DayClock.from_data()
	var hour := HOUR
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--hour="):
			hour = float(arg.trim_prefix("--hour="))
	clock.set_hour(hour)
	var lighting := DayLighting.new()
	add_child(lighting)
	lighting.attach(world.get_node("Sun") as DirectionalLight3D, (world.get_node("Environment") as WorldEnvironment).environment)
	lighting.apply(clock)
	var city: Node = (load(CITY) as GDScript).new()
	add_child(city)
	city.call(&"_on_world_ready", {})
	var site: CitySite = city.get(&"site")
	site.build_all()
	EventBus.publish(&"daytime.hour", {"hour": hour, "daylight": clock.daylight()})
	_camera.fov = 32.0
	add_child(_camera)
	_camera.current = true
	_camera.global_position = site.global_position + Vector3.UP * 3.0
	_camera.add_child(terrain.make_viewer())
	terrain.update_around([site.global_position], INF)
	_body = (load(BODY) as PackedScene).instantiate()
	_body.set_physics_process(false)
	add_child(_body)
	await _frames(LOAD_FRAMES)
	var pane := _find_pane(site)
	if pane.is_empty():
		push_error("no lit window with a clear view and 3 m of room behind it")
		get_tree().quit(1)
		return
	var sheet := Image.create(CELL.x * DEPTHS.size(), CELL.y * ANGLES.size(), false, Image.FORMAT_RGBA8)
	for row in ANGLES.size():
		_camera.global_position = _eye(pane, ANGLES[row])
		_camera.look_at(pane["at"])
		for column in DEPTHS.size():
			_body.visible = DEPTHS[column] > 0.0
			_body.global_position = _in_view(pane, ANGLES[row], absf(DEPTHS[column]))
			_body.look_at(_body.global_position + (pane["out"] as Vector3))
			await _frames(SETTLE_FRAMES)
			await RenderingServer.frame_post_draw
			var shot := get_viewport().get_texture().get_image()
			shot.convert(Image.FORMAT_RGBA8)
			var width := shot.get_height() * CELL.x / CELL.y
			shot = shot.get_region(Rect2i((shot.get_width() - width) / 2, 0, width, shot.get_height()))
			shot.resize(CELL.x, CELL.y, Image.INTERPOLATE_LANCZOS)
			sheet.blit_rect(shot, Rect2i(Vector2i.ZERO, CELL), Vector2i(column * CELL.x, row * CELL.y))
	var args := OS.get_cmdline_user_args()
	sheet.save_png(args[args.find("--out") + 1])
	get_tree().quit(0)


## The first lit window with bars, one floor up at most, that both views reach and that has
## floor to stand on 3 m in: `at` (its middle), `out` (away from the building), `floor`.
func _find_pane(site: CitySite) -> Dictionary:
	for node in site.find_children("WindowLights", "MeshInstance3D", true, false):
		var lights := node as MeshInstance3D
		var arrays := lights.mesh.surface_get_arrays(0)
		var points := arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
		var hours := arrays[Mesh.ARRAY_TEX_UV2] as PackedVector2Array
		var tones := arrays[Mesh.ARRAY_COLOR] as PackedColorArray
		var now := WindowLights.since_noon(HOUR)
		for i in range(0, points.size(), 6):
			var middle := (points[i] + points[i + 2]) / 2.0
			if tones[i].a < 0.5 or tones[i].b > tones[i].r or now < hours[i].x or now >= hours[i].y or middle.y > 6.0:
				continue
			var pane := {"at": lights.global_transform * middle, "out": lights.global_basis.z * signf(middle.z)}
			var floor_hit := _ray(_inside_at(pane, 3.0, 0.0), _inside_at(pane, 3.0, -2.2))
			if floor_hit.is_empty() or not _ray(_inside_at(pane, 0.6, 0.3), _inside_at(pane, 3.3, 0.3)).is_empty():
				continue
			pane["floor"] = (floor_hit["position"] as Vector3).y
			if ANGLES.all(func(angle: float) -> bool: return _ray(_eye(pane, angle), _inside_at(pane, -0.3, 0.0)).is_empty() and _ray(_in_view(pane, angle, 0.6) + Vector3.UP * 1.9, _in_view(pane, angle, 3.3) + Vector3.UP * 1.9).is_empty()):
				return pane
	return {}


func _eye(pane: Dictionary, angle: float) -> Vector3:
	return (pane["at"] as Vector3) + (pane["out"] as Vector3).rotated(Vector3.UP, deg_to_rad(angle)) * AWAY


## On the floor `depth` in from the pane, in line with its middle as seen from `_eye`.
func _in_view(pane: Dictionary, angle: float, depth: float) -> Vector3:
	var out := (pane["out"] as Vector3).rotated(Vector3.UP, deg_to_rad(angle))
	var spot := (pane["at"] as Vector3) - out * depth / cos(deg_to_rad(angle))
	return Vector3(spot.x, pane["floor"], spot.z)


func _inside_at(pane: Dictionary, depth: float, up: float) -> Vector3:
	return (pane["at"] as Vector3) - (pane["out"] as Vector3) * depth + Vector3.UP * up


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	return get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, PhysicsLayers.SOLID))


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame
