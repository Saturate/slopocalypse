extends GdUnitTestSuite
## A real player holding the real rifle shoots the real dummy on flat test ground. The
## local instance is the server here (no network peer), so this exercises server_fire.

const PLAYER := "res://modules/player/scenes/player.tscn"
const RIFLE := "res://modules/weapons/scenes/rifle.tscn"
const DUMMY := "res://modules/training/scenes/dummy.tscn"

var _ground: StaticBody3D
var _player: PlayerController
var _rifle: HitscanWeapon
var _dummy: DummyTarget
var _shots: Array[Dictionary] = []


func before_test() -> void:
	_ground = StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200.0, 1.0, 200.0)
	shape.shape = box
	shape.position = Vector3(0.0, -0.5, 0.0)
	_ground.add_child(shape)
	add_child(_ground)

	_player = (load(PLAYER) as PackedScene).instantiate()
	add_child(_player)
	_player.global_position = Vector3.ZERO
	_rifle = (load(RIFLE) as PackedScene).instantiate()
	_rifle.holder = _player
	_player.get_node("Head/Camera").add_child(_rifle)

	# Straight ahead (-Z), aimed at the middle of its body. The 1.75 m dummy's top is only
	# 10 cm over the eyes, and the gun's seeded spread (0.6 degrees, about 10 cm at this range)
	# took about one shot in 60 over it at eye level.
	_dummy = (load(DUMMY) as PackedScene).instantiate()
	add_child(_dummy)
	_dummy.global_position = Vector3(0.0, 0.0, -10.0)
	var eyes := float(_player.config["stand_height"]) - float(_player.config["eye_offset"])
	_player.intent().look_delta = Vector2(0.0, atan2(eyes - 1.0, 10.0))

	_shots.clear()
	EventBus.subscribe(&"weapon.landed", _on_fired)


func after_test() -> void:
	EventBus.unsubscribe(&"weapon.landed", _on_fired)
	_player.free()
	_dummy.free()
	_ground.free()


func _on_fired(p: Dictionary) -> void:
	_shots.append(p)


func _frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


func _hold_trigger(frames: int) -> void:
	_player.intent().fire = true
	await _frames(frames)
	_player.intent().fire = false


func test_hits_a_dummy_straight_ahead() -> void:
	await _frames(10)
	_player.intent().fire = true
	await get_tree().physics_frame
	_player.intent().fire = false
	await _frames(2)
	assert_int(_shots.size()).is_equal(1)
	# The damage comes from the round fired (its calibre's plain one: no inventory here),
	# times the gun's barrel-length factor.
	var round: Dictionary = HitscanWeapon.round_data(HitscanWeapon.plain_round_of("5.56x45"))
	var damage: float = float(round["damage"]) * float(_rifle.stats["damage"])
	assert_float(_shots[0]["damage"]).is_equal(damage)
	# What the round carried, beside what it dealt.
	assert_float(_shots[0]["round_damage"]).is_equal(damage)
	assert_float(_dummy.health().health).is_equal(_dummy.health().max_health - damage)


func test_rate_of_fire_follows_data() -> void:
	var fired: Array[int] = []
	var count := func(p: Dictionary) -> void: fired.append(int(p["round"]))
	EventBus.subscribe(&"weapon.fired", count)
	await _frames(10)
	await _hold_trigger(60)
	var expected := float(_rifle.stats["rounds_per_minute"]) / 60.0
	EventBus.unsubscribe(&"weapon.fired", count)
	assert_int(fired.size()).is_between(int(expected) - 1, int(expected) + 1)


func test_magazine_empties_and_reload_refills() -> void:
	await _frames(10)
	# Look away so the dummy's respawn timing doesn't matter here.
	_player.rotate_y(PI)
	await _hold_trigger(240)
	assert_int(_rifle.ammo()).is_equal(0)
	_player.intent().reload = true
	var reload_frames := int(ceil(float(_rifle.stats["reload_seconds"]) * Engine.physics_ticks_per_second)) + 5
	await _frames(reload_frames)
	assert_int(_rifle.ammo()).is_equal(int(_rifle.stats["magazine"]))


func test_shooting_away_from_the_dummy_misses() -> void:
	await _frames(10)
	_player.rotate_y(PI)
	await _hold_trigger(30)
	assert_int(_shots.size()).is_greater(0)
	assert_float(_dummy.health().health).is_equal(_dummy.health().max_health)


func test_aim_recovers_most_of_the_recoil_between_bursts() -> void:
	await _frames(10)
	var head: Node3D = _player.get_node("Head")
	var before := head.rotation.x
	await _hold_trigger(30)
	await _frames(2)
	var climbed := head.rotation.x - before
	await _frames(90)
	var left := head.rotation.x - before
	assert_float(left).is_less(climbed * 0.3)


func test_recoil_lifts_the_aim() -> void:
	await _frames(10)
	var head: Node3D = _player.get_node("Head")
	var before := head.rotation.x
	await _hold_trigger(30)
	await _frames(2)
	assert_float(head.rotation.x).is_greater(before)


func test_a_teammate_in_the_way_takes_no_damage() -> void:
	var mate: PlayerController = (load(PLAYER) as PackedScene).instantiate()
	add_child(mate)
	mate.global_position = Vector3(0.0, 0.0, -4.0)
	_player.add_to_group(&"players")
	mate.add_to_group(&"players")
	await _frames(10)
	_player.intent().fire = true
	await get_tree().physics_frame
	_player.intent().fire = false
	await _frames(2)
	var health := mate.get_node("Health") as HealthComponent
	assert_float(health.health).is_equal(health.max_health)
	mate.free()


func test_the_dead_do_not_shoot() -> void:
	_player.set_meta(&"dead", true)
	await _frames(10)
	await _hold_trigger(10)
	assert_int(_shots.size()).is_equal(0)


## A stand-in wall across the line of fire at `z`, between the player and the dummy, with
## the given `resistance` (a round goes on through when its penetration beats it).
func _wall(z: float, resistance := 10.0) -> StaticBody3D:
	var wall: StaticBody3D = auto_free(StaticBody3D.new())
	wall.set_script(load("res://modules/weapons/tests/scenario/pass_through_wall.gd"))
	wall.set("resistance", resistance)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4.0, 4.0, 0.2)
	shape.shape = box
	wall.add_child(shape)
	add_child(wall)
	wall.global_position = Vector3(0.0, 1.5, z)
	return wall


func _one_shot() -> void:
	await _frames(10)
	_player.intent().fire = true
	await get_tree().physics_frame
	_player.intent().fire = false
	await _frames(2)


func test_a_round_goes_through_a_wall_it_can_penetrate_and_hits_behind_for_less() -> void:
	# The wall's resistance (10) is below the 5.56 FMJ's penetration (20), so it goes on.
	_wall(-5.0)
	await _one_shot()
	var round: Dictionary = HitscanWeapon.round_data(HitscanWeapon.plain_round_of("5.56x45"))
	var damage: float = float(round["damage"]) * float(_rifle.stats["damage"])
	assert_float(_dummy.health().health).is_equal_approx(_dummy.health().max_health - damage * 0.6, 0.001)
	# Two stretches: up to the wall (the shot), then on from it (the same round, through).
	assert_int(_shots.size()).is_equal(2)
	assert_bool(bool(_shots[0]["through"])).is_false()
	assert_bool(bool(_shots[1]["through"])).is_true()


func test_a_round_stops_at_a_wall_it_cannot_penetrate() -> void:
	# The wall's resistance (60) is above the FMJ's penetration (20), so it stops there.
	_wall(-5.0, 60.0)
	await _one_shot()
	assert_float(_dummy.health().health).is_equal(_dummy.health().max_health)
	assert_int(_shots.size()).is_equal(1)


func test_a_round_goes_through_walls_it_beats_and_stops_at_the_first_it_cannot() -> void:
	# The FMJ (penetration 20) beats the first two walls (resistance 8, which each takes off it)
	# and stops at the third (60): no fixed cap, just what it has left against each layer.
	_wall(-3.0, 8.0)
	_wall(-5.0, 8.0)
	_wall(-7.0, 60.0)
	await _one_shot()
	# Three stretches: to the first wall, through to the second, through to the third.
	assert_int(_shots.size()).is_equal(3)
	assert_bool(bool(_shots[1]["through"])).is_true()
	assert_bool(bool(_shots[2]["through"])).is_true()
	# The dummy behind the third wall is safe.
	assert_float(_dummy.health().health).is_equal(_dummy.health().max_health)
