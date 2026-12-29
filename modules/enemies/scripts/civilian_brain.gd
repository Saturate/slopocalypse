class_name CivilianBrain
extends Node
## Server: an unarmed civilian (#342). Calm, they stroll along the pavements (`paths`, #416; to
## spots near home where there are none), stop now and then and look about. Gunfire or a blast within `hearing_range` alarms
## them: most run to the nearest refuge away from the noise (a building door) and crouch
## there; some freeze and crouch where they stand, and run a few seconds later. After `calm_seconds` of quiet they go back
## to strolling. They never carry or pick up anything and never attack.
##
## Blocked, they step to the right, so two who meet pass each other; still stuck after
## `stuck_seconds` they go somewhere else, or crouch where they are if they were fleeing and
## have tried `STUCK_TRIES` places. They get out of the way of a car about to hit them.

enum State { CALM, FLEE, HIDE }

const ARRIVED := 0.8
## Nearer than this to a corner on the way, they turn for the next.
const ROUND_CORNER := 0.6
## The same when someone stands in the way of it.
const ROUND_BLOCKED := 1.6
## Having got less than `NEARER` metres closer to the next corner for this long, someone steps
## aside.
const BLOCKED_SECONDS := 0.5
const NEARER := 0.35
const STUCK_TRIES := 3
## Blocked this near a refuge is near enough: others already crouch in front of the door.
const BESIDE_REFUGE := 2.4
const LOOK_FOR_CARS := 0.2
const LOOK_ABOUT := 1.2

var body: PlayerController
## enemies.json's `civilians` block.
var config: Dictionary = {}
var home := Vector3.ZERO
## Where to run when alarmed: building doors, world positions.
var refuges: Array[Vector3] = []
var state := State.CALM
## The way round things, or null to walk straight: has `route(from, to)` and
## `stroll_goal(from, home, rng, near, far)`, all in the world.
var paths: Object
## How many times this one gave up on where it was going; tests read it.
var gave_up := 0

var _goal := Vector3.ZERO
var _way: Array[Vector3] = []
## The nearest they have been to the next corner.
var _nearest := INF
var _still := 0.0
var _tries := 0
var _dodge := 0.0
var _car_check := 0.0
var _pause := 0.0
var _quiet := 0.0
## Frozen with fright for this much longer, and by a noise from where.
var _frozen := 0.0
var _noise := Vector3.ZERO
## How briskly this one walks, against the rest.
var _pace := 1.0
var _yaw := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_pace = 1.0 + _rng.randf_range(-1.0, 1.0) * float(config.get("walk_spread", 0.15))
	_yaw = body.rotation.y
	EventBus.subscribe(&"weapon.fired", _on_shot)
	EventBus.subscribe(&"weapon.landed", _on_landed)
	EventBus.subscribe(&"explosion", _on_explosion)


func _exit_tree() -> void:
	EventBus.unsubscribe(&"weapon.fired", _on_shot)
	EventBus.unsubscribe(&"weapon.landed", _on_landed)
	EventBus.unsubscribe(&"explosion", _on_explosion)


func _physics_process(delta: float) -> void:
	var prof := Prof.start()
	_physics_tick(delta)
	Prof.stop(&"enemies/civilian_brain:physics", prof)


func _physics_tick(delta: float) -> void:
	var intent := body.intent()
	if body.get_meta(&"dead", false):
		intent.move = Vector2.ZERO
		return
	if _get_clear_of_cars(delta, intent):
		return
	match state:
		State.CALM:
			intent.crouch = false
			intent.sprint = false
			if _pause > 0.0:
				_pause -= delta
				intent.move = Vector2.ZERO
			elif _way.is_empty():
				_head_for(_stroll_spot())
			elif _walk(delta, intent, float(config.get("walk_share", 0.5)) * _pace):
				var pauses: Array = config.get("pause_seconds", [2.0, 6.0])
				_pause = _rng.randf_range(float(pauses[0]), float(pauses[1]))
				_yaw += _rng.randf_range(-LOOK_ABOUT, LOOK_ABOUT)
			elif _still > float(config.get("stuck_seconds", 3.0)):
				gave_up += 1
				_head_for(_stroll_spot())
		State.FLEE:
			intent.sprint = true
			if _walk(delta, intent, 1.0) or (_still > BLOCKED_SECONDS and _flat(body.global_position, _goal).length() < BESIDE_REFUGE):
				state = State.HIDE
			elif _still > float(config.get("stuck_seconds", 3.0)):
				gave_up += 1
				_tries += 1
				if _tries >= STUCK_TRIES:
					state = State.HIDE
				else:
					_head_for(refuges[_rng.randi() % refuges.size()])
		State.HIDE:
			intent.move = Vector2.ZERO
			intent.sprint = false
			intent.crouch = true
			_quiet += delta
			if _frozen > 0.0:
				_frozen -= delta
				if _frozen <= 0.0 and not refuges.is_empty():
					_run_from(_noise)
			if _quiet >= float(config.get("calm_seconds", 90.0)):
				state = State.CALM
				_way.clear()
	intent.look_yaw = _yaw
	intent.look_pitch = 0.0
	intent.remote_look = true


func _head_for(goal: Vector3) -> void:
	_goal = goal
	_way.assign(paths.call(&"route", body.global_position, goal) if paths != null else [goal])
	_still = 0.0
	_nearest = INF


static func _flat(from: Vector3, to: Vector3) -> Vector2:
	return Vector2(to.x - from.x, to.z - from.z)


## Follows the way; true once at the end of it.
func _walk(delta: float, intent: PlayerIntent, speed: float) -> bool:
	var here := body.global_position
	var near := ROUND_CORNER if _still < BLOCKED_SECONDS else ROUND_BLOCKED
	while not _way.is_empty() and _flat(here, _way[0]).length() <= (maxf(ARRIVED, near) if _way.size() == 1 else near):
		_way.remove_at(0)
		_nearest = INF
	if _way.is_empty():
		intent.move = Vector2.ZERO
		return true
	# Shuffling to and fro in front of something in the way is not getting anywhere.
	var left := _flat(here, _way[0]).length()
	if left < _nearest - NEARER:
		_nearest = left
		_still = 0.0
	_still += delta
	_yaw = EnemyBrain.look_angles(here, _way[0]).x
	# Facing the way it walks: straight ahead, or past whoever is in the way on the right.
	intent.move = Vector2(0.0, speed) if _still < BLOCKED_SECONDS else Vector2(speed, speed * 0.4)
	return false


## Jumps away from a car about to hit them. True while at it.
func _get_clear_of_cars(delta: float, intent: PlayerIntent) -> bool:
	_car_check -= delta
	_dodge -= delta
	if _car_check <= 0.0:
		_car_check = LOOK_FOR_CARS
		var cars: Dictionary = config.get("cars", {})
		for car: Node in get_tree().get_nodes_in_group(&"vehicles"):
			if not car is RigidBody3D:
				continue
			var away := out_of_the_way(body.global_position, (car as Node3D).global_position, (car as RigidBody3D).linear_velocity, cars)
			if away != Vector3.ZERO:
				_dodge = float(cars.get("jump_seconds", 0.5))
				_yaw = EnemyBrain.look_angles(Vector3.ZERO, away).x
	if _dodge <= 0.0:
		return false
	intent.crouch = false
	intent.sprint = true
	intent.move = Vector2(0.0, 1.0)
	intent.look_yaw = _yaw
	intent.look_pitch = 0.0
	intent.remote_look = true
	return true


## Which way someone at `here` should jump from a car at `car` going `velocity`: out from its
## line on the side they are on. Zero if it will miss them. `cars` is enemies.json's
## `civilians.cars`.
static func out_of_the_way(here: Vector3, car: Vector3, velocity: Vector3, cars: Dictionary) -> Vector3:
	var going := Vector2(velocity.x, velocity.z)
	var speed := going.length()
	if speed < float(cars.get("faster_than", 2.0)) or absf(here.y - car.y) > 3.0:
		return Vector3.ZERO
	var from_car := _flat(car, here)
	var ahead := from_car.dot(going) / (speed * speed)
	if ahead < 0.0 or ahead > float(cars.get("seconds_ahead", 1.6)):
		return Vector3.ZERO
	var side := Vector2(-going.y, going.x) / speed
	var off := from_car.dot(side)
	if absf(off) > float(cars.get("passes_within", 2.0)):
		return Vector3.ZERO
	var out := side * (1.0 if off >= 0.0 else -1.0)
	return Vector3(out.x, 0.0, out.y)


func _stroll_spot() -> Vector3:
	if paths != null:
		var range_m: Array = config.get("stroll_distance", [12.0, 40.0])
		return paths.call(&"stroll_goal", body.global_position, home, _rng, float(range_m[0]), float(range_m[1]))
	var r := float(config.get("stroll_radius", 8.0))
	var a := _rng.randf() * TAU
	return home + Vector3(cos(a), 0.0, sin(a)) * _rng.randf_range(r * 0.3, r)


## Alarmed (running or hiding): it stays awake far from players (BrainSleep).
func busy() -> bool:
	return state != State.CALM


## Something loud happened at `at`.
func alarm(at: Vector3) -> void:
	if body.get_meta(&"dead", false):
		return
	if body.global_position.distance_to(at) > float(config.get("hearing_range", 60.0)):
		return
	_quiet = 0.0
	if BrainSleep.is_asleep(body):
		BrainSleep.wake(body)
	if state != State.CALM:
		return
	if refuges.is_empty() or _rng.randf() < float(config.get("freeze_share", 0.25)):
		var seconds: Array = config.get("freeze_seconds", [2.0, 6.0])
		_frozen = _rng.randf_range(float(seconds[0]), float(seconds[1]))
		_noise = at
		state = State.HIDE
		return
	_run_from(at)


func _run_from(noise: Vector3) -> void:
	_frozen = 0.0
	_tries = 0
	_head_for(refuge_from(noise))
	state = State.FLEE


## The nearest refuge on the far side from the noise; the nearest of all if none is.
func refuge_from(noise: Vector3) -> Vector3:
	var here := body.global_position
	var away := (here - noise)
	away.y = 0.0
	var best := refuges[0]
	var best_d := INF
	var best_away := Vector3.ZERO
	var best_away_d := INF
	for r: Vector3 in refuges:
		var d := here.distance_to(r)
		if d < best_d:
			best_d = d
			best = r
		if away.dot(r - here) > 0.0 and d < best_away_d:
			best_away_d = d
			best_away = r
	return best_away if best_away_d < INF else best


func _on_shot(p: Dictionary) -> void:
	if p.has("from"):
		alarm(p["from"] as Vector3)


func _on_landed(p: Dictionary) -> void:
	if p.has("to"):
		alarm(p["to"] as Vector3)


func _on_explosion(p: Dictionary) -> void:
	if p.has("position"):
		alarm(p["position"] as Vector3)
