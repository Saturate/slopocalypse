extends GdUnitTestSuite
## Real shots, blasts and falls on a body in parts (#567).

const PLAYER := "res://modules/player/scenes/player.tscn"
const RIFLE := "res://modules/weapons/scenes/rifle.tscn"
const BODY := "res://modules/body/body_module.gd"

var _module: Node
var _shooter: PlayerController
var _rifle: HitscanWeapon
var _target: PlayerController
var _health: HealthComponent


func before_test() -> void:
	_module = auto_free((load(BODY) as GDScript).new())
	add_child(_module)
	_module.set_physics_process(false)
	_shooter = _person(91, &"players")
	# Each gun rolls its spread from its own seed: enough at 6 m to miss an arm now and then.
	_shooter.aim_spread_multiplier = 0.0
	_rifle = (load(RIFLE) as PackedScene).instantiate()
	_rifle.holder = _shooter
	_shooter.get_node("Head/Camera").add_child(_rifle)
	_target = _person(-9001, &"enemies")
	_target.set_meta(&"team", "enemies")
	_target.global_position = Vector3(0.0, 0.0, -6.0)
	_health = _target.get_node("Health") as HealthComponent
	EventBus.publish(&"player.spawned", {"player": _target, "local": false, "npc": true})


func _person(peer: int, group: StringName) -> PlayerController:
	var person: PlayerController = auto_free((load(PLAYER) as PackedScene).instantiate())
	person.set_meta(&"peer_id", peer)
	person.add_to_group(group)
	add_child(person)
	person.set_physics_process(false)
	return person


func _shoot(at: Vector3) -> void:
	for i in 3:
		await get_tree().physics_frame
	var origin := (_shooter.get_node("Head") as Node3D).global_position
	_rifle.server_fire(origin, (at - origin).normalized())


func _hurt_parts() -> Array[String]:
	var out: Array[String] = []
	var parts: Dictionary = _module.call(&"server_body", _target)["parts"]
	for part: String in parts:
		if float(parts[part]["health"]) < float(parts[part]["most"]):
			out.append(part)
	return out


# The target faces -Z, away from the shooter, so its right is on the shooter's right.
func test_a_round_hurts_the_part_it_was_aimed_at(offset: Vector3, part: String, test_parameters := [
	[Vector3(0.0, 1.35, 0.0), "chest"],
	[Vector3(0.0, 1.0, 0.0), "stomach"],
	[Vector3(0.26, 1.2, 0.0), "right_arm"],
	[Vector3(-0.26, 1.2, 0.0), "left_arm"],
	[Vector3(0.12, 0.4, 0.0), "right_leg"],
	[Vector3(-0.12, 0.4, 0.0), "left_leg"],
]) -> void:
	await _shoot(_target.global_position + offset)
	assert_array(_hurt_parts()).contains_exactly([part])
	assert_bool(_health.is_dead()).is_false()


func test_a_round_through_the_head_kills() -> void:
	await _shoot(HeadHitbox.transform_of(_target).origin)
	assert_bool(_health.is_dead()).is_true()


func test_a_drop_from_a_step_is_safe_and_a_long_fall_hurts_only_the_legs() -> void:
	_module.call(&"server_land", _target, 8.0)
	assert_array(_hurt_parts()).is_empty()
	_module.call(&"server_land", _target, 17.0)
	assert_array(_hurt_parts()).contains_exactly_in_any_order(["left_leg", "right_leg"])


func test_someone_coming_back_from_the_dead_has_a_sound_body() -> void:
	_module.call(&"server_hurt", _target, "chest", 500.0)
	assert_bool(_health.is_dead()).is_true()
	_health.server_reset()
	assert_array(_hurt_parts()).is_empty()


func test_a_blast_beside_someone_kills_and_one_at_the_edge_does_not() -> void:
	_health.server_apply_blast(160.0, _target.global_position + Vector3(6.0, 0.0, 0.0), 6.0)
	assert_bool(_health.is_dead()).is_false()
	_health.server_reset()
	_health.server_apply_blast(160.0, _target.global_position + Vector3(0.5, 0.5, 0.0), 6.0)
	assert_bool(_health.is_dead()).is_true()


func test_a_mine_underfoot_destroys_the_legs_before_it_kills() -> void:
	_health.server_apply_blast(90.0, _target.global_position, 3.0)
	var parts: Dictionary = _module.call(&"server_body", _target)["parts"]
	assert_float(parts["left_leg"]["health"]).is_equal(0.0)
	assert_float(parts["right_leg"]["health"]).is_equal(0.0)
	assert_bool(_health.is_dead()).is_false()
