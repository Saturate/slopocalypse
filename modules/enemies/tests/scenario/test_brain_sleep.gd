extends GdUnitTestSuite
## Real soldiers and civilians with BrainSleep: far from every player they stand still and
## don't think; a player coming near wakes them; a shot or a blast wakes a sleeper at once,
## and one with a fight on stays awake however far the players are.

const PLAYER := "res://modules/player/scenes/player.tscn"
const ENEMIES := "res://modules/enemies/enemies_module.gd"
const WEAPONS := "res://modules/weapons/weapons_module.gd"
const INVENTORY := "res://modules/inventory/inventory_module.gd"

var _enemies: Node
var _sleep: BrainSleep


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
	_sleep = auto_free(BrainSleep.new())
	add_child(_sleep)


func _frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


func _soldier(at := Vector3.ZERO) -> PlayerController:
	var squad: Array[Node] = _enemies.call(&"server_spawn_squad", 1, at)
	await get_tree().process_frame
	var enemy := squad[0] as PlayerController
	enemy.global_position = at + Vector3.UP * 0.1
	await _frames(30)
	return enemy


func _player(at: Vector3) -> PlayerController:
	var p: PlayerController = auto_free((load(PLAYER) as PackedScene).instantiate())
	p.set_meta(&"peer_id", 1)
	p.add_to_group(&"players")
	add_child(p)
	p.global_position = at
	# Held still: only where it stands matters here.
	p.set_physics_process(false)
	return p


func test_a_soldier_with_nobody_near_sleeps_and_stands_still() -> void:
	var enemy := await _soldier()
	_sleep.update()
	assert_bool(BrainSleep.is_asleep(enemy)).is_true()
	assert_bool(enemy.is_physics_processing()).is_false()
	var at := enemy.global_position
	await _frames(120)
	assert_float(enemy.global_position.distance_to(at)).is_less(0.01)


func test_a_player_coming_near_wakes_it_and_leaving_puts_it_back_to_sleep() -> void:
	var enemy := await _soldier()
	var player := _player(Vector3(0, 0.1, 1000))
	_sleep.update()
	assert_bool(BrainSleep.is_asleep(enemy)).is_true()
	player.global_position = Vector3(0, 0.1, _sleep.distance - 10.0)
	_sleep.update()
	assert_bool(BrainSleep.is_asleep(enemy)).is_false()
	assert_bool(enemy.is_physics_processing()).is_true()
	# Between distance and distance + margin it stays as it is.
	player.global_position = Vector3(0, 0.1, _sleep.distance + _sleep.margin * 0.5)
	_sleep.update()
	assert_bool(BrainSleep.is_asleep(enemy)).is_false()
	player.global_position = Vector3(0, 0.1, _sleep.distance + _sleep.margin + 10.0)
	_sleep.update()
	assert_bool(BrainSleep.is_asleep(enemy)).is_true()


func test_a_sleeping_soldier_shot_at_wakes_at_once_and_stays_awake_in_the_fight() -> void:
	var enemy := await _soldier()
	var shooter := _player(Vector3(0, 0.1, 1000))
	_sleep.update()
	assert_bool(BrainSleep.is_asleep(enemy)).is_true()
	var chest := enemy.global_position + Vector3.UP * EnemyBrain.CHEST
	EventBus.publish(&"weapon.near_miss", {"round": 1, "holder": shooter, "body": enemy, "point": chest, "distance": 0.0, "from": shooter.global_position})
	var brain := enemy.get_node("Brain") as EnemyBrain
	assert_bool(BrainSleep.is_asleep(enemy)).is_false()
	assert_object(brain.target).is_same(shooter)
	# The shooter is far past the sleep distance, but it has a fight on.
	_sleep.update()
	assert_bool(BrainSleep.is_asleep(enemy)).is_false()


func test_a_blast_nearby_wakes_a_sleeping_soldier() -> void:
	var enemy := await _soldier()
	_sleep.update()
	assert_bool(BrainSleep.is_asleep(enemy)).is_true()
	EventBus.publish(&"explosion", {"position": enemy.global_position + Vector3(2, 0, 0), "radius": 2.0})
	assert_bool(BrainSleep.is_asleep(enemy)).is_false()


func test_a_sleeping_civilian_wakes_and_runs_at_gunfire() -> void:
	var c: PlayerController = _enemies.call(&"server_spawn_civilian", Vector3.ZERO, 0.0, [Vector3(0, 0, 12)])
	await get_tree().process_frame
	var brain := c.get_node("Brain") as CivilianBrain
	brain.config["freeze_share"] = 0.0
	_sleep.update()
	assert_bool(BrainSleep.is_asleep(c)).is_true()
	EventBus.publish(&"weapon.fired", {"from": Vector3(0, 0, -30), "to": Vector3(0, 0, -25), "damage": 0.0})
	assert_bool(BrainSleep.is_asleep(c)).is_false()
	assert_int(brain.state).is_equal(CivilianBrain.State.FLEE)
	_sleep.update()
	assert_bool(BrainSleep.is_asleep(c)).is_false()
	var at := c.global_position
	await _frames(60)
	assert_float(c.global_position.distance_to(at)).is_greater(0.5)


func test_a_dead_soldier_is_never_woken() -> void:
	var enemy := await _soldier()
	_sleep.update()
	assert_bool(BrainSleep.is_asleep(enemy)).is_true()
	(enemy.get_node("Health") as HealthComponent).server_apply_damage(1000.0, null)
	_player(Vector3(0, 0.1, 5))
	_sleep.update()
	EventBus.publish(&"explosion", {"position": enemy.global_position + Vector3(2, 0, 0), "radius": 2.0})
	assert_bool(enemy.is_physics_processing()).is_false()
	assert_bool(enemy.get_node("Brain").is_physics_processing()).is_false()


func test_a_squad_mates_callout_wakes_a_sleeper() -> void:
	var enemy := await _soldier()
	var foe := _player(Vector3(0, 0.1, 1000))
	_sleep.update()
	(enemy.get_node("Brain") as EnemyBrain).hear_callout(foe)
	assert_bool(BrainSleep.is_asleep(enemy)).is_false()


func test_falling_asleep_mid_burst_stops_the_gun() -> void:
	# The periodic sweep (every 0.5 s, as long as `_soldier` waits) could put it to sleep
	# before the trigger is pulled; then `update` finds it asleep already and the test
	# measures nothing. Only the explicit sweep below may do it.
	_sleep.set_physics_process(false)
	var enemy := await _soldier()
	assert_bool(BrainSleep.is_asleep(enemy)).is_false()
	enemy.intent().fire = true
	_sleep.update()
	var shots: Array = []
	var listen := func(p: Dictionary) -> void:
		if p.get("holder") == enemy:
			shots.append(p)
	EventBus.subscribe(&"weapon.fired", listen)
	await _frames(60)
	EventBus.unsubscribe(&"weapon.fired", listen)
	assert_array(shots).is_empty()


func test_a_brain_stopped_by_something_else_is_not_woken_by_a_shot() -> void:
	# With nobody connected the first sweep (due after `every`) would put the soldier to
	# sleep itself, and a sleeper is meant to wake; keep the sweep out of it.
	_sleep.set_physics_process(false)
	var enemy := await _soldier()
	var brain := enemy.get_node("Brain") as EnemyBrain
	assert_bool(BrainSleep.is_asleep(enemy)).is_false()
	brain.set_physics_process(false)
	EventBus.publish(&"explosion", {"position": enemy.global_position + Vector3(2, 0, 0), "radius": 2.0})
	assert_bool(brain.is_physics_processing()).is_false()


func test_a_player_in_a_car_counts_where_the_car_is() -> void:
	var enemy := await _soldier()
	var player := _player(Vector3(0, 0.1, 1000))
	# Seated: parked out of processing where they got in; the cars know where they are now.
	player.process_mode = Node.PROCESS_MODE_DISABLED
	var cars: Node = auto_free(FakeCars.new())
	cars.add_to_group(&"cars_api")
	add_child(cars)
	(cars as FakeCars).spot = Vector3(0, 0, 20)
	_sleep.update()
	assert_bool(BrainSleep.is_asleep(enemy)).is_false()


func test_a_player_turning_up_nearby_is_checked_at_once() -> void:
	var enemy := await _soldier()
	var player := _player(Vector3(0, 0.1, 1000))
	_sleep.update()
	assert_bool(BrainSleep.is_asleep(enemy)).is_true()
	player.global_position = Vector3(0, 0.1, 20)
	# One tick, well before the next sweep is due.
	_sleep._physics_process(1.0 / 60.0)
	assert_bool(BrainSleep.is_asleep(enemy)).is_false()


class FakeCars:
	extends Node
	var spot := Vector3.ZERO

	func car_spot_of(_player: Node3D) -> Variant:
		return spot


func _brain(enemy: PlayerController) -> EnemyBrain:
	return enemy.get_node("Brain") as EnemyBrain


func _until(done: Callable, seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not done.call() and Time.get_ticks_msec() < until:
		await get_tree().physics_frame


func test_soldiers_think_often_near_a_player_or_in_view_and_seldom_otherwise() -> void:
	_sleep.set_physics_process(false)
	# The player faces -Z.
	_player(Vector3(0, 0.1, 0))
	var near := await _soldier(Vector3(0, 0, -20))
	var ahead := await _soldier(Vector3(0, 0, -90))
	var behind := await _soldier(Vector3(0, 0, 90))
	_sleep.update()
	assert_float(_brain(near).think_every).is_equal(_sleep.near_seconds)
	assert_float(_brain(ahead).think_every).is_equal(_sleep.view_seconds)
	assert_float(_brain(behind).think_every).is_equal(_sleep.far_seconds)


func test_between_thinks_it_notices_nobody_until_it_thinks_again() -> void:
	_sleep.set_physics_process(false)
	var enemy := await _soldier()
	var brain := _brain(enemy)
	brain.set_think_every(100.0)
	brain._think_in = 100.0
	# Its patrol may have it walking or turning: hold it still, facing where it faces now,
	# so the player stays in its view until it thinks (#585).
	brain._walking = false
	brain._move_world = Vector3.ZERO
	brain._want_yaw = brain._yaw
	var ahead := Vector3(-sin(brain._yaw), 0.0, -cos(brain._yaw))
	# In plain sight ahead, but it is not thinking.
	var player := _player(enemy.global_position + ahead * 30.0 + Vector3.UP * 0.1)
	await _until(func() -> bool: return brain.target != null, 0.5)
	assert_object(brain.target).is_null()
	# Asked to think more often, it thinks at once.
	brain.set_think_every(0.1)
	await _until(func() -> bool: return brain.target == player, 1.0)
	assert_object(brain.target).is_same(player)


func test_between_thinks_it_keeps_turning_towards_where_it_chose_to_look() -> void:
	_sleep.set_physics_process(false)
	var enemy := await _soldier()
	var brain := _brain(enemy)
	brain.set_think_every(100.0)
	brain._think_in = 100.0
	var from := brain._yaw
	brain._want_yaw = from + 1.0
	await _frames(2)
	# A little each tick, never the whole way at once.
	var turned := angle_difference(from, brain._yaw)
	assert_float(turned).is_greater(0.0)
	assert_float(turned).is_less(0.5)
	await _until(func() -> bool: return absf(angle_difference(brain._yaw, from + 1.0)) < 0.01, 1.0)
	assert_float(absf(angle_difference(brain._yaw, from + 1.0))).is_less(0.01)
	assert_float(enemy.intent().look_yaw).is_equal_approx(brain._yaw, 0.001)


func test_between_thinks_it_walks_straight_to_where_it_chose_and_stops_there() -> void:
	_sleep.set_physics_process(false)
	var enemy := await _soldier()
	var brain := _brain(enemy)
	brain.set_think_every(100.0)
	brain._think_in = 100.0
	# It faces -Z and must turn to walk to the goal off to its right.
	var start := enemy.global_position
	var goal := start + Vector3(6.0, 0.0, 0.0)
	brain._walking = true
	brain._walk_goal = goal
	brain._walk_speed = 1.0
	brain._walk_stop = 0.0
	var widest := 0.0
	var until := Time.get_ticks_msec() + 4000
	while Time.get_ticks_msec() < until:
		await get_tree().physics_frame
		widest = maxf(widest, absf(enemy.global_position.z - start.z))
	var flat := Vector2(goal.x - enemy.global_position.x, goal.z - enemy.global_position.z)
	assert_float(flat.length()).override_failure_message("did not stop at its goal").is_less(0.5)
	# Turning while it walks bends the way a little, never into a loop or a swing past.
	assert_float(widest).is_less(1.5)


func test_a_burst_ends_on_time_between_thinks() -> void:
	_sleep.set_physics_process(false)
	var enemy := await _soldier()
	var brain := _brain(enemy)
	brain.set_think_every(100.0)
	brain._think_in = 100.0
	enemy.intent().fire = true
	brain._burst_left = 0.3
	await _until(func() -> bool: return not enemy.intent().fire, 1.0)
	assert_bool(enemy.intent().fire).is_false()
	assert_float(brain._burst_pause).is_greater(0.0)


func test_a_soldier_doubled_over_holds_its_fire() -> void:
	var enemy := await _soldier()
	var brain := _brain(enemy)
	brain.set(&"_burst_left", 5.0)
	enemy.intent().fire = true
	brain.call(&"_carry_on", 0.01)
	assert_bool(enemy.intent().fire).is_true()
	enemy.limits.retching = true
	brain.call(&"_carry_on", 0.01)
	assert_bool(enemy.intent().fire).is_false()
