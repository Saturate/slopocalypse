extends GdUnitTestSuite
## A real enemy soldier (player body, real rifle, brain) on flat ground spots a player in
## front of it, turns, and shoots them; it ignores a player behind a wall; it carries loot
## and drops it when killed.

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
	return enemy


func test_spots_a_player_in_front_and_shoots_them() -> void:
	_player.global_position = Vector3(0, 0.1, -15)
	await _enemy_at(Vector3(0, 0, 0))
	await _frames(300)
	var health := _player.get_node("Health") as HealthComponent
	assert_float(health.health).is_less(health.max_health)


func test_a_wall_hides_the_player() -> void:
	_player.global_position = Vector3(0, 0.1, -15)
	var wall: StaticBody3D = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(10.0, 6.0, 0.5)
	shape.shape = box
	wall.add_child(shape)
	add_child(wall)
	wall.global_position = Vector3(0, 3, -7)
	var enemy := await _enemy_at(Vector3(0, 0, 0))
	await _frames(120)
	var brain := enemy.get_node("Brain") as EnemyBrain
	assert_object(brain.target).is_null()
	var health := _player.get_node("Health") as HealthComponent
	assert_float(health.health).is_equal(health.max_health)


## Playtest: guards shot at players they couldn't see. Leaves only had collision at the
## trunk, so a guard's eyes went straight through a tree's crown.
func test_leaves_hide_the_player_too() -> void:
	_player.global_position = Vector3(0, 0.1, -15)
	var leaves: StaticBody3D = auto_free(StaticBody3D.new())
	leaves.collision_layer = PhysicsLayers.SIGHT
	leaves.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(10.0, 6.0, 2.0)
	shape.shape = box
	leaves.add_child(shape)
	add_child(leaves)
	leaves.global_position = Vector3(0, 3, -7)
	var enemy := await _enemy_at(Vector3(0, 0, 0))
	await _frames(180)
	var brain := enemy.get_node("Brain") as EnemyBrain
	assert_object(brain.target).is_null()
	var health := _player.get_node("Health") as HealthComponent
	assert_float(health.health).is_equal(health.max_health)


func test_killing_one_leaves_a_body_with_what_it_carried() -> void:
	if not ResourceLoader.exists(INVENTORY):
		return
	_player.global_position = Vector3(60, 0.1, 60)
	var enemy := await _enemy_at(Vector3(0, 0, 0))
	var before := get_tree().get_nodes_in_group(&"loot_bodies").size()
	(enemy.get_node("Health") as HealthComponent).server_apply_damage(1000.0)
	await get_tree().process_frame
	assert_bool(enemy.get_meta(&"dead", false)).is_true()
	assert_int(get_tree().get_nodes_in_group(&"loot_bodies").size()).is_equal(before + 1)


func test_a_killed_soldier_falls_as_a_ragdoll_once() -> void:
	_player.global_position = Vector3(60, 0.1, 60)
	var enemy := await _enemy_at(Vector3(0, 0, 0))
	Corpse.enabled = true
	(enemy.get_node("Health") as HealthComponent).server_apply_damage(1000.0)
	# A second report of the same death must not drop a second body.
	EventBus.publish(&"enemy.died", {"enemy": enemy})
	await get_tree().process_frame
	var corpses := get_tree().get_nodes_in_group(Corpse.GROUP)
	Corpse.enabled = DisplayServer.get_name() != "headless"
	assert_int(corpses.size()).is_equal(1)
	for corpse in corpses:
		corpse.free()


func test_a_guard_holds_its_post_and_watches_its_arc() -> void:
	_player.global_position = Vector3(80, 0.1, 80)
	var post := Vector3(4, 0, -6)
	var guard: PlayerController = _enemies.call(&"server_spawn_guard", post, 0.5)
	await _frames(60 * 6)
	assert_float(Vector2(guard.global_position.x - post.x, guard.global_position.z - post.z).length()).is_less(1.6)
	var brain := guard.get_node("Brain") as EnemyBrain
	assert_bool(brain.has_post).is_true()
	assert_float(absf(angle_difference(guard.rotation.y, 0.5))).is_less(deg_to_rad(40.0))


func test_a_patrol_walks_its_route() -> void:
	_player.global_position = Vector3(80, 0.1, 80)
	var route: Array = [Vector3(0, 0, 0), Vector3(10, 0, 0)]
	var guard: PlayerController = _enemies.call(&"server_spawn_guard", route[0], 0.0, route)
	var reached_far := false
	for i in 60 * 15:
		await get_tree().physics_frame
		if guard.global_position.distance_to(route[1]) < 2.0:
			reached_far = true
			break
	assert_bool(reached_far).is_true()


func _brain(enemy: PlayerController) -> EnemyBrain:
	return enemy.get_node("Brain") as EnemyBrain


func test_near_misses_pin_a_soldier_and_it_wears_off() -> void:
	_player.global_position = Vector3(0, 0.1, -40)
	var enemy := await _enemy_at(Vector3(0, 0, 0))
	var brain := _brain(enemy)
	var chest := enemy.global_position + Vector3.UP * 1.3
	for i in 6:
		EventBus.publish(&"weapon.near_miss", {"round": i, "holder": _player, "body": enemy, "point": chest + Vector3(1.0, 0.0, 0.0), "distance": 1.0, "from": _player.global_position + Vector3.UP * 1.5})
	assert_bool(brain.is_pinned()).is_true()
	await _frames(60 * 6)
	assert_bool(brain.is_pinned()).is_false()


func test_a_shot_far_off_does_not_pin() -> void:
	var enemy := await _enemy_at(Vector3(0, 0, 0))
	for i in 10:
		EventBus.publish(&"weapon.near_miss", {"round": i, "holder": _player, "body": enemy, "point": Vector3(30, 1, 0), "distance": 30.0, "from": Vector3(30, 1, 0)})
	assert_float(_brain(enemy).suppression).is_equal(0.0)


func test_no_shot_through_a_wall() -> void:
	_player.global_position = Vector3(0, 0.1, -12)
	var enemy := await _enemy_at(Vector3(0, 0, 0))
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(6, 4, 0.4)
	shape.shape = box
	wall.add_child(shape)
	add_child(auto_free(wall))
	wall.global_position = Vector3(0, 1.5, -6)
	await get_tree().physics_frame
	assert_bool(_brain(enemy).clear_shot(_player)).is_false()
	wall.global_position = Vector3(30, 1.5, -6)
	await get_tree().physics_frame
	assert_bool(_brain(enemy).clear_shot(_player)).is_true()


func test_a_frightened_soldier_runs_from_you() -> void:
	_player.global_position = Vector3(0, 0.1, -20)
	var enemy := await _enemy_at(Vector3(0, 0, 0))
	# Alone it loses 2: 8 becomes 6, the flee band.
	_brain(enemy).fortitude_start = 8
	var start := enemy.global_position.distance_to(_player.global_position)
	await _frames(60 * 4)
	assert_str(_brain(enemy).mood).is_equal(Fortitude.FLEE)
	assert_float(enemy.global_position.distance_to(_player.global_position)).is_greater(start + 3.0)


func test_a_soldier_with_nothing_left_gives_up_and_stops_shooting() -> void:
	_player.global_position = Vector3(0, 0.1, -15)
	var enemy := await _enemy_at(Vector3(0, 0, 0))
	# Alone and wounded: 6 - 2 - 2 = 2, the submit band.
	_brain(enemy).fortitude_start = 6
	(enemy.get_node("Health") as HealthComponent).server_apply_damage(50.0)
	await _frames(60 * 2)
	assert_bool(_brain(enemy).surrendered).is_true()
	assert_bool(enemy.get_meta(&"surrendered", false)).is_true()
	var health := _player.get_node("Health") as HealthComponent
	var before := health.health
	await _frames(60 * 3)
	assert_float(health.health).is_equal(before)


func _box(at: Vector3, size: Vector3) -> StaticBody3D:
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	wall.add_child(shape)
	add_child(auto_free(wall))
	wall.global_position = at
	return wall


## A round from the player passing a metre over `enemy`'s head: it is under fire (#600:
## a soldier not being shot at presses the fight instead of taking cover).
func _near_miss(enemy: PlayerController) -> void:
	var over := enemy.global_position + Vector3.UP * 2.3
	var from := _player.global_position + Vector3.UP * 1.5
	EventBus.publish(&"weapon.near_miss", {"round": 1, "holder": _player, "body": enemy, "point": over, "distance": 1.0, "from": from})


## `count` physics frames with a near miss on `enemy` every second.
func _frames_under_fire(enemy: PlayerController, count: int) -> void:
	for i in count:
		if i % 60 == 0:
			_near_miss(enemy)
		await get_tree().physics_frame


func test_under_fire_a_soldier_gets_behind_cover() -> void:
	_player.global_position = Vector3(0, 0.1, -20)
	# A low wall a few metres off to the side, between the soldier's side and the player.
	_box(Vector3(3, 0.6, -1.5), Vector3(2.4, 1.2, 0.3))
	await get_tree().physics_frame
	var enemy := await _enemy_at(Vector3(0, 0, 0))
	var brain := _brain(enemy)
	# Its patrol steps, aim jitter and peek timing are random; the same every run here.
	(brain.get(&"_rng") as RandomNumberGenerator).seed = 7
	# It may have picked a spot from its random spawn offset before being moved here.
	brain.set(&"_has_cover", false)
	brain.set(&"_cover_search_in", 0.0)
	# Give it time to pick a spot and get there (a busy machine runs fewer ticks a second).
	for i in 60 * 8:
		if i % 60 == 0:
			_near_miss(enemy)
		await get_tree().physics_frame
		if brain.has_cover() and brain.hidden_at(enemy.global_position, _player.global_position):
			break
	assert_bool(brain.has_cover()).is_true()
	# What counts: crouched where it now stands, the player cannot see it.
	assert_bool(brain.hidden_at(enemy.global_position, _player.global_position)).is_true()


func test_from_any_side_it_ends_up_hidden_behind_the_wall() -> void:
	_player.global_position = Vector3(0, 0.1, -20)
	_box(Vector3(3, 0.6, -1.5), Vector3(2.4, 1.2, 0.3))
	await get_tree().physics_frame
	var enemy := await _enemy_at(Vector3(0, 0, 0))
	var brain := _brain(enemy)
	# Behind the wall and off its ends; the starts that used to settle in sight.
	for start: Vector3 in [Vector3(-3, 0, 0), Vector3(0, 0, 2), Vector3(1, 0, 0), Vector3(-1, 0, -1), Vector3(-3, 0, -1), Vector3(0, 0, -2)]:
		enemy.global_position = start + Vector3.UP * 0.1
		enemy.velocity = Vector3.ZERO
		brain.set(&"_has_cover", false)
		brain.set(&"_cover_search_in", 0.0)
		await _frames_under_fire(enemy, 60 * 5)
		assert_bool(brain.has_cover()).override_failure_message("no cover from %s" % start).is_true()
		var ok := brain.hidden_at(enemy.global_position, _player.global_position)
		assert_bool(ok).override_failure_message("from %s it settled at %s, in sight" % [start, enemy.global_position]).is_true()


## Issue #247: on the player's side of the wall, it walked straight at a spot behind it and
## stayed pressed against the front face in plain view.
func test_in_front_of_a_wall_it_goes_round_to_cover() -> void:
	_player.global_position = Vector3(0, 0.1, -20)
	_box(Vector3(3, 0.6, -1.5), Vector3(2.4, 1.2, 0.3))
	await get_tree().physics_frame
	var enemy := await _enemy_at(Vector3(0, 0, 0))
	var brain := _brain(enemy)
	(brain.get(&"_rng") as RandomNumberGenerator).seed = 7
	var settle := float((brain.config["cover"] as Dictionary)["settle_seconds"])
	for start: Vector3 in [Vector3(2, 0, -3), Vector3(5, 0, -3)]:
		enemy.global_position = start + Vector3.UP * 0.1
		enemy.velocity = Vector3.ZERO
		brain.set(&"_has_cover", false)
		brain.set(&"_cover_search_in", 0.0)
		var pressed := 0.0
		var worst := 0.0
		for i in 60 * 5:
			if i % 60 == 0:
				_near_miss(enemy)
			await get_tree().physics_frame
			var at := enemy.global_position
			var at_face := at.x > 1.3 and at.x < 4.7 and at.z > -2.4 and at.z < -1.5
			if at_face and not brain.hidden_at(at, _player.global_position):
				pressed += 1.0 / 60.0
				worst = maxf(worst, pressed)
			else:
				pressed = 0.0
		assert_bool(brain.has_cover()).override_failure_message("no cover from %s" % start).is_true()
		assert_bool(brain.hidden_at(enemy.global_position, _player.global_position)).override_failure_message("from %s it ended at %s, in sight" % [start, enemy.global_position]).is_true()
		assert_float(worst).override_failure_message("from %s it stood at the wall's face in sight for %.1f s" % [start, worst]).is_less_equal(settle + 0.5)


func test_a_cover_route_never_goes_through_the_wall() -> void:
	_player.global_position = Vector3(0, 0.1, -20)
	_box(Vector3(3, 0.6, -1.5), Vector3(2.4, 1.2, 0.3))
	await get_tree().physics_frame
	var enemy := await _enemy_at(Vector3(3, 0, -3))
	await get_tree().physics_frame
	var brain := _brain(enemy)
	var route := brain.find_cover_route(_player.global_position)
	assert_bool(route.is_empty()).is_false()
	var from := enemy.global_position
	for leg in route:
		assert_bool(brain.can_walk(from, leg)).override_failure_message("blocked from %s to %s" % [from, leg]).is_true()
		from = leg


func test_a_spot_it_cannot_reach_does_not_stop_it_fighting() -> void:
	_player.global_position = Vector3(0, 0.1, -20)
	_box(Vector3(3, 0.6, -1.5), Vector3(2.4, 1.2, 0.3))
	await get_tree().physics_frame
	var enemy := await _enemy_at(Vector3(3, 0, -2.3))
	var brain := _brain(enemy)
	# A "hidden" spot inside the wall, which its body can never get onto.
	brain.set(&"_has_cover", true)
	brain.set(&"_cover", Vector3(3, 0, -1.5))
	brain.set(&"_cover_search_in", 100.0)
	# Firing, not hitting: aim error is random.
	var fired := false
	for i in 60 * 6:
		if i % 60 == 0:
			_near_miss(enemy)
		await get_tree().physics_frame
		fired = fired or enemy.intent().fire
	assert_bool(fired).is_true()


func test_when_the_player_moves_it_edges_back_out_of_sight() -> void:
	_player.global_position = Vector3(0, 0.1, -20)
	_box(Vector3(3, 0.6, -1.5), Vector3(2.4, 1.2, 0.3))
	await get_tree().physics_frame
	# Settled hidden, a step short of its spot near the wall's right end.
	var enemy := await _enemy_at(Vector3(4, 0, -1))
	var brain := _brain(enemy)
	brain.set(&"_has_cover", true)
	brain.set(&"_cover", Vector3(3.4, 0, -1))
	brain.set(&"_cover_search_in", 100.0)
	await _frames_under_fire(enemy, 60 * 2)
	# Off to the right, the wall's end no longer hides where it stands; the spot still does.
	_player.global_position = Vector3(16, 0.1, -20)
	await _frames_under_fire(enemy, 60 * 5)
	assert_bool(brain.hidden_at(enemy.global_position, _player.global_position)).override_failure_message("it stayed at %s, in sight" % enemy.global_position).is_true()


func test_out_in_the_open_it_fights_where_it_stands() -> void:
	_player.global_position = Vector3(0, 0.1, -20)
	var enemy := await _enemy_at(Vector3(0, 0, 0))
	await _frames(60 * 2)
	assert_bool(_brain(enemy).has_cover()).is_false()


func test_a_soldier_who_spots_you_calls_it_out() -> void:
	_player.global_position = Vector3(0, 0.1, -20)
	var spotter := await _enemy_at(Vector3(0, 0, 0))
	var mate := await _enemy_at(Vector3(8, 0, 6))
	# The mate looks the other way and cannot see the player itself.
	mate.rotation.y = PI
	(mate.get_node("Brain") as EnemyBrain).set(&"_yaw", PI)
	await _frames(30)
	assert_object(_brain(spotter).target).is_same(_player)
	assert_object(_brain(mate).target).is_same(_player)


## A stand-in window pane on the glass layer whose cracks hide what is behind it with
## `chance`, as a building's pane answers.
class FakePane extends StaticBody3D:
	var chance := 0.0

	func sight_block_chance() -> float:
		return chance


func _pane(at: Vector3, chance: float) -> FakePane:
	var pane: FakePane = auto_free(FakePane.new())
	pane.chance = chance
	pane.collision_layer = PhysicsLayers.GLASS
	pane.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4.0, 4.0, 0.05)
	shape.shape = box
	pane.add_child(shape)
	add_child(pane)
	pane.global_position = at
	return pane


func test_it_sees_through_glass_unless_cracks_hide_the_player() -> void:
	_player.global_position = Vector3(0, 0.1, -10)
	var enemy := await _enemy_at(Vector3.ZERO)
	var pane := _pane(Vector3(0, 1.4, -5), 0.0)
	await _frames(2)
	var brain := _brain(enemy)
	assert_bool(brain.clear_shot(_player)).is_true()
	pane.chance = 1.0
	assert_bool(brain.clear_shot(_player)).is_false()
	# Half cracked: some looks get through, some don't.
	pane.chance = 0.5
	var seen := 0
	for i in 200:
		if brain.clear_shot(_player):
			seen += 1
	assert_int(seen).is_between(60, 140)


class FakeSmoke extends Node:
	var thick := false

	func sight_blocked(_from: Vector3, _to: Vector3) -> bool:
		return thick


func test_it_cannot_see_through_whatever_the_sight_blockers_say_hides() -> void:
	_player.global_position = Vector3(0, 0.1, -10)
	var enemy := await _enemy_at(Vector3.ZERO)
	var smoke: FakeSmoke = auto_free(FakeSmoke.new())
	smoke.add_to_group(&"sight_blockers")
	add_child(smoke)
	await _frames(2)
	var brain := _brain(enemy)
	assert_bool(brain.clear_shot(_player)).is_true()
	smoke.thick = true
	assert_bool(brain.clear_shot(_player)).is_false()
	smoke.thick = false
	assert_bool(brain.clear_shot(_player)).is_true()


func test_a_soldier_on_a_ladder_climbs_down_to_fight() -> void:
	# Both hands on the rails it can't shoot, so it doesn't stop on the rungs to try.
	var owner := RefCounted.new()
	Ladders.add(owner, Transform3D(Basis.IDENTITY, Vector3(0, 3, 0)), Vector3(0.4, 3, 0.4), Vector3.FORWARD)
	_player.global_position = Vector3(0, 0.1, -15)
	var enemy := await _enemy_at(Vector3(0, 0, 0))
	enemy.global_position = Vector3(0, 3, 0)
	enemy.climbing = true
	var down := false
	for i in 300:
		await get_tree().physics_frame
		if enemy.is_on_floor() and not enemy.climbing:
			down = true
			break
	Ladders.remove(owner)
	assert_bool(down).is_true()


func test_a_soldier_who_loses_an_arm_gives_up() -> void:
	_player.global_position = Vector3(0, 0.1, -15)
	var enemy := await _enemy_at(Vector3(0, 0, 0))
	var brain := enemy.get_node("Brain") as EnemyBrain
	await _frames(60)
	assert_bool(brain.surrendered).is_false()
	enemy.limits.one_handed = true
	await _frames(60)
	assert_bool(brain.surrendered).is_true()


func test_a_soldier_aims_ahead_of_someone_running_and_sets_its_sights() -> void:
	_player.global_position = Vector3(0, 0.1, -80)
	var enemy := await _enemy_at(Vector3(0, 0, 0))
	var brain := _brain(enemy)
	brain.target = _player
	var eye := enemy.global_position + Vector3.UP * 1.6
	var chest := _player.global_position + Vector3.UP * EnemyBrain.CHEST
	_player.velocity = Vector3.ZERO
	assert_vector(brain._lead(eye, chest)).is_equal(chest)
	_player.velocity = Vector3(6, 0, 0)
	# 80 m takes a rifle round about a tenth of a second.
	assert_float(brain._lead(eye, chest).x - chest.x).is_between(0.45, 0.8)
	assert_float(HitscanWeapon.drawn_by(enemy).zero_metres()).is_equal(80.0)
