extends GdUnitTestSuite
## The one plate over the crosshair, shared by modules (#568).

var _plate: ProgressPlate


func before_test() -> void:
	var player: Node = auto_free(Node3D.new())
	add_child(player)
	_plate = ProgressPlate.of(player)
	assert_object(ProgressPlate.of(player)).is_same(_plate)


func test_the_end_of_a_meal_does_not_cover_the_bandage_that_ended_it() -> void:
	_plate.begin(&"eating", "Eating: Lefse", 2.0)
	_plate.begin(&"treating", "Bandage", 3.0)
	_plate.finish(&"eating", "Stopped")
	assert_str(_plate.shown()).is_equal("Bandage")
	assert_bool(_plate.is_running(&"treating")).is_true()


func test_a_note_gives_way_to_what_is_still_running() -> void:
	_plate.begin(&"eating", "Drinking: Akva", 4.0)
	_plate.say("You are full")
	assert_str(_plate.shown()).is_equal("You are full")
	_plate._process(2.1)
	assert_str(_plate.shown()).is_equal("Drinking: Akva")
