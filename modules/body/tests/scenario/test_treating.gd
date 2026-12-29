extends GdUnitTestSuite
## Treating yourself and a teammate, and severed limbs as items (#567).

const PLAYER := "res://modules/player/scenes/player.tscn"
const INVENTORY := "res://modules/inventory/inventory_module.gd"
const BODY := "res://modules/body/body_module.gd"
const ANA := 71
const BO := 72

var _inventory: Node
var _module: Node
var _ana: PlayerController
var _bo: PlayerController


func before_test() -> void:
	_inventory = auto_free((load(INVENTORY) as GDScript).new())
	add_child(_inventory)
	_module = auto_free((load(BODY) as GDScript).new())
	add_child(_module)
	_module.set_physics_process(false)
	_ana = _person(ANA, "Ana", Vector3.ZERO)
	_bo = _person(BO, "Bo", Vector3(1.0, 0.0, 0.0))


func _person(peer: int, named: String, at: Vector3) -> PlayerController:
	var person: PlayerController = auto_free((load(PLAYER) as PackedScene).instantiate())
	person.set_meta(&"peer_id", peer)
	person.set_meta(&"player_name", named)
	person.add_to_group(&"players")
	add_child(person)
	person.set_physics_process(false)
	person.global_position = at
	EventBus.publish(&"player.spawned", {"player": person, "local": false})
	return person


func _part(who: PlayerController, part: String) -> Dictionary:
	return (_module.call(&"model_of", who) as BodyModel).body["parts"][part]


func _run(seconds: float) -> void:
	for i in int(seconds * 60.0):
		_module.call(&"_physics_process", 1.0 / 60.0)


func _count(peer: int, item: String) -> int:
	return int(_inventory.call(&"count", peer, item))


func _give(peer: int, item: String, data: Dictionary = {}) -> void:
	assert_bool(_inventory.call(&"server_give", peer, item, data)).is_true()


func test_a_bandage_takes_its_time_and_is_used_up() -> void:
	_part(_ana, "chest")["bleeding"] = BodyRules.Bleeding.LIGHT
	var had := _count(ANA, "bandage")
	assert_bool(_inventory.call(&"server_use", ANA, "bandage")).is_true()
	_run(2.0)
	assert_int(_part(_ana, "chest")["bleeding"]).is_equal(BodyRules.Bleeding.LIGHT)
	_run(1.0)
	assert_int(_part(_ana, "chest")["bleeding"]).is_equal(BodyRules.Bleeding.NONE)
	assert_int(_count(ANA, "bandage")).is_equal(had - 1)


func test_moving_or_firing_stops_it_and_keeps_the_item() -> void:
	for disturb: Callable in [func() -> void: _ana.velocity = Vector3(3.0, 0.0, 0.0), func() -> void: _ana.intent().fire = true]:
		_part(_ana, "chest")["bleeding"] = BodyRules.Bleeding.LIGHT
		var had := _count(ANA, "bandage")
		assert_bool(_inventory.call(&"server_use", ANA, "bandage")).is_true()
		_run(1.0)
		disturb.call()
		_run(3.0)
		assert_int(_part(_ana, "chest")["bleeding"]).is_equal(BodyRules.Bleeding.LIGHT)
		assert_int(_count(ANA, "bandage")).is_equal(had)
		_ana.velocity = Vector3.ZERO
		_ana.intent().fire = false


func test_nothing_is_spent_on_a_sound_body() -> void:
	var had := _count(ANA, "medkit")
	assert_bool(_inventory.call(&"server_use", ANA, "medkit")).is_false()
	assert_int(_count(ANA, "medkit")).is_equal(had)


func test_a_first_aid_kit_heals_and_lasts_a_few_uses() -> void:
	var had := _count(ANA, "medkit")
	var uses := int(_module.get(&"config")["treatments"]["medkit"]["uses"])
	for i in uses:
		_part(_ana, "chest")["health"] = 20.0
		assert_bool(_inventory.call(&"server_use", ANA, "medkit")).is_true()
		_run(5.0)
		assert_float(_part(_ana, "chest")["health"]).is_equal(85.0)
		assert_int(_count(ANA, "medkit")).is_equal(had - 1 if i == uses - 1 else had)


func test_a_teammate_in_reach_is_treated_with_the_medics_item() -> void:
	_part(_bo, "left_leg")["bleeding"] = BodyRules.Bleeding.HEAVY
	var mine := _count(ANA, "tourniquet")
	var theirs := _count(BO, "tourniquet")
	assert_bool(_module.call(&"server_treat", ANA, BO, "tourniquet")).is_true()
	_run(2.0)
	assert_bool(_part(_bo, "left_leg")["tourniquet"]).is_true()
	assert_int(_count(ANA, "tourniquet")).is_equal(mine - 1)
	assert_int(_count(BO, "tourniquet")).is_equal(theirs)


func test_a_teammate_out_of_reach_is_not() -> void:
	_part(_bo, "left_leg")["bleeding"] = BodyRules.Bleeding.HEAVY
	_bo.global_position = Vector3(9.0, 0.0, 0.0)
	assert_bool(_module.call(&"server_treat", ANA, BO, "tourniquet")).is_false()


func _sever(who: PlayerController, part: String) -> Node:
	var model := _module.call(&"model_of", who) as BodyModel
	(model.body["parts"][part] as Dictionary).merge({"health": 0.0, "gone": true}, true)
	model.severed.emit(part)
	var found: Array[Node] = []
	for node in get_tree().root.find_children("*", "LootItem", true, false):
		if str(node.get(&"item")) == "limb_leg":
			found.append(node)
	return found.back() if not found.is_empty() else null


func test_a_severed_leg_drops_and_surgery_puts_it_back() -> void:
	var leg := _sever(_bo, "left_leg")
	_inventory.call(&"server_restore_items", ANA, [])
	_give(ANA, "limb_leg", leg.get_meta(&"data"))
	_give(ANA, "surgery_kit")
	assert_bool(_module.call(&"server_treat", ANA, BO, "surgery_kit")).is_true()
	_run(13.0)
	assert_bool(_part(_bo, "left_leg")["gone"]).is_false()
	assert_float(_part(_bo, "left_leg")["most"]).is_less(65.0)
	assert_int(_count(ANA, "limb_leg")).is_equal(0)


func test_a_limb_on_the_ground_goes_when_it_spoils() -> void:
	var leg := _sever(_bo, "left_leg")
	_inventory.call(&"server_clear_spoiled", Time.get_unix_time_from_system())
	assert_bool(leg.is_queued_for_deletion()).is_false()
	_inventory.call(&"server_clear_spoiled", Time.get_unix_time_from_system() + 16.0 * 60.0)
	assert_bool(leg.is_queued_for_deletion()).is_true()


func test_surgery_on_yourself_takes_twice_as_long() -> void:
	_part(_ana, "stomach")["health"] = 0.0
	_give(ANA, "surgery_kit")
	assert_bool(_module.call(&"server_treat", ANA, ANA, "surgery_kit")).is_true()
	_run(13.0)
	assert_float(_part(_ana, "stomach")["health"]).is_equal(0.0)
	_run(12.0)
	assert_float(_part(_ana, "stomach")["health"]).is_greater(0.0)


func test_someone_elses_leg_or_a_spoiled_one_does_not_fit() -> void:
	(_part(_bo, "left_leg") as Dictionary).merge({"health": 0.0, "gone": true}, true)
	_inventory.call(&"server_restore_items", ANA, [])
	_give(ANA, "surgery_kit")
	var fresh := Time.get_unix_time_from_system() + 600.0
	_give(ANA, "limb_leg", {"owner": "Cy", "part": "left_leg", "spoils_at": fresh})
	assert_bool(_module.call(&"server_treat", ANA, BO, "surgery_kit")).is_false()
	_inventory.call(&"server_take", ANA, "limb_leg")
	_give(ANA, "limb_leg", {"owner": Treating.owner_id(_bo), "part": "left_leg", "spoils_at": 5.0})
	assert_bool(_module.call(&"server_treat", ANA, BO, "surgery_kit")).is_false()


func test_a_medic_who_leaves_does_not_stop_everyone_elses_treatment() -> void:
	_part(_bo, "chest")["bleeding"] = BodyRules.Bleeding.LIGHT
	_part(_ana, "chest")["bleeding"] = BodyRules.Bleeding.LIGHT
	assert_bool(_module.call(&"server_treat", ANA, BO, "bandage")).is_true()
	assert_bool(_module.call(&"server_treat", BO, BO, "bandage")).is_true()
	_run(0.5)
	var told: Array[Dictionary] = []
	(_module.get(&"_treating") as Treating).changed.connect(func(job: Dictionary) -> void: told.append(job))
	_ana.free()
	assert_int(told.size()).is_equal(1)
	assert_float(told[0]["seconds"]).is_equal(0.0)
	_run(3.0)
	assert_int(_part(_bo, "chest")["bleeding"]).is_equal(BodyRules.Bleeding.NONE)


func test_only_players_are_treated() -> void:
	_bo.remove_from_group(&"players")
	_bo.add_to_group(&"enemies")
	_part(_bo, "chest")["bleeding"] = BodyRules.Bleeding.LIGHT
	assert_bool(_module.call(&"server_treat", ANA, BO, "bandage")).is_false()


func test_a_used_kit_and_a_limb_sell_for_less() -> void:
	var kit := {"item": "medkit", "data": {"uses": 1}, "share": 1.0}
	var limb := {"item": "limb_leg", "data": {}, "share": 1.0}
	EventBus.publish(&"trader.appraise", kit)
	EventBus.publish(&"trader.appraise", limb)
	assert_float(kit["share"]).is_equal_approx(1.0 / 3.0, 0.001)
	assert_float(limb["share"]).is_equal(0.0)


func test_every_medical_item_and_limb_has_a_model_on_the_ground() -> void:
	for item: String in ["medkit", "bandage", "tourniquet", "hemostatic", "splint", "painkillers", "surgery_kit", "limb_arm", "limb_leg", "limb_arm_soldier", "limb_leg_soldier"]:
		var info: Dictionary = _inventory.call(&"item_info", item)
		assert_bool(_inventory.call(&"has_own_model", str(info["model"]))).override_failure_message(item).is_true()


func test_health_follows_the_worst_part_that_can_kill() -> void:
	var health := _ana.get_node(^"Health") as HealthComponent
	health.server_apply_damage(60.0, null, &"chest", &"other")
	assert_float(health.health).is_less(35.0)


func test_the_nearest_teammate_who_is_there_is_offered_first() -> void:
	var me := _person(1, "Me", Vector3(0.0, 0.0, 1.0))
	_bo.global_position = Vector3(0.5, 0.0, 1.0)
	assert_array(_module.call(&"people_in_reach")).is_equal([1, BO, ANA])
	_bo.process_mode = Node.PROCESS_MODE_DISABLED
	assert_array(_module.call(&"people_in_reach")).is_equal([1, ANA])
	assert_object(me).is_not_null()


func test_closing_the_game_mid_treatment_raises_nothing() -> void:
	_part(_ana, "chest")["bleeding"] = BodyRules.Bleeding.LIGHT
	assert_bool(_module.call(&"server_treat", ANA, ANA, "bandage")).is_true()
	remove_child(_module)
	await assert_error(func() -> void: _ana.free()).is_success()
	add_child(_module)


func test_a_soldiers_limb_lands_under_them_not_on_their_head() -> void:
	var ground: StaticBody3D = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(50.0, 1.0, 50.0)
	shape.shape = box
	shape.position = Vector3(0.0, -0.5, 0.0)
	ground.add_child(shape)
	add_child(ground)
	_bo.remove_from_group(&"players")
	_bo.add_to_group(&"enemies")
	await get_tree().physics_frame
	await get_tree().physics_frame
	var limb := _inventory.call(&"server_drop_loot", "limb_leg_soldier", _bo.global_position) as Node3D
	assert_float(limb.global_position.y).is_equal_approx(0.0, 0.05)
