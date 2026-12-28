extends GdUnitTestSuite
## Drives the real player scene on the real world scene through PlayerIntent, stepping
## physics frames. No input events: headless Godot does not deliver them.

const WORLD := "res://modules/world/scenes/world.tscn"
const PLAYER := "res://modules/player/scenes/player.tscn"

var _world: Node3D
var _player: PlayerController


func before_test() -> void:
	# Like the game, wait for the spawn's terrain before putting anyone on it.
	_world = await VoxelWorld.add_and_wait(self, WORLD)
	_player = (load(PLAYER) as PackedScene).instantiate()
	add_child(_player)
	_player.global_position = (_world.get_node("SpawnPoint") as Marker3D).global_position + Vector3.UP * 2.0


func after_test() -> void:
	_player.free()
	_world.free()


func _frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


## Terrain streams in at its own pace; measuring before the player has landed is a flake.
func _landed() -> void:
	for i in 600:
		if _player.is_on_floor():
			break
		await get_tree().physics_frame
	await _frames(10)


func test_lands_and_stays_on_terrain() -> void:
	await _frames(300)
	assert_bool(_player.is_on_floor()).is_true()
	# The body origin is at the feet.
	var floor_y := (_world.get_node("Terrain") as VoxelWorld).surface_height(_player.global_position.x, _player.global_position.z)
	assert_float(_player.global_position.y).is_equal_approx(floor_y, 0.1)


func test_walks_forward_at_tuned_speed() -> void:
	await _landed()
	var start := _player.global_position
	_player.intent().move = Vector2(0.0, 1.0)
	await _frames(60)
	var walk: float = _player.config["walk_speed"]
	assert_float(_player.horizontal_speed()).is_equal_approx(walk, walk * 0.1)
	# Forward is -Z in Godot.
	assert_float(_player.global_position.z).is_less(start.z - 2.0)


func test_sprint_is_faster_than_walk() -> void:
	await _landed()
	_player.intent().move = Vector2(0.0, 1.0)
	_player.intent().sprint = true
	await _frames(60)
	var sprint: float = _player.config["sprint_speed"]
	assert_float(_player.horizontal_speed()).is_equal_approx(sprint, sprint * 0.1)


func test_turning_while_sprinting_follows_the_new_heading_at_once() -> void:
	await _landed()
	_player.intent().move = Vector2(0.0, 1.0)
	_player.intent().sprint = true
	await _frames(90)
	_player.intent().look_delta.x = PI / 2.0
	# A quarter of a second for the worst case, a 90 degree turn in one tick: speed then sits
	# about 0.6 m/s over walk speed, so a much lower `acceleration` needs a longer budget.
	await _frames(15)
	var heading := -_player.global_transform.basis.z
	var moving := Vector3(_player.velocity.x, 0.0, _player.velocity.z)
	assert_float(rad_to_deg(moving.angle_to(heading))).is_less(10.0)
	var walk: float = _player.config["walk_speed"]
	assert_float(_player.horizontal_speed()).is_greater(walk)


func test_crouch_lowers_the_head_and_slows_down() -> void:
	await _landed()
	var head: Node3D = _player.get_node("Head")
	var standing_eye := head.position.y
	_player.intent().crouch = true
	_player.intent().move = Vector2(0.0, 1.0)
	await _frames(60)
	assert_float(head.position.y).is_less(standing_eye - 0.4)
	var crouch: float = _player.config["crouch_speed"]
	assert_float(_player.horizontal_speed()).is_equal_approx(crouch, crouch * 0.1)


func test_jump_leaves_the_ground_and_comes_back() -> void:
	await _landed()
	var standing := _player.global_position.y
	_player.intent().jump = true
	await _frames(10)
	assert_bool(_player.is_on_floor()).is_false()
	assert_float(_player.global_position.y).is_greater(standing + 0.3)
	await _frames(120)
	assert_bool(_player.is_on_floor()).is_true()


func test_aiming_down_sights_slows_down_and_blocks_sprint() -> void:
	await _frames(60)
	_player.intent().move = Vector2(0.0, 1.0)
	_player.intent().sprint = true
	_player.intent().aim = true
	await _frames(90)
	var expected: float = float(_player.config["walk_speed"]) * float(_player.config["ads_speed_multiplier"])
	assert_bool(_player.is_sprinting()).is_false()
	assert_float(_player.horizontal_speed()).is_equal_approx(expected, expected * 0.1)


func test_a_heavy_load_in_the_hands_slows_walking() -> void:
	await _landed()
	_player.carry_speed_multiplier = 0.8
	_player.intent().move = Vector2(0.0, 1.0)
	await get_tree().create_timer(1.0).timeout
	var expected: float = float(_player.config["walk_speed"]) * 0.8
	assert_float(_player.horizontal_speed()).is_equal_approx(expected, expected * 0.08)


func test_heavy_armour_slows_walking_on_top_of_a_heavy_gun() -> void:
	await _landed()
	_player.carry_speed_multiplier = 0.8
	_player.worn_speed_multiplier = 0.75
	_player.intent().move = Vector2(0.0, 1.0)
	await get_tree().create_timer(1.0).timeout
	var expected: float = float(_player.config["walk_speed"]) * 0.6
	assert_float(_player.horizontal_speed()).is_equal_approx(expected, expected * 0.08)


func test_leaning_moves_the_eye_out_to_the_side() -> void:
	await _landed()
	_player.intent().lean = 1
	await _frames(30)
	var head := _player.get_node("Head") as Node3D
	assert_float(head.position.x).is_greater(0.25)
	assert_float(head.rotation.z).is_less(0.0)
	_player.intent().lean = -1
	await _frames(40)
	assert_float(head.position.x).is_less(-0.25)


func test_leaning_into_a_wall_stops_short_of_it() -> void:
	await _landed()
	var wall: StaticBody3D = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.2, 3.0, 3.0)
	shape.shape = box
	wall.add_child(shape)
	add_child(wall)
	# Just to the player's right (+X while facing -Z), closer than a full lean.
	wall.global_position = _player.global_position + _player.global_basis.x * 0.45 + Vector3.UP * 1.5
	await _frames(2)
	_player.intent().lean = 1
	await _frames(30)
	var head := _player.get_node("Head") as Node3D
	assert_float(head.position.x).is_less(0.25)
