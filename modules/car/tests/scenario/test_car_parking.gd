extends GdUnitTestSuite
## An empty car parks itself (#599): the handbrake goes on when the driver gets out and stays
## on while the driver's seat is empty, a driver's throttle lets it go, and after a while with
## nobody driving the car sleeps so it cannot creep away.

const CAR := "res://modules/car/scenes/box_car.tscn"
## Steeper than any road; the handbrake has to hold the car here.
const SLOPE_DEGREES := 20.0

var _ground: StaticBody3D
var _car: CarController
var _driver: Node3D
var _passenger: Node3D


func _make_ground(tilt_degrees: float) -> void:
	_ground = StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400.0, 1.0, 400.0)
	shape.shape = box
	shape.position = Vector3(0.0, -0.5, 0.0)
	_ground.add_child(shape)
	# Tilted about X: the car's nose (+Z) points down the slope.
	_ground.rotation.x = deg_to_rad(tilt_degrees)
	add_child(_ground)


func _make_car(at: Vector3) -> void:
	_car = (load(CAR) as PackedScene).instantiate()
	add_child(_car)
	_car.global_transform = Transform3D(_ground.global_basis, at)
	_driver = auto_free(Node3D.new())
	add_child(_driver)
	_passenger = auto_free(Node3D.new())
	add_child(_passenger)


func after_test() -> void:
	if is_instance_valid(_car):
		_car.free()
	if is_instance_valid(_ground):
		_ground.free()


func _frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


func _seconds(value: float) -> void:
	await _frames(int(value * Engine.physics_ticks_per_second))


func _flat() -> void:
	_make_ground(0.0)
	_make_car(Vector3(0.0, 1.0, 0.0))
	await _frames(60)


func _drive_then_get_out() -> void:
	_driver.global_position = _car.global_position
	_car.enter(_driver)
	_car.intent().throttle = 1.0
	await _frames(150)
	_car.exit_car(_driver)


func test_a_parked_car_has_its_handbrake_on() -> void:
	await _flat()
	assert_bool(_car.handbrake).is_true()


func test_an_empty_car_stops_within_two_seconds() -> void:
	await _flat()
	await _drive_then_get_out()
	assert_float(_car.speed()).is_greater(8.0)
	await _seconds(2.0)
	assert_float(_car.speed()).is_less(0.3)


func test_the_handbrake_holds_it_on_a_slope() -> void:
	_make_ground(SLOPE_DEGREES)
	_make_car(Vector3(0.0, 1.5, 0.0))
	await _seconds(1.5)
	var parked := _car.global_position
	await _seconds(5.0)
	assert_float(_car.global_position.distance_to(parked)).is_less(0.1)


func test_a_passenger_alone_does_not_release_it() -> void:
	await _flat()
	_driver.global_position = _car.global_position
	_passenger.global_position = _car.global_position
	_car.enter(_driver)
	_car.enter(_passenger)
	_car.intent().throttle = 1.0
	await _frames(60)
	_car.intent().throttle = 0.0
	_car.exit_car(_driver)
	await _frames(2)
	assert_object(_car.passenger).is_same(_passenger)
	assert_bool(_car.handbrake).is_true()
	await _seconds(2.0)
	assert_float(_car.speed()).is_less(0.3)


func test_throttle_from_a_driver_releases_it() -> void:
	await _flat()
	_driver.global_position = _car.global_position
	_car.enter(_driver)
	await _frames(2)
	# Sitting in it is not enough: it lets go when the driver gives throttle.
	assert_bool(_car.handbrake).is_true()
	_car.intent().throttle = -1.0
	await _frames(2)
	assert_bool(_car.handbrake).is_false()
	assert_float(_car.brake).is_equal(0.0)
	await _frames(60)
	assert_float(_car.forward_speed()).is_less(-0.5)


func test_it_sleeps_after_the_delay() -> void:
	await _flat()
	await _drive_then_get_out()
	var delay := float(_car.config["park_sleep_seconds"])
	await _seconds(delay - 1.0)
	assert_bool(_car.sleeping).is_false()
	await _seconds(1.5)
	assert_bool(_car.sleeping).is_true()


func test_a_hit_wakes_it_and_it_sleeps_again_after_the_delay() -> void:
	await _flat()
	await _drive_then_get_out()
	await _seconds(float(_car.config["park_sleep_seconds"]) + 0.5)
	assert_bool(_car.sleeping).is_true()
	_car.apply_central_impulse(_car.global_basis.x * _car.mass * 3.0)
	await _frames(5)
	assert_bool(_car.sleeping).is_false()
	assert_bool(_car.handbrake).is_true()
	await _seconds(float(_car.config["park_sleep_seconds"]) + 0.5)
	assert_bool(_car.sleeping).is_true()


func test_getting_in_wakes_it() -> void:
	await _flat()
	await _drive_then_get_out()
	await _seconds(float(_car.config["park_sleep_seconds"]) + 0.5)
	assert_bool(_car.sleeping).is_true()
	_car.enter(_driver)
	assert_bool(_car.sleeping).is_false()
