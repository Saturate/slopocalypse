extends Node3D
## Capture setup: three people from the side: one whole, one crawling without a left leg, one
## standing without a left arm.

const WORLD := "res://modules/world/scenes/world.tscn"
const PLAYER := "res://modules/player/scenes/player.tscn"
const WEAPONS := "res://modules/weapons/weapons_module.gd"
const LOST: Array[Array] = [[], [&"left_leg"], [&"left_arm"]]


func _ready() -> void:
	var world := await VoxelWorld.add_and_wait(self, WORLD)
	add_child((load(WEAPONS) as GDScript).new())
	var ground := VoxelWorld.spawn_of(world, Vector3(0.0, 0.1, 0.0))
	for i in LOST.size():
		var person := (load(PLAYER) as PackedScene).instantiate() as PlayerController
		person.set_meta(&"peer_id", 60 + i)
		person.add_to_group(&"players")
		add_child(person)
		person.global_position = ground + Vector3(0.0, 0.0, (i - 1) * 2.4)
		person.rotation.y = PI / 2.0
		person.limits.missing.assign(LOST[i])
		person.limits.crawling = &"left_leg" in person.limits.missing
		if &"left_arm" in person.limits.missing:
			person.intent().weapon_slot = 1
		EventBus.publish(&"player.spawned", {"player": person, "local": false})
		var animator := PlayerBodyAnimator.new()
		animator.name = "BodyAnimator"
		animator.player = person
		person.add_child(animator)
	var camera := Camera3D.new()
	add_child(camera)
	camera.current = true
	camera.fov = 45.0
	camera.global_position = ground + Vector3(-4.6, 1.9, 4.2)
	camera.look_at(ground + Vector3(0.0, 0.6, 0.0))
	if "--view=side" in OS.get_cmdline_user_args():
		camera.global_position = ground + Vector3(0.6, 0.45, 2.1)
		camera.look_at(ground + Vector3(0.6, 0.3, 0.0))
