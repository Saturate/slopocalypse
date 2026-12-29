class_name CameraShake
extends Node
## The one thing that turns a first-person camera's own rotation (aim turns the head above it,
## so a shake never moves a shot). Whoever wants a shake asks here and the ones running add up;
## with two owners each would undo the other's. Client only.

const NODE_NAME := "Shake"
## How often it swings, times a second round each axis: apart, so it never reads as a circle.
const SWINGS := Vector3(17.0, 13.0, 9.0)
## Roll is felt more than it is seen: half as much of it.
const ROLL := 0.5

## The view's usual field of view: zoomed in further (a scope), the shake turns the camera
## less, so it moves the picture about as much as from the hip.
var base_fov := 80.0

## Shakes running: who asked -> {strength (radians), seconds, left}.
var _shakes: Dictionary[StringName, Dictionary] = {}
var _time := 0.0


## `camera`'s shake, made the first time.
static func on(camera: Camera3D) -> CameraShake:
	var shake := camera.get_node_or_null(NODE_NAME) as CameraShake
	if shake == null:
		shake = CameraShake.new()
		shake.name = NODE_NAME
		camera.add_child(shake)
	return shake


## Shakes by up to `strength` radians, dying down over `seconds`. A weaker one from the same
## `source` never cuts a stronger one short.
func start(source: StringName, strength: float, seconds: float) -> void:
	if strength <= 0.0 or seconds <= 0.0 or strength_of(source) > strength:
		return
	_shakes[source] = {"strength": strength, "seconds": seconds, "left": seconds}
	set_process(true)


func stop(source: StringName) -> void:
	_shakes.erase(source)


## What is left of `source`'s shake, radians.
func strength_of(source: StringName) -> float:
	if not _shakes.has(source):
		return 0.0
	return float(_shakes[source]["strength"]) * float(_shakes[source]["left"]) / float(_shakes[source]["seconds"])


## Getting in a car stops the player, camera and all: the rest of a shake must not play when
## they get out.
func _notification(what: int) -> void:
	if what == NOTIFICATION_DISABLED:
		_shakes.clear()
		(get_parent() as Camera3D).rotation = Vector3.ZERO


func _process(delta: float) -> void:
	var camera := get_parent() as Camera3D
	_time += delta
	var amount := 0.0
	for source: StringName in _shakes.keys():
		_shakes[source]["left"] = float(_shakes[source]["left"]) - delta
		if float(_shakes[source]["left"]) <= 0.0:
			_shakes.erase(source)
		amount += strength_of(source)
	if _shakes.is_empty():
		camera.rotation = Vector3.ZERO
		set_process(false)
		return
	amount *= clampf(camera.fov / maxf(base_fov, 1.0), 0.0, 1.0)
	camera.rotation = Vector3(sin(_time * TAU * SWINGS.x), cos(_time * TAU * SWINGS.y), sin(_time * TAU * SWINGS.z) * ROLL) * amount
