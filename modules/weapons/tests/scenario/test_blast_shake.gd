extends GdUnitTestSuite
## A blast near a player on foot shakes their view, one far off does not, and the setting
## turns it off.

const PLAYER := "res://modules/player/scenes/player.tscn"
const SETTING := "shake_blasts"

var _camera: Camera3D
var _before: Variant


func before_test() -> void:
	_before = Settings.value(SETTING)
	add_child(auto_free(ExplosionEffects.new()))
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
