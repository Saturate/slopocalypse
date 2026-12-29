extends GdUnitTestSuite
## Round types (#564): the damage comes from the round fired, not the gun. Each round
## carries its own damage (rounds.json), the gun's barrel-length factor scales it, a mixed
## magazine fires its rounds in load order (last loaded first), and a shorter barrel hits
## softer. Shots go into a plate overhead, so the event's `round_damage` is what the round
## carried with nothing left of a target's health to cut it short.

const PLAYER := "res://modules/player/scenes/player.tscn"
const INVENTORY := "res://modules/inventory/inventory_module.gd"
const WEAPONS := "res://modules/weapons/weapons_module.gd"
const WALL := "res://modules/weapons/tests/scenario/pass_through_wall.gd"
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
	EventBus.subscribe(&"weapon.landed", _on_fired)
	var plate: StaticBody3D = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4.0, 0.4, 4.0)
	shape.shape = box
	plate.add_child(shape)
	add_child(plate)
	plate.global_position = Vector3(0.0, 105.0, 0.0)
	await get_tree().physics_frame


func after_test() -> void:
	EventBus.unsubscribe(&"weapon.landed", _on_fired)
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


## One shot into the plate overhead: nobody is hit, so the event says what the round carried.
func _fire_away() -> void:
	var gun := _gun()
	gun.rules.tick(1.0)
	gun.server_fire(Vector3(0.0, 100.0, 0.0), Vector3.UP)


## A stand-in wall across the line of fire at z=-5, with the given `resistance`.
func _wall(resistance: float) -> StaticBody3D:
	var wall: StaticBody3D = auto_free(StaticBody3D.new())
	wall.set_script(load(WALL))
	wall.set("resistance", resistance)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4.0, 4.0, 0.2)
	shape.shape = box
	wall.add_child(shape)
	add_child(wall)
	wall.global_position = Vector3(0.0, 1.5, -5.0)
	return wall


## One shot straight ahead, at the wall.
func _fire_at_wall() -> void:
	var gun := _gun()
	gun.rules.tick(1.0)
	gun.server_fire(Vector3(0.0, 1.65, 0.0), Vector3.FORWARD)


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


func test_a_round_stops_where_its_penetration_does_not_beat_the_wall() -> void:
	# A wall of resistance 30: the 5.56 FMJ (penetration 20) stops at it, the 5.56 AP
	# (45) goes on through. The same wall, decided by the round's penetration.
	_wall(30.0)
	# Something further on for the round that gets through to land in.
	_wall(100.0).global_position.z = -9.0
	await get_tree().physics_frame  # let the wall register in the physics space
	_load(["ammo_556"])
	_shots.clear()
	_fire_at_wall()
	assert_int(_shots.size()).override_failure_message("the FMJ stops at the wall").is_equal(1)
	_load(["ammo_556_ap"])
	_shots.clear()
	_fire_at_wall()
	# The AP goes on: a second stretch, from the wall's far side, marked `through`.
	assert_int(_shots.size()).override_failure_message("the AP goes on through").is_equal(2)
	assert_bool(bool(_shots[1]["through"])).is_true()


func test_only_tracer_rounds_carry_the_tracer_flag() -> void:
	# The flag is on the round's data, decided by the server and replayed with the shot.
	_load(["ammo_556"])
	_fire_away()
	assert_bool(bool(_shots[0].get("tracer", false))).override_failure_message("the FMJ is not a tracer").is_false()
	_load(["ammo_556_tracer"])
	_shots.clear()
	_fire_away()
	assert_bool(bool(_shots[0].get("tracer", false))).override_failure_message("the tracer round is a tracer").is_true()
