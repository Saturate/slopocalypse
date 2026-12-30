extends GdUnitTestSuite
## Squads sent out by a base: records while nobody is near, soldiers once a player comes
## close, records again with their losses kept, and none left when they were all killed.


class Ground:
	extends Node

	func map_city() -> Dictionary:
		return {"centre": Vector3(1000, 0, 0)}

	func road_way(_from: Vector3, _to: Vector3, _beside: float) -> PackedVector3Array:
		return PackedVector3Array([Vector3(20, 0, 0), Vector3(500, 0, 0), Vector3(1000, 0, 0)])


class City:
	extends Node
	var room := false
	var moved_in: Array = []

	func server_move_in(faction: String, strong: int, at: Vector3) -> bool:
		if room:
			moved_in = [faction, strong, at]
		return room

	func way_to_a_door(_from: Vector3, _pick: float) -> Array[Vector3]:
		return [Vector3(1000, 0, 100)]


class Inventory:
	extends Node
	var loaded: Array[int] = []

	func server_load_up(peer: int, _pack: String, _table: String, _rolls: int) -> void:
		loaded.append(peer)


class Soldiers:
	extends Node
	var orders: Array[Array] = []
	var fighting := false
	var walking := true

	func server_plan_march(_faction: String, spots: Array[Vector3]) -> Array[Dictionary]:
		var out: Array[Dictionary] = []
		for spot in spots:
			out.append({"position": spot})
		return out

	func server_spawn_marcher(info: Dictionary, points: Array[Vector3], place: int, _of: int) -> Node:
		var man := Node3D.new()
		add_child(man)
		man.global_position = info["position"]
		man.set_meta(&"peer_id", -10 - place)
		orders.append(points)
		return man

	func server_march(_squad: Array, points: Array[Vector3]) -> void:
		orders.append(points)

	func is_marching(_man: Node) -> bool:
		return walking

	func is_patrolling(_man: Node) -> bool:
		return not fighting


var _squads: BaseSquads
var _city: City
var _inventory: Inventory
var _soldiers: Soldiers
var _player: Node3D


func before_test() -> void:
	_city = City.new()
	_inventory = Inventory.new()
	for made: Array in [[Ground.new(), &"ground"], [_city, &"city_api"], [_inventory, &"inventory_api"]]:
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
	_squads.config = {"out_at_once": 1.0, "size": [4.0, 4.0], "every_seconds": 1000.0, "stay_seconds": [60.0, 60.0], "pace": 2.0, "beside_road": 2.0, "appear": 350.0, "vanish": 400.0, "fight_seconds": 30.0, "check_seconds": 0.5, "muster": [[0.0, 0.0, 0.0]], "carry": {"pack": "bag_small", "loot": "crates", "rolls": 3.0}}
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
	_land()


func _land() -> void:
	for i in 8:
		_squads._physics_process(0.0)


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
	assert_array(_soldiers.orders.back()).is_equal([Vector3(1000, 0, 0), Vector3(500, 0, 0), Vector3(20, 0, 0), Vector3.ZERO])


func test_they_carry_loot_on_the_way_home_and_none_on_the_way_out() -> void:
	_meet_at(300.0)
	assert_array(_inventory.loaded).is_empty()
	_player.global_position = Vector3(0, 0, 5000)
	_squads.server_update(0.5)
	_trip().leg = SquadTrip.Leg.HOME
	_meet_at(600.0)
	assert_array(_inventory.loaded).contains_exactly([-10, -11, -12, -13])


func test_met_at_the_house_they_load_up_when_they_leave() -> void:
	_trip().leg = SquadTrip.Leg.THERE
	_meet_at(_trip().length())
	assert_array(_inventory.loaded).is_empty()
	_squads.server_update(61.0)
	assert_int(_inventory.loaded.size()).is_equal(4)


func test_a_squad_that_arrives_unseen_may_take_a_house_and_stay() -> void:
	_city.room = true
	_trip().along = _trip().length() - 1.0
	_squads.server_update(0.5)
	assert_array(_city.moved_in).is_equal(["militia", 4, Vector3(1000, 0, 100)])
	assert_array(_squads.trips).is_empty()


func test_they_land_one_a_tick() -> void:
	_trip().along = 300.0
	_player.global_position = _trip().place() + Vector3(0, 0, 200)
	_squads.server_update(0.5)
	for i in 4:
		assert_int(_men().size()).is_equal(i)
		_squads._physics_process(0.0)
	assert_int(_men().size()).is_equal(4)


func test_at_either_end_of_the_way_no_two_share_a_spot() -> void:
	for leg: SquadTrip.Leg in [SquadTrip.Leg.OUT, SquadTrip.Leg.HOME]:
		_trip().leg = leg
		for along: float in [0.0, _trip().length()]:
			_trip().along = along
			var row := _trip().row(5, BaseSquads.APART)
			for i in range(1, 5):
				assert_float(row[i].distance_to(row[i - 1])).is_equal_approx(BaseSquads.APART, 0.01)


func test_nobody_sets_out_while_somebody_is_at_the_base() -> void:
	_squads.trips.clear()
	_player.global_position = Vector3(0, 0, 100)
	_squads.server_update(1001.0)
	assert_array(_squads.trips).is_empty()
	_player.global_position = Vector3(0, 0, 5000)
	_squads.server_update(0.5)
	assert_int(_squads.trips.size()).is_equal(1)


func test_those_left_have_arrived_once_they_stand_short_of_the_end() -> void:
	_meet_at(900.0)
	for i in 3:
		(_men()[i] as Node).set_meta(&"dead", true)
	(_men()[3] as Node3D).global_position = Vector3(1000, 0, 90)
	_squads.server_update(0.5)
	assert_int(_trip().leg).is_equal(SquadTrip.Leg.OUT)
	_soldiers.walking = false
	_squads.server_update(0.5)
	assert_int(_trip().leg).is_equal(SquadTrip.Leg.THERE)


func test_a_squad_back_in_the_yard_no_longer_counts_as_out() -> void:
	_trip().leg = SquadTrip.Leg.HOME
	_meet_at(100.0)
	_soldiers.walking = false
	_squads.server_update(0.5)
	assert_int(_trip().leg).is_equal(SquadTrip.Leg.DONE)
	_player.global_position = Vector3(0, 0, 380)
	_squads.server_update(1001.0)
	assert_int(_men().size()).is_equal(4)
	assert_int(_squads.trips.size()).is_equal(2)


func test_one_who_gave_up_is_taken_away_once_nobody_is_near() -> void:
	_meet_at(300.0)
	var man: Node = _men()[0]
	man.set_meta(&"surrendered", true)
	_squads.server_update(0.5)
	assert_bool(man.is_queued_for_deletion()).is_false()
	_player.global_position = Vector3(0, 0, 5000)
	_squads.server_update(0.5)
	assert_bool(man.is_queued_for_deletion()).is_true()


func test_a_squad_killed_to_the_last_is_gone() -> void:
	_meet_at(300.0)
	for man: Node in _men():
		man.set_meta(&"dead", true)
	_squads.server_update(0.5)
	assert_array(_squads.trips).is_empty()
