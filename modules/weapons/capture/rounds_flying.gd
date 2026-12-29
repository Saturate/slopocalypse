extends Node3D
## Capture (#566): a burst of tracers seen from beside and behind the shooter, so the rounds are
## in the air for several frames on their way to a wall 250 m off.

const WORLD := "res://modules/world/scenes/world.tscn"
const PLAYER := "res://modules/player/scenes/player.tscn"
const MODULE := "res://modules/weapons/weapons_module.gd"

var _player: PlayerController
var _ticks := 0


func _ready() -> void:
	GunAssembly.override_build = "mg_standard"
	var world := await VoxelWorld.add_and_wait(self, WORLD)
	add_child((load(MODULE) as GDScript).new())
	_player = (load(PLAYER) as PackedScene).instantiate()
	add_child(_player)
	_player.global_position = VoxelWorld.spawn_of(world, Vector3(0.0, 0.1, 0.0))
	EventBus.publish(&"player.spawned", {"player": _player, "local": false})
	var animator := PlayerBodyAnimator.new()
	animator.player = _player
	_player.add_child(animator)
	_player.intent().look_delta = Vector2(0.0, 0.05)
	var gun := _player.get_node("Head/Camera").get_node_or_null("Weapon_primary") as HitscanWeapon
	if gun != null:
		gun.round_mix = ["ammo_762_tracer"]
	var camera := Camera3D.new()
	add_child(camera)
	camera.global_position = _player.global_position + Vector3(4.0, 2.6, 4.0)
	camera.look_at(_player.global_position + Vector3(0.0, 2.6, -22.0))
	camera.current = true


func _physics_process(_delta: float) -> void:
	if _player == null:
		return
	_ticks += 1
	_player.intent().fire = _ticks > 20
