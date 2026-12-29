extends GdUnitTestSuite
## A parked car stops what it looks like it would stop: its windows and its wheels are drawn, so
## a round must not fly through them.

const VALUES := {"seed": 230, "wear": 1.0}

var _car: VoxPiece


func before_test() -> void:
	_car = auto_free(VoxPiece.new())
	_car.generator = "VoxCar"
	_car.params = VALUES
	add_child(_car)
	await get_tree().physics_frame
	await get_tree().physics_frame


func _hit(from: Vector3, to: Vector3) -> Dictionary:
	return _car.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, PhysicsLayers.SOLID))


func test_a_round_at_any_window_hits_the_car() -> void:
	var p := VoxCar.new().with_defaults(VALUES)
	var cab := (VoxCar.cab_front(p) + VoxCar.cab_back(p)) / 2.0
	for x: float in [3.0, -3.0]:
		var side := _hit(Vector3(x, 1.5, cab), Vector3(0.0, 1.5, cab))
		assert_bool(side.is_empty()).override_failure_message("through the door window from %s" % x).is_false()
		assert_float(absf((side["position"] as Vector3).x)).is_greater(0.7)
	assert_bool(_hit(Vector3(0.3, 1.5, -4.0), Vector3(0.3, 1.5, cab)).is_empty()).override_failure_message("through the rear window").is_false()
	assert_bool(_hit(Vector3(0.3, 1.5, 4.0), Vector3(0.3, 1.5, cab)).is_empty()).override_failure_message("through the windscreen").is_false()


func test_a_round_at_any_wheel_hits_it() -> void:
	var p := VoxCar.new().with_defaults(VALUES)
	for side: float in [1.0, -1.0]:
		for end: float in [1.0, -1.0]:
			# Below the body, where only the tyre is.
			var at := Vector3(side * float(p["wheel_x"]), 0.2, end * float(p["wheel_z"]))
			var hit := _hit(at + Vector3(side * 3.0, 0.0, 0.0), at)
			assert_bool(hit.is_empty()).override_failure_message("through the wheel at %s" % at).is_false()
			assert_float(absf((hit["position"] as Vector3).x)).is_equal_approx(float(p["wheel_x"]) + float(p["wheel_width"]) / 2.0, 0.02)


func test_a_round_passes_under_the_car_and_over_the_open_bed() -> void:
	assert_bool(_hit(Vector3(3.0, 0.2, 0.0), Vector3(-3.0, 0.2, 0.0)).is_empty()).is_true()
	assert_bool(_hit(Vector3(3.0, 1.3, -1.5), Vector3(-3.0, 1.3, -1.5)).is_empty()).is_true()


func test_the_boxes_stay_within_what_is_drawn() -> void:
	for extra: Dictionary in [{}, {"length": 4.8, "width": 2.15, "wheel_x": 0.9, "wheel_z": 1.6, "wheel_radius": 0.45}]:
		var model: PartedModel = auto_free(VoxCar.new().looks(extra))
		add_child(model)
		model.show_now()
		var drawn := model.bounds().grow(0.02)
		for box in VoxCar.collision(extra):
			assert_bool(drawn.encloses(box)).override_failure_message("%s is outside %s" % [box, drawn]).is_true()


func test_a_server_needs_no_voxels_for_it() -> void:
	assert_object(_car.model).is_null()
	assert_int(_car.shape_count()).is_equal(VoxCar.collision(VALUES).size())
