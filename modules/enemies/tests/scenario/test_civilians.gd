extends GdUnitTestSuite
## Civilians: unarmed, their own side (soldiers don't count or fight them), alarmed by
## shooting into running for a refuge away from it, and a death names its source.

const ENEMIES := "res://modules/enemies/enemies_module.gd"
const WEAPONS := "res://modules/weapons/weapons_module.gd"
const INVENTORY := "res://modules/inventory/inventory_module.gd"
const PLAYER := "res://modules/player/scenes/player.tscn"

var _enemies: Node


func before_test() -> void:
	var ground: StaticBody3D = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200.0, 1.0, 200.0)
	shape.shape = box
	shape.position = Vector3(0.0, -0.5, 0.0)
	ground.add_child(shape)
	add_child(ground)
	add_child(auto_free((load(WEAPONS) as GDScript).new()))
	add_child(auto_free((load(INVENTORY) as GDScript).new()))
	_enemies = auto_free((load(ENEMIES) as GDScript).new())
	add_child(_enemies)


func _civilian(at := Vector3.ZERO, refuges: Array = []) -> PlayerController:
	var c: PlayerController = _enemies.call(&"server_spawn_civilian", at, 0.0, refuges)
	await get_tree().process_frame
	return c


func test_a_civilian_is_unarmed_and_not_a_soldier() -> void:
	var c := await _civilian()
	assert_bool(c.is_in_group(&"civilians")).is_true()
	assert_bool(c.is_in_group(&"enemies")).is_false()
	assert_str(HitscanWeapon.team_of(c)).is_equal("civilians")
	for child in c.get_node("Head/Camera").get_children():
		assert_bool(child is HitscanWeapon).is_false()
	assert_object(c.get_node("Brain")).is_instanceof(CivilianBrain)
	assert_int((_enemies.call(&"enemies") as Array).size()).is_equal(0)


func test_shooting_nearby_sends_them_to_a_refuge_away_from_it() -> void:
	var behind := Vector3(0, 0, 12)
	var c := await _civilian(Vector3.ZERO, [Vector3(0, 0, -12), behind])
	var brain := c.get_node("Brain") as CivilianBrain
	brain.config["freeze_share"] = 0.0
	# Shots from the far side of the first refuge.
	EventBus.publish(&"weapon.landed", {"from": Vector3(0, 0, -30), "to": Vector3(0, 0, -25), "damage": 0.0})
	assert_int(brain.state).is_equal(CivilianBrain.State.FLEE)
	for i in 600:
		await get_tree().physics_frame
		if brain.state == CivilianBrain.State.HIDE:
			break
	assert_int(brain.state).is_equal(CivilianBrain.State.HIDE)
	assert_float(c.global_position.distance_to(behind)).is_less(2.0)


func test_someone_frozen_with_fright_runs_a_little_later() -> void:
	var door := Vector3(0, 0, 9)
	var c := await _civilian(Vector3.ZERO, [door])
	var brain := c.get_node("Brain") as CivilianBrain
	brain.config["freeze_share"] = 1.0
	brain.config["freeze_seconds"] = [0.5, 0.5]
	EventBus.publish(&"weapon.landed", {"from": Vector3(0, 0, -30), "to": Vector3(0, 0, -25), "damage": 0.0})
	assert_int(brain.state).is_equal(CivilianBrain.State.HIDE)
	for i in 600:
		await get_tree().physics_frame
		if brain.state == CivilianBrain.State.HIDE and c.global_position.distance_to(door) < 2.0:
			break
	assert_float(c.global_position.distance_to(door)).is_less(2.0)
	assert_int(brain.state).is_equal(CivilianBrain.State.HIDE)


func test_shooting_far_away_does_not_alarm_them() -> void:
	var c := await _civilian()
	var brain := c.get_node("Brain") as CivilianBrain
	EventBus.publish(&"weapon.landed", {"from": Vector3(0, 0, -500), "to": Vector3(0, 0, -490), "damage": 0.0})
	assert_int(brain.state).is_equal(CivilianBrain.State.CALM)


func test_a_civilians_death_names_its_source() -> void:
	var c := await _civilian()
	var shooter: PlayerController = auto_free((load(PLAYER) as PackedScene).instantiate())
	shooter.add_to_group(&"players")
	add_child(shooter)
	var got: Array = []
	var listen := func(p: Dictionary) -> void: got.append(p.get("source"))
	EventBus.subscribe(&"civilian.died", listen)
	(c.get_node("Health") as HealthComponent).server_apply_damage(1000.0, shooter)
	EventBus.unsubscribe(&"civilian.died", listen)
	assert_array(got).contains_exactly([shooter])


## Knows one way round, by a corner off to the side.
class RoundTheCorner extends RefCounted:
	func route(_from: Vector3, to: Vector3) -> Array[Vector3]:
		return [Vector3(6, 0, 0), to]

	func stroll_goal(_from: Vector3, _home: Vector3, _rng: RandomNumberGenerator, _near: float, _far: float) -> Vector3:
		return Vector3(6, 0, 8)


func test_they_follow_the_way_they_are_given() -> void:
	var c: PlayerController = _enemies.call(&"server_spawn_civilian", Vector3.ZERO, 0.0, [], RoundTheCorner.new())
	await get_tree().process_frame
	var brain := c.get_node("Brain") as CivilianBrain
	var furthest_z_before_corner := 0.0
	for i in 900:
		await get_tree().physics_frame
		if c.global_position.x < 5.0:
			furthest_z_before_corner = maxf(furthest_z_before_corner, c.global_position.z)
		if c.global_position.distance_to(Vector3(6, 0, 8)) < 1.5:
			break
	assert_float(c.global_position.distance_to(Vector3(6, 0, 8))).is_less(1.5)
	assert_float(furthest_z_before_corner).is_less(0.5)
	assert_int(brain.gave_up).is_equal(0)


func test_two_who_meet_pass_each_other() -> void:
	var one: PlayerController = _enemies.call(&"server_spawn_civilian", Vector3(-4, 0, 0), 0.0, [])
	var other: PlayerController = _enemies.call(&"server_spawn_civilian", Vector3(4, 0, 0), 0.0, [])
	await get_tree().process_frame
	(one.get_node("Brain") as CivilianBrain)._head_for(Vector3(6, 0, 0))
	(other.get_node("Brain") as CivilianBrain)._head_for(Vector3(-6, 0, 0))
	for i in 900:
		await get_tree().physics_frame
		if one.global_position.x > 1.0 and other.global_position.x < -1.0:
			break
	assert_float(one.global_position.x).is_greater(1.0)
	assert_float(other.global_position.x).is_less(-1.0)


func test_someone_standing_on_the_corner_holds_nobody_up() -> void:
	var standing: PlayerController = _enemies.call(&"server_spawn_civilian", Vector3(6, 0, 0), 0.0, [])
	var c: PlayerController = _enemies.call(&"server_spawn_civilian", Vector3.ZERO, 0.0, [], RoundTheCorner.new())
	await get_tree().process_frame
	(standing.get_node("Brain") as CivilianBrain)._pause = 1000.0
	var brain := c.get_node("Brain") as CivilianBrain
	for i in 900:
		await get_tree().physics_frame
		if c.global_position.distance_to(Vector3(6, 0, 8)) < 1.7:
			break
	assert_float(c.global_position.distance_to(Vector3(6, 0, 8))).is_less(1.7)
	assert_int(brain.gave_up).is_equal(0)


func test_someone_with_a_wall_in_the_way_gives_up_on_it() -> void:
	var wall: StaticBody3D = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.4, 3.0, 60.0)
	shape.shape = box
	shape.position = Vector3(3.0, 1.5, 0.0)
	wall.add_child(shape)
	add_child(wall)
	var c := await _civilian()
	var brain := c.get_node("Brain") as CivilianBrain
	brain._head_for(Vector3(12, 0, 0))
	for i in 900:
		await get_tree().physics_frame
		if brain.gave_up > 0:
			break
	assert_int(brain.gave_up).is_greater(0)


func test_they_jump_out_from_a_cars_line_on_their_own_side() -> void:
	var going := Vector3(0, 0, -12)
	var cars: Dictionary = (_enemies.get("config")["civilians"] as Dictionary)["cars"]
	assert_vector(CivilianBrain.out_of_the_way(Vector3(0.8, 0, -10), Vector3.ZERO, going, cars)).is_equal_approx(Vector3.RIGHT, Vector3.ONE * 0.001)
	assert_vector(CivilianBrain.out_of_the_way(Vector3(-0.8, 0, -10), Vector3.ZERO, going, cars)).is_equal_approx(Vector3.LEFT, Vector3.ONE * 0.001)
	# Past it, far off to the side, or a parked car: nothing to do.
	assert_vector(CivilianBrain.out_of_the_way(Vector3(0.8, 0, 5), Vector3.ZERO, going, cars)).is_equal(Vector3.ZERO)
	assert_vector(CivilianBrain.out_of_the_way(Vector3(4, 0, -10), Vector3.ZERO, going, cars)).is_equal(Vector3.ZERO)
	assert_vector(CivilianBrain.out_of_the_way(Vector3(0.8, 0, -3), Vector3.ZERO, Vector3.ZERO, cars)).is_equal(Vector3.ZERO)
