extends GdUnitTestSuite
## Squads sent out by a base: records while nobody is near, soldiers once a player comes
## close, records again with their losses kept, and none left when they were all killed.


class Ground:
	extends Node

	func map_city() -> Dictionary:
		return {"centre": Vector3(1000, 0, 0)}

	func road_way(_from: Vector3, _to: Vector3, _beside: float) -> PackedVector3Array:
		return PackedVector3Array([Vector3.ZERO, Vector3(500, 0, 0), Vector3(1000, 0, 0)])


class City:
	extends Node

	func way_to_a_door(_from: Vector3, _pick: float) -> Array[Vector3]:
		return [Vector3(1000, 0, 100)]


class Soldiers:
	extends Node
	var orders: Array[Array] = []
	var fighting := false

	func server_spawn_march(_faction: String, spots: Array[Vector3], points: Array[Vector3]) -> Array[Node]:
		var out: Array[Node] = []
		for spot in spots:
			var man := Node3D.new()
			add_child(man)
			man.global_position = spot
			out.append(man)
		server_march(out, points)
		return out

	func server_march(_squad: Array, points: Array[Vector3]) -> void:
		orders.append(points)

	func is_patrolling(_man: Node) -> bool:
		return not fighting


var _squads: BaseSquads
var _soldiers: Soldiers
var _player: Node3D


func before_test() -> void:
	for made: Array in [[Ground.new(), &"ground"], [City.new(), &"city_api"]]:
		var node: Node = auto_free(made[0])
		node.add_to_group(made[1])
		add_child(node)
	_soldiers = auto_free(Soldiers.new())
	_soldiers.add_to_group(&"enemies_api")
	add_child(_soldiers)
	_player = auto_free(Node3D.new())
	_player.add_to_group(&"players")
	add_child(_player)
	_player.global_position = Vector3(0, 0, 5000)
	_squads = auto_free(BaseSquads.new())
	_squads.config = {"out_at_once": 1.0, "size": [4.0, 4.0], "every_seconds": 1000.0, "stay_seconds": [60.0, 60.0], "pace": 2.0, "beside_road": 2.0, "appear": 350.0, "vanish": 400.0, "fight_seconds": 30.0, "check_seconds": 0.5}
	_squads.bases = [{"faction": "militia", "frame": Transform3D.IDENTITY, "men": []}]
	_squads.set_physics_process(false)
	add_child(_squads)
	_squads.server_update(0.5)


func _trip() -> SquadTrip:
	return _squads.trips[0]


func _men() -> Array:
	return _soldiers.get_children().filter(func(man: Node) -> bool: return not man.is_queued_for_deletion())


func _meet_at(metres: float) -> void:
	_trip().along = metres
	_player.global_position = _trip().place() + Vector3(0, 0, 200)
	_squads.server_update(0.5)


func test_a_squad_nobody_is_near_has_no_soldiers_and_still_gets_on() -> void:
	assert_int(_squads.trips.size()).is_equal(1)
	_trip().along = 100.0
	_squads.server_update(10.0)
	assert_float(_trip().along).is_equal_approx(120.0, 0.01)
	assert_array(_men()).is_empty()


func test_they_stand_one_behind_the_other_where_the_squad_has_got_to() -> void:
	_meet_at(300.0)
	assert_int(_men().size()).is_equal(4)
	for i in 4:
		assert_vector((_men()[i] as Node3D).global_position).is_equal_approx(Vector3(_trip().along - i * BaseSquads.APART, 0, 0), Vector3.ONE * 0.01)
	assert_array(_soldiers.orders[0]).is_equal([Vector3(500, 0, 0), Vector3(1000, 0, 0), Vector3(1000, 0, 100)])


func test_losses_are_kept_when_they_go_out_of_reach() -> void:
	_meet_at(300.0)
	(_men()[0] as Node).set_meta(&"dead", true)
	(_men()[1] as Node3D).global_position = Vector3(420, 0, 0)
	_player.global_position = Vector3(0, 0, 5000)
	_squads.server_update(0.5)
	assert_int(_trip().strength).is_equal(3)
	assert_float(_trip().along).is_equal_approx(420.0, 0.01)
	assert_int(_men().size()).override_failure_message("only the dead one is left lying").is_equal(1)
	_squads.server_update(10.0)
	assert_float(_trip().along).is_equal_approx(440.0, 0.01)


func test_one_who_gave_up_does_not_hold_the_others_back() -> void:
	_meet_at(300.0)
	(_men()[0] as Node).set_meta(&"surrendered", true)
	_squads.server_update(0.5)
	assert_int(_trip().strength).is_equal(3)


func test_nobody_vanishes_out_of_a_fight_until_it_has_dragged_on_unseen() -> void:
	_meet_at(300.0)
	_soldiers.fighting = true
	_player.global_position = Vector3(0, 0, 5000)
	_squads.server_update(0.5)
	assert_int(_men().size()).is_equal(4)
	_squads.server_update(20.0)
	assert_int(_men().size()).is_equal(4)
	_squads.server_update(10.0)
	assert_int(_men().size()).is_equal(0)
	assert_int(_trip().strength).is_equal(4)


func test_a_fight_someone_is_near_goes_on() -> void:
	_meet_at(300.0)
	_soldiers.fighting = true
	_squads.server_update(100.0)
	assert_int(_men().size()).is_equal(4)


func test_at_the_house_they_stay_and_then_walk_home() -> void:
	_meet_at(1000.0)
	(_men()[0] as Node3D).global_position = Vector3(1000, 0, 97)
	_squads.server_update(0.5)
	assert_int(_trip().leg).is_equal(SquadTrip.Leg.THERE)
	_squads.server_update(61.0)
	assert_int(_trip().leg).is_equal(SquadTrip.Leg.HOME)
	assert_array(_soldiers.orders.back()).is_equal([Vector3(1000, 0, 0), Vector3(500, 0, 0), Vector3.ZERO])


func test_a_squad_killed_to_the_last_is_gone() -> void:
	_meet_at(300.0)
	for man: Node in _men():
		man.set_meta(&"dead", true)
	_squads.server_update(0.5)
	assert_array(_squads.trips).is_empty()
