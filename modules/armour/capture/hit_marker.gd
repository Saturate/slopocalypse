extends Node3D
## Capture setup (#565): the shooter's hit marker and the arc that shows where you were hit
## from, first for a hit on the body, then for one that went through armour, then for one armour
## stopped (`--frames 88 --sheet 3`).

const PLAYER := "res://modules/player/scenes/player.tscn"
const RIFLE := "res://modules/weapons/scenes/rifle.tscn"

var _player: PlayerController
var _rifle: HitscanWeapon
var _ticks := 0


func _ready() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.36, 0.42, 0.38)
	add_child(env)
	_player = (load(PLAYER) as PackedScene).instantiate()
	PlayerController.hold_still(_player)
	add_child(_player)
	_player.visible = false
	_rifle = (load(RIFLE) as PackedScene).instantiate()
	_rifle.holder = _player
	_player.get_node("Head/Camera").add_child(_rifle)
	var feedback := ShotFeedback.new()
	feedback.local_player = _player
	add_child(feedback)


func _process(_delta: float) -> void:
	_ticks += 1
	# Late in each half only: arcs last longer than a half, and would pile up.
	if _ticks % 30 != 20:
		return
	var armour: int = [0, HitscanWeapon.ARMOUR_THROUGH, HitscanWeapon.ARMOUR_STOPPED][mini(_ticks / 30, 2)]
	var ahead := {"weapon": _rifle, "holder": _player, "target": self, "damage": 6.0, "armour": armour}
	EventBus.publish(&"weapon.landed", ahead)
	EventBus.publish(&"weapon.landed", {"weapon": null, "holder": null, "from": Vector3(8.0, 1.0, -3.0), "target": _player, "damage": 6.0, "armour": armour})


func _physics_process(_delta: float) -> void:
	if _ticks > 0 and _ticks % 30 >= 20:
		_hold_marker()


## The marker fades in a fraction of a second; kept lit so the picture catches it.
func _hold_marker() -> void:
	for child in get_children():
		if child is ShotFeedback:
			child.set(&"_hit_timer", ShotFeedback.HIT_MARKER_SECONDS)
			if (child.get(&"_arcs") as Array).size() > 1:
				(child.get(&"_arcs") as Array).pop_front()
