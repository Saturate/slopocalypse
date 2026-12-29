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


func before_test() -> void:
	_told.clear()
	EventBus.subscribe(&"city.held", _hear)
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


func _hear(p: Dictionary) -> void:
	_told.append(p)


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
		assert_int(_enemies.calls.size()).is_equal(int(_hold.config["window_posts"]) + 2)
		var house := _site.houses[str(_hold.held["house"])]
		for call in _enemies.calls:
			assert_str(call["faction"]).is_equal("rivals")
			assert_str(_room_at(call["at"])).is_empty()
			assert_bool((house.global_transform * house.bounds()).has_point(call["at"])).is_true()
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


func test_only_old_houses_are_taken_never_an_office_tower() -> void:
	var towers := _site.houses.values().filter(func(h: CityBuilding) -> bool: return h.generator == "VoxOffice")
	assert_int(towers.size()).is_greater(0)
	for id: String in _hold.call(&"_whole_houses"):
		assert_str(_site.houses[id].generator).is_equal("VoxApartment")
