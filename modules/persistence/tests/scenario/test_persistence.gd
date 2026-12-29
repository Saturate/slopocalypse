extends GdUnitTestSuite
## A player who leaves and comes back finds their backpack, guns, health and spot as they
## left them; the world keeps its loot and crate state. Runs on an in-memory save.

const PLAYER := "res://modules/player/scenes/player.tscn"
const INVENTORY := "res://modules/inventory/inventory_module.gd"
const WEAPONS := "res://modules/weapons/weapons_module.gd"
const PERSISTENCE := "res://modules/persistence/persistence_module.gd"

var _inventory: Node
var _weapons: Node
var _saves: Node


func before_test() -> void:
	_inventory = auto_free((load(INVENTORY) as GDScript).new())
	add_child(_inventory)
	_weapons = auto_free((load(WEAPONS) as GDScript).new())
	add_child(_weapons)
	_saves = auto_free((load(PERSISTENCE) as GDScript).new())
	_saves.set(&"enabled", false)
	add_child(_saves)
	assert_bool(_saves.call(&"start", ":memory:")).is_true()


func _spawn(peer: int, at: Vector3 = Vector3.ZERO) -> PlayerController:
	var player: PlayerController = auto_free((load(PLAYER) as PackedScene).instantiate())
	player.set_meta(&"peer_id", peer)
	player.add_to_group(&"players")
	add_child(player)
	# Nothing to stand on here; keep them where they are put.
	player.set_physics_process(false)
	player.global_position = at
	EventBus.publish(&"player.spawned", {"player": player, "local": false})
	return player


## What Net and the player module do when a peer drops.
func _leave(peer: int, player: PlayerController) -> void:
	_saves.call(&"_on_peer_leaving", peer)
	_inventory.call(&"_on_peer_left", peer)
	remove_child(player)


func test_a_returning_player_gets_their_gear_and_spot_back() -> void:
	var first := _spawn(61, Vector3(12.0, 3.0, -7.0))
	assert_bool(_saves.call(&"server_admit", 61, "Ranger", "key-a")).is_true()
	assert_bool(_inventory.call(&"server_give", 61, "medkit")).is_true()
	var kits: int = _inventory.call(&"count", 61, "medkit")
	(first.get_node("Health") as HealthComponent).server_apply_damage(35.0)
	# Builds live on the gun items now.
	assert_bool(_inventory.call(&"server_set_slot_data", 61, "secondary", {"build": GunAssembly.build("pistol_tactical")})).is_true()
	_leave(61, first)

	var again := _spawn(62)
	assert_bool(_saves.call(&"server_admit", 62, "ranger", "key-a")).is_true()
	assert_int(_inventory.call(&"count", 62, "medkit")).is_equal(kits)
	assert_float((again.get_node("Health") as HealthComponent).health).is_equal_approx(65.0, 0.01)
	assert_vector(again.global_position).is_equal_approx(Vector3(12.0, 3.2, -7.0), Vector3.ONE * 0.01)
	assert_dict(_weapons.call(&"build_of", 62, "secondary")).is_equal(GunAssembly.build("pistol_tactical"))


func test_a_saved_spot_now_inside_a_car_starts_them_at_the_spawn() -> void:
	var first := _spawn(68, Vector3(20.0, 1.0, -9.0))
	assert_bool(_saves.call(&"server_admit", 68, "Driver", "key-d")).is_true()
	_leave(68, first)
	# A car parked over the spot since.
	var car := StaticBody3D.new()
	car.add_to_group(&"vehicles")
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.0, 1.6, 4.5)
	shape.shape = box
	car.add_child(shape)
	add_child(auto_free(car))
	car.global_position = Vector3(20.0, 1.8, -9.0)
	await get_tree().physics_frame
	var again := _spawn(69, Vector3(1.0, 0.0, 1.0))
	assert_bool(_saves.call(&"server_admit", 69, "driver", "key-d")).is_true()
	assert_vector(again.global_position).is_equal_approx(Vector3(1.0, 0.0, 1.0), Vector3.ONE * 0.01)


class FakeCars:
	extends Node
	var spot: Variant = null

	func exit_spot_of(_player: Node3D) -> Variant:
		return spot

	func car_spot_of(_player: Node3D) -> Variant:
		return spot


func test_a_driver_is_saved_beside_the_car_not_where_they_got_in() -> void:
	var cars: FakeCars = auto_free(FakeCars.new())
	cars.add_to_group(&"cars_api")
	add_child(cars)
	var driver := _spawn(70, Vector3(5.0, 1.0, 5.0))
	assert_bool(_saves.call(&"server_admit", 70, "Wheels", "key-w")).is_true()
	cars.spot = Vector3(30.0, 1.0, -4.0)
	_leave(70, driver)
	cars.spot = null
	var again := _spawn(71)
	assert_bool(_saves.call(&"server_admit", 71, "wheels", "key-w")).is_true()
	assert_vector(again.global_position).is_equal_approx(Vector3(30.0, 1.2, -4.0), Vector3.ONE * 0.01)


func test_someone_elses_name_is_refused() -> void:
	_spawn(63)
	assert_bool(_saves.call(&"server_admit", 63, "Ranger", "key-a")).is_true()
	_spawn(64)
	assert_bool(_saves.call(&"server_admit", 64, "Ranger", "key-b")).is_false()


func test_the_same_name_cannot_play_twice_at_once() -> void:
	_spawn(65)
	assert_bool(_saves.call(&"server_admit", 65, "Ranger", "key-a")).is_true()
	_spawn(66)
	assert_bool(_saves.call(&"server_admit", 66, "RANGER", "key-a")).is_false()


func test_a_bad_name_is_refused() -> void:
	_spawn(67)
	assert_bool(_saves.call(&"server_admit", 67, "   ", "key-a")).is_false()


func test_dying_then_leaving_starts_over_at_the_spawn_with_nothing() -> void:
	var first := _spawn(68, Vector3(40.0, 2.0, 40.0))
	assert_bool(_saves.call(&"server_admit", 68, "Ranger", "key-a")).is_true()
	(first.get_node("Health") as HealthComponent).server_apply_damage(1000.0)
	EventBus.publish(&"player.died", {"player": first, "position": first.global_position})
	first.set_meta(&"dead", true)
	_leave(68, first)

	var again := _spawn(69)
	assert_bool(_saves.call(&"server_admit", 69, "Ranger", "key-a")).is_true()
	assert_array(_inventory.call(&"server_items_of", 69)).is_empty()
	assert_vector(again.global_position).is_equal(Vector3.ZERO)
	assert_float((again.get_node("Health") as HealthComponent).health).is_equal(100.0)


func test_the_world_keeps_its_loot_and_emptied_crates() -> void:
	var player := _spawn(70)
	var crate: LootCrate = _inventory.call(&"server_spawn_crate", Vector3(0, 0, -1.5))
	# Known contents that fit, rather than a random roll.
	_inventory.call(&"server_restore_world", {"loot": [], "crates": [{"index": 0, "items": ["medkit", "muz_flash", "grp_ar_std"], "refill_seconds": -1.0}]})
	_inventory.call(&"server_spawn_loot", "medkit", Vector3(3.0, 0.0, 4.0))
	await get_tree().process_frame
	_inventory.call(&"server_search", 70, crate)
	assert_bool(crate.get_meta(&"empty", false)).is_true()
	assert_bool(_saves.call(&"server_save_world")).is_true()

	# The next session lays out fresh loot and full crates before the save is loaded.
	for node: Node in get_tree().get_nodes_in_group(&"loot"):
		node.queue_free()
	_inventory.call(&"server_spawn_loot", "mag_30", Vector3(9.0, 0.0, 9.0))
	_inventory.call(&"server_restore_world", {"loot": [], "crates": [{"index": 0, "items": ["medkit"], "refill_seconds": -1.0}]})
	await get_tree().process_frame
	assert_bool(crate.get_meta(&"empty", false)).is_false()

	_saves.call(&"server_load_world")
	await get_tree().process_frame
	var loot := get_tree().get_nodes_in_group(&"loot").filter(func(n: Node) -> bool: return not n.is_queued_for_deletion())
	assert_int(loot.size()).is_equal(1)
	assert_str((loot[0] as LootItem).item).is_equal("medkit")
	assert_vector((loot[0] as LootItem).global_position).is_equal_approx(Vector3(3.0, 0.0, 4.0), Vector3.ONE * 0.01)
	assert_bool(crate.get_meta(&"empty", false)).is_true()
	assert_array(_inventory.call(&"crate_contents", crate)).is_empty()
	remove_child(player)


## Ground that is 30 m high past x = 50 (as if a mountain now stood there) and 0 elsewhere.
func _add_ground() -> Node:
	var script := GDScript.new()
	script.source_code = "extends Node\nfunc ground_height(x: float, _z: float) -> float:\n\treturn 30.0 if x > 50.0 else 0.0\n"
	script.reload()
	var ground: Node = auto_free(Node.new())
	ground.set_script(script)
	ground.add_to_group(&"ground")
	add_child(ground)
	return ground


## Playtest: the world changed under a saved spot (a mountain went up where the road was),
## and the returning player was put inside it.
func test_a_saved_spot_now_under_the_ground_starts_you_at_the_spawn() -> void:
	_add_ground()
	var first := _spawn(91, Vector3(60.0, 2.0, 5.0))
	assert_bool(_saves.call(&"server_admit", 91, "Scout", "key-s")).is_true()
	assert_bool(_inventory.call(&"server_give", 91, "medkit")).is_true()
	var kits: int = _inventory.call(&"count", 91, "medkit")
	_leave(91, first)

	var again := _spawn(92)
	assert_bool(_saves.call(&"server_admit", 92, "scout", "key-s")).is_true()
	assert_vector(again.global_position).is_equal(Vector3.ZERO)
	assert_int(_inventory.call(&"count", 92, "medkit")).is_equal(kits)


func test_saved_loot_now_under_the_ground_is_not_put_back() -> void:
	_add_ground()
	_inventory.call(&"server_restore_world", {"loot": [{"item": "medkit", "position": Vector3(60.0, 1.0, 0.0)}, {"item": "mag_ar_30", "position": Vector3(3.0, 0.0, 0.0)}], "crates": []})
	await get_tree().process_frame
	var loot := get_tree().get_nodes_in_group(&"loot").filter(func(n: Node) -> bool: return not n.is_queued_for_deletion())
	assert_array(loot.map(func(n: Node) -> String: return (n as LootItem).item)).contains_exactly(["mag_ar_30"])


func test_tokens_come_back_with_the_player() -> void:
	var missions: Node = auto_free((load("res://modules/missions/missions_module.gd") as GDScript).new())
	add_child(missions)
	var first := _spawn(71)
	assert_bool(_saves.call(&"server_admit", 71, "Courier", "key-c")).is_true()
	missions.call(&"server_set_tokens", 71, 340)
	_leave(71, first)
	_spawn(72)
	assert_bool(_saves.call(&"server_admit", 72, "Courier", "key-c")).is_true()
	assert_int(missions.call(&"server_tokens_of", 72)).is_equal(340)


func test_faction_standing_comes_back_with_the_player() -> void:
	var factions: Node = auto_free((load("res://modules/factions/factions_module.gd") as GDScript).new())
	add_child(factions)
	var first := _spawn(75)
	assert_bool(_saves.call(&"server_admit", 75, "Envoy", "key-e")).is_true()
	factions.call(&"server_set_standing", 75, {"regulars": 45.0, "militia": -80.0})
	_leave(75, first)
	_spawn(76)
	assert_bool(_saves.call(&"server_admit", 76, "Envoy", "key-e")).is_true()
	var back: Dictionary = factions.call(&"server_standing_of", 76)
	assert_float(float(back["regulars"])).is_equal(45.0)
	assert_float(float(back["militia"])).is_equal(-80.0)


func test_kill_stats_come_back_with_the_player() -> void:
	var stats: Node = auto_free((load("res://modules/stats/stats_module.gd") as GDScript).new())
	add_child(stats)
	var first := _spawn(77)
	assert_bool(_saves.call(&"server_admit", 77, "Tally", "key-t")).is_true()
	stats.call(&"server_set_stats", 77, {"kills.soldier": 4.0, "longest_kill": 180.0})
	_leave(77, first)
	_spawn(78)
	assert_bool(_saves.call(&"server_admit", 78, "Tally", "key-t")).is_true()
	var back: Dictionary = stats.call(&"server_stats_of", 78)
	assert_float(float(back["kills.soldier"])).is_equal(4.0)
	assert_float(float(back["longest_kill"])).is_equal(180.0)


func test_a_new_player_starts_with_the_starting_tokens_and_a_save_keeps_its_own() -> void:
	var missions: Node = auto_free((load("res://modules/missions/missions_module.gd") as GDScript).new())
	add_child(missions)
	var start := int((missions.get(&"config") as Dictionary)["starting_tokens"])
	assert_int(start).is_greater(0)
	# What Net does on connect, before the player spawns and the save is looked up.
	missions.call(&"_on_peer_joined", 73)
	var first := _spawn(73)
	assert_bool(_saves.call(&"server_admit", 73, "Rookie", "key-r")).is_true()
	assert_int(missions.call(&"server_tokens_of", 73)).is_equal(start)

	missions.call(&"server_set_tokens", 73, 0)
	_leave(73, first)
	missions.call(&"_on_peer_joined", 74)
	_spawn(74)
	assert_bool(_saves.call(&"server_admit", 74, "Rookie", "key-r")).is_true()
	assert_int(missions.call(&"server_tokens_of", 74)).is_equal(0)


func test_wounds_come_back_with_the_player() -> void:
	var bodies: Node = auto_free((load("res://modules/body/body_module.gd") as GDScript).new())
	add_child(bodies)
	bodies.set_physics_process(false)
	var first := _spawn(87)
	EventBus.publish(&"player.spawned", {"player": first, "local": false})
	assert_bool(_saves.call(&"server_admit", 87, "Limper", "key-l")).is_true()
	bodies.call(&"server_hurt", first, "left_leg", 200.0, "other")
	var model := bodies.call(&"model_of", first) as BodyModel
	model.body["parts"]["left_leg"]["gone"] = true
	model.body["parts"]["left_leg"]["bleeding"] = BodyRules.Bleeding.HEAVY
	var left := (first.get_node("Health") as HealthComponent).health
	_leave(87, first)
	var again := _spawn(88)
	EventBus.publish(&"player.spawned", {"player": again, "local": false})
	assert_bool(_saves.call(&"server_admit", 88, "Limper", "key-l")).is_true()
	var leg: Dictionary = bodies.call(&"server_body", again)["parts"]["left_leg"]
	assert_bool(leg["gone"]).is_true()
	assert_int(leg["bleeding"]).is_equal(BodyRules.Bleeding.HEAVY)
	assert_float(leg["health"]).is_equal(0.0)
	assert_float((again.get_node("Health") as HealthComponent).health).is_equal_approx(left, 0.01)


func test_hunger_comes_back_with_the_player_with_or_without_a_body_module() -> void:
	var food: Node = auto_free((load("res://modules/food/food_module.gd") as GDScript).new())
	add_child(food)
	food.set_physics_process(false)
	var first := _spawn(89)
	assert_bool(_saves.call(&"server_admit", 89, "Hungry", "key-h")).is_true()
	food.call(&"server_set_need", first, "energy", 31.0)
	food.call(&"server_set_need", first, "hydration", 12.0)
	_leave(89, first)
	var again := _spawn(90)
	assert_bool(_saves.call(&"server_admit", 90, "Hungry", "key-h")).is_true()
	var stomach: Dictionary = food.call(&"server_stomach", again)
	assert_float(stomach["energy"]).is_equal_approx(31.0, 0.01)
	assert_float(stomach["hydration"]).is_equal_approx(12.0, 0.01)
