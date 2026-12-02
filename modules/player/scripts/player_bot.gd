class_name PlayerBot
extends Node
## Drives a player without a keyboard, through the same intent path a human uses: on a
## remote client it sends the intent to the server over the network. Used by the network
## smoke test (`--bot=walk`) and later by soak runs.
##
## "walk": walks forward turning slowly, firing short bursts.

## The behaviours this bot knows; other modules may handle other `--bot=` names.
const BEHAVIOURS: Array[String] = ["walk"]

var player: PlayerController
var behaviour := "walk"

var _ticks := 0
var _yaw := 0.0


func _ready() -> void:
	_yaw = player.rotation.y


func _physics_process(_delta: float) -> void:
	var prof := Prof.start()
	_physics_tick(_delta)
	Prof.stop(&"player/player_bot:physics", prof)


func _physics_tick(_delta: float) -> void:
	_ticks += 1
	var intent := player.intent()
	intent.move = Vector2(0.0, 1.0)
	_yaw += 0.004
	intent.fire = (_ticks % 90) < 10
	# Guns fire the rounds carried (#563). Reloading only an empty gun keeps it partly loaded
	# most of the time, which the net smoke reads as proof the count came from the server.
	var reload := _ticks % 90 == 20 and _gun_is_empty()
	if multiplayer.is_server():
		player.rotation.y = _yaw
		intent.reload = intent.reload or reload
	else:
		intent.submit.rpc_id(1, intent.move, _yaw, 0.0, false, false, intent.fire, false)
		if reload:
			intent.submit_action.rpc_id(1, &"reload")


## Group and method names, not a module dependency: the weapons module tags held guns. On a
## client this is the count the server last sent, so a client that never hears it keeps its
## own full copy, never reloads, and fires nothing.
func _gun_is_empty() -> bool:
	for w: Node in get_tree().get_nodes_in_group(&"held_weapons"):
		if w.get(&"holder") != player or w.get(&"active") == false or not w.has_method(&"ammo"):
			continue
		var reloading := w.has_method(&"is_reloading") and bool(w.call(&"is_reloading"))
		return int(w.call(&"ammo")) == 0 and not reloading
	return false
