extends GdUnitTestSuite
## S brakes while the car rolls forward and W brakes while it rolls back (#598); either only
## drives once the car is nearly stopped, so pressing against the way it moves stops it.

const STOP := 1.0


func test_s_at_speed_brakes() -> void:
	assert_bool(CarController.pedal_brakes(-1.0, 12.0, STOP)).is_true()


func test_s_when_stopped_reverses() -> void:
	assert_bool(CarController.pedal_brakes(-1.0, 0.0, STOP)).is_false()
	assert_bool(CarController.pedal_brakes(-1.0, 0.5, STOP)).is_false()


func test_w_rolling_back_brakes() -> void:
	assert_bool(CarController.pedal_brakes(1.0, -4.0, STOP)).is_true()


func test_pressing_the_way_it_moves_drives() -> void:
	assert_bool(CarController.pedal_brakes(1.0, 12.0, STOP)).is_false()
	assert_bool(CarController.pedal_brakes(-1.0, -4.0, STOP)).is_false()


func test_no_pedal_no_brake() -> void:
	assert_bool(CarController.pedal_brakes(0.0, 12.0, STOP)).is_false()
