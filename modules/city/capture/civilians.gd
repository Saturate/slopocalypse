extends Node3D
## Capture setup (--frames 1100 --sheet 9): people walking a junction's pavements and zebra
## crossings (#416), and in the last three pictures running for the doors as shots ring out.

const WORLD := "res://modules/world/scenes/world.tscn"
const CITY := "res://modules/city/city_module.gd"
const MODULES := ["res://modules/weapons/weapons_module.gd", "res://modules/inventory/inventory_module.gd", "res://modules/enemies/enemies_module.gd"]

const SHOTS_AT := 760
const PEOPLE := 16

var _camera := Camera3D.new()
var _city: Node
var _site: CitySite
var _ticks := 0


func _ready() -> void:
	var world := await VoxelWorld.add_and_wait(self, WORLD)
	var terrain := world.get_node("Terrain") as VoxelWorld
	for path: String in MODULES:
		add_child((load(path) as GDScript).new())
	_city = (load(CITY) as GDScript).new()
	add_child(_city)
	_city.call(&"_on_world_ready", {})
	_site = _city.get(&"site")
	_camera.fov = 70.0
	_camera.far = 600.0
	add_child(_camera)
	_camera.current = true
	_camera.position = Vector3(0.0, 40.0, 0.0)
	_camera.add_child(terrain.make_viewer())
	(world.get_node("Scenery") as SceneryScatter).update_around([_site.global_position], INF)
	terrain.update_around([_site.global_position], INF)


## A corner seen from just above head height.
func _physics_process(_delta: float) -> void:
	if _site == null or _site.pending() > 0:
		return
	_ticks += 1
	var people := _city.get(&"civilians") as CityCivilians
	var street: Rect2 = (_site.plan["streets"] as Array)[2]
	var corner := Vector2(street.position.x, 0.0)
	var nearest := INF
	for crossing: Rect2 in _site.plan["crossings"]:
		if crossing.get_center().distance_to(street.get_center()) < nearest:
			nearest = crossing.get_center().distance_to(street.get_center())
			corner = crossing.get_center()
	var middle := _site.global_transform * Vector3(corner.x, 0.0, corner.y)
	if _ticks == 2:
		# Nobody walks about, or stays, where there is no player.
		var watcher := Node3D.new()
		watcher.add_to_group(&"players")
		add_child(watcher)
		watcher.global_position = middle
		_gather(people, middle)
	_camera.global_position = middle + _site.global_basis * Vector3(4.5, 3.4, 12.5)
	_camera.look_at(middle + _site.global_basis * Vector3(-4.0, 0.0, -4.0))
	if _ticks == SHOTS_AT:
		EventBus.publish(&"weapon.fired", {"from": middle + Vector3.UP, "to": middle, "damage": 0.0})


## A busier corner than the game has: everyone lives at it and stays round it.
func _gather(people: CityCivilians, middle: Vector3) -> void:
	people.config["max_alive"] = 0
	var enemies := get_tree().get_first_node_in_group(&"enemies_api")
	(enemies.get(&"config")["civilians"] as Dictionary)["stroll_distance"] = [9.0, 17.0]
	people.paths = PavementPaths.make(_site.plan, _site.global_transform)
	var doors: Array = []
	for b: Dictionary in _site.plan["buildings"]:
		if people.door_of(b).distance_to(middle) < 45.0:
			doors.append(people.door_of(b))
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	var taken: Array[Vector3] = []
	for i in PEOPLE:
		var spot := people.paths.spot_near(middle, rng, 16.0, taken)
		taken.append(spot)
		var person: PlayerController = enemies.call(&"server_spawn_civilian", spot, rng.randf() * TAU, doors, people.paths)
		(person.get_node(^"Brain") as CivilianBrain).home = middle
