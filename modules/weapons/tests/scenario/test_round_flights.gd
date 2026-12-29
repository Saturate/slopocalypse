extends GdUnitTestSuite
## Rounds in the air (#566): they take time to arrive and drop on the way, never skip a thin
## wall however fast they are, hit people where the shooter saw them, and tell whoever they
## pass close to. The local instance is the server here.

const PLAYER := "res://modules/player/scenes/player.tscn"
const RIFLE := "res://modules/weapons/scenes/rifle.tscn"
const WEAPONS := "res://modules/weapons/weapons_module.gd"

var _shooter: PlayerController
var _gun: HitscanWeapon
var _flights: RoundFlights
var _landed: Array[Dictionary] = []
var _near: Array[Dictionary] = []


func before_test() -> void:
	add_child(auto_free((load(WEAPONS) as GDScript).new()))
	_shooter = _person(Vector3.ZERO, "players")
	_gun = (load(RIFLE) as PackedScene).instantiate()
	_gun.holder = _shooter
	_shooter.get_node("Head/Camera").add_child(_gun)
	_flights = RoundFlights.of(_gun)
	_landed.clear()
	_near.clear()
	EventBus.subscribe(&"weapon.landed", _on_landed)
	EventBus.subscribe(&"weapon.near_miss", _on_near)


func after_test() -> void:
	EventBus.unsubscribe(&"weapon.landed", _on_landed)
	EventBus.unsubscribe(&"weapon.near_miss", _on_near)


func _on_landed(p: Dictionary) -> void:
	p["frame"] = Engine.get_physics_frames()
	_landed.append(p)


func _on_near(p: Dictionary) -> void:
	_near.append(p)


## Someone who stays where they are put: no floor, no falling.
func _person(at: Vector3, group: String) -> PlayerController:
	var person: PlayerController = auto_free((load(PLAYER) as PackedScene).instantiate())
	person.add_to_group(group)
	add_child(person)
	person.set_physics_process(false)
	person.global_position = at
	return person


func _wall(distance: float, thick := 0.05) -> StaticBody3D:
	var wall: StaticBody3D = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(20.0, 40.0, thick)
	shape.shape = box
	wall.add_child(shape)
	add_child(wall)
	wall.global_position = Vector3(0.0, 0.0, -distance)
	return wall


func _launch(from: Vector3, velocity: Vector3, round_id := "ammo_556") -> int:
	var round := HitscanWeapon.round_data(round_id)
	return _flights.server_launch(_gun, from, velocity, {"round": round, "damage": 10.0, "penetration": 0.0, "tracer": false})


func _until_landed(frames := 300) -> void:
	for i in frames:
		if not _landed.is_empty():
			return
		await get_tree().physics_frame


func test_a_round_takes_its_time_and_drops_as_its_data_says() -> void:
	_wall(300.0)
	await get_tree().physics_frame
	var round := HitscanWeapon.round_data("ammo_556")
	var speed := float(round["speed_mps"])
	var fired := Engine.get_physics_frames()
	_launch(Vector3(0, 5, 0), Vector3.FORWARD * speed)
	assert_int(_landed.size()).override_failure_message("300 m takes more than one tick").is_equal(0)
	await _until_landed()
	var seconds := RoundFlights.time_to(speed, float(round["drag"]), 300.0)
	# A round flies its first tick at once, so it lands up to a tick early.
	assert_float((int(_landed[0]["frame"]) - fired) / 60.0).is_equal_approx(seconds, 2.1 / 60.0)
	var drop := 5.0 - (_landed[0]["to"] as Vector3).y
	# Slowing down, it falls for longer than drag-free, but not faster than free fall.
	assert_float(drop).is_between(0.5 * 9.81 * pow(300.0 / speed, 2.0), 0.5 * 9.81 * seconds * seconds + 0.01)


func test_the_fastest_round_never_skips_a_thin_wall() -> void:
	for d: float in [3.0, 19.9, 20.1, 40.0, 61.0]:
		_landed.clear()
		var wall := _wall(d, 0.02)
		await get_tree().physics_frame
		_launch(Vector3(0, 5, 0), Vector3.FORWARD * 1200.0)
		await _until_landed()
		assert_object(_landed[0]["collider"]).override_failure_message("wall at %s m" % d).is_same(wall)
		wall.free()


func test_a_gun_hits_where_it_aims_at_its_zero() -> void:
	_wall(200.0)
	await get_tree().physics_frame
	var round := HitscanWeapon.round_data(HitscanWeapon.plain_round_of(_gun.calibre))
	var speed := float(round["speed_mps"])
	_gun.zeroed_at = 200.0
	var up := RoundFlights.elevation(speed, float(round["drag"]), 200.0)
	_launch(Vector3(0, 5, 0), Vector3(0, sin(up), -cos(up)) * speed)
	await _until_landed()
	assert_float((_landed[0]["to"] as Vector3).y).is_equal_approx(5.0, 0.03)


func test_a_runner_is_hit_where_the_shooter_saw_them() -> void:
	var runner := _person(Vector3(0, 0, -10), "enemies")
	for i in 20:
		runner.global_position.x += 0.1
		_flights._record()
		await get_tree().physics_frame
	var health := runner.get_node("Health") as HealthComponent
	var before := health.health
	var now_at := runner.global_position
	# Six ticks back they were 0.6 m short of where they are, outside their own width.
	var ballistics: Ballistics = _flights._ballistics
	var saw := now_at - Vector3(0.6, 0, 0)
	_flights._flights[9001] = {"weapon": _gun, "holder": _shooter, "team": "players", "origin": Vector3(saw.x, 1.0, 0), "reach": 0.0, "from": Vector3(saw.x, 1.0, 0), "scale": 1.0, "passes": 0, "peers": [], "tracer": false, "round": HitscanWeapon.round_data("ammo_556"), "damage": 10.0, "penetration": 0.0}
	_flights._record()
	ballistics.launch(9001, _shooter.get_instance_id(), Vector3(saw.x, 1.0, 0), Vector3.FORWARD * 900.0, 0.0, 0.1)
	_flights._judge(ballistics.step_one(9001, 1.0 / 60.0, _flights._space(), _flights._query))
	assert_float(health.health).is_less(before)
	assert_object(_landed[0]["target"]).is_same(runner)


func test_the_same_shot_without_lag_misses_them() -> void:
	var runner := _person(Vector3(0, 0, -10), "enemies")
	for i in 20:
		runner.global_position.x += 0.1
		_flights._record()
		await get_tree().physics_frame
	_launch(Vector3(runner.global_position.x - 0.6, 1.0, 0), Vector3.FORWARD * 900.0)
	assert_int(_landed.size()).is_equal(0)


func test_passing_close_is_told_once_with_how_close() -> void:
	var passed := _person(Vector3(1.0, 0, -100), "enemies")
	await get_tree().physics_frame
	_launch(Vector3(0, 1.3, 0), Vector3(0, 0.0, -900.0))
	for i in 20:
		await get_tree().physics_frame
	assert_int(_near.size()).is_equal(1)
	assert_object(_near[0]["body"]).is_same(passed)
	assert_object(_near[0]["holder"]).is_same(_shooter)
	assert_float(float(_near[0]["distance"])).is_between(0.5, 1.2)


func test_a_round_into_the_sky_is_forgotten() -> void:
	_launch(Vector3(0, 5, 0), Vector3.UP * 900.0)
	await _until_landed(400)
	assert_array(_flights.in_flight()).is_empty()
	assert_object(_landed[0]["collider"]).is_null()
	assert_bool(bool(_landed[0]["last"])).is_true()


func test_the_gun_may_be_gone_when_its_round_lands() -> void:
	_wall(200.0)
	await get_tree().physics_frame
	_launch(Vector3(0, 5, 0), Vector3.FORWARD * 900.0)
	_gun.free()
	await _until_landed()
	assert_object(_landed[0]["weapon"]).is_null()
	assert_object(_landed[0]["holder"]).is_same(_shooter)


func test_a_round_into_the_wall_in_front_of_someone_passes_close_to_them() -> void:
	var hidden := _person(Vector3(0, 0, -50), "enemies")
	_wall(48.8)
	await get_tree().physics_frame
	_launch(Vector3(0, 1.0, 0), Vector3.FORWARD * 900.0)
	await _until_landed()
	assert_int(_near.size()).is_equal(1)
	assert_object(_near[0]["body"]).is_same(hidden)
	assert_float(float(_near[0]["distance"])).is_between(1.0, 1.4)


func test_how_close_it_passed_is_told_at_its_closest_wherever_its_ticks_end() -> void:
	# Wherever the 15 m stretches happen to end, somebody's place is just past one of them.
	var people: Array[PlayerController] = []
	for i in 30:
		people.append(_person(Vector3(0.5, 0, -100.0 - i * 1.7), "enemies"))
	await get_tree().physics_frame
	_launch(Vector3(0, 1.0, 0), Vector3.FORWARD * 900.0)
	for i in 20:
		await get_tree().physics_frame
	assert_int(_near.size()).is_equal(people.size())
	for near in _near:
		assert_float(float(near["distance"])).is_less(0.9)


func test_blood_is_told_where_they_are_now() -> void:
	var runner := _person(Vector3(0, 0, -10), "enemies")
	_launch_at_past(runner, Vector3(0.6, 0, 0))
	assert_float((_landed[0]["to"] as Vector3).x).is_equal_approx(runner.global_position.x, 0.4)


## A round at where `runner` stood 0.1 s ago, `moved` short of where they are now.
func _launch_at_past(runner: PlayerController, moved: Vector3) -> void:
	var ids := PackedInt64Array([runner.get_instance_id()])
	var heights := PackedFloat32Array([runner.height()])
	_flights._record()
	_flights._ballistics.record(10000.0, ids, PackedVector3Array([runner.global_position - moved]), heights)
	_flights._ballistics.record(10000.1, ids, PackedVector3Array([runner.global_position]), heights)
	var from := runner.global_position - moved + Vector3(0, 1.0, 8)
	_flights._flights[9002] = {"weapon": _gun, "holder": _shooter, "team": "players", "origin": from, "reach": 0.0, "from": from, "scale": 1.0, "passes": 0, "peers": [], "tracer": false, "round": HitscanWeapon.round_data("ammo_556"), "damage": 10.0, "penetration": 0.0}
	_flights._ballistics.launch(9002, _shooter.get_instance_id(), from, Vector3.FORWARD * 900.0, 0.0, 0.1)
	_flights._judge(_flights._ballistics.step_one(9002, 1.0 / 60.0, _flights._space(), _flights._query))


func test_a_teammate_is_spared_when_the_shooter_has_left() -> void:
	var mate := _person(Vector3(0, 0, -100), "players")
	await get_tree().physics_frame
	_launch(Vector3(0, 1.0, 0), Vector3.FORWARD * 900.0)
	_shooter.free()
	await _until_landed()
	assert_object(_landed[0]["collider"]).is_same(mate)
	assert_float(float(_landed[0]["damage"])).is_equal(0.0)


func test_a_wall_takes_its_resistance_off_the_penetration() -> void:
	# 45 goes through a 30, and has 15 left: not enough for a 20 behind it.
	for wall: Array in [[-5.0, 30.0], [-8.0, 20.0]]:
		var body := _wall(-float(wall[0]))
		body.set_script(load("res://modules/weapons/tests/scenario/pass_through_wall.gd"))
		body.set("resistance", wall[1])
	await get_tree().physics_frame
	_flights.server_launch(_gun, Vector3(0, 1, 0), Vector3.FORWARD * 900.0, {"round": HitscanWeapon.round_data("ammo_556_ap"), "damage": 10.0, "penetration": 45.0, "tracer": false})
	assert_int(_landed.size()).is_equal(2)
	assert_bool(bool(_landed[1]["last"])).is_true()


func test_a_shot_looks_back_by_the_round_trip_and_no_further_than_allowed() -> void:
	assert_float(RoundFlights.rewind_seconds(80.0, 0.05)).is_equal_approx(0.13, 0.0001)
	assert_float(RoundFlights.rewind_seconds(900.0, 0.05)).is_equal_approx(float(RoundFlights.config()["max_rewind_ms"]) / 1000.0, 0.0001)


func test_a_round_does_all_its_damage_in_range_and_less_past_it() -> void:
	var far := float(RoundFlights.config()["far_damage_share"])
	assert_float(RoundFlights.damage_share(50.0, 50.0)).is_equal(1.0)
	assert_float(RoundFlights.damage_share(75.0, 50.0)).is_equal_approx((1.0 + far) / 2.0, 0.0001)
	assert_float(RoundFlights.damage_share(400.0, 50.0)).is_equal_approx(far, 0.0001)


func test_only_a_scope_can_be_zeroed_and_only_to_its_marks() -> void:
	var module := _flights.get_parent()
	_shooter.set_meta(&"peer_id", 1)
	_gun.active = true
	assert_bool(module.call(&"server_set_zero", 1, 200.0)).override_failure_message("no scope").is_false()
	_gun.stats["magnification"] = 4.0
	assert_bool(module.call(&"server_set_zero", 1, 137.0)).is_false()
	assert_bool(module.call(&"server_set_zero", 1, 200.0)).is_true()
	assert_float(_gun.zero_metres()).is_equal(200.0)
