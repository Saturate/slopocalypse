extends GdUnitTestSuite
## Lit windows: the same ones for everyone, on in the evening and off by day, and their
## share and hours come from the data.

const PARAMS := {"floors": 4.0, "stairwells": 2.0, "seed": 4.0, "balconies": 0.0}
const CONFIG := {"share": 0.5, "stairs": true, "on": [17.5, 20.5], "off": [22.0, 2.5], "tones": [[1.0, 0.8, 0.5], [0.8, 0.9, 1.0]]}


func _flats(lit: Array[Dictionary]) -> Array[Dictionary]:
	return lit.filter(func(w: Dictionary) -> bool: return not w["stairs"])


func test_the_same_building_lights_the_same_windows() -> void:
	assert_str(var_to_str(WindowLights.roll(PARAMS, CONFIG))).is_equal(var_to_str(WindowLights.roll(PARAMS, CONFIG)))
	assert_str(var_to_str(WindowLights.roll(PARAMS.merged({"seed": 5.0}, true), CONFIG))).is_not_equal(var_to_str(WindowLights.roll(PARAMS, CONFIG)))


func test_the_share_decides_how_many_flats_windows_light_up() -> void:
	var every := _flats(WindowLights.roll(PARAMS, CONFIG.merged({"share": 1.0}, true)))
	var half := _flats(WindowLights.roll(PARAMS, CONFIG))
	assert_int(every.size()).is_equal(4 * 2 * 4 * 2)
	assert_int(half.size()).is_between(every.size() / 4, every.size() * 3 / 4)
	assert_int(_flats(WindowLights.roll(PARAMS, CONFIG.merged({"share": 0.0}, true))).size()).is_equal(0)


func test_lights_come_on_in_the_evening_and_go_off_past_midnight() -> void:
	for window in WindowLights.roll(PARAMS, CONFIG):
		var on := float(window["on"])
		var off := float(window["off"])
		assert_float(on).is_between(WindowLights.since_noon(17.5), WindowLights.since_noon(20.5))
		assert_float(off).is_between(WindowLights.since_noon(22.0), WindowLights.since_noon(2.5))
		assert_float(off).is_greater(on)


func test_a_covered_window_never_lights_up() -> void:
	var all_lit := CONFIG.merged({"share": 1.0}, true)
	var open := WindowLights.roll(PARAMS, all_lit).size()
	var covered := WindowLights.roll(PARAMS.merged({"covered_width": 6.0, "covered_left": 4.0}), all_lit).size()
	assert_int(covered).is_less(open)


func test_the_panes_sit_at_the_walls_outer_face_so_they_show_along_the_street() -> void:
	var lights: WindowLights = auto_free(WindowLights.new())
	lights.show_windows(WindowLights.roll(PARAMS, CONFIG))
	var half := float(VoxApartment.new().layout(PARAMS)["depth"]) / 2.0
	for point in lights.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array:
		assert_float(absf(point.z)).is_between(half - 0.05, half)


func test_the_panes_face_out_of_the_building() -> void:
	var lights: WindowLights = auto_free(WindowLights.new())
	lights.show_windows(WindowLights.roll(PARAMS, CONFIG.merged({"share": 1.0}, true)))
	var points := lights.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array
	assert_int(points.size()).is_greater(0)
	for i in range(0, points.size(), 3):
		# Godot's front faces wind clockwise.
		var out := (points[i + 2] - points[i]).cross(points[i + 1] - points[i])
		assert_float(signf(out.z)).is_equal(signf(points[i].z))


func test_no_pane_hangs_in_a_gateway() -> void:
	var params := PARAMS.merged({"gateway": 1.0, "flat_width": 6.5, "depth": 9.5}, true)
	var gate: AABB = VoxApartment.new().layout(params)["gateway"]
	var ground := 0
	for window in WindowLights.roll(params, CONFIG.merged({"share": 1.0}, true)):
		var at: Vector3 = window["at"]
		if at.y > gate.end.y or bool(window["stairs"]):
			continue
		ground += 1
		assert_float(absf(at.x - gate.get_center().x) - (window["size"] as Vector2).x / 2.0).is_greater_equal(gate.size.x / 2.0)
	assert_int(ground).is_equal(4 * 2 * 2 - 2 * 2)


func test_the_hour_reaches_the_shader_and_a_new_session_starts_dark() -> void:
	var data: Dictionary = (Data.load_json("res://modules/city/data/city.json") as Dictionary)["lit_windows"]
	WindowLights.set_hour(1.0)
	assert_float(float(WindowLights.material().get_shader_parameter(&"since_noon"))).is_equal(13.0)
	WindowLights.configure(data)
	assert_float(float(WindowLights.material().get_shader_parameter(&"since_noon"))).is_equal(0.0)


func test_lights_may_come_on_past_midnight() -> void:
	for window in WindowLights.roll(PARAMS, CONFIG.merged({"on": [23.0, 1.0], "off": [2.0, 3.0]}, true)):
		assert_float(float(window["on"])).is_between(11.0, 13.0)


func test_broken_data_is_refused_with_the_field_named() -> void:
	var good: Dictionary = (Data.load_json("res://modules/city/data/city.json") as Dictionary)["lit_windows"]
	assert_bool(WindowLights.valid("here", good)).is_true()
	for bad: Dictionary in [{"tones": []}, {"tones": [[1.0, 0.5]]}, {"on": [18.0]}]:
		Log.begin_capture()
		assert_bool(WindowLights.valid("here", good.merged(bad, true))).is_false()
		var entries := Log.end_capture()
		assert_str(LogCapture.text(entries)).contains(str(bad.keys()[0]))


func test_every_corner_knows_its_pane_so_people_behind_it_can_be_told_from_the_room() -> void:
	var lights: WindowLights = auto_free(WindowLights.new())
	lights.show_windows(WindowLights.roll(PARAMS, CONFIG))
	var arrays := lights.mesh.surface_get_arrays(0)
	var points := arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var pane := arrays[Mesh.ARRAY_CUSTOM0] as PackedFloat32Array
	assert_int(pane.size()).is_equal(points.size() * 3)
	for i in range(0, points.size(), 6):
		var low := points[i + 5]
		var middle := Vector3((points[i].x + points[i + 1].x) / 2.0, low.y, low.z)
		for corner in range(i, i + 6):
			assert_vector(Vector3(pane[corner * 3], pane[corner * 3 + 1], pane[corner * 3 + 2])).is_equal_approx(middle, Vector3.ONE * 0.001)
