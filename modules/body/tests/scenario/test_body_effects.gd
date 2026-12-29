extends GdUnitTestSuite
## What injuries do to moving, aiming and reloading (#567), through the real player and gun.

const PLAYER := "res://modules/player/scenes/player.tscn"
const RIFLE := "res://modules/weapons/scenes/rifle.tscn"
const BODY := "res://modules/body/body_module.gd"

var _module: Node
var _player: PlayerController
var _model: BodyModel


func before_test() -> void:
	var floor_body: StaticBody3D = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200.0, 1.0, 200.0)
	shape.shape = box
	shape.position.y = -0.5
	floor_body.add_child(shape)
	add_child(floor_body)
	_module = auto_free((load(BODY) as GDScript).new())
	add_child(_module)
	_player = auto_free((load(PLAYER) as PackedScene).instantiate())
	_player.set_meta(&"peer_id", 1)
	_player.add_to_group(&"players")
	add_child(_player)
	EventBus.publish(&"player.spawned", {"player": _player, "local": true})
	_model = _module.call(&"model_of", _player)


func _ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


func _pace(sprint: bool) -> float:
	_player.put_at(Vector3(0.0, 0.05, 0.0))
	_player.intent().move = Vector2(0.0, 1.0)
	_player.intent().sprint = sprint
	await _ticks(90)
	return _player.horizontal_speed()


func test_a_destroyed_leg_stops_sprinting_and_slows_walking() -> void:
	var sprint := await _pace(true)
	var walk := await _pace(false)
	assert_float(sprint).is_greater(walk + 0.5)
	_model.body["parts"]["left_leg"]["health"] = 0.0
	assert_float(await _pace(true)).is_equal_approx(walk * 0.5, 0.2)


func test_a_lost_leg_means_crawling_low_and_never_jumping() -> void:
	(_model.body["parts"]["left_leg"] as Dictionary).merge({"health": 0.0, "gone": true}, true)
	var pace := await _pace(false)
	assert_float(pace).is_between(0.3, 2.0)
	assert_float(_player.height()).is_equal_approx(float(_player.config["crawl_height"]), 0.001)
	assert_float(await _jump()).is_less(0.1)
	BodyRules.treat(_model.body, "left_leg", BodyRules.SURGERY, _module.get(&"config"), true)
	await _ticks(30)
	assert_float(await _jump()).is_greater(0.2)


## How high the player gets on a jump, metres.
func _jump() -> float:
	_player.intent().move = Vector2.ZERO
	await _ticks(30)
	_player.intent().jump = true
	var top := 0.0
	for i in 20:
		await get_tree().physics_frame
		top = maxf(top, _player.global_position.y)
	return top


func test_a_mended_body_stands_and_sprints_again() -> void:
	(_model.body["parts"]["left_leg"] as Dictionary).merge({"health": 0.0, "gone": true}, true)
	await _ticks(30)
	BodyRules.treat(_model.body, "left_leg", BodyRules.SURGERY, _module.get(&"config"), true)
	await _ticks(30)
	assert_bool(_player.limits.crawling).is_false()
	assert_bool(_player.limits.can_sprint).is_true()


func test_a_destroyed_arm_widens_shots_and_slows_the_reload() -> void:
	var rifle: HitscanWeapon = (load(RIFLE) as PackedScene).instantiate()
	rifle.holder = _player
	_player.get_node("Head/Camera").add_child(rifle)
	var steady := rifle.spread_scale(false)
	_model.body["parts"]["right_arm"]["health"] = 0.0
	await _ticks(30)
	assert_float(rifle.spread_scale(false)).is_equal_approx(steady * 2.0, 0.001)
	rifle.active = false
	rifle.rules.set_ammo(0)
	rifle.rules.start_reload()
	await _ticks(int(float(rifle.stats["reload_seconds"]) * 60.0 * 1.2))
	assert_bool(rifle.is_reloading()).is_true()
	await _ticks(int(float(rifle.stats["reload_seconds"]) * 60.0 * 0.6))
	assert_bool(rifle.is_reloading()).is_false()


func test_landing_on_a_broken_leg_hurts_that_leg() -> void:
	_model.body["parts"]["left_leg"]["fracture"] = true
	_module.call(&"server_land", _player, 5.0)
	assert_float(_model.body["parts"]["left_leg"]["health"]).is_less(65.0)
	assert_float(_model.body["parts"]["right_leg"]["health"]).is_equal(65.0)


func test_a_real_drop_from_high_up_hurts_the_legs() -> void:
	_player.put_at(Vector3(0.0, 9.0, 0.0))
	await _ticks(120)
	assert_float(_model.body["parts"]["left_leg"]["health"]).is_less(65.0)
	assert_float(_model.body["parts"]["chest"]["health"]).is_equal(85.0)


func test_the_owner_is_told_when_the_body_changes() -> void:
	var told: Array[Dictionary] = []
	var listen := func(p: Dictionary) -> void: told.append(p)
	EventBus.subscribe(&"body.changed", listen)
	await _ticks(30)
	told.clear()
	await _ticks(30)
	assert_int(told.size()).is_equal(0)
	_module.call(&"server_hurt", _player, "stomach", 5.0, "other")
	await _ticks(30)
	EventBus.unsubscribe(&"body.changed", listen)
	assert_int(told.size()).is_equal(1)
