extends GdUnitTestSuite
## People in the city walk round its buildings (#416): every stretch of pavement they use is
## clear, the way to any door leads there, and when shooting starts next to them they get to a
## door instead of walking into a wall.

const ENEMIES := "res://modules/enemies/enemies_module.gd"
const FLEE_SECONDS := 25.0
const PEOPLE := 10
## CivilianBrain's HIDE; the enemies module may not be there.
const HIDING := 2
const AT_THE_DOOR := 0.8

var _site: CitySite
var _paths: PavementPaths


func before_test() -> void:
	_site = auto_free(CitySite.new())
	_site.config = Data.load_json("res://modules/city/data/city.json")
	add_child(_site)
	_site.build_all()
	var ground: StaticBody3D = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	ground.add_child(shape)
	add_child(ground)
	_paths = PavementPaths.make(_site.plan, _site.global_transform)
	await get_tree().physics_frame
	await get_tree().physics_frame


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func test_no_building_or_thing_stands_on_the_way() -> void:
	var space := _site.get_world_3d().direct_space_state
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.3
	capsule.height = 1.4
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = capsule
	query.collision_mask = PhysicsLayers.SOLID
	# They stop before they reach the spot at a door itself, beside its steps.
	var doors: Array[Vector3] = []
	for b: Dictionary in _site.plan["buildings"]:
		for d: Vector2 in b["doors"]:
			doors.append(_site.global_transform * Vector3(d.x, CitySite.KERB, d.y))
	var legs := _paths.legs()
	assert_int(legs.size()).is_greater(200)
	for leg: Array in legs:
		var from: Vector3 = leg[0]
		var to: Vector3 = leg[1]
		for step in ceili(from.distance_to(to) / 0.25):
			query.transform = Transform3D(Basis.IDENTITY, from.move_toward(to, step * 0.25) + Vector3.UP * 1.25)
			for hit in space.intersect_shape(query, 4):
				var by_a_door := doors.any(func(door: Vector3) -> bool: return _flat(door, query.transform.origin) < AT_THE_DOOR)
				if not by_a_door:
					fail("%s stands on the way at %s" % [hit["collider"], query.transform.origin])
					return


func test_there_is_a_way_to_every_door_from_anywhere() -> void:
	var from := _site.global_transform * Vector3((_site.plan["blocks"][0] as Rect2).position.x + 1.5, 0.15, (_site.plan["blocks"][0] as Rect2).position.y + 1.5)
	for b: Dictionary in _site.plan["buildings"]:
		for d: Vector2 in b["doors"]:
			var door := _site.global_transform * Vector3(d.x, CitySite.KERB, d.y)
			assert_float(_paths.off_the_way(door)).override_failure_message("the door at %s is on no way" % door).is_less(0.5)
			var way := _paths.route(from, door)
			var at := from
			for next in way:
				assert_float(at.distance_to(next)).override_failure_message("a leap of %.1f m on the way to %s" % [at.distance_to(next), door]).is_less(20.0)
				at = next


func test_people_stroll_round_their_own_door() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var home := _site.global_transform * Vector3((_site.plan["buildings"][0]["door_out"] as Vector2).x, CitySite.KERB, (_site.plan["buildings"][0]["door_out"] as Vector2).y)
	var at := _paths.spot_near(home, rng, 12.0)
	for i in 40:
		var next := _paths.stroll_goal(at, home, rng, 12.0, 40.0)
		assert_float(next.distance_to(home)).is_less(41.0)
		at = next


func test_nobody_starts_inside_someone_else() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for b: Dictionary in _site.plan["buildings"]:
		var door := _site.global_transform * Vector3((b["door_out"] as Vector2).x, CitySite.KERB, (b["door_out"] as Vector2).y)
		var taken: Array[Vector3] = []
		for i in 3:
			var spot := _paths.spot_near(door, rng, 12.0, taken)
			for other in taken:
				assert_float(spot.distance_to(other)).is_greater(0.8)
			taken.append(spot)


func test_everyone_near_a_shot_reaches_a_door_or_crouches() -> void:
	if not ResourceLoader.exists(ENEMIES):
		return
	var enemies: Node = auto_free((load(ENEMIES) as GDScript).new())
	add_child(enemies)
	(enemies.get("config")["civilians"] as Dictionary)["freeze_share"] = 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var middle := _site.global_transform * Vector3((_site.plan["blocks"][1] as Rect2).end.x - 6.0, 0.15, (_site.plan["blocks"][1] as Rect2).position.y + 6.0)
	var refuges: Array = []
	for b: Dictionary in _site.plan["buildings"]:
		var d: Vector2 = b["door_out"]
		var door := _site.global_transform * Vector3(d.x, CitySite.KERB, d.y)
		if door.distance_to(middle) < 45.0:
			refuges.append(door)
	assert_int(refuges.size()).is_greater(2)
	var people: Array[PlayerController] = []
	var taken: Array[Vector3] = []
	for i in PEOPLE:
		var spot := _paths.spot_near(middle, rng, 25.0, taken)
		taken.append(spot)
		people.append(enemies.call(&"server_spawn_civilian", spot, 0.0, refuges, _paths))
	for i in 60:
		await get_tree().physics_frame
	EventBus.publish(&"weapon.fired", {"from": middle})
	var hidden := 0
	for tick in int(FLEE_SECONDS * 60.0):
		await get_tree().physics_frame
		hidden = people.filter(func(p: PlayerController) -> bool: return p.get_node("Brain").get("state") == HIDING).size()
		if hidden == PEOPLE:
			break
	assert_int(hidden).is_equal(PEOPLE)
	var gave_up := 0
	for person in people:
		gave_up += int(person.get_node("Brain").get("gave_up"))
		assert_bool(refuges.any(func(door: Vector3) -> bool: return _flat(door, person.global_position) < 2.5)).override_failure_message("%s stopped at %s, at no door" % [person.name, person.global_position]).is_true()
	assert_int(gave_up).is_less_equal(1)
