extends Node3D
## Capture setup (#620, #621): the bottom corners of the HUD, run with --frames 600 --sheet 4.
## Thin HUD text shrinks away on a sheet, so with `-- --shots=<folder>` it also saves four
## moments full size (fresh, faded_ground, faded_sky, faded_night .png). Carrying a medkit,
## two charges and a glowstick with a loaded rifle: everything fresh over the ground, then
## the health and ammo readouts faded back over the same ground, against the daytime sky,
## and at night. The key rows must stand clear above the health number throughout; the
## faded digits must stay readable.

const WORLD := "res://modules/world/scenes/world.tscn"
const PLAYER := "res://modules/player/scenes/player.tscn"
const WEAPONS := "res://modules/weapons/weapons_module.gd"
const INVENTORY := "res://modules/inventory/inventory_module.gd"
const GLOWSTICKS := "res://modules/glowsticks/glowsticks_module.gd"
const DAY := 12.0
const NIGHT := 23.0
## Captured frames (30 a second): the readouts fade after 4 s of nothing new.
const SKY_FRAME := 330
const NIGHT_FRAME := 460
const SHOTS := {105: "fresh", 300: "faded_ground", 450: "faded_sky", 598: "faded_night"}
const DOWN := -0.5
const UP := 0.9

var _clock: DayClock
var _lighting := DayLighting.new()
var _player: PlayerController
var _frames := 0
var _pitch := DOWN
var _shots := ""


## Stands in for the day and night module the glowsticks ask whether it is night.
func clock() -> DayClock:
	return _clock


func _ready() -> void:
	add_to_group(&"daytime_api")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			_shots = arg.trim_prefix("--shots=")
	var world := await VoxelWorld.add_and_wait(self, WORLD)
	_clock = DayClock.from_data()
	add_child(_lighting)
	var env := world.get_node("Environment") as WorldEnvironment
	_lighting.attach(world.get_node("Sun") as DirectionalLight3D, env.environment)
	_clock.set_hour(DAY)
	_lighting.apply(_clock)
	add_child((load(WEAPONS) as GDScript).new())
	var inventory: Node = (load(INVENTORY) as GDScript).new()
	add_child(inventory)
	add_child((load(GLOWSTICKS) as GDScript).new())
	_player = (load(PLAYER) as PackedScene).instantiate()
	_player.set_meta(&"peer_id", 1)
	_player.add_to_group(&"players")
	add_child(_player)
	_player.global_position = VoxelWorld.spawn_of(world, Vector3(0.0, 0.1, 0.0))
	# The player module registers the local player's keys in the game; the key caps name them.
	var player_data: Variant = Data.load_json("res://modules/player/data/player.json")
	InputBindings.register((player_data as Dictionary).get("bindings", {}) if player_data is Dictionary else {}, &"player")
	EventBus.publish(&"player.spawned", {"player": _player, "local": true})
	PlayerBody.first_person(_player.get_node("Body"))
	(_player.get_node("Head/Camera") as Camera3D).current = true
	var hud := PlayerHud.new()
	hud.player = _player
	_player.add_child(hud)
	inventory.call(&"server_give", 1, "glowstick")
	# Guns start empty (#563): one reload takes the kit's full spare.
	_player.intent().reload = true
	_look(DOWN)


func _look(pitch: float) -> void:
	_pitch = pitch


func _physics_process(_delta: float) -> void:
	if _player == null:
		return
	_player.intent().remote_look = true
	_player.intent().look_yaw = _player.rotation.y
	_player.intent().look_pitch = _pitch


func _process(_delta: float) -> void:
	if _player == null:
		return
	_frames += 1
	if _frames == SKY_FRAME:
		_look(UP)
	if _frames == NIGHT_FRAME:
		_look(DOWN)
		_clock.set_hour(NIGHT)
		_lighting.apply(_clock)
	if not _shots.is_empty() and SHOTS.has(_frames):
		get_viewport().get_texture().get_image().save_png(_shots.path_join("%s.png" % SHOTS[_frames]))
