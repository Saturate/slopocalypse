extends GdUnitTestSuite
## Armour worn in the gear, hit by real shots (#565): the zone decides whether it counts, the
## round and the class what gets through, and its wear stays with the item.

const PLAYER := "res://modules/player/scenes/player.tscn"
const RIFLE := "res://modules/weapons/scenes/rifle.tscn"
const INVENTORY := "res://modules/inventory/inventory_module.gd"
const ARMOUR := "res://modules/armour/armour_module.gd"
const TRADER := "res://modules/trader/trader_module.gd"
const GUARD := -9001
const VEST := Vector3(0.0, 1.3, 0.0)
const LEGS := Vector3(0.0, 0.4, 0.0)

var _inventory: Node
var _armour: Node
var _shooter: PlayerController
var _rifle: HitscanWeapon
var _guard: PlayerController
var _health: HealthComponent


func before_test() -> void:
	_inventory = auto_free((load(INVENTORY) as GDScript).new())
	add_child(_inventory)
	_armour = auto_free((load(ARMOUR) as GDScript).new())
	add_child(_armour)
	# Soldiers dress themselves by odds; these tests dress them by hand.
	for band: Array in _armour.get(&"config")["soldiers"]["bands"]:
		band[1] = 0.0
		band[2] = 0.0
	_shooter = auto_free((load(PLAYER) as PackedScene).instantiate())
	_shooter.set_meta(&"peer_id", 91)
	add_child(_shooter)
	_rifle = (load(RIFLE) as PackedScene).instantiate()
	_rifle.holder = _shooter
	_shooter.get_node("Head/Camera").add_child(_rifle)
	_guard = _person(GUARD, &"enemies")
	_guard.set_meta(&"team", "enemies")
	_guard.global_position = Vector3(0.0, 0.0, -6.0)
	_health = _guard.get_node("Health") as HealthComponent
	_shooter.set_physics_process(false)
	EventBus.publish(&"player.spawned", {"player": _guard, "local": false, "npc": true})


func _person(peer: int, group: StringName) -> PlayerController:
	var person: PlayerController = auto_free((load(PLAYER) as PackedScene).instantiate())
	person.set_meta(&"peer_id", peer)
	person.add_to_group(group)
	add_child(person)
	person.set_physics_process(false)
	return person


func _shoot(at: Vector3) -> Dictionary:
	var seen: Array[Dictionary] = []
	var listen := func(p: Dictionary) -> void: seen.append(p)
	EventBus.subscribe(&"weapon.landed", listen)
	for i in 3:
		await get_tree().physics_frame
	var origin := (_shooter.get_node("Head") as Node3D).global_position
	_rifle.server_fire(origin, (at - origin).normalized())
	EventBus.unsubscribe(&"weapon.landed", listen)
	return seen[0]


func _wear(slot: String, item: String, data: Dictionary = {}) -> void:
	assert_bool(_inventory.call(&"server_wear", GUARD, slot, item, data)).is_true()


func _condition(slot: String) -> Dictionary:
	var worn: Dictionary = _inventory.call(&"slot_item", GUARD, slot)
	return _armour.call(&"condition", str(worn["item"]), worn["data"])


func _head() -> Vector3:
	return (_guard.get_node("Head") as Node3D).global_position


func test_a_heavy_vest_stops_a_plain_round_and_wears_down() -> void:
	_wear("armour", "armour_6")
	var shot := await _shoot(_guard.global_position + VEST)
	assert_int(shot["armour"]).is_equal(HitscanWeapon.ARMOUR_STOPPED)
	assert_float(_health.max_health - _health.health).is_between(0.5, 10.0)
	assert_float(_condition("armour")["left"]).is_less(100.0)


func test_a_leg_hit_ignores_the_vest() -> void:
	_wear("armour", "armour_6")
	var shot := await _shoot(_guard.global_position + LEGS)
	assert_int(shot["armour"]).is_equal(0)
	assert_float(_health.max_health - _health.health).is_greater(15.0)
	assert_float(_condition("armour")["left"]).is_equal(100.0)


func test_a_helmet_that_stops_the_round_saves_a_soldier_from_the_headshot() -> void:
	_wear("helmet", "helmet_heavy")
	var shot := await _shoot(_head())
	assert_int(shot["armour"]).is_equal(HitscanWeapon.ARMOUR_STOPPED)
	assert_bool(shot["headshot"]).is_true()
	assert_bool(_health.is_dead()).is_false()


func test_a_round_through_the_helmet_still_kills_a_soldier() -> void:
	(_armour.get(&"config")["rules"] as Dictionary)["per_class"] = 0.0
	_wear("helmet", "helmet_heavy")
	var shot := await _shoot(_head())
	assert_int(shot["armour"]).is_equal(HitscanWeapon.ARMOUR_THROUGH)
	assert_bool(_health.is_dead()).is_true()


func test_a_vest_does_not_cover_the_head() -> void:
	_wear("armour", "armour_6")
	await _shoot(_head())
	assert_bool(_health.is_dead()).is_true()


func test_spent_armour_never_goes_below_nothing() -> void:
	_wear("armour", "armour_6", {"durability": 1.0, "most": 100.0})
	await _shoot(_guard.global_position + VEST)
	assert_float(_condition("armour")["left"]).is_equal(0.0)


func test_wear_and_repairs_survive_a_save() -> void:
	var player := _person(92, &"players")
	EventBus.publish(&"player.spawned", {"player": player, "local": false})
	assert_bool(_inventory.call(&"server_wear", 92, "armour", "armour_3", {"durability": 21.0, "most": 52.0})).is_true()
	var saved: Array = _inventory.call(&"server_items_of", 92)
	_inventory.call(&"server_restore_items", 92, saved)
	var worn: Dictionary = _inventory.call(&"slot_item", 92, "armour")
	assert_str(worn["item"]).is_equal("armour_3")
	assert_dict(_armour.call(&"condition", "armour_3", worn["data"])).is_equal({"left": 21.0, "most": 52.0})


func test_dressing_someone_replaces_what_they_wore() -> void:
	_wear("armour", "armour_1")
	assert_bool(_armour.call(&"server_dress", _guard, "armour_6")).is_true()
	assert_str(str((_armour.call(&"server_condition", _guard, "armour") as Dictionary)["item"])).is_equal("armour_6")


func test_heavy_armour_slows_whoever_wears_it_until_it_comes_off() -> void:
	var player := _person(93, &"players")
	EventBus.publish(&"player.spawned", {"player": player, "local": false})
	_inventory.call(&"server_wear", 93, "armour", "armour_6")
	await get_tree().process_frame
	assert_float(player.worn_speed_multiplier).is_equal_approx(0.82, 0.001)
	var gear: InventoryGear = _inventory.call(&"grid_of", 93)
	gear.remove(int(_inventory.call(&"slot_item", 93, "armour")["uid"]))
	_inventory.call(&"_send", 93)
	await get_tree().process_frame
	assert_float(player.worn_speed_multiplier).is_equal(1.0)


func test_soldiers_deep_in_the_map_wear_worn_armour() -> void:
	for band: Array in _armour.get(&"config")["soldiers"]["bands"]:
		band[1] = 1.0
		band[2] = 1.0
	var soldier := _person(-9002, &"enemies")
	soldier.set_meta(&"faction", "regulars")
	EventBus.publish(&"player.spawned", {"player": soldier, "local": false, "npc": true})
	for slot: String in ["armour", "helmet"]:
		var worn: Dictionary = _inventory.call(&"slot_item", -9002, slot)
		assert_dict(worn).is_not_empty()
		var now: Dictionary = _armour.call(&"condition", str(worn["item"]), worn["data"])
		assert_float(now["left"]).is_less(float(now["most"]))


func test_repairing_what_you_looted_never_pays() -> void:
	if not ResourceLoader.exists(TRADER):
		return
	var trader: Node = auto_free((load(TRADER) as GDScript).new())
	add_child(trader)
	var items: Dictionary = _armour.get(&"config")["items"]
	for item: String in items:
		var most := float(items[item]["durability"])
		for left in range(0, int(most), 5):
			var data := {"durability": float(left), "most": most}
			var offer: Dictionary = trader.call(&"appraise", item, data)
			if (offer["mended"] as Dictionary).is_empty():
				continue
			var gained := int(trader.call(&"worn_value", item, 1, offer["mended"])) - int(trader.call(&"worn_value", item, 1, data))
			assert_int(gained).override_failure_message("%s at %d" % [item, left]).is_less_equal(int(offer["tokens"]))


func test_every_piece_is_an_item_that_fits_its_slot() -> void:
	var items: Dictionary = _armour.get(&"config")["items"]
	for item: String in items:
		assert_str(str((_inventory.call(&"item_info", item) as Dictionary).get("kind", ""))).is_equal(str(items[item]["slot"]))
		assert_object(auto_free(_inventory.call(&"item_model", item))).is_not_null()


class HalvingWall extends StaticBody3D:
	func bullet_exit(point: Vector3, direction: Vector3, _damage: float, _penetration: float) -> Dictionary:
		return {"exit": point + direction * 0.4, "scale": 0.5}


func _wear_of_a_shot() -> float:
	var before := float(_condition("armour")["left"])
	await _shoot(_guard.global_position + VEST)
	return before - float(_condition("armour")["left"])


func test_a_round_slowed_by_a_wall_wears_the_vest_less() -> void:
	_wear("armour", "armour_6")
	var straight := await _wear_of_a_shot()
	_rifle.rules.start_reload_to(30)
	await get_tree().create_timer(3.0).timeout
	var wall: HalvingWall = auto_free(HalvingWall.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4.0, 4.0, 0.2)
	shape.shape = box
	wall.add_child(shape)
	add_child(wall)
	wall.global_position = Vector3(0.0, 1.0, -3.0)
	assert_float(await _wear_of_a_shot()).is_equal_approx(straight * 0.5, 0.01)


func test_a_late_joiner_sees_and_slows_people_who_appear_after_the_news() -> void:
	_armour.call(&"_catch_up", {94: {"armour": "armour_6"}})
	var late := _person(94, &"players")
	EventBus.publish(&"player.spawned", {"player": late, "local": false})
	assert_float(late.worn_speed_multiplier).is_equal_approx(0.82, 0.001)
