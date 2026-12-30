extends GdUnitTestSuite
## A squad on the march (#343): it walks its points in turn without stopping, passes over one it
## can't reach, stands guard where the way ends, and goes on after losing sight of a foe.

const ENEMIES := "res://modules/enemies/enemies_module.gd"
const POINTS: Array[Vector3] = [Vector3(0, 0, -4), Vector3(4, 0, -4)]

var _enemies: Node


func before_test() -> void:
	_block(Vector3(0, -0.5, 0), Vector3(200, 1, 200))
	_enemies = auto_free((load(ENEMIES) as GDScript).new())
	add_child(_enemies)


func _block(at: Vector3, size: Vector3) -> void:
	var body: StaticBody3D = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	add_child(body)
	body.global_position = at


func _squad(count: int) -> Array[Node]:
	var spots: Array[Vector3] = []
	for i in count:
		spots.append(Vector3(0, 0, i * 2.0))
	var plan: Array[Dictionary] = _enemies.call(&"server_plan_march", "", spots)
	var out: Array[Node] = []
	for i in plan.size():
		out.append(_enemies.call(&"server_spawn_marcher", plan[i], POINTS, i, count))
	return out


func _brain(man: Node) -> EnemyBrain:
	return man.get_node("Brain") as EnemyBrain


func _walk(seconds: float, until: Callable) -> void:
	for i in int(seconds * Engine.physics_ticks_per_second):
		if until.call():
			return
		await get_tree().physics_frame


func test_a_squad_walks_to_the_end_and_stands_there_in_a_row() -> void:
	var men := _squad(2)
	await _walk(20.0, func() -> bool: return men.all(func(man: Node) -> bool: return not _brain(man).is_marching()))
	await _walk(1.0, func() -> bool: return false)
	assert_float((men[0] as Node3D).global_position.distance_to(POINTS[1])).is_less(EnemyBrain.ARRIVED + 0.3)
	assert_bool(_brain(men[0]).has_post).is_true()
	assert_float((men[0] as Node3D).global_position.distance_to((men[1] as Node3D).global_position)).is_greater(1.5)


func test_a_point_walled_in_is_passed_over() -> void:
	_block(POINTS[0] + Vector3(-3, 1, 0), Vector3(7, 3, 3.4))
	var man := _squad(1)[0]
	_brain(man).march([POINTS[0] + Vector3(-3, 0, 0), Vector3(6, 0, 2)] as Array[Vector3], 0.0)
	await _walk(20.0, func() -> bool: return not _brain(man).is_marching())
	assert_float((man as Node3D).global_position.distance_to(Vector3(6, 0, 2))).is_less(EnemyBrain.ARRIVED + 0.3)


func test_after_a_chase_it_goes_on_with_its_march() -> void:
	var man := _squad(1)[0]
	var brain := _brain(man)
	var gone: PlayerController = auto_free((load("res://modules/player/scenes/player.tscn") as PackedScene).instantiate())
	brain.target = gone
	brain.state = EnemyBrain.State.CHASE
	brain.last_seen = (man as Node3D).global_position
	brain.set(&"_lost_for", 1000.0)
	var nearest: Array[float] = [INF]
	await _walk(20.0, func() -> bool:
		nearest[0] = minf(nearest[0], (man as Node3D).global_position.distance_to(POINTS[0]))
		return not brain.is_marching())
	assert_float(nearest[0]).override_failure_message("it cut straight to the end").is_less(EnemyBrain.ARRIVED + 0.3)
	assert_float((man as Node3D).global_position.distance_to(POINTS[1])).is_less(EnemyBrain.ARRIVED + 0.3)


func test_a_foe_gone_from_the_world_in_mid_fight_is_forgotten() -> void:
	var man := _squad(1)[0]
	var brain := _brain(man)
	var gone := (load("res://modules/player/scenes/player.tscn") as PackedScene).instantiate() as Node3D
	brain.target = gone
	brain.state = EnemyBrain.State.FIGHT
	gone.free()
	await _walk(20.0, func() -> bool: return not brain.is_marching())
	assert_int(brain.state).is_equal(EnemyBrain.State.PATROL)
	assert_float((man as Node3D).global_position.distance_to(POINTS[1])).is_less(EnemyBrain.ARRIVED + 0.3)
