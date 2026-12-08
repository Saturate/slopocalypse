extends Node3D
## Capture (#564): first-person view firing tracer rounds at a dummy, so the bright streak
## from the muzzle is visible. The rifle cycles tracer rounds (its loadout), not the plain FMJ,
## so every shot leaves a streak.

const WORLD := "res://modules/world/scenes/world.tscn"
const PLAYER := "res://modules/player/scenes/player.tscn"
const DUMMY := "res://modules/training/scenes/dummy.tscn"
const MODULE := "res://modules/weapons/weapons_module.gd"

var _player: PlayerController
var _ticks := 0


func _ready() -> void:
	# Voxel terrain streams in; wait for the spawn area before dropping anything onto it.
	var world := await VoxelWorld.add_and_wait(self, WORLD)
	# Equipped the way the game does it: one rifle, held by the body, seen in first person.
	add_child((load(MODULE) as GDScript).new())
	_player = (load(PLAYER) as PackedScene).instantiate()
	add_child(_player)
	_player.global_position = VoxelWorld.spawn_of(world, Vector3(0.0, 0.1, 0.0))
	EventBus.publish(&"player.spawned", {"player": _player, "local": true})
	var animator := PlayerBodyAnimator.new()
	animator.player = _player
	_player.add_child(animator)
	PlayerBody.first_person(_player.get_node("Body"))
	(_player.get_node("Head/Camera") as Camera3D).current = true
	var dummy: Node3D = (load(DUMMY) as PackedScene).instantiate()
	add_child(dummy)
	dummy.global_position = VoxelWorld.spawn_of(world, Vector3(0.0, 0.0, -8.0))
	# The rifle cycles tracer rounds, so every shot leaves its streak.
	var gun := _player.get_node("Head/Camera").get_node_or_null("Weapon_primary") as HitscanWeapon
	if gun != null:
		var mix: Array = []
		for i in 30:
			mix.append("ammo_556_tracer")
		gun.round_mix = mix


func _physics_process(_delta: float) -> void:
	if _player == null:
		return
	_ticks += 1
	# Bursts lined up with the capture frames, so the sampled frames land mid-burst and show
	# the tracer streaks and hit markers; the pauses between bursts show recoil recovery.
	_player.intent().fire = _ticks > 20 and (_ticks % 25) < 6 or (_ticks % 25) > 21
