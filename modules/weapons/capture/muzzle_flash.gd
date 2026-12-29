extends Node3D
## Capture (#647): guns firing, for the flash at the muzzle and the light it throws.
## `--scene=noon`, `dusk` or `night`; `--view=first` (through the shooter's eyes) or `side`;
## `--build=` a build from parts.json.

const WORLD := "res://modules/world/scenes/world.tscn"
const PLAYER := "res://modules/player/scenes/player.tscn"
const WEAPONS := "res://modules/weapons/weapons_module.gd"
const DAYTIME := "res://modules/daytime/daytime_module.gd"
const HOURS := {"noon": 13.0, "dusk": 18.8, "night": 23.0}

var _player: PlayerController
var _ticks := 0


func _ready() -> void:
	GunAssembly.override_build = _option("build", "ar_cqb")
	var world := await VoxelWorld.add_and_wait(self, WORLD)
	add_child((load(WEAPONS) as GDScript).new())
	var daytime: Node = (load(DAYTIME) as GDScript).new()
	add_child(daytime)
	EventBus.publish(&"world.ready", {"spawn": Vector3.ZERO})
	(daytime.call(&"clock") as DayClock).set_hour(HOURS[_option("scene", "noon")])
	_player = (load(PLAYER) as PackedScene).instantiate()
	add_child(_player)
	_player.global_position = VoxelWorld.spawn_of(world, Vector3(0.0, 0.1, 0.0))
	var first := _option("view", "side") == "first"
	EventBus.publish(&"player.spawned", {"player": _player, "local": first})
	var animator := PlayerBodyAnimator.new()
	animator.player = _player
	_player.add_child(animator)
	if first:
		PlayerBody.first_person(_player.get_node("Body"))
		(_player.get_node("Head/Camera") as Camera3D).current = true
		return
	var camera := Camera3D.new()
	add_child(camera)
	camera.fov = 50.0
	camera.global_position = _player.global_position + Vector3(3.4, 1.7, -1.6)
	camera.look_at(_player.global_position + Vector3(0.0, 1.15, -0.7))
	camera.current = true


func _physics_process(_delta: float) -> void:
	if _player == null:
		return
	_ticks += 1
	_player.intent().fire = _ticks > 20 and _ticks % 4 < 2


func _option(name: String, otherwise: String) -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--%s=" % name):
			return arg.get_slice("=", 1)
	return otherwise
