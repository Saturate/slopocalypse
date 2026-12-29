extends GdUnitTestSuite
## Headshots are judged against the drawn head (#596): a box the size of the ragdoll's head
## that the server places where the animated skeleton's head bone puts it, standing,
## crouched, leaning and aiming. Arms and guns beside the head are not the head, and a shot
## through the head counts even where it misses the body's capsule.

const PLAYER := "res://modules/player/scenes/player.tscn"
const RIFLE := "res://modules/weapons/scenes/rifle.tscn"
const WEAPONS := "res://modules/weapons/weapons_module.gd"
## How far the server's head box may sit from the drawn head's middle, metres: once a pose
## has settled, and while it is still blending (the clips swing the head along a curve the
## box follows in a straight line).
const FOLLOW := 0.04
const FOLLOW_BLENDING := 0.06

var _ground: StaticBody3D
var _weapons: Node
var _shooter: PlayerController
var _rifle: HitscanWeapon


func before_test() -> void:
	_ground = StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(100.0, 1.0, 100.0)
	shape.shape = box
	shape.position = Vector3(0.0, -0.5, 0.0)
	_ground.add_child(shape)
	add_child(_ground)
	_weapons = (load(WEAPONS) as GDScript).new()
	add_child(_weapons)
	_shooter = (load(PLAYER) as PackedScene).instantiate()
	PlayerController.hold_still(_shooter)
	add_child(_shooter)
	_shooter.global_position = Vector3(0.0, 0.0, 6.0)
	_rifle = (load(RIFLE) as PackedScene).instantiate()
	_rifle.holder = _shooter
	# Every round goes exactly where it is aimed: the tests are about where it lands.
	_rifle.stats = {"spread_degrees": 0.0}
	_shooter.get_node("Head/Camera").add_child(_rifle)


func after_test() -> void:
	_shooter.free()
	_weapons.free()
	_ground.free()


## A guard (killed outright by a headshot) posed by the real body animator, as a client
## draws it, turned a little so the body's axes are not the world's.
func _guard(crouch: bool, lean: int, pitch: float = 0.0, aim: bool = false, frames: int = 60) -> PlayerController:
	var guard: PlayerController = auto_free((load(PLAYER) as PackedScene).instantiate())
	guard.set_meta(&"team", "enemies")
	guard.set_meta(&"peer_id", 40)
	PlayerController.hold_still(guard)
	add_child(guard)
	guard.rotation.y = 0.3
	EventBus.publish(&"player.spawned", {"player": guard, "local": false})
	_weapons.call(&"server_set_build", 40, GunAssembly.build("ar_standard"))
	var animator := PlayerBodyAnimator.new()
	animator.name = "BodyAnimator"
	animator.player = guard
	guard.add_child(animator)
	guard.intent().crouch = crouch
	guard.intent().lean = lean
	guard.intent().aim = aim
	(guard.get_node("Head") as Node3D).rotation.x = pitch
	# Crouch and lean blend in over a few tenths of a second.
	for i in frames:
		await get_tree().process_frame
	return guard


## The middle of the head as drawn: the head bone after animation and the aim modifier
## (which only hold inside `skeleton_updated`), plus the ragdoll head box's centre.
func _drawn_head(body: PlayerController) -> Vector3:
	return (await _drawn_and_server(body))[0]


## The drawn head's middle and the server's head box middle, read on the same frame.
func _drawn_and_server(body: PlayerController) -> Array[Vector3]:
	var skeleton := body.get_node("Body/Skeleton") as Skeleton3D
	var bone := skeleton.find_bone("Head")
	var out: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var read := func() -> void:
		out[0] = skeleton.global_transform * skeleton.get_bone_global_pose(bone) * HeadHitbox.bone_centre()
		out[1] = HeadHitbox.transform_of(body).origin
	skeleton.skeleton_updated.connect(read)
	await get_tree().process_frame
	skeleton.skeleton_updated.disconnect(read)
	return out


## Fired from inside a physics step, like in play, from six metres straight behind `at`
## along the way `guard` faces.
func _shoot_at(guard: PlayerController, at: Vector3) -> void:
	for i in 3:
		await get_tree().physics_frame
	var back := guard.global_basis.z.normalized()
	_rifle.server_fire(at + back * 6.0, -back)


func _health(body: PlayerController) -> HealthComponent:
	return body.get_node("Health") as HealthComponent


func test_the_head_shape_follows_the_drawn_head() -> void:
	# Standing, crouched, leaning, looking up and down, aiming, and mixes of them; the last two
	# a few frames into crouching, while the pose is still blending.
	for pose: Array in [[false, 0, 0.0, false, 60], [true, 0, 0.0, false, 60], [false, -1, 0.0, false, 60], [false, 1, 0.0, false, 60], [true, 1, 0.0, false, 60], [false, 0, 0.6, false, 60], [false, 0, -0.6, false, 60], [false, 0, 0.0, true, 60], [true, 0, 0.0, true, 60], [false, -1, 0.4, false, 60], [true, 0, 0.0, false, 4], [true, 0, 0.0, false, 10]]:
		var guard := await _guard(pose[0], pose[1], pose[2], pose[3], pose[4])
		var both := await _drawn_and_server(guard)
		var drawn := both[0]
		var server := both[1]
		var within := FOLLOW if pose[4] >= 60 else FOLLOW_BLENDING
		assert_float(server.distance_to(drawn)).override_failure_message("pose %s: head box at %s, drawn head at %s" % [pose, server, drawn]).is_less(within)
		guard.queue_free()
		await get_tree().process_frame


func test_the_head_shape_follows_someone_shorter_or_taller() -> void:
	for tall: float in [0.94, 1.02]:
		for crouch: bool in [false, true]:
			var guard := await _guard(crouch, 0, 0.0, false, 60)
			guard.body_scale = tall
			var both := await _drawn_and_server(guard)
			assert_float(both[1].distance_to(both[0])).override_failure_message("%.2f tall: head box at %s, drawn head at %s" % [tall, both[1], both[0]]).is_less(FOLLOW)
			guard.queue_free()
			await get_tree().process_frame


func test_a_shot_at_the_drawn_head_is_a_headshot_standing_crouched_and_leaning() -> void:
	for pose: Array in [[false, 0], [true, 0], [false, -1], [false, 1]]:
		var guard := await _guard(pose[0], pose[1])
		await _shoot_at(guard, await _drawn_head(guard))
		assert_float(_health(guard).health).override_failure_message("pose %s: the guard lived" % [pose]).is_equal(0.0)
		guard.queue_free()
		await get_tree().process_frame


func test_a_raised_arm_at_head_height_is_not_the_head() -> void:
	var guard := await _guard(false, 0)
	var head := await _drawn_head(guard)
	# Beside the head at its height, inside the body's capsule: where a raised arm or a gun is.
	var beside := head + guard.global_basis.x.normalized() * 0.2
	assert_bool(HitscanWeapon.is_headshot(guard, beside)).is_false()
	await _shoot_at(guard, beside)
	var health := _health(guard)
	assert_float(health.health).is_greater(0.0)
	assert_float(health.health).is_less(health.max_health)


func test_a_shot_past_the_capsule_but_through_the_head_is_a_headshot() -> void:
	var guard := await _guard(false, 1)
	var head := await _drawn_head(guard)
	var side := guard.global_basis.x.normalized()
	# The outer edge of the leaning head, where the capsule's rounded top no longer reaches,
	# shot along the way the guard faces.
	var edge := head + side * 0.09
	for i in 3:
		await get_tree().physics_frame
	var origin := edge + guard.global_basis.z.normalized() * 6.0
	var ray := PhysicsRayQueryParameters3D.create(origin, edge + (edge - origin).normalized() * 2.0, PhysicsLayers.BULLETS, [_shooter.get_rid()])
	assert_bool(_shooter.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()).override_failure_message("the ray hits the capsule; the test needs one that misses it").is_true()
	_rifle.server_fire(origin, (edge - origin).normalized())
	assert_float(_health(guard).health).is_equal(0.0)


func test_a_shot_from_below_into_the_chest_is_not_a_headshot() -> void:
	var guard := await _guard(false, 0)
	var health := _health(guard)
	# From 20 degrees below, at the body's middle just under the head: the round meets the
	# capsule at the upper chest; carried on, it would rise into the head.
	var front := -guard.global_basis.z.normalized()
	var at := guard.global_position + Vector3.UP * 1.55
	var way := (front * -1.0 * cos(deg_to_rad(20.0)) + Vector3.UP * sin(deg_to_rad(20.0))).normalized()
	for i in 3:
		await get_tree().physics_frame
	_rifle.server_fire(at - way * 6.0, way)
	assert_float(health.health).is_greater(0.0)
	assert_float(health.health).is_less(health.max_health)


func test_someone_in_a_car_leaves_no_head_behind() -> void:
	var guard := await _guard(false, 0)
	var head := await _drawn_head(guard)
	# Parked the way the player module parks someone who gets into a car.
	guard.process_mode = Node.PROCESS_MODE_DISABLED
	guard.visible = false
	(guard.get_node("Shape") as CollisionShape3D).disabled = true
	await _shoot_at(guard, head)
	assert_float(_health(guard).health).is_equal(_health(guard).max_health)


func test_the_box_is_on_the_drawn_head_of_someone_crawling() -> void:
	for pitch: float in [0.0, 0.3, 1.2, -0.2, -0.6, -1.2]:
		var guard := await _guard(false, 0, pitch)
		guard.limits.crawling = true
		for i in 60:
			await get_tree().process_frame
		var at := await _drawn_and_server(guard)
		var inverse := guard.global_transform.affine_inverse()
		assert_float(at[0].distance_to(at[1])).override_failure_message("ARM pitch %s: drawn %s, box %s" % [pitch, inverse * at[0], inverse * at[1]]).is_less(FOLLOW)
		guard.queue_free()
