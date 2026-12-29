extends GdUnitTestSuite
## The server never builds what a car looks like, and what is built follows car.json.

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


func test_the_looks_take_their_sizes_from_the_cars_data() -> void:
	var config: Dictionary = Data.load_json(CONFIG)
	var values: Dictionary = (load(LOOKS) as GDScript).callv(&"looks_of", [config])
	for key: String in ["length", "width", "wheel_x", "wheel_z", "wheel_radius", "wheel_width"]:
		assert_float(float(values[key])).is_equal(float(config[key]))
	assert_float(float(values["paint"])).is_equal(float(config["looks"]["paint"]))
