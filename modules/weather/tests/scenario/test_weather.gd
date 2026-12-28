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
	assert_float(module.get(&"wetness")).is_equal(float((module.get(&"_config") as Dictionary)["start_wetness"]))


func test_wetness_is_kept_between_dry_and_soaked() -> void:
	var module := _module()
	module.call(&"server_set_wetness", 3.0)
	assert_float(module.get(&"wetness")).is_equal(1.0)
	module.call(&"server_set_wetness", -1.0)
	assert_float(module.get(&"wetness")).is_equal(0.0)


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
	data["cover"]["cell"] = 0.0
	FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(data))
	Log.begin_capture()
	assert_dict((load(MODULE) as GDScript).call(&"read_config", path)).is_empty()
	Log.end_capture()
	DirAccess.remove_absolute(path)


func test_dry_roads_are_lit_like_other_voxel_models() -> void:
	assert_str(WetGround.material().shader.code).contains("render_mode diffuse_burley;")
	assert_str(WetGround.material().shader.code).contains("dry_roughness : hint_range(0.0, 1.0) = 0.92;")
	assert_float(VoxGenerator.material().roughness).is_equal_approx(0.92, 0.001)
	assert_int(VoxGenerator.material().diffuse_mode).is_equal(BaseMaterial3D.DIFFUSE_BURLEY)


func test_a_run_can_start_wet() -> void:
	var module := load(MODULE) as GDScript
	assert_float(module.call(&"starting_wetness", 0.2, PackedStringArray(["--solo"]))).is_equal(0.2)
	assert_float(module.call(&"starting_wetness", 0.2, PackedStringArray(["--wetness=0.7"]))).is_equal(0.7)
	Log.begin_capture()
	assert_float(module.call(&"starting_wetness", 0.2, PackedStringArray(["--wetness=lots"]))).is_equal(0.2)
	Log.end_capture()
