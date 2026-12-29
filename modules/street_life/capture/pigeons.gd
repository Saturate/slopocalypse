extends Node3D
## Capture setup (`--frames 540 --sheet 9`): a flock on open ground, the same flock going up in
## four pictures, birds on a roof ridge, smoke over the roofs, and litter down a street twice.
## Needs the city.

const WORLD := "res://modules/world/scenes/world.tscn"
const CITY := "res://modules/city/city_module.gd"
const MODULE := "res://modules/street_life/street_life_module.gd"
const SHOT := 60
const SETTLE := 6

var _camera := Camera3D.new()
var _ticks := 0
var _city: Node
var _site: Node3D
var _life: Node
var _spots: Dictionary = {}
var _flock := 0


func _ready() -> void:
	var world := await VoxelWorld.add_and_wait(self, WORLD)
	var terrain := world.get_node("Terrain") as VoxelWorld
	_life = (load(MODULE) as GDScript).new()
	add_child(_life)
	EventBus.subscribe(&"city.life_spots", func(p: Dictionary) -> void: _spots = p)
	_city = (load(CITY) as GDScript).new()
	add_child(_city)
	_city.call(&"_on_world_ready", {})
	_site = _city.get(&"site")
	_site.call(&"build_all")
	_camera.fov = 65.0
	_camera.far = 800.0
	add_child(_camera)
	_camera.current = true
	_camera.global_position = _site.global_position + Vector3.UP * 30.0
	_camera.add_child(terrain.make_viewer())
	(world.get_node("Scenery") as SceneryScatter).update_around([_site.global_position], INF)
	terrain.update_around([_site.global_position], INF)


func _process(_delta: float) -> void:
	if _spots.is_empty() or int(_site.call(&"pending")) > 0:
		return
	_ticks += 1
	if _ticks % SHOT == SETTLE:
		_shot(_ticks / SHOT)


func _shot(i: int) -> void:
	var flocks: Array = (_life.get(&"flocks") as Flocks).flocks
	match i:
		0:
			for k in flocks.size():
				var perch: Dictionary = flocks[k]["perch"]
				if (perch["from"] as Vector3).distance_to(_site.global_position) < (flocks[_flock]["perch"]["from"] as Vector3).distance_to(_site.global_position):
					_flock = k
			var at: Vector3 = flocks[_flock]["perch"]["from"]
			_camera.global_position = at + _clear_side(at) * 4.8 + Vector3.UP * 1.5
			_camera.look_at(at)
		1:
			var at: Vector3 = flocks[_flock]["perch"]["from"]
			_life.call(&"server_send_up", _flock)
			_camera.global_position = at + _clear_side(at) * 9.0 + Vector3.UP * 1.7
			_camera.look_at(at + Vector3.UP * 4.0)
		2:
			_camera.look_at((_life.get(&"pigeons") as PigeonView).bird_at(_flock, 0))
		3, 4:
			_camera.look_at((_life.get(&"pigeons") as PigeonView).bird_at(_flock, 0))
		5:
			var ridge: Dictionary = _spots["ridges"][0]
			(_life.get(&"pigeons") as PigeonView).settle({"flock": 90, "to": {"from": ridge["from"], "to": ridge["to"], "reach": 0.0}, "birds": 11, "seed": 3})
			var along := ((ridge["to"] as Vector3) - (ridge["from"] as Vector3)).normalized()
			var bird := (_life.get(&"pigeons") as PigeonView).bird_at(90, 5)
			_camera.global_position = bird + along.cross(Vector3.UP) * 3.6 + along * 1.5 + Vector3.UP * 0.9
			_camera.look_at(bird)
		6:
			var tops: Array = (_spots["chimneys"] as Array).filter(func(at: Vector3) -> bool: return ChimneySmoke.is_lit(at, 0.22))
			_camera.global_position = (tops[0] as Vector3) + Vector3(13.0, 5.0, 15.0)
			_camera.look_at((tops[0] as Vector3) + Vector3(3.0, 1.0, 0.0))
		7, 8:
			var street: Dictionary = (_spots["streets"] as Array)[2]
			var where: Transform3D = street["where"]
			_camera.global_position = where * Vector3(1.5, 1.7, -20.0)
			_camera.look_at(where * Vector3(-0.5, 0.0, -6.0))


## A direction from `at` with nothing in the way of a camera ten metres off.
func _clear_side(at: Vector3) -> Vector3:
	for i in 16:
		var side := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 16.0)
		var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.8, at + side * 10.0 + Vector3.UP * 1.7)
		if get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
			return side
	return Vector3.FORWARD
