extends GdUnitTestSuite
## The puffs a plume is drawn with fill the sphere the server blocks sight with.


func test_the_puffs_stay_in_the_sphere_that_hides_you() -> void:
	var cloud := SmokeView.puffs(700)
	for i in cloud.instance_count:
		var c := cloud.get_instance_custom_data(i)
		assert_float(Vector3(c.r, c.g, c.b).length()).is_less(1.05)


func test_no_line_through_the_middle_finds_a_gap() -> void:
	var config: Dictionary = Data.load_json("res://modules/smoke/data/smoke.json")
	var cloud := SmokeView.puffs(int(config["puffs"]))
	var open := 0
	for angle in 36:
		var way := Vector3(cos(angle * TAU / 36.0), 0.0, sin(angle * TAU / 36.0))
		var hit := false
		for i in cloud.instance_count:
			var c := cloud.get_instance_custom_data(i)
			var at := Vector3(c.r, c.g, c.b)
			hit = hit or (at - way * at.dot(way)).length() < 0.1
		open += 0 if hit else 1
	assert_int(open).is_equal(0)


func test_a_puff_is_solid_in_the_middle_and_gone_at_its_border() -> void:
	var picture := SmokeView.puff_picture()
	var side := SmokeView.PUFF_PIXELS
	for corner: Vector2i in [Vector2i(0, 0), Vector2i(side, 0), Vector2i(0, side), Vector2i(side, side)]:
		var middle := picture.get_pixelv(corner + Vector2i.ONE * (side / 2)).r
		assert_float(middle).is_greater(0.4)
		for i in side:
			for edge: Vector2i in [Vector2i(i, 0), Vector2i(0, i), Vector2i(i, side - 1), Vector2i(side - 1, i)]:
				assert_float(picture.get_pixelv(corner + edge).r).is_less(0.02)
