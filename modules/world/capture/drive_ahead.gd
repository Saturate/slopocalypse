extends Node3D
## Measures how far building keeps ahead of a car (#709): the camera drives the highway at
## `--speed=` metres a second (25) in real time, the world building itself as in play, and it prints once a
## second how near the closest scenery and ground still missing are. It ends itself:
##   tools/godot/... --max-fps 60 -s res://tools/gd/capture.gd -- --setup
##     res://modules/world/capture/drive_ahead.gd --out <png> --frames 100000

const WORLD := "res://modules/world/scenes/world.tscn"
const FROM := 20.0
const SECONDS := 40.0
const SETTLE_SECONDS := 20.0

var _camera := Camera3D.new()
var _speed := 25.0
var _driven := 0.0
var _waited := 0.0
var _next := 0.0
var _worst_trees := INF
var _worst_ground := INF
var _voxels: VoxelWorld
var _scatter: SceneryScatter


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--speed="):
			_speed = float(arg.trim_prefix("--speed="))
	var world := await VoxelWorld.add_and_wait(self, WORLD)
	_scatter = world.get_node("Scenery")
	add_child(_camera)
	_camera.fov = 75.0
	_camera.far = 1200.0
	_camera.current = true
	_voxels = world.get_node("Terrain")
	_camera.add_child(_voxels.make_viewer())
	_drive()


func _process(delta: float) -> void:
	if _voxels == null:
		return
	if _waited < SETTLE_SECONDS:
		_waited += delta
		return
	_driven += delta * _speed
	_drive()
	if _driven / _speed < _next:
		return
	_next += 1.0
	var trees := _missing_scenery()
	var ground := _missing_ground()
	_worst_trees = minf(_worst_trees, trees)
	_worst_ground = minf(_worst_ground, ground)
	print("ahead: %3d m driven, scenery missing at %.0f m, ground at %.0f m, %d fps" % [_driven, trees, ground, Engine.get_frames_per_second()])
	if _next > SECONDS:
		print("ahead: worst at %.0f m/s: scenery %.0f m, ground %.0f m" % [_speed, _worst_trees, _worst_ground])
		get_tree().quit(0)


func _drive() -> void:
	var at := _voxels.road_point(FROM + _driven)
	var on := _voxels.road_point(FROM + _driven + 10.0)
	_camera.global_position = at + Vector3.UP * 1.6
	_camera.look_at(on + Vector3.UP * 1.6)


func _missing_scenery() -> float:
	var out := INF
	var chunks: Dictionary = _scatter.get(&"_chunks")
	var building: Dictionary = _scatter.get(&"_building")
	var points: Array[Vector3] = [_camera.global_position]
	for i in int(_scatter.call(&"_cols")) * int(_scatter.call(&"_rows")):
		if not chunks.has(i) or building.has(i):
			out = minf(out, float(_scatter.call(&"_nearest", i, points)))
	return out


func _missing_ground() -> float:
	var out := INF
	var tiles: Dictionary = _voxels.get(&"_tiles")
	var points: Array[Vector3] = [_camera.global_position]
	var wanted: Dictionary = _voxels.call(&"_tiles_near", points, 300.0)
	for key: Vector2i in wanted:
		if not tiles.has(key):
			out = minf(out, float(wanted[key]))
	return out
