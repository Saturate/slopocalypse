extends GdUnitTestSuite
## A player's gun fires the rounds in its magazine (#563, slice 4): it starts with what its
## magazine holds (a new player's is empty), each shot takes a round off the gun item, a
## reload takes the fullest magazine that fits from rig, pockets or backpack and puts the
## old one back with its rounds, there is no reload without one, and fitting or removing a
## magazine part keeps its rounds.

const PLAYER := "res://modules/player/scenes/player.tscn"
const INVENTORY := "res://modules/inventory/inventory_module.gd"
const WEAPONS := "res://modules/weapons/weapons_module.gd"
const PEER := 93

var _inventory: Node
var _weapons: Node
var _player: PlayerController


func before_test() -> void:
	Net.extra_args = PackedStringArray()
	_inventory = auto_free((load(INVENTORY) as GDScript).new())
	add_child(_inventory)
	_weapons = auto_free((load(WEAPONS) as GDScript).new())
	add_child(_weapons)
	_player = auto_free((load(PLAYER) as PackedScene).instantiate())
	_player.set_meta(&"peer_id", PEER)
	_player.add_to_group(&"players")
	add_child(_player)
	_player.set_physics_process(false)
	EventBus.publish(&"player.spawned", {"player": _player, "local": false})


func _gun(slot: String = "primary") -> HitscanWeapon:
	return _player.get_node("Head/Camera").get_node_or_null("Weapon_" + slot) as HitscanWeapon


func _gun_rounds(slot: String = "primary") -> Array:
	return ((_inventory.call(&"slot_item", PEER, slot) as Dictionary).get("data", {}) as Dictionary).get("rounds", [])


func _mags(item: String) -> Array:
	return (_inventory.call(&"grid_of", PEER) as InventoryGear).all_items().filter(func(p: Dictionary) -> bool: return str(p["item"]) == item and p.has("grid"))


## Takes the kit's full 45-round spare away, so the magazines a test gives are the only ones.
func _without_kit_spare() -> void:
	var gear: InventoryGear = _inventory.call(&"grid_of", PEER)
	for placed: Dictionary in _mags("mag_ar_45"):
		gear.remove(int(placed["uid"]))


func _tick(gun: HitscanWeapon, seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		gun.rules.tick(0.05)
		t += 0.05


func _fire(gun: HitscanWeapon) -> void:
	gun.rules.tick(1.0)
	gun.server_fire(Vector3(0, 100, 0), Vector3.UP)


func test_a_new_players_rifle_starts_empty_and_a_reload_loads_the_full_spare() -> void:
	var gun := _gun()
	assert_int(gun.rules.ammo()).is_equal(0)
	gun.request_reload()
	# The kit's spare is a 45: a different part, so the build changes and the gun is rebuilt.
	await get_tree().process_frame
	gun = _gun()
	_tick(gun, float(gun.stats["reload_seconds"]) + 0.1)
	assert_int(gun.rules.ammo()).is_equal(45)
	assert_int(_gun_rounds().size()).is_equal(45)
	# The empty 30 it had is back in the gear.
	assert_int(_mags("mag_ar_30").size()).is_equal(1)


func test_each_shot_takes_a_round_off_the_gun() -> void:
	_without_kit_spare()
	_inventory.call(&"server_give", PEER, "mag_ar_30", {"rounds": ["ammo_556", "ammo_556", "ammo_556"]})
	var gun := _gun()
	gun.request_reload()
	_tick(gun, float(gun.stats["reload_seconds"]) + 0.1)
	assert_int(gun.rules.ammo()).is_equal(3)
	_fire(gun)
	_fire(gun)
	assert_int(gun.rules.ammo()).is_equal(1)
	assert_int(_gun_rounds().size()).is_equal(1)


func test_a_gun_replaced_by_its_own_reload_does_not_fire_that_tick() -> void:
	var old := _gun()
	old._draw_left = 0.0
	old._trigger_was_down = false
	_player.intent().reload = true
	_player.intent().fire = true
	old._physics_tick(1.0 / 60.0)
	assert_bool(old.is_inside_tree()).is_false()
	assert_object(_gun()).is_not_same(old)
	assert_int(_gun_rounds().size()).is_equal(45)


func test_a_reload_takes_the_fullest_and_puts_the_old_one_back_with_its_rounds() -> void:
	_without_kit_spare()
	_inventory.call(&"server_give", PEER, "mag_ar_30", {"rounds": ["ammo_556", "ammo_556"]})
	_inventory.call(&"server_give", PEER, "mag_ar_30", {"rounds": ["ammo_556", "ammo_556", "ammo_556", "ammo_556", "ammo_556"]})
	var gun := _gun()
	gun.request_reload()
	_tick(gun, float(gun.stats["reload_seconds"]) + 0.1)
	assert_int(gun.rules.ammo()).is_equal(5)
	_fire(gun)
	gun.request_reload()
	_tick(gun, float(gun.stats["reload_seconds"]) + 0.1)
	# The two-round magazine is the fullest 30 left; the gun's four go back in its place.
	assert_int(gun.rules.ammo()).is_equal(2)
	var loads := _mags("mag_ar_30").map(func(p: Dictionary) -> int: return (_inventory.call(&"rounds_of", int(p["uid"])) as Array).size())
	assert_bool(loads.has(4)).is_true()


func test_no_magazine_with_rounds_no_reload() -> void:
	# The kit's full 45 out of the way: nothing loaded that fits.
	_without_kit_spare()
	var said := []
	var hear := func(p: Dictionary) -> void: said.append(p)
	EventBus.subscribe(&"weapons.no_magazine", hear)
	var gun := _gun()
	gun.request_reload()
	EventBus.unsubscribe(&"weapons.no_magazine", hear)
	assert_bool(gun.rules.is_reloading()).is_false()
	assert_int(said.size()).is_equal(1)


func test_taking_a_magazine_part_off_keeps_its_rounds() -> void:
	# Three rounds into the fitted 30 by hand (as a reload of a 30 would put them there).
	var gun := _gun()
	var rifle := int((_inventory.call(&"slot_item", PEER, "primary") as Dictionary)["uid"])
	var data: Dictionary = (_inventory.call(&"data_of", rifle) as Dictionary).duplicate(true)
	data["rounds"] = ["ammo_556", "ammo_556", "ammo_556"]
	_inventory.call(&"server_set_item_data", PEER, rifle, data)
	var build: Dictionary = (gun.get_meta(&"build", {}) as Dictionary).duplicate()
	build["magazine"] = "mag_ar_45"
	assert_bool(_weapons.call(&"server_set_build", PEER, build)).is_true()
	# The 45 fitted is the kit's full one; the 30 that came off holds the gun's three.
	assert_int(_gun_rounds().size()).is_equal(45)
	var loads := _mags("mag_ar_30").map(func(p: Dictionary) -> int: return (_inventory.call(&"rounds_of", int(p["uid"])) as Array).size())
	assert_bool(loads.has(3)).is_true()


func test_a_revolver_loads_loose_rounds_one_at_a_time() -> void:
	# The starting pistol out, a Python in its place.
	var gear: InventoryGear = _inventory.call(&"grid_of", PEER)
	gear.remove(int((_inventory.call(&"slot_item", PEER, "secondary") as Dictionary)["uid"]))
	assert_bool(_inventory.call(&"server_give", PEER, "gun_python")).is_true()
	await get_tree().process_frame
	_inventory.call(&"server_give", PEER, "ammo_357", {"count": 3})
	var gun := _gun("secondary")
	assert_bool(gun.round_by_round).is_true()
	assert_int(gun.rules.ammo()).is_equal(0)
	gun.request_reload()
	for i in 80:
		gun._physics_tick(0.05)
	assert_int(gun.rules.ammo()).is_equal(3)
	assert_int(_gun_rounds("secondary").size()).is_equal(3)
	assert_int(int(_inventory.call(&"count", PEER, "ammo_357"))).is_equal(0)


func test_guns_magazines_and_rounds_show_their_calibre() -> void:
	assert_str(str(_inventory.call(&"calibre_shown", "mag_ar_30"))).is_equal("5.56x45")
	assert_str(str(_inventory.call(&"calibre_shown", "ammo_357"))).is_equal(".357 Magnum")
	assert_str(str(_inventory.call(&"calibre_shown", "gun_python"))).is_equal(".357 Magnum")
	assert_str(str(_inventory.call(&"calibre_shown", "medkit"))).is_empty()


func test_a_gun_of_the_same_build_with_rounds_in_it_holds_them() -> void:
	# As a save restore does: the slot's gun is replaced by one of the same build, loaded.
	var gun := _gun()
	assert_int(gun.rules.ammo()).is_equal(0)
	var data: Dictionary = ((_inventory.call(&"slot_item", PEER, "primary") as Dictionary).get("data", {}) as Dictionary).duplicate(true)
	data["rounds"] = ["ammo_556", "ammo_556", "ammo_556", "ammo_556"]
	_inventory.call(&"server_set_slot_data", PEER, "primary", data)
	assert_object(_gun()).is_same(gun)
	assert_int(gun.rules.ammo()).is_equal(4)


func test_rebuilding_a_loaded_revolver_takes_no_loose_rounds() -> void:
	var gear: InventoryGear = _inventory.call(&"grid_of", PEER)
	gear.remove(int((_inventory.call(&"slot_item", PEER, "secondary") as Dictionary)["uid"]))
	assert_bool(_inventory.call(&"server_give", PEER, "gun_python", {"rounds": ["ammo_357", "ammo_357", "ammo_357", "ammo_357", "ammo_357", "ammo_357"]})).is_true()
	await get_tree().process_frame
	_inventory.call(&"server_give", PEER, "ammo_357", {"count": 6})
	var gun := _gun("secondary")
	_weapons.call(&"_feed", _player, "secondary", gun, true)
	for i in 40:
		gun._physics_tick(0.05)
	assert_int(gun.rules.ammo()).is_equal(6)
	assert_int(_gun_rounds("secondary").size()).is_equal(6)
	assert_int(int(_inventory.call(&"count", PEER, "ammo_357"))).is_equal(6)


## The bench bot (#622): a supplied player's spare magazines are refilled, so a bot that
## fires its magazine dry and reloads keeps firing through the run instead of going dry.
func test_a_supplied_player_keeps_reloading_full_magazines() -> void:
	Net.extra_args = PackedStringArray(["--supplied"])
	var peer := 94
	var player: PlayerController = auto_free((load(PLAYER) as PackedScene).instantiate())
	player.set_meta(&"peer_id", peer)
	player.add_to_group(&"players")
	add_child(player)
	player.set_physics_process(false)
	EventBus.publish(&"player.spawned", {"player": player, "local": false})
	await get_tree().process_frame
	var gun := player.get_node("Head/Camera").get_node_or_null("Weapon_primary") as HitscanWeapon
	# The first reload fits the kit's full 45 (a different part, so the gun is rebuilt).
	gun.request_reload()
	await get_tree().process_frame
	gun = player.get_node("Head/Camera").get_node_or_null("Weapon_primary") as HitscanWeapon
	_tick(gun, float(gun.stats["reload_seconds"]) + 0.1)
	assert_int(gun.rules.ammo()).is_equal(45)
	# The bot fires it dry; the 30 that came off goes back to the rig.
	while gun.rules.ammo() > 0:
		_fire(gun)
	# physics_frame fires before the tick, so one more frame for the supply pass to have run.
	for i in 2:
		await get_tree().physics_frame
	# The next reload finds the returned magazine refilled.
	gun.request_reload()
	await get_tree().process_frame
	gun = player.get_node("Head/Camera").get_node_or_null("Weapon_primary") as HitscanWeapon
	_tick(gun, float(gun.stats["reload_seconds"]) + 0.1)
	assert_int(gun.rules.ammo()).is_equal(30)
	# And again: the 45 comes back full.
	while gun.rules.ammo() > 0:
		_fire(gun)
	for i in 2:
		await get_tree().physics_frame
	gun.request_reload()
	await get_tree().process_frame
	gun = player.get_node("Head/Camera").get_node_or_null("Weapon_primary") as HitscanWeapon
	_tick(gun, float(gun.stats["reload_seconds"]) + 0.1)
	assert_int(gun.rules.ammo()).is_equal(45)
