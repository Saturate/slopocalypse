extends GdUnitTestSuite
## A headshot kills a soldier however hurt they already are (#567).

const PLAYER := "res://modules/player/scenes/player.tscn"
const BODY := "res://modules/body/body_module.gd"


func test_a_headshot_kills_a_soldier_already_hurt_in_the_chest() -> void:
	add_child(auto_free((load(BODY) as GDScript).new()))
	var soldier: PlayerController = auto_free((load(PLAYER) as PackedScene).instantiate())
	soldier.set_meta(&"team", "enemies")
	soldier.set_meta(&"peer_id", 40)
	add_child(soldier)
	EventBus.publish(&"player.spawned", {"player": soldier, "local": false})
	var health := soldier.get_node(^"Health") as HealthComponent
	health.server_apply_damage(75.0, null, &"chest", &"other")
	assert_float(health.health).is_greater(0.0)
	var weapon: HitscanWeapon = auto_free(HitscanWeapon.new())
	health.server_apply_damage(float(weapon.call(&"_damage_for", soldier, true, health, 25.0)), null, &"head", &"round")
	assert_float(health.health).is_equal(0.0)
