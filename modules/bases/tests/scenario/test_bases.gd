extends GdUnitTestSuite
## A base fills up with its faction's soldiers, stays empty after a fight as long as a player
## is near, and gets its men back once nobody is.

const MODULE := "res://modules/bases/bases_module.gd"


class Ground:
	extends Node

	func map_site_list() -> Array[Dictionary]:
		return [{"kind": "base", "centre": Vector3(0.0, 5.0, 0.0), "toward": Vector3.FORWARD}]


class Factions:
	extends Node

	func ids() -> Array:
		return ["militia"]

	func info(_id: String) -> Dictionary:
		return {"tint": [0.5, 0.4, 0.3]}


class Cars:
	extends Node

	func car_spot_of(_player: Node3D) -> Variant:
		return Vector3(30.0, 5.0, 0.0)


class Soldiers:
	extends Node
	var posted: Array[Dictionary] = []
	var kept_clear: Array[Vector3] = []

	func server_keep_clear(at: Vector3, _metres: float) -> void:
		kept_clear.append(at)

	func server_spawn_guard(at: Vector3, yaw: float, route: Array = [], faction := "") -> Node:
		var man := Node3D.new()
		add_child(man)
		man.global_position = at
		posted.append({"at": at, "yaw": yaw, "route": route, "faction": faction, "man": man})
		return man


var _module: Node
var _soldiers: Soldiers


func before_test() -> void:
	var ground: Ground = auto_free(Ground.new())
	ground.add_to_group(&"ground")
	add_child(ground)
	var factions: Factions = auto_free(Factions.new())
	factions.add_to_group(&"factions_api")
	add_child(factions)
	_soldiers = auto_free(Soldiers.new())
	_soldiers.add_to_group(&"enemies_api")
	add_child(_soldiers)
	_module = auto_free((load(MODULE) as GDScript).new())
	add_child(_module)
	_module.set_physics_process(false)
	EventBus.publish(&"world.ready", {})


func _run(seconds: float) -> void:
	for i in ceili(seconds):
		_module.call(&"_physics_process", 1.0)


func _alive() -> int:
	return int((_module.call(&"bases") as Array)[0]["alive"])


func _full() -> int:
	return ((_module.get("config") as Dictionary)["posts"] as Array).size() + ((_module.get("config") as Dictionary)["routes"] as Array).size()


func test_every_post_is_manned_by_the_faction_whose_base_it_is() -> void:
	_run(_full())
	assert_int(_alive()).is_equal(_full())
	for man in _soldiers.posted:
		assert_str(man["faction"]).is_equal("militia")


func test_wandering_squads_are_kept_off_it() -> void:
	assert_array(_soldiers.kept_clear).is_equal([Vector3(0.0, 5.0, 0.0)])


func test_a_full_base_gets_nobody_more() -> void:
	_run(_full() + 200.0)
	assert_int(_soldiers.posted.size()).is_equal(_full())


func test_the_dead_are_replaced_at_their_post_once_nobody_is_near() -> void:
	_run(_full())
	(_soldiers.posted[2]["man"] as Node).set_meta(&"dead", true)
	var player: Node3D = auto_free(Node3D.new())
	add_child(player)
	player.global_position = Vector3(60.0, 5.0, 0.0)
	player.add_to_group(&"players")
	_run(200.0)
	assert_int(_alive()).is_equal(_full() - 1)
	player.global_position = Vector3(2000.0, 5.0, 0.0)
	_run(2.0)
	assert_int(_alive()).is_equal(_full())
	assert_vector(_soldiers.posted.back()["at"]).is_equal(_soldiers.posted[2]["at"])


func test_one_who_gave_up_is_replaced_and_taken_away() -> void:
	_run(_full())
	var man: Node = _soldiers.posted[2]["man"]
	man.set_meta(&"surrendered", true)
	assert_int(_alive()).is_equal(_full() - 1)
	_run(60.0)
	assert_int(_alive()).is_equal(_full())
	assert_bool(man.is_queued_for_deletion()).is_true()


## Someone at the wheel is where the car is; their body stays where they got in.
func test_a_player_driving_in_counts_as_near() -> void:
	_run(_full())
	(_soldiers.posted[2]["man"] as Node).set_meta(&"dead", true)
	var player: Node3D = auto_free(Node3D.new())
	add_child(player)
	player.global_position = Vector3(2000.0, 5.0, 0.0)
	player.add_to_group(&"players")
	var cars: Cars = auto_free(Cars.new())
	cars.add_to_group(&"cars_api")
	add_child(cars)
	_run(200.0)
	assert_int(_alive()).is_equal(_full() - 1)


func test_a_soldier_gone_from_the_world_counts_as_lost() -> void:
	_run(_full())
	(_soldiers.posted[3]["man"] as Node).free()
	assert_int(_alive()).is_equal(_full() - 1)
	_run(60.0)
	assert_int(_alive()).is_equal(_full())
