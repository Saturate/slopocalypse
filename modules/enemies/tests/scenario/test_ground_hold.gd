extends GdUnitTestSuite
## Soldiers never end up under the ground (#534): one whose ground has no collision yet is
## held still where it stands, whoever is near, until it has; one found under the surface is
## put back on top.

const ENEMIES := "res://modules/enemies/enemies_module.gd"
const WEAPONS := "res://modules/weapons/weapons_module.gd"
const INVENTORY := "res://modules/inventory/inventory_module.gd"
const PLAYER := "res://modules/player/scenes/player.tscn"

var _ground: FakeGround
var _floor: StaticBody3D
var _enemies: Node
var _sleep: BrainSleep


func before_test() -> void:
	_ground = auto_free(FakeGround.new())
	_ground.add_to_group(&"ground")
	add_child(_ground)
	add_child(auto_free((load(WEAPONS) as GDScript).new()))
	add_child(auto_free((load(INVENTORY) as GDScript).new()))
	_enemies = auto_free((load(ENEMIES) as GDScript).new())
	add_child(_enemies)
	_sleep = auto_free(BrainSleep.new())
	add_child(_sleep)
	# Only the explicit sweeps below, so the tests choose when it looks.
	_sleep.set_physics_process(false)


func _frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


## The collision the server builds once the ground there is ready.
func _build_floor() -> void:
	_floor = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200.0, 1.0, 200.0)
	shape.shape = box
	shape.position = Vector3(0.0, -0.5, 0.0)
	_floor.add_child(shape)
	add_child(_floor)
	_ground.ready_now = true


func _player_near() -> PlayerController:
	var p: PlayerController = auto_free((load(PLAYER) as PackedScene).instantiate())
	p.set_meta(&"peer_id", 1)
	p.add_to_group(&"players")
	add_child(p)
	p.global_position = Vector3(0, 0.1, 10)
	p.set_physics_process(false)
	return p


func _spawn() -> PlayerController:
	var squad: Array[Node] = _enemies.call(&"server_spawn_squad", 1, Vector3.ZERO)
	await get_tree().process_frame
	return squad[0] as PlayerController


func test_a_soldier_landing_where_the_ground_is_not_built_is_held_still() -> void:
	_player_near()
	var enemy := await _spawn()
	var at := enemy.global_position
	await _frames(60)
	assert_float(enemy.global_position.distance_to(at)).is_less(0.01)
	assert_bool(enemy.is_physics_processing()).is_false()
	# A player near does not wake it while there is nothing to stand on.
	_sleep.update()
	assert_bool(enemy.is_physics_processing()).is_false()


func test_once_the_ground_is_built_it_carries_on_and_stands_on_it() -> void:
	_player_near()
	var enemy := await _spawn()
	await _frames(10)
	_build_floor()
	_sleep.update()
	assert_bool(BrainSleep.is_asleep(enemy)).is_false()
	assert_bool(enemy.is_physics_processing()).is_true()
	await _frames(60)
	assert_float(enemy.global_position.y).is_greater(-0.2)


func test_a_soldier_found_under_the_ground_is_put_back_on_top() -> void:
	_build_floor()
	_player_near()
	var enemy := await _spawn()
	await _frames(10)
	enemy.global_position = Vector3(3.0, -297.0, 4.0)
	_sleep.update()
	assert_float(enemy.global_position.y).is_greater_equal(0.0)
	assert_float(enemy.global_position.y).is_less(1.0)
	assert_float(enemy.global_position.x).is_equal_approx(3.0, 0.01)
	await _frames(60)
	assert_float(enemy.global_position.y).is_greater(-0.2)


func test_a_sleeping_soldier_under_the_ground_is_put_back_too() -> void:
	_build_floor()
	var enemy := await _spawn()
	await _frames(10)
	_sleep.update()
	assert_bool(BrainSleep.is_asleep(enemy)).is_true()
	enemy.global_position = Vector3(0.0, -50.0, 0.0)
	_sleep.update()
	assert_float(enemy.global_position.y).is_greater_equal(0.0)


func test_a_soldier_on_the_ground_or_a_floor_above_it_is_left_alone() -> void:
	_build_floor()
	_player_near()
	var enemy := await _spawn()
	await _frames(30)
	var at := enemy.global_position
	_sleep.update()
	assert_float(enemy.global_position.distance_to(at)).is_less(0.01)
	enemy.global_position = Vector3(0.0, 6.0, 0.0)
	_sleep.update()
	assert_float(enemy.global_position.y).is_equal_approx(6.0, 0.01)


func test_ground_that_says_nothing_about_readiness_holds_nobody() -> void:
	# A plain body in the `ground` group with no height functions (some tests, captures).
	_ground.remove_from_group(&"ground")
	_build_floor()
	_player_near()
	var enemy := await _spawn()
	await _frames(5)
	_sleep.update()
	assert_bool(enemy.is_physics_processing()).is_true()


## Answers like the voxel world: the surface is at 0 everywhere, but its collision is built
## only once `ready_now` is set.
class FakeGround:
	extends Node3D
	var ready_now := false

	func ground_height(_x: float, _z: float) -> float:
		return 0.0

	func surface_height(_x: float, _z: float) -> float:
		return 0.0

	func is_ready_at(_point: Vector3, _radius: float = 8.0) -> bool:
		return ready_now
