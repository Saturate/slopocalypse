extends GdUnitTestSuite
## The enemies module picks squad spots nobody watches and no fight just crossed (#676).

const ENEMIES := "res://modules/enemies/enemies_module.gd"

var _enemies: Node


func before_test() -> void:
	_enemies = auto_free((load(ENEMIES) as GDScript).new())
	add_child(_enemies)
	(_enemies.get(&"config") as Dictionary)["first_spawn_seconds"] = 1.0e6
	EventBus.publish(&"world.ready", {"spawn": Vector3(0.0, 1.0, 0.0)})


func _against(spot: Vector3, people: Array[Node] = []) -> float:
	return _enemies.call(&"_against", spot, people)


func _someone_at(at: Vector3) -> Node3D:
	var body: Node3D = auto_free(Node3D.new())
	add_child(body)
	body.global_position = at
	return body


func test_a_spot_in_front_of_a_player_is_worse_than_one_behind() -> void:
	var people: Array[Node] = [_someone_at(Vector3(600.0, 0.0, 0.0))]
	assert_float(_against(Vector3(600.0, 0.0, -250.0), people)).is_greater(0.0)
	assert_float(_against(Vector3(600.0, 0.0, 250.0), people)).is_equal(0.0)


func test_too_close_is_worse_than_in_view() -> void:
	var people: Array[Node] = [_someone_at(Vector3(600.0, 0.0, 0.0))]
	assert_float(_against(Vector3(600.0, 0.0, 50.0), people)).is_greater(_against(Vector3(600.0, 0.0, -250.0), people))


func test_where_a_soldier_died_stays_quiet() -> void:
	var spot := Vector3(600.0, 0.0, 0.0)
	assert_float(_against(spot)).is_equal(0.0)
	(_enemies.get(&"_spots") as SquadSpots).note_death(spot, _enemies.call(&"_now"))
	assert_float(_against(spot)).is_greater(0.0)


func test_ground_somebody_holds_counts_against_a_spot() -> void:
	var spot := Vector3(600.0, 0.0, 250.0)
	assert_float(_against(spot)).is_equal(0.0)
	_enemies.call(&"server_keep_clear", spot + Vector3(100.0, 30.0, 0.0), 160.0)
	assert_float(_against(spot)).is_greater(0.0)
	assert_float(_against(spot + Vector3(-80.0, 0.0, 0.0))).is_equal(0.0)
