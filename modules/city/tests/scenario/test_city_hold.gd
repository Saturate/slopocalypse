extends GdUnitTestSuite
## A squad hostile to the city's guards holds one of its houses: every man and the supplies
## stand on a floor with room round them, everyone is told whose it is until the last man is
## dead, and another house is taken only later and with nobody near.


class FakeEnemies extends Node:
	var calls: Array[Dictionary] = []

	func _ready() -> void:
		add_to_group(&"enemies_api")

	func server_spawn_guard(at: Vector3, yaw: float, _route: Array = [], faction := "") -> Node:
		var man := Node3D.new()
		add_child(man)
		man.global_position = at
		calls.append({"at": at, "yaw": yaw, "faction": faction, "man": man})
		return man


class FakeFactions extends Node:
	func _ready() -> void:
		add_to_group(&"factions_api")

	func guard_faction() -> String:
		return "guards"

	func rivals_of(id: String) -> Array:
		return ["rivals"] if id == "guards" else []

	func info(_id: String) -> Dictionary:
		return {"tint": [0.2, 0.4, 0.6]}


class FakeInventory extends Node:
	var crates: Array[Vector3] = []
	var removed := 0

	func _ready() -> void:
		add_to_group(&"inventory_api")

	func roll_crate_loot() -> Array:
		return []

	func server_spawn_mission_crate(at: Vector3, _items: Array) -> Node:
		crates.append(at)
		var crate := Node.new()
		add_child(crate)
		return crate

	func server_remove_container(node: Node) -> void:
		removed += 1
		node.queue_free()


var _enemies: FakeEnemies
var _inventory: FakeInventory
var _site: CitySite
var _hold: CityHold
var _told: Array[Dictionary] = []
var _fort: HouseFort


func before_test() -> void:
	_told.clear()
	EventBus.subscribe(&"city.held", _hear)
	EventBus.subscribe(&"city.fortified", _fortify)
	_enemies = auto_free(FakeEnemies.new())
	add_child(_enemies)
	_inventory = auto_free(FakeInventory.new())
	add_child(_inventory)
	add_child(auto_free(FakeFactions.new()))
	var cfg: Dictionary = Data.load_json("res://modules/city/data/city.json")
	_site = auto_free(CitySite.new())
	_site.config = cfg
	add_child(_site)
	_site.build_all()
	_hold = auto_free(CityHold.new())
	_hold.config = cfg["hold"]
	_hold.site = _site
	add_child(_hold)
	_hold.set_process(false)
	await get_tree().physics_frame
	await get_tree().physics_frame


func after_test() -> void:
	EventBus.unsubscribe(&"city.held", _hear)
	EventBus.unsubscribe(&"city.fortified", _fortify)


func _hear(p: Dictionary) -> void:
	_told.append(p)


func _fortify(p: Dictionary) -> void:
	if is_instance_valid(_fort):
		_fort.free()
	_fort = HouseFort.on(_site.houses[p["house"]], p["pieces"])


func _room_at(at: Vector3) -> String:
	var space := _site.get_world_3d().direct_space_state
	if space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.5, at + Vector3.DOWN * 0.6, PhysicsLayers.SOLID)).is_empty():
		return "no floor at %s" % at
	var body := CapsuleShape3D.new()
	body.radius = 0.3
	body.height = 1.6
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = body
	query.transform = Transform3D(Basis.IDENTITY, at + Vector3.UP * 1.0)
	query.collision_mask = PhysicsLayers.SOLID
	return "" if space.intersect_shape(query, 1).is_empty() else "no room at %s" % at


func test_rivals_of_the_guards_stand_in_one_house_with_room_round_them() -> void:
	for take in 6:
		_enemies.calls.clear()
		assert_bool(_hold.server_take()).is_true()
		var house := _site.houses[str(_hold.held["house"])]
		var saddle_roof := int(house.params.get("roof", 0)) != 2
		assert_int(_enemies.calls.size()).is_equal(int(_hold.config["window_posts"]) + 2 + int(saddle_roof))
		await get_tree().physics_frame
		await get_tree().physics_frame
		for call in _enemies.calls:
			assert_str(call["faction"]).is_equal("rivals")
			assert_str(_room_at(call["at"])).is_empty()
			assert_bool((house.global_transform * house.bounds().grow(0.5)).has_point(call["at"])).is_true()
		assert_str(_room_at(_inventory.crates.back())).is_empty()
	assert_int(_inventory.removed).is_equal(5)


func test_it_is_theirs_until_the_last_man_is_dead() -> void:
	_hold._process(0.1)
	assert_int(_told.size()).is_equal(1)
	assert_str(_told[0]["faction"]).is_equal("rivals")
	for i in _enemies.calls.size():
		_hold._process(0.1)
		assert_int(_told.size()).is_equal(1)
		(_enemies.calls[i]["man"] as Node).set_meta(&"dead", true)
	_hold._process(0.1)
	assert_int(_told.size()).is_equal(2)
	assert_bool(_told[1].is_empty()).is_true()


func test_one_who_gave_up_no_longer_holds_it_and_is_gone_by_the_next() -> void:
	_hold._process(0.1)
	var sitting: Node = _enemies.calls[0]["man"]
	sitting.set_meta(&"surrendered", true)
	for i in range(1, _enemies.calls.size()):
		(_enemies.calls[i]["man"] as Node).set_meta(&"dead", true)
	_hold._process(0.1)
	assert_dict(_hold.held).is_empty()
	assert_bool(sitting.is_queued_for_deletion()).is_false()
	_hold._process(float(_hold.config["again_seconds"]) + 1.0)
	assert_dict(_hold.held).is_not_empty()
	assert_bool(sitting.is_queued_for_deletion()).is_true()


func test_another_house_is_taken_later_and_only_with_nobody_near() -> void:
	_hold._process(0.1)
	for call in _enemies.calls:
		(call["man"] as Node).set_meta(&"dead", true)
	_hold._process(0.1)
	var near: Node3D = auto_free(Node3D.new())
	near.add_to_group(&"players")
	add_child(near)
	near.global_position = _site.global_position
	_hold._process(float(_hold.config["again_seconds"]) + 1.0)
	assert_int(_told.size()).is_equal(2)
	near.global_position = _site.global_position + Vector3.RIGHT * (float(_hold.config["again_distance"]) + 5.0)
	_hold._process(float(_hold.config["again_seconds"]) + 1.0)
	assert_int(_told.size()).is_equal(3)
	assert_bool(_told[2].is_empty()).is_false()


func _cleared() -> void:
	_hold._process(0.1)
	for call in _enemies.calls:
		(call["man"] as Node).set_meta(&"dead", true)
	_hold._process(0.1)
	_enemies.calls.clear()


func _squads_come() -> void:
	var squads: Node = auto_free(Node.new())
	squads.add_to_group(&"squads_api")
	add_child(squads)


func test_with_squads_on_the_road_a_house_waits_for_one_that_gets_there() -> void:
	_squads_come()
	_cleared()
	var whole: Array[String] = _hold.call(&"_whole_houses")
	var house := _site.houses[whole[whole.size() - 1]]
	var door := house.global_position + Vector3(0.5, 0.0, 0.5)
	assert_bool(_hold.server_move_in("rivals", 5, door)).override_failure_message("too soon after the last").is_false()
	_hold._process(float(_hold.config["again_seconds"]) + 1.0)
	assert_int(_told.size()).override_failure_message("nobody is just there").is_equal(2)
	assert_bool(_hold.server_move_in("guards", 5, door)).is_false()
	assert_bool(_hold.server_move_in("rivals", 3, door)).is_false()
	assert_bool(_hold.server_move_in("rivals", 5, door)).is_true()
	assert_str(_hold.held["house"]).is_equal(whole[whole.size() - 1])
	assert_int(_enemies.calls.size()).override_failure_message("as many inside as walked there").is_equal(5)
	assert_bool(_hold.server_move_in("rivals", 5, door)).override_failure_message("held already").is_false()


func test_nobody_moves_in_while_a_player_is_there_to_see_it() -> void:
	_squads_come()
	_cleared()
	_hold._process(float(_hold.config["again_seconds"]) + 1.0)
	var near: Node3D = auto_free(Node3D.new())
	near.add_to_group(&"players")
	add_child(near)
	near.global_position = _site.global_position
	assert_bool(_hold.server_move_in("rivals", 5, _site.global_position)).is_false()


func test_only_old_houses_are_taken_never_an_office_tower() -> void:
	var towers := _site.houses.values().filter(func(h: CityBuilding) -> bool: return h.generator == "VoxOffice")
	assert_int(towers.size()).is_greater(0)
	for id: String in _hold.call(&"_whole_houses"):
		assert_str(_site.houses[id].generator).is_equal("VoxApartment")


func _kinds() -> Array[int]:
	var out: Array[int] = []
	for piece: Dictionary in _hold.fort["pieces"]:
		out.append(int(piece["params"]["kind"]))
	return out


func test_its_ground_floor_is_boarded_and_no_door_is() -> void:
	_hold.server_take()
	var house := _site.houses[str(_hold.held["house"])]
	var boards := _kinds().count(VoxBarricade.WINDOW_BOARDS)
	assert_int(boards).is_greater_equal(2)
	var space := _site.get_world_3d().direct_space_state
	await get_tree().physics_frame
	await get_tree().physics_frame
	for piece: Dictionary in _hold.fort["pieces"]:
		if int(piece["params"]["kind"]) != VoxBarricade.WINDOW_BOARDS:
			continue
		var middle: Vector3 = (piece["at"] as Vector3) + Vector3.UP * 0.7
		var ray := PhysicsRayQueryParameters3D.create(house.global_transform * (middle + Vector3.FORWARD), house.global_transform * (middle + Vector3.BACK * 0.05), PhysicsLayers.SOLID)
		assert_dict(space.intersect_ray(ray)).is_not_empty()
	var door: Vector3 = (house.plan()["doors"] as Array)[0]
	for bay: Vector3 in house.plan()["doors"]:
		if absf(bay.x - (_hold.held["flags"] as PackedVector3Array)[0].x) < absf(door.x - (_hold.held["flags"] as PackedVector3Array)[0].x):
			door = bay
	var level := float(house.plan()["ground"]) + 1.0
	var out := PhysicsRayQueryParameters3D.create(house.global_transform * Vector3(door.x, level, door.z - 2.5), house.global_transform * Vector3(door.x, level, door.z - 0.1), PhysicsLayers.SOLID)
	assert_dict(space.intersect_ray(out)).is_empty()


func test_a_blast_takes_what_it_reaches_and_who_joins_sees_the_rest() -> void:
	_hold.server_take()
	var pieces: Array = _hold.fort["pieces"]
	var before := _fort.standing()
	assert_int(before).is_equal(pieces.size())
	var house := _site.houses[str(_hold.held["house"])]
	_fort.blast(house.global_transform * (pieces[0]["at"] as Vector3), 1.0)
	assert_int(_fort.standing()).is_equal(before - 1)
	var left := _fort.left_of(pieces)
	assert_dict(left[0]).is_empty()
	var joined := HouseFort.on(house, left)
	assert_int(joined.standing()).is_equal(before - 1)
	joined.free()


func test_boards_and_lookout_go_with_the_wall_and_roof_that_carry_them() -> void:
	_hold.server_take()
	var house := _site.houses[str(_hold.held["house"])]
	_fort._process(1.0)
	assert_int(_fort.standing()).is_equal((_hold.fort["pieces"] as Array).size())
	for piece: Dictionary in _hold.fort["pieces"]:
		for at: Vector3 in piece["holds"]:
			house.model.carve_box(at - Vector3.ONE * 0.6, at + Vector3.ONE * 0.6)
	_fort._process(1.0)
	assert_int(_fort.standing()).is_equal(_kinds().count(VoxBarricade.SANDBAGS))


func test_nothing_is_stood_on_a_thing_already_there() -> void:
	var house := _site.houses[_hold.call(&"_whole_houses")[0]]
	var posts := HousePosts.of(house.params, 4, 1)
	var bags := func(pieces: Array[Dictionary]) -> Array: return pieces.filter(func(p: Dictionary) -> bool: return int(p["params"]["kind"]) == VoxBarricade.SANDBAGS)
	var free: Array = bags.call(HouseFort.of(house.params, posts, 1, PackedVector3Array()))
	assert_int(free.size()).is_equal(2)
	var taken: Array = bags.call(HouseFort.of(house.params, posts, 1, PackedVector3Array([free[0]["at"]])))
	assert_int(taken.size()).is_equal(1)
