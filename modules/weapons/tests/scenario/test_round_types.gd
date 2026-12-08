extends GdUnitTestSuite
## Round types (#564): the damage comes from the round fired, not the gun. Each round
## carries its own damage (rounds.json), the gun's barrel-length factor scales it, a mixed
## magazine fires its rounds in load order (last loaded first), and a shorter barrel hits
## softer. Shots go into the sky, so the event's `round_damage` is what the round carried
## with nothing left of a target's health to cut it short.

const PLAYER := "res://modules/player/scenes/player.tscn"
const INVENTORY := "res://modules/inventory/inventory_module.gd"
const WEAPONS := "res://modules/weapons/weapons_module.gd"
const PEER := 93

var _inventory: Node
var _weapons: Node
var _player: PlayerController
var _shots: Array[Dictionary] = []


func before_test() -> void:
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
	EventBus.subscribe(&"weapon.fired", _on_fired)


func after_test() -> void:
	EventBus.unsubscribe(&"weapon.fired", _on_fired)
	_shots.clear()


func _on_fired(p: Dictionary) -> void:
	_shots.append(p)


func _gun() -> HitscanWeapon:
	return _player.get_node("Head/Camera").get_node_or_null("Weapon_primary") as HitscanWeapon


## What `round_id` carries through this gun: the round's damage times the barrel's factor.
func _deals(round_id: String) -> float:
	return float(HitscanWeapon.round_data(round_id)["damage"]) * float(_gun().stats["damage"])


## Puts `rounds` (item ids, in load order) in the gun and waits out the reload.
func _load(rounds: Array) -> void:
	var gear: InventoryGear = _inventory.call(&"grid_of", PEER)
	for placed: Dictionary in gear.all_items():
		if str(placed["item"]).begins_with("mag_") and placed.has("grid"):
			gear.remove(int(placed["uid"]))
	_inventory.call(&"server_give", PEER, "mag_ar_30", {"rounds": rounds})
	var gun := _gun()
	gun.request_reload()
	var t := 0.0
	while t < float(gun.stats["reload_seconds"]) + 0.1:
		gun.rules.tick(0.05)
		t += 0.05


## One shot into the sky: nothing is hit, so the event carries only what the round carried.
func _fire_away() -> void:
	var gun := _gun()
	gun.rules.tick(1.0)
	gun.server_fire(Vector3(0.0, 100.0, 0.0), Vector3.UP)


func test_the_damage_comes_from_the_round_fired() -> void:
	_load(["ammo_556"])
	_fire_away()
	assert_float(_shots[0]["round_damage"]).override_failure_message("FMJ").is_equal(_deals("ammo_556"))
	_load(["ammo_556_ap"])
	_fire_away()
	assert_float(_shots[1]["round_damage"]).override_failure_message("AP").is_equal(_deals("ammo_556_ap"))
	# The AP round carries less than the FMJ: its damage is in its own data.
	assert_float(_deals("ammo_556_ap")).is_less(_deals("ammo_556"))


func test_a_mixed_magazine_fires_in_load_order() -> void:
	# Loaded FMJ (25), then AP (20), then soft point (30): the soft point (last loaded)
	# fires first. The three carry different damage, so the order is what is checked.
	_load(["ammo_556", "ammo_556_ap", "ammo_556_sp"])
	_fire_away()
	_fire_away()
	_fire_away()
	var carried: Array = _shots.map(func(p: Dictionary) -> float: return float(p["round_damage"]))
	assert_float(carried[0]).override_failure_message("first shot").is_equal(_deals("ammo_556_sp"))
	assert_float(carried[1]).override_failure_message("second shot").is_equal(_deals("ammo_556_ap"))
	assert_float(carried[2]).override_failure_message("third shot").is_equal(_deals("ammo_556"))


func test_the_barrel_factor_scales_the_round() -> void:
	var standard := float(_gun().stats["damage"])
	# The CQB build's shorter barrel: a smaller factor on the same round.
	assert_bool(_weapons.call(&"server_set_build", PEER, GunAssembly.build("ar_cqb"))).is_true()
	await get_tree().process_frame
	var gun := _gun()
	assert_float(float(gun.stats["damage"])).is_less(standard)
	# The rebuild started an empty reload; let it finish so a fresh one can load.
	var t := 0.0
	while t < float(gun.stats["reload_seconds"]) + 0.1:
		gun.rules.tick(0.05)
		t += 0.05
	# Reload for the rebuilt gun, then fire the same round through the shorter barrel.
	_load(["ammo_556", "ammo_556", "ammo_556"])
	_fire_away()
	assert_float(_shots[0]["round_damage"]).is_equal(float(HitscanWeapon.round_data("ammo_556")["damage"]) * float(gun.stats["damage"]))
