extends Node3D
## Capture setup: the pictures behind the loading screen, one a run at 1920x1080 (#612).
## `--scene=` street, road, camp, harbour, woods or fight:
##   node tools/capture.ts --setup res://modules/loading/capture/pictures.gd
##     --out modules/loading/pictures/street.png --frames 260 -- --scene=street
## The bottom third is kept quiet: the screen's text sits there.

const SIZE := Vector2i(1920, 1080)
const WORLD := "res://modules/world/scenes/world.tscn"
const PLAYER := "res://modules/player/scenes/player.tscn"
const CAR := "res://modules/car/scenes/box_car.tscn"
const M := "res://modules/%s/%s_module.gd"
const HOURS := {"street": 19.2, "road": 18.3, "camp": 19.5, "harbour": 7.2, "woods": 17.6, "fight": 18.4}
## How far round the camp the woods are looked for, metres.
const WOODS_REACH := 700.0
## Physics ticks (two a captured frame) at which the fight opens fire and the blast goes off,
## counted so both are at their best in frame 260.
const FIRE_FROM := 450
const BLAST_AT := 500

var _scene := "street"
var _world: Node3D
var _terrain: VoxelWorld
var _camera := Camera3D.new()
var _clock: DayClock
var _lighting := DayLighting.new()
var _shooters: Array[PlayerController] = []
var _ticks := 0
var _blast := Vector3.INF


## Stands in for the day and night module the glowsticks ask whether it is night.
func clock() -> DayClock:
	return _clock


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--scene="):
			_scene = arg.trim_prefix("--scene=")
	get_tree().root.size = SIZE
	add_to_group(&"daytime_api")
	_world = await VoxelWorld.add_and_wait(self, WORLD)
	_terrain = _world.get_node("Terrain")
	_clock = DayClock.from_data()
	add_child(_lighting)
	_lighting.attach(_world.get_node("Sun") as DirectionalLight3D, (_world.get_node("Environment") as WorldEnvironment).environment)
	_clock.set_hour(float(HOURS[_scene]))
	_lighting.apply(_clock)
	_camera.fov = 60.0
	_camera.far = 1500.0
	add_child(_camera)
	_camera.current = true
	_camera.add_child(_terrain.make_viewer())
	call("_%s" % _scene)
	EventBus.publish(&"daytime.hour", {"hour": _clock.hour, "daylight": _clock.daylight()})


func _physics_process(_delta: float) -> void:
	_ticks += 1
	for body in _shooters:
		body.intent().fire = _ticks > FIRE_FROM
	if _blast != Vector3.INF and _ticks == BLAST_AT:
		EventBus.publish(&"explosion", {"position": _blast, "radius": 4.0, "source": null})


func _module(id: String) -> Node:
	var node: Node = (load(M % [id, id]) as GDScript).new()
	add_child(node)
	return node


func _look(from: Vector3, to: Vector3) -> void:
	_camera.global_position = from
	_camera.look_at(to)
	_terrain.update_around([from, to], INF)
	(_world.get_node("Scenery") as SceneryScatter).update_around([from, to], INF)


func _ground(at: Vector3, above := 0.0) -> Vector3:
	return Vector3(at.x, _terrain.ground_height(at.x, at.z) + above, at.z)


## Flat, toward where the sun stands.
func _sunward() -> Vector3:
	var way := (_world.get_node("Sun") as Node3D).global_basis.z
	return Vector3(way.x, 0.0, way.z).normalized()


func _car(at: Vector3, facing: Vector3) -> Node3D:
	var car: Node3D = (load(CAR) as PackedScene).instantiate()
	add_child(car)
	# Its nose is +Z.
	car.global_transform = Transform3D(Basis.looking_at(-facing, Vector3.UP), at)
	return car


func _person(peer: int, at: Vector3, facing: Vector3) -> PlayerController:
	var p: PlayerController = (load(PLAYER) as PackedScene).instantiate()
	p.name = "Player%d" % peer
	p.set_meta(&"peer_id", peer)
	p.add_to_group(&"players")
	add_child(p)
	p.global_transform = Transform3D(Basis.looking_at(Vector3(facing.x, 0.0, facing.z), Vector3.UP), at)
	EventBus.publish(&"player.spawned", {"player": p, "local": false})
	var animator := PlayerBodyAnimator.new()
	animator.player = p
	p.add_child(animator)
	return p


func _street() -> void:
	_module("lights")
	var city := _module("city")
	city.call(&"_on_world_ready", {})
	var site: CitySite = city.get(&"site")
	site.build_all()
	var street: Rect2 = (site.plan["streets"] as Array)[2]
	var x := street.get_center().x
	var z := street.position.y + 8.0
	_look(site.global_transform * Vector3(x - 2.5, 1.5, z), site.global_transform * Vector3(x + 1.0, 4.2, z + 40.0))
	_car(site.global_transform * Vector3(x - 2.4, 0.6, z + 13.0), site.global_basis * Vector3(0.35, 0.0, -1.0))
	var weather := _module("weather")
	weather.call(&"_on_world_ready", {})
	weather.set_process(false)
	weather.call(&"server_set_weather", "dry")
	weather.call(&"server_set_wetness", 0.8)


func _road() -> void:
	# The stretch of highway that runs most toward the low sun.
	var sun := _sunward()
	var best := 0.0
	var score := -INF
	for m in range(60, 900, 20):
		var way := (_terrain.road_point(m + 30.0) - _terrain.road_point(m)).normalized()
		if absf(way.dot(sun)) > score:
			score = absf(way.dot(sun))
			best = m
	var at := _terrain.road_point(best)
	var way := (_terrain.road_point(best + 5.0) - at).normalized()
	if way.dot(sun) < 0.0:
		way = -way
	var side := way.cross(Vector3.UP)
	_car(at + side * 1.2 + Vector3.UP * 0.7, -way)
	_look(_ground(at - way * 8.5 - side * 3.2, 1.3), at + way * 6.0 + side * 0.6 + Vector3.UP * 2.0)


func _camp() -> void:
	var layout: CampLayout = _world.get("camp")
	for id: String in ["weapons", "inventory", "glowsticks", "lights", "camp", "missions", "trader", "car"]:
		_module(id)
	EventBus.publish(&"world.ready", {"spawn": VoxelWorld.spawn_of(_world, Vector3.UP), "camp": layout, "car": (_world.get_node("CarSpawn") as Node3D).global_transform, "forward": Vector3.FORWARD})
	var eye := layout.point(Vector2(-2.2, 2.6)) + Vector3.UP * 1.5
	var target := layout.point(Vector2(5.0, -10.0)) + Vector3.UP * 2.3
	_look(eye, target)
	var people := [[2, Vector2(-2.6, -4.6), Vector2(12.0, 1.0)], [3, Vector2(-0.9, -5.6), Vector2(12.0, -5.0)]]
	for who: Array in people:
		var at := layout.point(who[1]) + Vector3.UP * 0.1
		_person(who[0], at, layout.point(who[2]) - at)
	var inventory := get_children().filter(func(n: Node) -> bool: return n.has_method(&"server_give"))[0] as Node
	var sticks := get_children().filter(func(n: Node) -> bool: return n.has_method(&"server_crack"))[0] as Node
	for who: Array in people:
		inventory.call(&"server_give", who[0], GlowstickRules.ITEM)
		# On the ground at their feet: worn, two together drown the people in blue.
		sticks.call(&"server_crack", who[0])
		sticks.call(&"server_drop", who[0])
	# The lamp the picture is lit by, off to the side.
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.72, 0.42)
	lamp.light_energy = 3.0
	lamp.omni_range = 14.0
	lamp.shadow_enabled = true
	add_child(lamp)
	lamp.global_position = layout.point(Vector2(3.5, -2.0)) + Vector3.UP * 3.2


func _harbour() -> void:
	var harbour := (_terrain.heights as MapShape).harbour()
	var module := _module("harbour")
	EventBus.publish(&"world.ready", {"harbour": harbour})
	var line := HarbourPlan.jetty_line(harbour, _terrain.ground_height, module.get(&"config"))
	var start: Vector3 = line["start"]
	var out: Vector3 = line["facing"]
	var right := out.cross(Vector3.UP)
	_look(_ground(start - out * 4.0 - right * 9.0, 2.2), start + out * float(line["length"]) * 0.8 + right * 1.0 + Vector3.UP * 2.6)


func _woods() -> void:
	var land := (_terrain.heights as MapShape).land
	var biomes := (_terrain.heights as MapShape).biomes()
	var home := _terrain.home
	var at := home
	var most := -INF
	for x in range(-14, 15):
		for z in range(-14, 15):
			var p := home + Vector3(x, 0.0, z) * WOODS_REACH / 14.0
			if p.distance_to(home) < 120.0 or not land.bounds().has_point(Vector2(p.x, p.z)) or land.is_sea(p.x, p.z) or _terrain.near_road(p, 25.0, 0.0):
				continue
			var trees := biomes.forest(p.x, p.z) - biomes.rock(p.x, p.z)
			if trees > most:
				most = trees
				at = p
	_module("weapons")
	_module("factions")
	var enemies := _module("enemies")
	var sun := _sunward()
	var side := sun.cross(Vector3.UP)
	_look(_ground(at - sun * 9.0, 1.4), _ground(at + sun * 10.0, 3.0))
	for spot: Vector2 in [Vector2(-0.6, 2.4), Vector2(2.0, 3.4), Vector2(3.9, 0.0)]:
		var guard: Node = enemies.call(&"server_spawn_guard", _ground(at + side * spot.x + sun * spot.y, 0.1), atan2(sun.x, sun.z) + spot.x * 0.12, [], "militia")
		(guard.get_node("Brain") as Node).process_mode = Node.PROCESS_MODE_DISABLED


func _fight() -> void:
	_module("weapons")
	_module("smoke")
	add_child(ExplosionEffects.new())
	var sun := _sunward()
	var side := sun.cross(Vector3.UP)
	var at := VoxelWorld.spawn_of(_world, Vector3(0.0, 0.0, 0.0)) - sun * 60.0
	_look(_ground(at - sun * 4.4 - side * 1.9, 1.7), _ground(at + sun * 14.0 + side * 1.0, 2.0))
	_shooters.append(_person(2, _ground(at, 0.1), sun))
	_shooters.append(_person(3, _ground(at + side * 3.4 + sun * 0.8, 0.1), sun))
	for body in _shooters:
		body.intent().aim = true
	_blast = _ground(at + sun * 24.0 - side * 5.0, 0.3)
	for i in 3:
		var wall := MeshInstance3D.new()
		wall.mesh = VoxGenerator.to_mesh(VoxWall.new().build({"seed": i + 4}))
		add_child(wall)
		wall.global_transform = Transform3D(Basis.looking_at(sun, Vector3.UP), _ground(at + sun * 1.3 + side * (float(i) * 3.1 - 1.0), -1.75))
