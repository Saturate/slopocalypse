extends GdUnitTestSuite
## The module in a city: the server's flocks come from the city's own open ground and roofs, go
## up when somebody runs at them, and a machine with a screen shows the same birds as another.

const MODULE := "res://modules/street_life/street_life_module.gd"

var _heard: Array[Dictionary] = []


func _hear(p: Dictionary) -> void:
	_heard.append(p)


func before_test() -> void:
	_heard.clear()
	EventBus.subscribe(&"street_life.flew", _hear)


func after_test() -> void:
	EventBus.unsubscribe(&"street_life.flew", _hear)


func _spots() -> Dictionary:
	return {"open": [{"at": Vector3.ZERO, "reach": 2.0}, {"at": Vector3(40, 0, 0), "reach": 2.0}, {"at": Vector3(0, 0, 40), "reach": 2.0}], "ridges": [], "chimneys": [Vector3(5, 15, 5)], "streets": []}


func _module() -> Node:
	var module: Node = auto_free((load(MODULE) as GDScript).new())
	add_child(module)
	(module.get("config")["flocks"] as Dictionary)["count"] = 1.0
	EventBus.publish(&"city.life_spots", _spots())
	return module


func _runner(at: Vector3, speed: float) -> void:
	var body: CharacterBody3D = auto_free(CharacterBody3D.new())
	body.add_to_group(&"players")
	add_child(body)
	body.global_position = at
	body.velocity = Vector3(speed, 0, 0)


func test_the_server_has_flocks_and_nothing_to_draw() -> void:
	var module := _module()
	assert_int((module.get("flocks") as Flocks).flocks.size()).is_equal(1)
	assert_int(module.get_child_count()).is_equal(0)


func test_a_flock_goes_up_for_a_runner_and_not_for_someone_standing_there() -> void:
	var module := _module()
	var at: Vector3 = (module.get("flocks") as Flocks).flocks[0]["perch"]["from"]
	_runner(at + Vector3(0, 0, 7.5), 0.0)
	for i in 40:
		await get_tree().physics_frame
	assert_array(_heard).is_empty()
	_runner(at + Vector3(0, 0, 8.0), 6.0)
	for i in 40:
		await get_tree().physics_frame
	assert_int(_heard.size()).is_equal(1)
	assert_vector(_heard[0]["from"]["from"]).is_equal(at)


func test_nobody_sits_in_a_car_left_behind() -> void:
	var module := _module()
	var at: Vector3 = (module.get("flocks") as Flocks).flocks[0]["perch"]["from"]
	_runner(at + Vector3(0, 0, 2.0), 6.0)
	get_tree().get_nodes_in_group(&"players")[-1].process_mode = Node.PROCESS_MODE_DISABLED
	for i in 40:
		await get_tree().physics_frame
	assert_array(_heard).is_empty()


func test_a_flight_goes_over_a_house_in_the_way() -> void:
	var module := _module()
	var house: StaticBody3D = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(10, 25, 60)
	shape.shape = box
	shape.position = Vector3(20, 12.5, 0)
	house.add_child(shape)
	add_child(house)
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_float(module.call(&"_clears", Vector3.ZERO, Vector3(40, 0, 0))).is_greater(25.0)
	assert_float(module.call(&"_clears", Vector3(-40, 0, 0), Vector3.ZERO)).is_equal(float(module.get("config")["flocks"]["height"]))


func test_a_flock_leaves_when_its_place_is_gone() -> void:
	var module := _module()
	var at: Vector3 = (module.get("flocks") as Flocks).flocks[0]["perch"]["from"]
	var spots := _spots()
	spots["open"] = (spots["open"] as Array).filter(func(spot: Dictionary) -> bool: return spot["at"] != at)
	EventBus.publish(&"city.life_spots", spots)
	assert_int(_heard.size()).is_equal(1)
	assert_vector(_heard[0]["from"]["from"]).is_equal(at)


func test_a_shot_sends_them_up() -> void:
	_module()
	EventBus.publish(&"weapon.fired", {"from": Vector3(20, 1, 20), "to": Vector3.ZERO})
	assert_int(_heard.size()).is_equal(1)


func test_two_screens_show_the_same_birds() -> void:
	var one := _view()
	var other := _view()
	var flight := {"flock": 2, "from": {"from": Vector3.ZERO, "to": Vector3.ZERO, "reach": 2.0}, "to": {"from": Vector3(30, 12, 0), "to": Vector3(44, 12, 0), "reach": 0.0}, "over": 14.0, "birds": 8, "seed": 77}
	one.settle({"flock": 2, "to": flight["from"], "birds": 8, "seed": 5})
	one.fly(flight)
	# The other joined later, and was told only where they sit.
	other.settle(flight)
	for i in 5:
		await get_tree().process_frame
	one._process(float(one.config["flight_seconds"]))
	assert_int(one.shown().x).is_equal(8)
	assert_int(one.shown().y).is_equal(0)
	for i in 8:
		assert_vector(one.bird_at(2, i)).is_equal_approx(other.bird_at(2, i), Vector3.ONE * 0.001)
		assert_float(one.bird_at(2, i).y).is_equal_approx(12.0, 0.001)
		assert_float(one.bird_at(2, i).x).is_between(29.9, 44.1)


func test_birds_in_the_air_go_over_the_roofs_and_start_and_end_on_their_spots() -> void:
	var view := _view()
	var ground := {"from": Vector3.ZERO, "to": Vector3.ZERO, "reach": 2.0}
	view.settle({"flock": 0, "to": ground, "birds": 6, "seed": 5})
	view.fly({"flock": 0, "from": ground, "to": {"from": Vector3(50, 0, 0), "to": Vector3(50, 0, 0), "reach": 2.0}, "over": 14.0, "birds": 6, "seed": 6})
	var highest := 0.0
	var before := view.bird_at(0, 0)
	for i in 200:
		view._process(float(view.config["flight_seconds"]) / 200.0)
		assert_float(before.distance_to(view.bird_at(0, 0))).is_less(2.0)
		before = view.bird_at(0, 0)
		highest = maxf(highest, before.y)
	assert_float(highest).is_greater(12.0)
	assert_float(before.distance_to(Vector3(50, 0, 0))).is_less(2.2)


func _view() -> PigeonView:
	var view: PigeonView = auto_free(PigeonView.new())
	view.config = (Data.load_json("res://modules/street_life/data/street_life.json") as Dictionary)["flocks"]
	if get_viewport().get_camera_3d() == null:
		var camera: Camera3D = auto_free(Camera3D.new())
		add_child(camera)
		camera.current = true
	add_child(view)
	return view
