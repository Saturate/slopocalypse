extends GdUnitTestSuite
## Grass bends away from what moves through it, lies flat behind wheels and stands up again.

const CFG := "res://modules/world/data/world.json"

var _press: GrassPress


func before_test() -> void:
	_press = GrassPress.create(((Data.load_json(CFG) as Dictionary)["grass"] as Dictionary)["press"], CFG)
	_press.step(0.1, Vector3.ZERO)


func _member(group: StringName, at: Vector3) -> Node3D:
	var node: Node3D = auto_free(Node3D.new())
	add_child(node)
	node.global_position = at
	node.add_to_group(group)
	return node


static func _flat(_x: float, _z: float) -> float:
	return 0.0


func test_a_person_pushes_the_grass_away_and_it_stands_up_again() -> void:
	_member(&"players", Vector3(2.0, 0.0, 3.0))
	_press.press_groups(get_tree(), _flat)
	assert_float(_press.pressed(2.25, 3.0)).is_greater(0.4)
	assert_float(_press.pressed(4.0, 3.0)).is_equal(0.0)
	_press.step(3.0, Vector3.ZERO)
	assert_float(_press.pressed(2.25, 3.0)).is_equal(0.0)


func test_someone_standing_still_keeps_it_down() -> void:
	_member(&"players", Vector3(2.0, 0.0, 3.0))
	for frame in 60:
		_press.step(0.1, Vector3.ZERO)
		_press.press_groups(get_tree(), _flat)
		assert_float(_press.pressed(2.25, 3.0)).is_greater(0.4)


func test_wheels_leave_tracks_that_outlast_the_rest() -> void:
	var car := _member(&"vehicles", Vector3(0.0, 0.4, 5.0))
	for step in 40:
		car.global_position.z = 5.0 - step * 0.25
		_press.press_groups(get_tree(), _flat)
	_press.step(21.0, Vector3.ZERO)
	assert_float(_press.pressed(0.85, 0.0)).is_greater(0.8)
	assert_float(_press.pressed(-0.85, 0.0)).is_greater(0.8)
	assert_float(_press.pressed(0.0, 0.0)).is_equal(0.0)


func test_what_flies_over_touches_nothing() -> void:
	_member(&"players", Vector3(2.0, 3.0, 3.0))
	_press.press_groups(get_tree(), _flat)
	assert_float(_press.pressed(2.25, 3.0)).is_equal(0.0)


## The texture wraps round: ground coming into reach must not show marks left on the ground
## that went out of it on the other side.
func test_old_marks_are_not_seen_again_on_new_ground() -> void:
	_press.push(Vector2(-25.0, 0.0), 0.6, 1.0, 100.0)
	assert_float(_press.pressed(-25.25, 0.0)).is_greater(0.5)
	for step in 30:
		_press.step(0.01, Vector3(step + 1.0, 0.0, 0.0))
	assert_float(_press.pressed(-25.25 + GrassPress.SIZE, 0.0)).is_equal(0.0)
	_press.push(Vector2(20.0, 5.0), 0.6, 1.0, 100.0)
	_press.step(0.01, Vector3(28.0, 0.0, 3.0))
	assert_float(_press.pressed(20.25, 5.0)).is_greater(0.5)


func test_blasts_are_forgotten_and_only_the_newest_are_kept() -> void:
	for n in GrassPress.MAX_BLASTS + 2:
		_press.blast(Vector3(n, 0.0, 0.0), 3.0)
	assert_int(_press.blasts.size()).is_equal(GrassPress.MAX_BLASTS)
	assert_float(_press.blasts[-1].x).is_equal(GrassPress.MAX_BLASTS + 1.0)
	_press.step(20.0, Vector3.ZERO)
	assert_int(_press.blasts.size()).is_equal(0)


## Its clock starts again before the times it keeps get too coarse, and nothing pressed
## before that may look freshly pressed after it.
func test_starting_the_clock_again_forgets_everything() -> void:
	_press.push(Vector2.ZERO, 0.6, 1.0, 100000.0)
	_press.step(GrassPress.FORGET, Vector3.ZERO)
	assert_float(_press.pressed(0.25, 0.0)).is_greater(0.5)
	_press.step(GrassPress.FORGET_ANYWAY - GrassPress.FORGET, Vector3.ZERO)
	assert_float(_press.now).is_less(1.0)
	assert_float(_press.pressed(0.25, 0.0)).is_equal(0.0)


func test_everything_the_data_names_stays_down_while_it_stands_there() -> void:
	var groups: Dictionary = (((Data.load_json(CFG) as Dictionary)["grass"] as Dictionary)["press"] as Dictionary)["groups"]
	for group: String in groups:
		assert_float(float(groups[group]["seconds"]) * GrassPress.HELD).override_failure_message(group).is_greater(GrassPress.AGAIN)


func test_a_car_lays_the_grass_the_way_it_goes() -> void:
	var car := _member(&"vehicles", Vector3.ZERO)
	for way: float in [1.0, -1.0]:
		_press.call(&"_forget")
		for step in 4:
			car.global_position.z = step * 0.25 * way
			_press.press_groups(get_tree(), _flat)
		var texel: Color = (_press.get(&"_image") as Image).get_pixel(3, posmod(int(way * 4.0), GrassPress.SIDE))
		assert_float(texel.g * way).is_greater(0.5)


func test_the_clock_waits_for_wheel_tracks_to_rise() -> void:
	_press.step(GrassPress.FORGET - 5.0, Vector3.ZERO)
	_press.push(Vector2.ZERO, 0.6, 1.0, 60.0)
	_press.step(10.0, Vector3.ZERO)
	assert_float(_press.pressed(0.25, 0.0)).is_greater(0.5)
	_press.step(60.0, Vector3.ZERO)
	assert_float(_press.now).is_less(1.0)


func test_a_step_on_a_wheel_track_does_not_lift_it() -> void:
	_press.push(Vector2.ZERO, 0.6, 0.65, 60.0)
	_press.push(Vector2.ZERO, 0.6, 0.75, 2.5)
	_press.step(5.0, Vector3.ZERO)
	assert_float(_press.pressed(0.25, 0.0)).is_greater(0.4)


func test_the_hidden_and_the_dead_press_nothing() -> void:
	_member(&"players", Vector3(2.0, 0.0, 3.0)).visible = false
	_member(&"enemies", Vector3(8.0, 0.0, 3.0)).set_meta(&"dead", true)
	_press.press_groups(get_tree(), _flat)
	assert_float(_press.pressed(2.25, 3.0)).is_equal(0.0)
	assert_float(_press.pressed(8.25, 3.0)).is_equal(0.0)


func test_a_blast_high_up_leaves_the_grass() -> void:
	_press.blast(Vector3.ZERO, 3.0, 40.0)
	assert_int(_press.blasts.size()).is_equal(0)
	_press.blast(Vector3.ZERO, 3.0, 4.0)
	assert_float(_press.blasts[0].z).is_less(3.0 * 2.5)
