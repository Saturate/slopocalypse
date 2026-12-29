extends GdUnitTestSuite
## Shakes from different sources share one camera without undoing each other, and it ends level.


func _camera() -> Camera3D:
	var camera: Camera3D = auto_free(Camera3D.new())
	add_child(camera)
	return camera


func test_it_turns_the_camera_and_ends_level() -> void:
	var camera := _camera()
	var shake := CameraShake.on(camera)
	shake.start(&"a", 0.1, 0.5)
	shake._process(0.02)
	assert_float(camera.rotation.length()).is_greater(0.0)
	shake._process(0.6)
	assert_vector(camera.rotation).is_equal(Vector3.ZERO)


func test_one_source_ending_leaves_the_other_running() -> void:
	var camera := _camera()
	var shake := CameraShake.on(camera)
	shake.start(&"a", 0.1, 0.1)
	shake.start(&"b", 0.1, 1.0)
	shake._process(0.2)
	assert_float(camera.rotation.length()).is_greater(0.0)
	assert_object(CameraShake.on(camera)).is_same(shake)


func test_a_weaker_shake_does_not_cut_a_stronger_one_short() -> void:
	var shake := CameraShake.on(_camera())
	shake.start(&"a", 0.1, 1.0)
	shake.start(&"a", 0.02, 0.1)
	assert_float(shake.strength_of(&"a")).is_equal_approx(0.1, 0.0001)


func test_getting_in_a_car_ends_the_shake() -> void:
	var camera := _camera()
	var shake := CameraShake.on(camera)
	shake.start(&"a", 0.1, 1.0)
	shake._process(0.02)
	camera.process_mode = Node.PROCESS_MODE_DISABLED
	assert_float(shake.strength_of(&"a")).is_equal(0.0)
	assert_vector(camera.rotation).is_equal(Vector3.ZERO)
