extends GdUnitTestSuite
## The server sets how wet the ground is; roofs keep it dry; reflections come and go with it.

const MODULE := "res://modules/weather/weather_module.gd"

var _env: WorldEnvironment


func after_test() -> void:
	Settings.set_value("wet_reflections", true)


func _module() -> Node:
	_env = auto_free(WorldEnvironment.new())
	_env.environment = Environment.new()
	_env.add_to_group(&"world_environment")
	add_child(_env)
	var module: Node = auto_free((load(MODULE) as GDScript).new())
	add_child(module)
	EventBus.publish(&"world.ready", {})
	return module


func _box(node: CollisionObject3D, at: Vector3, size: Vector3) -> void:
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = size
	node.add_child(shape)
	add_child(node)
	node.global_position = at


func test_the_data_is_valid() -> void:
	var module := _module()
	assert_object(module.call(&"clock")).is_not_null()


func test_wetness_is_kept_between_dry_and_soaked() -> void:
	var module := _module()
	module.call(&"server_set_wetness", 3.0)
	assert_float((module.call(&"clock") as WeatherClock).wetness).is_equal(1.0)
	module.call(&"server_set_wetness", -1.0)
	assert_float((module.call(&"clock") as WeatherClock).wetness).is_equal(0.0)


func test_reflections_are_on_only_while_the_ground_is_wet_and_wanted() -> void:
	var module := _module()
	assert_bool(_env.environment.ssr_enabled).is_false()
	module.call(&"server_set_wetness", 0.6)
	assert_bool(_env.environment.ssr_enabled).is_true()
	Settings.set_value("wet_reflections", false)
	assert_bool(_env.environment.ssr_enabled).is_false()
	Settings.set_value("wet_reflections", true)
	assert_bool(_env.environment.ssr_enabled).is_true()
	module.call(&"server_set_wetness", 0.0)
	assert_bool(_env.environment.ssr_enabled).is_false()


func test_an_unknown_weather_is_refused() -> void:
	var module := _module()
	module.call(&"server_set_weather", "heavy_rain")
	module.call(&"server_set_weather", "frogs")
	assert_str((module.call(&"clock") as WeatherClock).kind).is_equal("heavy_rain")


func test_others_on_this_machine_hear_the_weather() -> void:
	var module := _module()
	var heard := []
	var listen := func(p: Dictionary) -> void: heard.append(p)
	EventBus.subscribe(&"weather.changed", listen)
	module.call(&"server_set_weather", "heavy_rain")
	module.call(&"_process_tick", 0.25)
	EventBus.unsubscribe(&"weather.changed", listen)
	assert_int(heard.size()).is_greater(0)
	assert_float(heard[-1]["cloud"]).is_equal(1.0)
	assert_float(heard[-1]["rain"]).is_equal(1.0)
	assert_float(heard[-1]["open"]).is_equal(1.0)


func test_a_roof_is_seen_and_people_and_cars_are_not() -> void:
	var watch: RoofWatch = auto_free(RoofWatch.new())
	watch.config = {"size": 16.0, "cell": 0.5, "rays_per_tick": 32.0, "above": 40.0, "below": 20.0, "uploads_per_second": 5.0}
	add_child(watch)
	watch.set_physics_process(false)
	_box(auto_free(StaticBody3D.new()), Vector3(-4.0, 3.0, 0.0), Vector3(4.0, 0.2, 4.0))
	_box(auto_free(CharacterBody3D.new()), Vector3(4.0, 1.0, 0.0), Vector3(2.0, 2.0, 2.0))
	var car := RigidBody3D.new()
	car.freeze = true
	_box(auto_free(car), Vector3(4.0, 1.0, 5.0), Vector3(2.0, 2.0, 2.0))
	await get_tree().physics_frame
	await get_tree().physics_frame
	watch.look(Vector3(0.0, 1.7, 0.0), watch.cover.heights.size())
	assert_float(watch.cover.height_over(Vector2(-4.0, 0.0))).is_equal_approx(3.1, 0.01)
	assert_float(watch.cover.height_over(Vector2(4.0, 0.0))).is_equal(SkyCover.OPEN)
	assert_float(watch.cover.height_over(Vector2(4.0, 5.0))).is_equal(SkyCover.OPEN)
	assert_float(watch.cover.height_over(Vector2(0.0, -5.0))).is_equal(SkyCover.OPEN)


func test_data_that_cannot_work_is_refused() -> void:
	var path := "user://weather_test.json"
	var data: Dictionary = (load(MODULE) as GDScript).call(&"read_config", "res://modules/weather/data/weather.json").duplicate(true)
	for spoil: Callable in [
		func(d: Dictionary) -> void: d["cover"]["cell"] = 0.0,
		func(d: Dictionary) -> void: d["pace"]["dry_seconds"] = 0.0,
		func(d: Dictionary) -> void: d["start_kind"] = "frogs",
		func(d: Dictionary) -> void: d["kinds"]["dry"]["next"] = {"frogs": 1.0},
		func(d: Dictionary) -> void: d["kinds"]["dry"]["next"] = {},
		func(d: Dictionary) -> void: d["kinds"]["dry"]["minutes"] = [5.0, 1.0],
		func(d: Dictionary) -> void: d["rain"]["box"] = [1.0],
		func(d: Dictionary) -> void: d["kinds"]["heavy_rain"]["rain"] = 2.0,
		func(d: Dictionary) -> void: d["kinds"]["heavy_rain"]["cloud"] = 0.1,
	]:
		var bad := data.duplicate(true)
		spoil.call(bad)
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string(JSON.stringify(bad))
		file.close()
		Log.begin_capture()
		assert_dict((load(MODULE) as GDScript).call(&"read_config", path)).is_empty()
		Log.end_capture()
	DirAccess.remove_absolute(path)


func test_dry_roads_are_lit_like_other_voxel_models() -> void:
	assert_str(WetGround.material().shader.code).contains("render_mode diffuse_burley;")
	assert_str(WetGround.material().shader.code).contains("dry_roughness : hint_range(0.0, 1.0) = 0.92;")
	assert_float(VoxGenerator.material().roughness).is_equal_approx(0.92, 0.001)
	assert_int(VoxGenerator.material().diffuse_mode).is_equal(BaseMaterial3D.DIFFUSE_BURLEY)


func test_a_run_can_ask_for_its_weather() -> void:
	var module := load(MODULE) as GDScript
	var args := PackedStringArray(["--solo", "--weather=heavy_rain", "--wetness=0.7"])
	assert_str(module.call(&"asked_for", "--weather=", args)).is_equal("heavy_rain")
	assert_str(module.call(&"asked_for", "--wetness=", args)).is_equal("0.7")
	assert_str(module.call(&"asked_for", "--weather=", PackedStringArray(["--solo"]))).is_empty()


func test_rain_is_loud_outside_and_faint_well_inside() -> void:
	var watch: RoofWatch = auto_free(RoofWatch.new())
	watch.config = {"size": 16.0, "cell": 0.5, "rays_per_tick": 32.0, "above": 40.0, "below": 20.0, "uploads_per_second": 5.0}
	add_child(watch)
	watch.set_physics_process(false)
	_box(auto_free(StaticBody3D.new()), Vector3(-4.0, 3.0, 0.0), Vector3(6.0, 0.2, 6.0))
	await get_tree().physics_frame
	await get_tree().physics_frame
	watch.look(Vector3(0.0, 1.7, 0.0), watch.cover.heights.size())
	assert_float(watch.openness(Vector3(5.0, 1.7, 0.0))).is_equal(1.0)
	assert_float(watch.openness(Vector3(-4.0, 1.7, 0.0))).is_equal(0.0)
	assert_float(watch.openness(Vector3(-1.2, 1.7, 0.0))).is_between(0.2, 0.8)
	assert_float(watch.openness(Vector3(-4.0, 5.0, 0.0))).is_equal(1.0)


func test_rain_is_drawn_after_all_other_see_through_things() -> void:
	var config: Dictionary = (load(MODULE) as GDScript).call(&"read_config", "res://modules/weather/data/weather.json")["rain"]
	var view: RainView = auto_free(RainView.new())
	view.config = config.merged({"drops": 20.0, "splashes": 0.0}, true)
	add_child(view)
	assert_int(view.get_child_count()).is_equal(1)
	var drops := view.get_node("Drops") as MeshInstance3D
	assert_int((drops.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()).is_equal(80)
	assert_float(drops.sorting_offset).is_greater(100000.0)
