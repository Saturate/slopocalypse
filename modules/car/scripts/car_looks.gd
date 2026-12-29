extends Node3D
## Client-only looks: puts the car's parts (VoxCar) here and a wheel on each wheel, made when the
## car appears and shared by every car. Its size is read off the car it is on, whose collision
## and wheels were built from car.json, so what is seen always fits them; the rest is car.json's.
## The server never builds meshes. No class_name and no autoload named, so the scene builder can
## attach it.
##
## A client's copy of the car is frozen and only follows the transform the server syncs, so
## nothing moves its wheels. Here they move from what the car is seen to do: they spin with
## the distance it rolls, the front ones turn with how sharply it turns at its speed, and each
## sits on the ground under it within its spring travel, so wheels drop into dips and push up
## over bumps. Where the car is simulated (the server, in-process tests) its physics moves the
## wheels and this leaves them alone.

const CONFIG := "res://modules/car/data/car.json"

## How quickly the shown steering follows the turn it reads (per second).
const STEER_FOLLOW := 10.0

## On for frozen copies (clients); a capture may switch it on to see it in-process.
var animate := false
var _radius := 0.38
var _rest := 0.3
var _travel := 0.25
var _wheelbase := 2.7
var _max_steer := deg_to_rad(30.0)
## Per wheel: {wheel, mesh, lay (the mesh's resting transform on its axle), front, angle}.
var _wheels: Array[Dictionary] = []
var _steer := 0.0
var _last := Transform3D()
var _has_last := false


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var cfg: Variant = get_node(^"/root/Data").call(&"load_json", CONFIG)
	if not cfg is Dictionary:
		return
	var c: Dictionary = cfg
	for child in get_parent().get_children():
		if child is VehicleWheel3D:
			var mesh := child.get_node_or_null("Mesh") as MeshInstance3D
			if mesh == null:
				continue
			mesh.basis = VoxCar.wheel_turn(signf(child.position.x))
			_radius = (child as VehicleWheel3D).wheel_radius
			_rest = (child as VehicleWheel3D).wheel_rest_length
			_travel = (child as VehicleWheel3D).suspension_travel
			_wheelbase = absf(child.position.z) * 2.0
			_wheels.append({"wheel": child, "mesh": mesh, "lay": mesh.transform, "front": (child as VehicleWheel3D).use_as_steering, "angle": 0.0})
	var parts := VoxCar.car_looks(looks_of(c, get_parent()), false)
	parts.name = "Parts"
	parts.shown.connect(func() -> void:
		for w: Dictionary in _wheels:
			(w["mesh"] as MeshInstance3D).mesh = parts.part(VoxCar.WHEEL_PART).mesh)
	add_child(parts)
	_max_steer = deg_to_rad(float(c.get("max_steer_degrees", 30.0)))
	var car := get_parent() as RigidBody3D
	animate = car != null and car.freeze and not multiplayer.is_server()


## VoxCar's parameters for `car`: its own size, and the rest from car.json `c`.
static func looks_of(c: Dictionary, car: Node) -> Dictionary:
	var out: Dictionary = (c.get("looks", {}) as Dictionary).duplicate()
	out["wheel_width"] = c["wheel_width"]
	var body := (car.get_node(^"Shape") as CollisionShape3D).shape as BoxShape3D
	out["length"] = body.size.z
	out["width"] = body.size.x
	var wheel := car.get_node(^"WheelFL") as VehicleWheel3D
	out["wheel_x"] = absf(wheel.position.x)
	out["wheel_z"] = absf(wheel.position.z)
	out["wheel_radius"] = wheel.wheel_radius
	return out


func _physics_process(delta: float) -> void:
	if not animate or _wheels.is_empty() or delta <= 0.0:
		return
	var t := Prof.start()
	_move_wheels(delta)
	Prof.stop(&"car/car_looks:wheels", t)


func _move_wheels(delta: float) -> void:
	var car := get_parent() as Node3D
	var now := car.global_transform
	if not _has_last:
		_last = now
		_has_last = true
	# The car drives along +Z (VehicleBody3D's nose).
	var nose := now.basis.z.normalized()
	var rolled := (now.origin - _last.origin).dot(nose)
	var turned := signed_turn(_last.basis.z, nose, now.basis.y)
	_last = now
	_steer = lerpf(_steer, steer_for(rolled / delta, turned / delta, _wheelbase, _max_steer), 1.0 - exp(-STEER_FOLLOW * delta))
	var space := car.get_world_3d().direct_space_state
	var down := -now.basis.y.normalized()
	for w: Dictionary in _wheels:
		var wheel: Node3D = w["wheel"]
		w["angle"] = fmod(float(w["angle"]) + rolled / _radius, TAU)
		var mount := wheel.global_position
		var query := PhysicsRayQueryParameters3D.create(mount, mount + down * (_rest + _travel + _radius))
		if car is CollisionObject3D:
			query.exclude = [(car as CollisionObject3D).get_rid()]
		var hit := space.intersect_ray(query)
		var reach := INF if hit.is_empty() else mount.distance_to(hit["position"])
		var drop := hub_drop(reach, _radius, _rest, _travel)
		var steer := _steer if bool(w["front"]) else 0.0
		# Hub down on its spring, turned for steering, spun about its axle (x), then laid on it.
		(w["mesh"] as Node3D).transform = Transform3D(Basis(Vector3.UP, steer), Vector3.DOWN * drop) * Transform3D(Basis(Vector3.RIGHT, float(w["angle"])), Vector3.ZERO) * (w["lay"] as Transform3D)


## How far below its mount a wheel's hub sits: where the tyre meets ground `reach` metres
## down (INF: nothing under it), kept within the spring's rest length plus or minus its travel.
static func hub_drop(reach: float, radius: float, rest: float, travel: float) -> float:
	return clampf(reach - radius, rest - travel, rest + travel)


## The steering angle that turns a car with `wheelbase` at `turn_rate` (radians per second)
## while it rolls at `speed` (metres per second along its nose), within `max_steer`. Standing
## still it reads nothing. Same sign as the turn, flipped when reversing.
static func steer_for(speed: float, turn_rate: float, wheelbase: float, max_steer: float) -> float:
	if absf(speed) < 0.3:
		return 0.0
	return clampf(atan(wheelbase * turn_rate / speed), -max_steer, max_steer)


## The signed angle from `from` to `to` about `up` (positive turning left, as seen from above).
static func signed_turn(from: Vector3, to: Vector3, up: Vector3) -> float:
	var a := Vector3(from.x, 0.0, from.z) if up.is_zero_approx() else from - up * from.dot(up)
	var b := to - up * to.dot(up)
	if a.is_zero_approx() or b.is_zero_approx():
		return 0.0
	return a.signed_angle_to(b, up.normalized())
