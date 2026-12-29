extends GdUnitTestSuite
## A blast near a player on foot shakes their view, one far off does not, and the setting
## turns it off. The soot goes on the ground, never on a body between.

const PLAYER := "res://modules/player/scenes/player.tscn"
const SETTING := "shake_blasts"

var _camera: Camera3D
var _effects: ExplosionEffects
var _before: Variant


func before_test() -> void:
	_before = Settings.value(SETTING)
	_effects = auto_free(ExplosionEffects.new())
	add_child(_effects)
	var player: PlayerController = auto_free((load(PLAYER) as PackedScene).instantiate())
	add_child(player)
	_camera = player.find_children("*", "Camera3D", true, false)[0]
	_camera.current = true


func after_test() -> void:
	Settings.set_value(SETTING, _before)
	for node in get_tree().root.get_children():
		if node is CPUParticles3D or node is BlastFire:
			node.queue_free()


func _blast(away: float) -> float:
	EventBus.publish(&"explosion", {"position": _camera.global_position + Vector3.FORWARD * away, "radius": 3.0})
	return CameraShake.on(_camera).strength_of(&"blast")


func test_a_blast_close_by_shakes_the_view() -> void:
	assert_float(_blast(5.0)).is_greater(0.0)


func test_one_far_off_does_not() -> void:
	assert_float(_blast(200.0)).is_equal(0.0)


func test_the_setting_turns_it_off() -> void:
	Settings.set_value(SETTING, false)
	assert_float(_blast(5.0)).is_equal(0.0)


func _box(body: PhysicsBody3D, at: Vector3, size: Vector3) -> void:
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = size
	body.add_child(shape)
	body.position = at
	add_child(body)


func test_soot_lands_on_the_ground_under_the_body_that_blew_up() -> void:
	var spot := Vector3(300, 0, 300)
	_box(auto_free(StaticBody3D.new()) as StaticBody3D, spot + Vector3.DOWN * 0.5, Vector3(10, 1, 10))
	_box(auto_free(CharacterBody3D.new()) as CharacterBody3D, spot + Vector3.UP, Vector3.ONE * 0.6)
	await get_tree().physics_frame
	await get_tree().physics_frame
	EventBus.publish(&"explosion", {"position": spot + Vector3.UP, "radius": 3.0})
	assert_int(_effects.marks.count()).is_equal(1)
	var mark := _effects.marks.get_child(0) as Decal
	assert_float(mark.global_position.y).is_between(-0.2, 0.2)


func test_a_blast_high_in_the_air_leaves_none() -> void:
	EventBus.publish(&"explosion", {"position": Vector3(300, 60, 300), "radius": 3.0})
	assert_int(_effects.marks.count()).is_equal(0)
