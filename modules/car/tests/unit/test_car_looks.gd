extends GdUnitTestSuite
## The server never builds what a car looks like, and what is built fits the car it is on.

const CAR := "res://modules/car/scenes/box_car.tscn"
const LOOKS := "res://modules/car/scripts/car_looks.gd"
const CONFIG := "res://modules/car/data/car.json"


func test_a_server_builds_no_meshes() -> void:
	var before := PartedModel.made_count()
	var car: CarController = auto_free((load(CAR) as PackedScene).instantiate())
	add_child(car)
	assert_int(PartedModel.made_count()).is_equal(before)
	assert_int(car.get_node("Looks").get_child_count()).is_equal(0)
	for wheel: Node in car.get_children():
		if wheel is VehicleWheel3D:
			assert_object((wheel.get_node("Mesh") as MeshInstance3D).mesh).is_null()


func test_the_looks_fit_the_car_they_are_on_whatever_a_tweaked_file_says() -> void:
	var config: Dictionary = Data.load_json(CONFIG)
	var tweaked := config.duplicate(true)
	for key: String in ["length", "width", "wheel_x", "wheel_z", "wheel_radius"]:
		tweaked[key] = float(config[key]) * 1.2
	tweaked["wheel_width"] = 0.36
	tweaked["looks"]["paint"] = 2.0
	var car: CarController = auto_free((load(CAR) as PackedScene).instantiate())
	var values := _values(tweaked, car)
	for key: String in ["length", "width", "wheel_x", "wheel_z", "wheel_radius"]:
		assert_float(float(values[key])).override_failure_message(key).is_equal_approx(float(config[key]), 0.001)
	assert_float(float(values["wheel_width"])).is_equal(0.36)
	assert_float(float(values["paint"])).is_equal(2.0)


func test_a_wheel_pushed_all_the_way_up_and_turned_all_the_way_stays_inside_its_arch() -> void:
	var config: Dictionary = Data.load_json(CONFIG)
	var car: CarController = auto_free((load(CAR) as PackedScene).instantiate())
	var values := _values(config, car)
	var edges := _along_edges(CarParts.build(VoxCar.new().with_defaults(values))[0]["solid"])
	var tyre := CarWheel.solid(float(values["wheel_radius"]), float(values["wheel_width"]))
	var ground := (car.get_node("Looks") as Node3D).position
	var lock := deg_to_rad(float(config["max_steer_degrees"]))
	for wheel_name: String in ["WheelFL", "WheelRL"]:
		var wheel := car.get_node(wheel_name) as VehicleWheel3D
		var drop: float = (load(LOOKS) as GDScript).callv(&"hub_drop", [0.0, wheel.wheel_radius, wheel.wheel_rest_length, wheel.suspension_travel])
		var hub := wheel.position - ground + Vector3.DOWN * drop
		for steer: float in ([-lock, 0.0, lock] if wheel.use_as_steering else [0.0]):
			var turned := Transform3D(Basis(Vector3.UP, steer), hub)
			var outline := PackedVector2Array()
			var inner := INF
			for q in tyre.points:
				var at := turned * q
				outline.append(Vector2(at.z, at.y))
				inner = minf(inner, at.x)
			outline = Geometry2D.convex_hull(outline)
			var hits := 0
			for q in edges:
				if q.x > inner and Geometry2D.is_point_in_polygon(Vector2(q.z, q.y), outline):
					hits += 1
			assert_int(hits).override_failure_message("%s turned %.2f cuts through the body at %d points" % [wheel_name, steer, hits]).is_equal(0)


## Points at most 2 cm apart along every edge of `m`, on the car's left, where the wheels are.
func _along_edges(m: PanelMesh) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in m.indices.size():
		var a := m.points[m.indices[i]]
		var b := m.points[m.indices[i + 1 if i % 3 < 2 else i - 2]]
		if maxf(a.x, b.x) < 0.0:
			continue
		var pieces := maxi(ceili(a.distance_to(b) / 0.02), 1)
		for k in pieces:
			out.append(a.lerp(b, float(k) / pieces))
	return out


func _values(config: Dictionary, car: Node) -> Dictionary:
	return (load(LOOKS) as GDScript).callv(&"looks_of", [config, car])
