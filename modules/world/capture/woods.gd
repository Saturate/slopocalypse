extends Node3D
## Capture setup for reviewing trees in the game's own light: inside the densest woods near the
## road, along their edge, up into the crowns, from high above to the far edge, walking towards
## a far tree as it turns into a near one, and a felled tree. `--frames 480 --sheet 8`.

const WORLD := "res://modules/world/scenes/world.tscn"
const SHOT := 60
const HOUR := 10.5

var _camera := Camera3D.new()
var _ticks := 0
var _terrain: VoxelWorld
var _scenery: SceneryScatter
var _woods := Vector3.ZERO
var _tree := Vector2i(-1, -1)


func _ready() -> void:
	var world := await VoxelWorld.add_and_wait(self, WORLD)
	_terrain = world.get_node("Terrain")
	_scenery = world.get_node("Scenery")
	var clock := DayClock.from_data()
	clock.set_hour(HOUR)
	var lighting := DayLighting.new()
	add_child(lighting)
	lighting.attach(world.get_node("Sun") as DirectionalLight3D, (world.get_node("Environment") as WorldEnvironment).environment)
	_camera.fov = 75.0
	_camera.far = 900.0
	add_child(_camera)
	_camera.current = true
	lighting.apply(clock)
	_camera.add_child(_terrain.make_viewer())
	_scenery.update_around([_terrain.road_point(200.0)], INF)
	var most := 0
	for i: int in _scenery.loaded_chunks():
		if _scenery.tree_count(i) > most:
			most = _scenery.tree_count(i)
			_tree = Vector2i(i, most / 2)
	_woods = _scenery.tree_position(_tree)
	_scenery.update_around([_woods], INF)
	_terrain.update_around([_woods], INF)
	_shot(0)


func _process(_delta: float) -> void:
	if _woods == Vector3.ZERO:
		return
	_ticks += 1
	# Halfway between pictures, so the grass has grown where the camera went.
	if _ticks > SHOT and _ticks % SHOT == SHOT / 2:
		_shot(_ticks / SHOT)


func _eye(x: float, z: float, up: float = 1.7) -> Vector3:
	var at := _woods + Vector3(x, 0.0, z)
	return Vector3(at.x, _terrain.ground_height(at.x, at.z) + up, at.z)


func _shot(n: int) -> void:
	match n % 8:
		0:
			_see(_eye(5.0, 6.0), _eye(-20.0, -14.0, 3.0))
		1:
			_see(_eye(-4.0, 9.0), _eye(18.0, -16.0, 4.0))
		2:
			_see(_eye(2.5, 3.0), _eye(-3.0, -5.0, 9.0))
		3:
			_see(_eye(60.0, 60.0, 2.0), _eye(0.0, 0.0, 5.0))
		4:
			_see(_eye(30.0, 40.0, 70.0), _eye(-50.0, -55.0, 0.0))
		5:
			_see(_eye(-70.0, 30.0, 14.0), _eye(60.0, -60.0, 2.0))
		6:
			_scenery.fell_tree(_tree, Vector3(1.0, 0.0, -0.4), 1.1)
			_see(_eye(8.0, 12.0, 3.2), _eye(5.0, -2.0, 0.8))
		7:
			_see(_eye(-1.2, 2.8), _eye(0.7, -0.1, 0.8))


func _see(at: Vector3, target: Vector3) -> void:
	_camera.global_position = at
	_camera.look_at(target)
