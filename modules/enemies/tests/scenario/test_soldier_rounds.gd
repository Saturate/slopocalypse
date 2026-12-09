extends GdUnitTestSuite
## Soldiers' loadouts (#564): the deeper from the camp and the more regular the faction, the
## more premium rounds a soldier carries; the mix is on its gun item, so a picked-up gun holds it.

const ENEMIES := "res://modules/enemies/enemies_module.gd"
const WEAPONS := "res://modules/weapons/weapons_module.gd"
const INVENTORY := "res://modules/inventory/inventory_module.gd"
const FACTIONS := "res://modules/factions/factions_module.gd"

var _enemies: Node
var _inventory: Node


func before_test() -> void:
	var ground: StaticBody3D = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4000.0, 1.0, 4000.0)
	shape.shape = box
	shape.position = Vector3(0.0, -0.5, 0.0)
	ground.add_child(shape)
	add_child(ground)
	add_child(auto_free((load(FACTIONS) as GDScript).new()))
	add_child(auto_free((load(WEAPONS) as GDScript).new()))
	_inventory = auto_free((load(INVENTORY) as GDScript).new())
	add_child(_inventory)
	_enemies = auto_free((load(ENEMIES) as GDScript).new())
	add_child(_enemies)
	# No auto-spawn during the test; a camp round the origin so distance from it is defined.
	(_enemies.get(&"config") as Dictionary)["first_spawn_seconds"] = 1000.0
	var camp := CampLayout.new()
	camp.centre = Vector3.ZERO
	camp.out = Vector3.FORWARD
	camp.right = Vector3.RIGHT
	camp.half = 20.0
	EventBus.publish(&"world.ready", {"spawn": Vector3.ZERO, "camp": camp})


func _chance(faction: String, at: Vector3) -> float:
	return float(_enemies.call(&"_premium_chance", faction, at))


func test_the_premium_odds_rise_with_distance_from_the_camp() -> void:
	# Inside the camp is the nearest band; 1 km out is the deepest.
	assert_float(_chance("militia", Vector3.ZERO)).is_less(_chance("militia", Vector3(1000.0, 0.0, 0.0)))


func test_regulars_carry_more_premium_than_scavengers_at_the_same_distance() -> void:
	var at := Vector3(500.0, 0.0, 0.0)
	assert_float(_chance("regulars", at)).is_greater(_chance("scavengers", at))


func test_a_soldiers_loadout_is_a_full_magazine_of_its_calibre() -> void:
	var rounds: Array = _enemies.call(&"_roll_rounds", "gun_rifle", "militia", Vector3(500.0, 0.0, 0.0))
	assert_int(rounds.size()).is_equal(30)
	for r in rounds:
		assert_bool(HitscanWeapon.round_data(str(r)).is_empty()).override_failure_message(str(r)).is_false()


func test_a_spawned_soldiers_gun_item_carries_its_loadout() -> void:
	var guard: PlayerController = _enemies.call(&"server_spawn_guard", Vector3(500.0, 0.0, 0.0), 0.0, [], "militia")
	await get_tree().process_frame
	var peer := int(guard.get_meta(&"peer_id"))
	var gun: Dictionary = _inventory.call(&"slot_item", peer, "primary")
	assert_bool(gun.is_empty()).override_failure_message("the guard's rifle").is_false()
	var rounds: Array = (gun.get("data", {}) as Dictionary).get("rounds", [])
	assert_int(rounds.size()).is_equal(30)
