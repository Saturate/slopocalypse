extends GdUnitTestSuite
## A player down in tall grass is only spotted from close by; standing, seen from above or
## after firing they are as visible as anyone.

const PLAYER := "res://modules/player/scenes/player.tscn"
const ENEMIES := "res://modules/enemies/enemies_module.gd"
const WEAPONS := "res://modules/weapons/weapons_module.gd"
const INVENTORY := "res://modules/inventory/inventory_module.gd"

var _ground: StaticBody3D
var _enemies: Node
var _player: PlayerController


func before_test() -> void:
	_ground = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200.0, 1.0, 200.0)
	shape.shape = box
	shape.position = Vector3(0.0, -0.5, 0.0)
	_ground.add_child(shape)
	add_child(_ground)
	add_child(auto_free((load(WEAPONS) as GDScript).new()))
	if ResourceLoader.exists(INVENTORY):
		add_child(auto_free((load(INVENTORY) as GDScript).new()))
	_enemies = auto_free((load(ENEMIES) as GDScript).new())
	add_child(_enemies)
	# Brave by default, so the fighting tests are not about fear; fear tests lower it.
	((_enemies.get(&"config") as Dictionary)["fortitude"] as Dictionary)["start"] = [20, 20]
	_player = auto_free((load(PLAYER) as PackedScene).instantiate())
	_player.set_meta(&"peer_id", 1)
	_player.add_to_group(&"players")
	add_child(_player)
	EventBus.publish(&"player.spawned", {"player": _player, "local": false})


func _frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


func _enemy_at(at: Vector3) -> PlayerController:
	var squad: Array[Node] = _enemies.call(&"server_spawn_squad", 1, at)
	await get_tree().process_frame
	var enemy := squad[0] as PlayerController
	# Spawned with a random offset; put it exactly where the test wants it, facing -Z.
	enemy.global_position = at + Vector3.UP * 0.1
	# Its brain has had a moment to see the player standing: these tests ask it themselves.
	var brain := enemy.get_node("Brain") as EnemyBrain
	brain.set_physics_process(false)
	brain.target = null
	brain.state = EnemyBrain.State.PATROL
	return enemy


class FakeGrass extends Node:
	var metres := 0.75

	func grass_cover(_feet: Vector3) -> float:
		return metres


func _grass(metres: float) -> void:
	var grass: FakeGrass = auto_free(FakeGrass.new())
	grass.metres = metres
	grass.add_to_group(&"sight_cover")
	add_child(grass)


func _found_from(enemy: PlayerController) -> Node3D:
	var brain := enemy.get_node("Brain") as EnemyBrain
	brain.set(&"_yaw", 0.0)
	return brain.call(&"_find_target")


func _down() -> void:
	_player.intent().crouch = true
	await _frames(20)
	assert_float(_player.height()).is_less(1.2)


func test_crouched_in_tall_grass_is_not_seen_from_afar_but_is_close_by() -> void:
	_grass(0.75)
	_player.global_position = Vector3(0, 0.1, -30)
	var enemy := await _enemy_at(Vector3.ZERO)
	assert_object(_found_from(enemy)).is_same(_player)
	await _down()
	assert_object(_found_from(enemy)).is_null()
	_player.global_position = Vector3(0, 0.1, -9)
	await _frames(2)
	assert_object(_found_from(enemy)).is_same(_player)


func test_short_grass_hides_nobody() -> void:
	_grass(0.18)
	_player.global_position = Vector3(0, 0.1, -30)
	var enemy := await _enemy_at(Vector3.ZERO)
	await _down()
	assert_object(_found_from(enemy)).is_same(_player)


func test_firing_from_the_grass_gives_you_away_for_a_while() -> void:
	_grass(0.75)
	_player.global_position = Vector3(0, 0.1, -30)
	var enemy := await _enemy_at(Vector3.ZERO)
	var brain := enemy.get_node("Brain") as EnemyBrain
	await _down()
	assert_object(_found_from(enemy)).is_null()
	brain.call(&"_on_shot_heard", {"holder": _player, "origin": _player.global_position, "end": Vector3(50, 0, -30)})
	assert_object(_found_from(enemy)).is_same(_player)


func test_a_soldier_already_fighting_you_follows_you_further_into_the_grass() -> void:
	_grass(0.75)
	_player.global_position = Vector3(0, 0.1, -20)
	var enemy := await _enemy_at(Vector3.ZERO)
	var brain := enemy.get_node("Brain") as EnemyBrain
	await _down()
	assert_object(_found_from(enemy)).is_null()
	brain.target = _player
	brain.state = EnemyBrain.State.FIGHT
	assert_object(_found_from(enemy)).is_same(_player)


func test_from_above_grass_hides_less() -> void:
	var cfg: Dictionary = (_enemies.get(&"config") as Dictionary)["grass"]
	assert_float(EnemyBrain.spot_range(0.7, 8.0, 12.0, 70.0, cfg)).is_equal_approx(12.0, 0.01)
	assert_float(EnemyBrain.spot_range(0.7, 20.0, 12.0, 70.0, cfg)).is_between(35.0, 50.0)
	assert_float(EnemyBrain.spot_range(1.0, 40.0, 12.0, 70.0, cfg)).is_equal_approx(70.0, 0.01)
	assert_float(EnemyBrain.spot_range(0.42, 0.0, 12.0, 70.0, cfg)).is_equal_approx(70.0, 0.01)


func test_standing_never_hides_however_tall_the_grass() -> void:
	_grass(1.0)
	_player.global_position = Vector3(0, 0.1, -65)
	var enemy := await _enemy_at(Vector3.ZERO)
	assert_object(_found_from(enemy)).is_same(_player)


func test_a_round_passing_gives_away_someone_too_far_off_to_hear() -> void:
	_grass(0.75)
	_player.global_position = Vector3(0, 0.1, -55)
	var enemy := await _enemy_at(Vector3.ZERO)
	await _down()
	assert_object(_found_from(enemy)).is_null()
	EventBus.publish(&"weapon.near_miss", {"round": 1, "holder": _player, "body": enemy, "point": Vector3(1, 1, 0), "distance": 1.0, "from": _player.global_position})
	assert_object(_found_from(enemy)).is_same(_player)
