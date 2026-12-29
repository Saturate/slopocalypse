extends Node3D
## Capture setup: a meadow where tall grass meets short, in the hour's own light: from
## standing height, crouched in it, and from above. `--hour=` picks the hour (13), `--look=`
## the light; `--light-grass` turns the "Thick grass" setting off. Films CELL_SECONDS of each view.
##   node tools/capture.ts --setup res://modules/world/capture/grass.gd
##     --out screenshots/grass.png --frames 360 --sheet 3

const WORLD := "res://modules/world/scenes/world.tscn"
const CELL_SECONDS := 2.0

var _camera := Camera3D.new()
var _terrain: VoxelWorld
var _t := 0.0
var _edge := Vector3.ZERO
var _into := Vector3.FORWARD


func _ready() -> void:
	Settings.set_value("thick_grass", not OS.get_cmdline_user_args().has("--light-grass"))
	var world := await VoxelWorld.add_and_wait(self, WORLD)
	_terrain = world.get_node("Terrain")
	var scenery: SceneryScatter = world.get_node("Scenery")
	var lighting: Node = (load("res://modules/daytime/scripts/day_lighting.gd") as GDScript).new()
	add_child(lighting)
	var clock: RefCounted = (load("res://modules/daytime/scripts/day_clock.gd") as GDScript).call(&"from_data")
	clock.call(&"set_hour", float(_option("hour", "13")))
	lighting.call(&"attach", world.get_node("Sun"), (world.get_node("Environment") as WorldEnvironment).environment)
	lighting.call(&"apply", clock)
	_camera.fov = 75.0
	_camera.far = 900.0
	add_child(_camera)
	_camera.current = true
	_camera.add_child(_terrain.make_viewer())
	_find_edge(scenery.get_node("Grass") as GrassField)
	_place()
	scenery.update_around([_edge], INF)
	_terrain.update_around([_edge], INF)


static func _option(key: String, fallback: String) -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--%s=" % key):
			return arg.get_slice("=", 1)
	return fallback


## The first spot out from the camp with short grass behind it and a tall patch ahead.
func _find_edge(field: GrassField) -> void:
	var home := _terrain.home
	for ring in range(3, 60):
		for k in 24:
			var out := Vector3.FORWARD.rotated(Vector3.UP, TAU * k / 24.0)
			var at := home + out * ring * 12.0
			var ahead := at + out * 10.0
			var land := _terrain.heights
			if land.near_road(at.x, at.z, 14.0) or land.in_water(at.x, at.z) or land.biomes().forest(at.x, at.z) > 0.2:
				continue
			if absf(land.height_at(ahead.x, ahead.z) - land.height_at(at.x, at.z)) > 1.0:
				continue
			if field.maps.open_height(at.x, at.z) < 0.25 and field.maps.open_height(ahead.x, ahead.z) > 0.6:
				_edge = at
				_into = out
				return
	push_error("no meadow edge near the camp")


func _process(delta: float) -> void:
	if _edge != Vector3.ZERO:
		_t += delta
	_place()


func _place() -> void:
	if _terrain == null:
		return
	var view := int(_t / CELL_SECONDS)
	var at := _edge + _into * (0.0 if view == 0 else 11.0 if view == 1 else -6.0)
	at.y = _terrain.surface_height(at.x, at.z) + (1.7 if view == 0 else 0.9 if view == 1 else 11.0)
	_camera.global_position = at
	var to := at + _into * 12.0
	_camera.look_at(Vector3(to.x, at.y - (1.5 if view == 0 else 0.4 if view == 1 else 9.0), to.z))
