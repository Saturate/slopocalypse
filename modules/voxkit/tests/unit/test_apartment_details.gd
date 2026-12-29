extends GdUnitTestSuite
## The thin parts of a house belong to its wall: where they sit, and that they go with it.

const PARAMS := {"walls": 1.0, "floors": 4.0, "interior": 1.0, "seed": 3.0, "stairwells": 2.0, "gateway": 1.0, "end_windows": 1.0}


func test_every_window_has_a_frame_and_all_of_it_is_held() -> void:
	var things := ApartmentDetails.things(PARAMS)
	var windows := VoxApartment.new().windows(PARAMS)
	assert_int(things["frame"].size() + things["small_frame"].size()).is_equal(windows.size())
	var model := VoxApartment.new().build(PARAMS)
	for shape in things:
		for thing: Dictionary in things[shape]:
			assert_bool(ApartmentDetails._is_held(model, thing["held"])).override_failure_message("%s at %s hangs on nothing" % [shape, (thing["at"] as Transform3D).origin]).is_true()


func test_every_player_sees_the_same_curtains() -> void:
	assert_that(ApartmentDetails.things(PARAMS)).is_equal(ApartmentDetails.things(PARAMS))


func test_what_the_wall_held_goes_with_it() -> void:
	var model := VoxApartment.new().build(PARAMS)
	var details: ApartmentDetails = auto_free(ApartmentDetails.new())
	details._things = ApartmentDetails.things(PARAMS)
	var before := details._things["frame"].size()
	var plan := VoxApartment.new().layout(PARAMS)
	var x := float(plan["length"]) / 2.0
	var front := -float(plan["depth"]) / 2.0
	var cells := model.cells_in_box(Vector3(-x, 0.0, front - 0.5), Vector3(x, 20.0, front + 0.6))
	assert_bool(model.apply_edits(VoxelModel.edit_cut_box(cells[0], cells[1]))).is_true()
	details.keep(model)
	assert_int(details._things["frame"].size()).is_between(before / 3, before * 2 / 3)
	assert_int(details._things["pipe"].size()).is_equal(0)


func test_a_falling_piece_takes_its_windows_along_once() -> void:
	var model := VoxApartment.new().build(PARAMS)
	var details: ApartmentDetails = auto_free(ApartmentDetails.new())
	details._things = ApartmentDetails.things(PARAMS)
	var before := details._things["frame"].size()
	var along: ApartmentDetails = auto_free(details.go_with(model, Vector3.ZERO))
	assert_int(along._things["frame"].size()).is_equal(before)
	assert_int(details._things["frame"].size()).is_equal(0)
	assert_object(details.go_with(model, Vector3.ZERO)).is_null()


func test_frames_in_the_ends_lie_along_the_end_wall() -> void:
	var x := float(VoxApartment.new().layout(PARAMS)["length"]) / 2.0
	var at_ends := ApartmentDetails.things(PARAMS)["frame"].filter(func(t: Dictionary) -> bool: return absf((t["at"] as Transform3D).origin.x) > x - 0.4)
	assert_int(at_ends.size()).is_greater(0)
	for thing: Dictionary in at_ends:
		var along := (thing["at"] as Transform3D).basis.x
		assert_float(absf(along.z)).is_equal_approx(VoxApartment.WINDOW.x, 0.001)
		assert_float(along.x).is_equal_approx(0.0, 0.001)
