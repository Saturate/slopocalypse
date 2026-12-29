extends GdUnitTestSuite
## The cubes a plume is drawn with fill the sphere the server blocks sight with.


func test_the_cubes_stay_in_the_sphere_that_hides_you() -> void:
	var cloud := SmokeView.cubes(700)
	for i in cloud.instance_count:
		var c := cloud.get_instance_custom_data(i)
		assert_float(Vector3(c.r, c.g, c.b).length()).is_less(1.05)


func test_no_line_through_the_middle_finds_a_gap() -> void:
	var config: Dictionary = Data.load_json("res://modules/smoke/data/smoke.json")
	var cloud := SmokeView.cubes(int(config["cubes"]))
	var open := 0
	for angle in 36:
		var way := Vector3(cos(angle * TAU / 36.0), 0.0, sin(angle * TAU / 36.0))
		var hit := false
		for i in cloud.instance_count:
			var c := cloud.get_instance_custom_data(i)
			var at := Vector3(c.r, c.g, c.b)
			hit = hit or (at - way * at.dot(way)).length() < 0.05
		open += 0 if hit else 1
	assert_int(open).is_equal(0)
