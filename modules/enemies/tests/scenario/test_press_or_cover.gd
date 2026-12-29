extends GdUnitTestSuite
## Soldiers weigh taking cover against pressing the fight (#600): close in on a lone player
## they shoot or close in rather than run, under fire from far off they take cover, a squad
## that outnumbers one player has someone pushing, cover is left once the shooting stops, and
## no cover run is longer than the threat is far or heads in towards its gun.

const PLAYER := "res://modules/player/scenes/player.tscn"
const ENEMIES := "res://modules/enemies/enemies_module.gd"
const WEAPONS := "res://modules/weapons/weapons_module.gd"

var _enemies: Node
var _player: PlayerController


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
	_enemies = auto_free((load(ENEMIES) as GDScript).new())
	add_child(_enemies)
	# Brave, so these are about cover and not about fear.
	((_enemies.get(&"config") as Dictionary)["fortitude"] as Dictionary)["start"] = [20, 20]
	_player = auto_free((load(PLAYER) as PackedScene).instantiate())
	_player.set_meta(&"peer_id", 1)
	_player.add_to_group(&"players")
	PlayerController.hold_still(_player)
	add_child(_player)
	EventBus.publish(&"player.spawned", {"player": _player, "local": false})


func _box(at: Vector3, size: Vector3) -> void:
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	wall.add_child(shape)
	add_child(auto_free(wall))
	wall.global_position = at


func _squad(count: int, at: Vector3, spacing := 1.0) -> Array[PlayerController]:
	var out: Array[PlayerController] = []
	for enemy in _enemies.call(&"server_spawn_squad", count, at):
		out.append(enemy as PlayerController)
	# Spawned with random offsets; side by side here, `spacing` apart, facing -Z. Placed and
	# seeded before any physics step and again after the frame: a loaded machine runs several
	# steps in it, and a brain thinking unseeded then goes somewhere else each run.
	_line_up(out, at, spacing, true)
	await get_tree().process_frame
	_line_up(out, at, spacing, false)
	return out


func _line_up(squad: Array[PlayerController], at: Vector3, spacing: float, and_seed: bool) -> void:
	for i in squad.size():
		squad[i].global_position = at + Vector3((float(i) - (squad.size() - 1) / 2.0) * spacing, 0.1, 0.0)
		if and_seed:
			(squad[i].get_node("Brain").get(&"_rng") as RandomNumberGenerator).seed = 11 + i


func _brain(enemy: PlayerController) -> EnemyBrain:
	return enemy.get_node("Brain") as EnemyBrain


## A round from the player ending a metre over `enemy`'s chest (into a wall behind it).
func _near_miss(enemy: PlayerController) -> void:
	var over := enemy.global_position + Vector3.UP * 2.3
	var from := _player.global_position + Vector3.UP * 1.5
	EventBus.publish(&"weapon.near_miss", {"round": 1, "holder": _player, "body": enemy, "point": over, "distance": 1.0, "from": from})


## A wall a few metres to the soldier's right, hiding a spot behind it from the player (-Z).
func _cover_near(at: Vector3) -> void:
	_box(at + Vector3(3.0, 0.6, -1.5), Vector3(2.4, 1.2, 0.3))


func test_a_lone_player_five_metres_off_with_no_fire_is_shot_or_closed_on() -> void:
	_player.global_position = Vector3(0.0, 0.1, -5.0)
	_cover_near(Vector3.ZERO)
	await get_tree().physics_frame
	var enemy := (await _squad(1, Vector3.ZERO))[0]
	var brain := _brain(enemy)
	var start := enemy.global_position.distance_to(_player.global_position)
	var fired := false
	for i in 60 * 4:
		await get_tree().physics_frame
		fired = fired or enemy.intent().fire
		assert_bool(enemy.get_meta(&"moving_to_cover", false)).override_failure_message("it ran for cover from a player %.1f m off" % start).is_false()
	assert_bool(brain.has_cover()).is_false()
	assert_bool(fired).is_true()
	assert_float(enemy.global_position.distance_to(_player.global_position)).is_less_equal(start + 0.5)


func test_under_fire_at_forty_metres_it_takes_cover() -> void:
	_player.global_position = Vector3(0.0, 0.1, -40.0)
	_cover_near(Vector3.ZERO)
	await get_tree().physics_frame
	var enemy := (await _squad(1, Vector3.ZERO))[0]
	var brain := _brain(enemy)
	var hidden := false
	for i in 60 * 8:
		if i % 60 == 0:
			_near_miss(enemy)
		await get_tree().physics_frame
		hidden = brain.has_cover() and brain.hidden_at(enemy.global_position, _player.global_position)
		if hidden:
			break
	assert_bool(hidden).override_failure_message("under fire it stayed at %s in sight" % enemy.global_position).is_true()


func test_a_squad_of_four_against_one_player_has_someone_pushing() -> void:
	_player.global_position = Vector3(0.0, 0.1, -30.0)
	_cover_near(Vector3.ZERO)
	_box(Vector3(-3.0, 0.6, -1.5), Vector3(2.4, 1.2, 0.3))
	await get_tree().physics_frame
	var squad := await _squad(4, Vector3.ZERO, 3.0)
	var starts: Array[float] = []
	for enemy in squad:
		starts.append(enemy.global_position.distance_to(_player.global_position))
	var pushed := false
	for i in 60 * 6:
		# The player fires back at one of them now and then.
		if i % 60 == 0:
			_near_miss(squad[0])
		await get_tree().physics_frame
	for k in squad.size():
		var closer := starts[k] - squad[k].global_position.distance_to(_player.global_position)
		pushed = pushed or (_brain(squad[k]).is_pressing() and closer > 3.0)
	assert_bool(pushed).override_failure_message("all four held back").is_true()


func test_quiet_in_cover_it_moves_up_again() -> void:
	await _quiet_in_cover_moves_up(1.2)


## Behind a wall taller than it stands, its own wall must not count as the player's cover.
func test_its_own_tall_wall_is_not_the_players_cover() -> void:
	_player.global_position = Vector3(0.0, 0.1, -30.0)
	_box(Vector3(0.0, 1.1, -1.0), Vector3(3.0, 2.2, 0.3))
	await get_tree().physics_frame
	var enemy := (await _squad(1, Vector3.ZERO))[0]
	var brain := _brain(enemy)
	brain.target = _player
	await get_tree().physics_frame
	assert_bool(brain.threat_in_cover(_player.global_position)).is_false()
	# A wall right in front of the player, up to their eyes, is.
	_box(Vector3(0.0, 1.0, -28.5), Vector3(3.0, 2.0, 0.3))
	await get_tree().physics_frame
	assert_bool(brain.threat_in_cover(_player.global_position)).is_true()


func test_against_three_players_it_takes_cover_unshot() -> void:
	_player.global_position = Vector3(0.0, 0.1, -30.0)
	for k in 2:
		var other: PlayerController = auto_free((load(PLAYER) as PackedScene).instantiate())
		other.set_meta(&"peer_id", 2 + k)
		other.add_to_group(&"players")
		PlayerController.hold_still(other)
		add_child(other)
		other.global_position = Vector3(2.0 + 2.0 * k, 0.1, -30.0)
	_cover_near(Vector3.ZERO)
	await get_tree().physics_frame
	var enemy := (await _squad(1, Vector3.ZERO))[0]
	var brain := _brain(enemy)
	var hidden := false
	for i in 60 * 8:
		await get_tree().physics_frame
		hidden = brain.has_cover() and brain.hidden_at(enemy.global_position, _player.global_position)
		if hidden:
			break
	assert_bool(hidden).override_failure_message("alone against three it stayed in the open at %s" % enemy.global_position).is_true()


func test_the_weighing() -> void:
	var enemy := (await _squad(1, Vector3(60.0, 0.0, 60.0)))[0]
	var brain := _brain(enemy)
	# Outnumbering them outweighs their cover; being outnumbered outweighs them in the open.
	assert_bool(brain.takes_cover({"distance": 30.0, "threat_in_cover": true, "outnumber": true})).is_false()
	assert_bool(brain.takes_cover({"distance": 30.0, "threat_exposed": true, "outnumbered": true})).is_true()
	assert_bool(brain.takes_cover({"distance": 30.0, "threat_exposed": true, "threat_higher": true})).is_true()
	# Under fire beats an exposed threat; a reloading one beats a hurt soldier.
	assert_bool(brain.takes_cover({"distance": 30.0, "under_fire": true, "threat_exposed": true})).is_true()
	assert_bool(brain.takes_cover({"distance": 30.0, "hurt": true, "threat_reloading": true})).is_false()
	# A tie keeps what it was doing; close in, it never takes cover.
	assert_bool(brain.takes_cover({"distance": 30.0, "threat_in_cover": true, "threat_hurt": true}, true)).is_true()
	assert_bool(brain.takes_cover({"distance": 30.0, "threat_in_cover": true, "threat_hurt": true}, false)).is_false()
	assert_bool(brain.takes_cover({"distance": 5.0, "under_fire": true, "hurt": true}, true)).is_false()


func _quiet_in_cover_moves_up(wall_height: float) -> void:
	_player.global_position = Vector3(0.0, 0.1, -30.0)
	_box(Vector3(3.0, wall_height / 2.0, -1.5), Vector3(2.4, wall_height, 0.3))
	await get_tree().physics_frame
	var enemy := (await _squad(1, Vector3.ZERO))[0]
	var brain := _brain(enemy)
	for i in 60 * 5:
		if i % 60 == 0:
			_near_miss(enemy)
		await get_tree().physics_frame
	assert_bool(brain.has_cover()).is_true()
	var leave := float((brain.config["tactics"] as Dictionary)["leave_cover_seconds"])
	for i in int(60 * (leave + 3.0)):
		await get_tree().physics_frame
	assert_bool(brain.has_cover()).override_failure_message("it stayed in cover with nothing shooting at it").is_false()
	assert_bool(brain.is_pressing()).is_true()


func test_no_cover_further_away_than_the_threat() -> void:
	_player.global_position = Vector3(0.0, 0.1, -9.0)
	# The only cover is 10 m behind it, further than the player is.
	_box(Vector3(0.0, 0.6, 10.0), Vector3(3.0, 1.2, 0.3))
	await get_tree().physics_frame
	var enemy := (await _squad(1, Vector3.ZERO))[0]
	await get_tree().physics_frame
	var route := _brain(enemy).find_cover_route(_player.global_position)
	assert_array(route).override_failure_message("it picked cover at %s" % [route]).is_empty()


func test_no_cover_run_in_towards_the_threat() -> void:
	_player.global_position = Vector3(0.0, 0.1, -20.0)
	# The only cover is a wall 8 m from the player: every spot it hides is 4 m or more in
	# towards them.
	_box(Vector3(0.0, 0.6, -12.0), Vector3(3.0, 1.2, 0.3))
	await get_tree().physics_frame
	var enemy := (await _squad(1, Vector3.ZERO))[0]
	await get_tree().physics_frame
	var route := _brain(enemy).find_cover_route(_player.global_position)
	assert_array(route).override_failure_message("it picked cover at %s" % [route]).is_empty()


func test_under_fire_but_rushed_to_five_metres_it_stops_running_and_fights() -> void:
	_player.global_position = Vector3(0.0, 0.1, -30.0)
	_cover_near(Vector3.ZERO)
	await get_tree().physics_frame
	var enemy := (await _squad(1, Vector3.ZERO))[0]
	var brain := _brain(enemy)
	for i in 60 * 2:
		if i % 60 == 0:
			_near_miss(enemy)
		await get_tree().physics_frame
	# The player rushes it, still firing.
	_player.global_position = enemy.global_position + Vector3(0.0, 0.0, -5.0)
	var running := 0
	for i in 60 * 3:
		if i % 60 == 0:
			_near_miss(enemy)
		await get_tree().physics_frame
		if i > 60 and enemy.get_meta(&"moving_to_cover", false):
			running += 1
	assert_int(running).override_failure_message("it kept running for cover with the player 5 m off").is_equal(0)
	assert_bool(brain.has_cover()).is_false()


func test_no_cover_run_across_the_line_of_fire() -> void:
	_player.global_position = Vector3(0.0, 0.1, -30.0)
	# The only cover is ten metres off to the side: the run crosses the player's line of fire.
	_box(Vector3(10.0, 0.6, -1.5), Vector3(2.4, 1.2, 0.3))
	await get_tree().physics_frame
	var enemy := (await _squad(1, Vector3.ZERO))[0]
	await get_tree().physics_frame
	var route := _brain(enemy).find_cover_route(_player.global_position)
	assert_array(route).override_failure_message("it picked cover at %s" % [route]).is_empty()


## Walking in, a soldier keeps aiming at the player (here up on a block) and keeps firing,
## instead of looking level along its walk.
func test_walking_in_it_keeps_aiming_and_firing() -> void:
	_box(Vector3(0.0, 2.0, -22.0), Vector3(4.0, 4.0, 4.0))
	_player.global_position = Vector3(0.0, 4.1, -22.0)
	await get_tree().physics_frame
	var squad := await _squad(3, Vector3.ZERO, 3.0)
	var fired_walking := false
	var worst := 0.0
	for i in 60 * 6:
		await get_tree().physics_frame
		for enemy in squad:
			var brain := _brain(enemy)
			if not brain.is_pressing() or enemy.velocity.length() < 0.5 or brain.get(&"_seen_for") < 2.0:
				continue
			var eye := (enemy.get_node("Head/Camera") as Node3D).global_position
			var want := EnemyBrain.look_angles(eye, _player.global_position + Vector3.UP * EnemyBrain.CHEST).y
			worst = maxf(worst, absf(enemy.intent().look_pitch - want))
			fired_walking = fired_walking or enemy.intent().fire
	assert_bool(fired_walking).override_failure_message("nobody fired while walking in").is_true()
	# Within the aim error it allows itself, never levelled off.
	assert_float(worst).is_less(deg_to_rad(10.0))
