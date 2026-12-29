extends GdUnitTestSuite
## The loading screen: its stages tick off in order from what the game says, it goes once the
## player stands in the loaded world and not before, and a join that fails says why with a way
## back that outlives the session's scene.

const MODULE := "res://modules/loading/loading_module.gd"

var _module: Node
var _screen: LoadingScreen


func before_test() -> void:
	_module = (load(MODULE) as GDScript).new()
	add_child(_module)
	_module.call(&"open")
	_screen = _module.get(&"screen")
	_screen.config = _screen.config.merged({"fade_seconds": 0.05, "body_wait_seconds": 0.3}, true)


func after_test() -> void:
	if is_instance_valid(_screen):
		_screen.free()
	_module.free()
	Net.menu_message = ""
	UiStack.clear()


func _say(stage: String, progress := -1.0) -> void:
	EventBus.publish(&"session.loading", {"text": "Loading", "stage": stage, "progress": progress, "place": "Map test, seed 1"})


func test_nothing_covers_a_headless_run() -> void:
	var quiet: Node = auto_free((load(MODULE) as GDScript).new())
	add_child(quiet)
	assert_object(quiet.get(&"screen")).is_null()


func test_the_stages_tick_off_in_order() -> void:
	assert_str(_screen.stage()).is_equal("connect")
	assert_array(_screen.done_stages()).is_empty()
	var ticked: Array[StringName] = [&"connect"]
	for stage: StringName in [&"map", &"world", &"ground"]:
		_say(stage, 0.5)
		assert_str(_screen.stage()).is_equal(stage)
		assert_array(_screen.done_stages()).is_equal(ticked)
		ticked.append(stage)


func test_it_goes_once_the_player_stands_in_the_loaded_world() -> void:
	_say("ground", 1.0)
	EventBus.publish(&"session.loading", {"text": ""})
	await await_millis(100)
	assert_bool(_screen.is_going()).is_false()
	assert_bool(UiStack.is_open(_screen)).is_true()
	EventBus.publish(&"player.spawned", {"player": null, "local": false})
	await await_millis(50)
	assert_bool(_screen.is_going()).is_false()
	EventBus.publish(&"player.spawned", {"player": null, "local": true})
	await await_millis(300)
	assert_bool(UiStack.is_blocking()).is_false()
	assert_bool(is_instance_valid(_screen)).is_false()


func test_it_stays_until_everything_stands() -> void:
	_screen.config = _screen.config.merged({"settle_frames": 2.0}, true)
	EventBus.publish(&"player.spawned", {"player": null, "local": true})
	EventBus.publish(&"session.loading", {"text": ""})
	for i in 20:
		FrameBudget.open(&"a house")
		await get_tree().process_frame
	assert_bool(_screen.is_going()).is_false()
	assert_str(_screen.stage()).is_equal("build")
	assert_int(FrameBudget.allowance).is_greater(FrameBudget.MS)
	for i in 8:
		await get_tree().process_frame
	assert_bool(_screen.is_going()).is_true()
	assert_int(FrameBudget.allowance).is_equal(FrameBudget.MS)


func test_something_that_never_finishes_does_not_keep_it_up_for_ever() -> void:
	_screen.config = _screen.config.merged({"build_wait_seconds": 0.2}, true)
	EventBus.publish(&"player.spawned", {"player": null, "local": true})
	EventBus.publish(&"session.loading", {"text": ""})
	Log.begin_capture()
	var until := Time.get_ticks_msec() + 3000
	while is_instance_valid(_screen) and Time.get_ticks_msec() < until:
		FrameBudget.expect()
		await get_tree().process_frame
	assert_str(LogCapture.text(Log.end_capture())).contains("still building")
	assert_bool(is_instance_valid(_screen)).is_false()


func test_a_world_nobody_gets_a_body_in_is_not_covered_for_ever() -> void:
	EventBus.publish(&"session.loading", {"text": ""})
	await await_millis(700)
	assert_bool(is_instance_valid(_screen)).is_false()


func test_a_failed_join_says_why_and_outlives_the_session() -> void:
	Net.menu_message = "Could not reach 10.0.0.1:7777."
	Net.left.emit("Could not reach 10.0.0.1:7777.")
	await get_tree().process_frame
	assert_str(_screen.failure()).contains("10.0.0.1:7777")
	assert_object(_screen.get_parent()).is_same(get_tree().root)
	assert_str(Net.menu_message).is_empty()
	# The next scene empties the stack as it starts.
	UiStack.clear()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_bool(UiStack.is_top(_screen)).is_true()
	var back := _screen.find_children("*", "Button", true, false)[0] as Button
	assert_str(back.text).contains("Back")
	back.pressed.emit()
	await get_tree().process_frame
	assert_bool(is_instance_valid(_screen)).is_false()


func test_leaving_by_choice_shows_no_reason() -> void:
	Net.left.emit("")
	assert_str(_screen.failure()).is_empty()


func test_the_heading_says_whose_world_it_is() -> void:
	assert_str(LoadingScreen.where(Net.Mode.SOLO, "127.0.0.1", 50000, 0)).is_equal("Solo")
	assert_str(LoadingScreen.where(Net.Mode.CLIENT, "10.0.0.1", 7777, 0)).is_equal("10.0.0.1:7777")
	assert_str(LoadingScreen.where(Net.Mode.SOLO, "127.0.0.1", 7777, 7777)).is_equal("Hosting on port 7777")


func test_a_bug_report_leaves_the_address_out_of_its_picture() -> void:
	assert_bool(_screen.is_in_group(&"hidden_from_reports")).is_true()


func test_going_back_gives_the_menu_its_focus_again() -> void:
	var menu: Button = auto_free(Button.new())
	get_tree().root.add_child(menu)
	menu.grab_focus()
	Net.left.emit("The server closed the connection.")
	await get_tree().process_frame
	await get_tree().process_frame
	assert_bool(menu.has_focus()).is_false()
	(_screen.find_children("*", "Button", true, false)[0] as Button).pressed.emit()
	assert_bool(menu.has_focus()).is_true()
