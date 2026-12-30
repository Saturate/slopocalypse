class_name EnemyBrain
extends Node
## Server only: drives one enemy soldier through the same intent a player's keyboard
## fills, so it moves, aims and shoots with the real body and gun. It patrols around its
## home, spots players it can see (range, cone, line of sight) or hears shooting, turns to
## them, and fires bursts once it has had time to react; its aim tightens the longer it
## watches. Lost targets are chased to where they were last seen, then forgotten. A guard
## (`has_post`) does not wander: it holds its post, slowly scanning either side of
## `post_yaw`, or walks its `route` round and round, and goes back there after a fight.
##
## Under fire it is a person, not a turret (`Fortitude`): bullets passing close and blasts
## nearby build suppression, which pins it (it ducks and its aim goes wide); while fighting
## its fortitude band decides whether it fights (chases, fires freely), postures (holds its
## ground and fires when it has a shot), flees (runs from the threat, firing only when
## cornered) or submits (drops its gun and stays down for good). It never fires unless a
## ray from its muzzle to the target is clear of walls and leaves.
##
## In a fight it weighs taking cover against pressing (`tactics`, #600). It takes cover when
## that is worth more: under fire, hurt, or the threat has the better position (higher, in
## cover, more of them). It presses when its side outnumbers the threat or the threat is
## reloading, hurt or in the open, and always once the threat is within `press_range`: there
## it fires or closes in instead of turning its back to run. Pressing, it fires and, with fight
## in it, walks in until `push_to` metres off. In cover with nothing passing close for
## `leave_cover_seconds`, it weighs it again, so it moves up rather than staying put.
## Cover is a spot near it that hides it (crouched) from the threat, preferably one it can
## stand up from to fire, never further than the threat nor a run that closes on it by more
## than `max_closing_metres`; it runs there (one squad mate at a time while the others keep
## firing), then hides and peeks in turns; pinned, it stays down. A soldier who spots someone
## calls it out to squad mates within earshot.
##
## A gunner (`gunner`, the soldier its faction gives the machine gun) does not wait when a foe
## it was firing on ducks out of sight: for `suppress.seconds` it fires long bursts at where it
## last saw them, wide on purpose, into the cover, so they keep their head down. That covers
## its squad mates, who then move to cover without taking turns. It still won't fire into a
## wall right in front of its own muzzle.
##
## It never walks into the players' camp (`keep_out`): the part of a step that would take it
## in through the fence or gate is dropped, so it slides along the fence and a soldier
## chasing someone into the camp stops at the gate and fights from there; one already inside
## (pushed in) may walk out or along but never deeper. It never picks cover inside the camp.

enum State { PATROL, FIGHT, CHASE }

## How high on a player to aim and to check sight against: the chest.
const CHEST := 1.3
## How long, in physics ticks, and how far someone moves before the grass they are in is
## looked up again.
const GRASS_TICKS := 15
const GRASS_STEP := 0.5
## Soldiers set their sights in steps of this many metres.
const LEAD_STEP := 10.0
## Close enough to a patrol point to count as there.
const ARRIVED := 1.5
## A point of a march is passed over when walking there took longer than at this pace (m/s),
## and this many seconds more.
const LEG_SLOWEST := 1.2
const LEG_SPARE := 4.0
## Between thinks a walk stops this close to its goal at the latest, so it never overshoots
## an arrival the next think would have counted (cover, corners).
const HALT := 0.15
## Fire only when the aim is within this of the target, radians.
const ON_TARGET := 0.12
## Where a body counts as hidden from a threat: something solid in front of the waist.
const WAIST := 0.9
## The muzzle sits about this far in front of the eye.
const MUZZLE_AHEAD := 0.6
## Metres ahead a step is checked against `keep_out`: about a stride.
const STEP_AHEAD := 1.0

var body: PlayerController
var config: Dictionary = {}
var home := Vector3.ZERO
## The players' camp, which it must not walk into; null lets it go anywhere.
var keep_out: CampLayout

## Set at spawn for a squad's gunner (see the class comment).
var gunner := false

## A guard's post and route (see the class comment).
var has_post := false
var post_yaw := 0.0
var route: Array[Vector3] = []

## Fear: the fixed starting fortitude, the band it is in now, and suppression (pinned above
## the config's threshold).
var fortitude_start := 20
var mood := Fortitude.FIGHT
var suppression := 0.0
var surrendered := false

var state := State.PATROL
## Rival soldiers near enough to be worth looking at (`_refresh_rivals`), and the factions
## module answering who is hostile to whom (none: soldiers fight only players).
const RIVAL_SCAN_SECONDS := 0.5
var _near_rivals: Array[Node] = []
var _rival_scan_in := randf() * RIVAL_SCAN_SECONDS
var _factions: Node
var target: Node3D
var last_seen := Vector3.ZERO
## Seconds between thinks (`set_think_every`; 0 is every tick). Between them its body goes
## on with what it last decided (walking, firing) and turns towards where it last chose to
## look, so the gap reads as reaction time. Looking round for foes is most of a think's cost.
var think_every := 0.0
var _think_in := 0.0
var _since_think := 0.0
var _want_yaw := 0.0
var _want_pitch := 0.0
## What the body keeps doing between thinks, in the world, so turning doesn't bend it: walk
## to `_walk_goal` (when `_walking`), or else move along `_move_world`.
var _walking := false
## Walking in while pressing: the look stays where the fight aimed it (the walk moves it
## toward its goal whichever way it faces), instead of turning to the walk goal.
var _walk_keeps_look := false
var _walk_goal := Vector3.ZERO
var _walk_speed := 0.0
var _walk_stop := 0.0
var _move_world := Vector3.ZERO

var _rng := RandomNumberGenerator.new()
var _yaw := 0.0
var _pitch := 0.0
var _seen_for := 0.0
## Player's instance id -> physics tick this soldier last heard them fire, or their round
## pass.
var _gave_away: Dictionary[int, int] = {}
var _lost_for := 0.0
var _goal := Vector3.ZERO
var _pause := 0.0
var _burst_left := 0.0
var _burst_pause := 0.0
var _error := Vector2.ZERO
var _route_index := 0
## Points still to walk on a march (`march`), and how long it gives the next one.
var _marching: Array[Vector3] = []
var _leg_left := 0.0
var _scan_time := 0.0
var _evaluate_in := 0.0
## Cover: the spot it uses (valid while `_has_cover`), when it looks again, and the peek cycle.
var _has_cover := false
var _cover := Vector3.ZERO
## Corners to pass on the way to `_cover` when the straight way is blocked.
var _cover_via: Array[Vector3] = []
var _cover_search_in := 0.0
## How long it has been edging onto the current spot while in sight.
var _settle_for := 0.0
var _peeking := false
var _peek_left := 0.0
## The foe it last fired on (past its reaction time): only a foe it was fighting is suppressed,
## not one it only heard.
var _engaged_with: Node3D
## Laying down suppressing fire this think; mirrored to the body's `suppressing` meta for mates.
var _suppressing := false
## Seconds since a round last passed close to it (or hit it).
var _since_shot_at := INF
## Its last choice between cover and pressing, and when it weighs it again.
var _wants_cover := false
var _decide_in := 0.0
## Seconds since its choice last changed: it keeps a choice at least `tactics.hold_seconds`.
var _held_for := INF


func _ready() -> void:
	_rng.randomize()
	fortitude_start = Fortitude.roll(_fear(), _rng)
	_yaw = body.rotation.y
	_want_yaw = _yaw
	_goal = route[0] if not route.is_empty() else home
	EventBus.subscribe(&"weapon.fired", _on_shot_heard)
	EventBus.subscribe(&"weapon.near_miss", _on_near_miss)
	EventBus.subscribe(&"explosion", _on_explosion)


func _exit_tree() -> void:
	EventBus.unsubscribe(&"weapon.fired", _on_shot_heard)
	EventBus.unsubscribe(&"weapon.near_miss", _on_near_miss)
	EventBus.unsubscribe(&"explosion", _on_explosion)


func _fear() -> Dictionary:
	return config.get("fortitude", {})


func _suppression_cfg() -> Dictionary:
	return config.get("suppression", {})


func _suppress_cfg() -> Dictionary:
	return config.get("suppress", {})


## Something on its mind (a foe, or fire it is still shaking off): it stays awake far from
## players (BrainSleep).
func busy() -> bool:
	return not surrendered and (is_instance_valid(target) or suppression > 0.0)


## Walking its patrol or holding its post with nobody in mind: the opposite of fighting,
## stalking someone or keeping its head down under fire, when a soldier keeps quiet
## (glowsticks).
func is_patrolling() -> bool:
	return state == State.PATROL and not is_instance_valid(target) and not surrendered and suppression <= 0.0


## Wakes it if it was asleep (BrainSleep): something happened to it.
## `think_now`: it has something new to act on, so it thinks on the next tick whatever its
## rate (not for more of the fire it is already fighting through).
func _stir(think_now := true) -> void:
	if think_now:
		_think_in = 0.0
	if BrainSleep.is_asleep(body):
		BrainSleep.wake(body)


func is_pinned() -> bool:
	return suppression >= float(_suppression_cfg().get("pinned", 1.0))


## Closest distance from `point` to the segment `a`..`b`.
static func distance_to_segment(point: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var t := clampf((point - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	return point.distance_to(a + ab * t)


## The yaw and pitch that look from `from` toward `to` (yaw about +Y with -Z forward,
## pitch positive up), as the player's body and head use them.
static func look_angles(from: Vector3, to: Vector3) -> Vector2:
	var d := to - from
	var flat := Vector2(d.x, d.z).length()
	return Vector2(atan2(-d.x, -d.z), atan2(d.y, flat))


## Whether a point at `to` is inside a cone of `cone_degrees` around `facing_yaw`.
static func in_cone(from: Vector3, facing_yaw: float, to: Vector3, cone_degrees: float) -> bool:
	var want := look_angles(from, to).x
	return absf(angle_difference(facing_yaw, want)) <= deg_to_rad(cone_degrees) / 2.0


## Aim error for how long the target has been watched: wide at first, settling down.
static func aim_error(seen_for: float, widest: float, tightest: float, settle_seconds: float) -> float:
	return lerpf(widest, tightest, clampf(seen_for / maxf(settle_seconds, 0.01), 0.0, 1.0))


func _physics_process(delta: float) -> void:
	var prof := Prof.start()
	_since_think += delta
	_think_in -= delta
	if _think_in <= 0.0:
		_think_in = think_every
		_suppressing = false
		_physics_tick(_since_think)
		_since_think = 0.0
		if body.get_meta(&"suppressing", false) != _suppressing:
			body.set_meta(&"suppressing", _suppressing)
	_carry_on(delta)
	Prof.stop(&"enemies/enemy_brain:physics", prof)


## How often it thinks: more often while players are near or looking its way (BrainSleep
## sets it). Sooner takes effect at once; later, from a random point, so brains spread
## their thinking over the ticks.
func set_think_every(seconds: float) -> void:
	if seconds < think_every:
		_think_in = minf(_think_in, seconds)
	elif seconds > think_every:
		# Never later than already due: a stir may be waiting for the next tick.
		_think_in = minf(_think_in, _rng.randf() * seconds)
	think_every = seconds


## Every tick, cheap (no rays): the head turns at its turn speed towards where the last think
## chose to look; the body walks on to the goal it chose (stopping there) or along the way
## it chose, kept out of the camp, and a burst ends on time.
func _carry_on(delta: float) -> void:
	if surrendered or body.get_meta(&"dead", false):
		return
	var intent := body.intent()
	if _walking and not _walk_keeps_look:
		var flat := Vector2(_walk_goal.x - body.global_position.x, _walk_goal.z - body.global_position.z)
		if flat.length() > maxf(_walk_stop, HALT):
			_want_yaw = look_angles(body.global_position, _walk_goal).x
	var step := float(config["turn_speed"]) * delta
	_yaw += clampf(angle_difference(_yaw, _want_yaw), -step, step)
	_pitch = move_toward(_pitch, _want_pitch, step)
	intent.look_yaw = _yaw
	intent.look_pitch = _pitch
	if _walking:
		var flat := Vector2(_walk_goal.x - body.global_position.x, _walk_goal.z - body.global_position.z)
		intent.move = Vector2.ZERO if flat.length() <= maxf(_walk_stop, HALT) else _body_move(Vector3(flat.x, 0.0, flat.y).normalized() * _walk_speed)
	else:
		intent.move = _body_move(_move_world)
	_hold_out(intent)
	if (body as PlayerController).limits.retching:
		intent.fire = false
	if intent.fire:
		_burst_left -= delta
		if _burst_left <= 0.0:
			intent.fire = false
			var pauses: Array = _suppress_cfg().get("pause_seconds", config["burst_pause_seconds"]) if _suppressing else config["burst_pause_seconds"]
			_burst_pause = _rng.randf_range(float(pauses[0]), float(pauses[1]))


## `way` (world, flat) as a move in the body's frame at the current yaw.
func _body_move(way: Vector3) -> Vector2:
	var right := Vector3(cos(_yaw), 0.0, -sin(_yaw))
	var forward := Vector3(-sin(_yaw), 0.0, -cos(_yaw))
	return Vector2(way.dot(right), way.dot(forward))


func _physics_tick(delta: float) -> void:
	var intent := body.intent()
	if body.get_meta(&"dead", false):
		intent.move = Vector2.ZERO
		intent.fire = false
		return
	suppression = maxf(suppression - float(_suppression_cfg().get("decay", 0.35)) * delta, 0.0)
	_since_shot_at += delta
	if surrendered:
		intent.move = Vector2.ZERO
		intent.fire = false
		intent.aim = false
		intent.crouch = true
		return
	_refresh_rivals(delta)
	_walking = false
	_walk_keeps_look = false
	# A foe can leave the world in the middle of a fight: a squad taken out of it, a player who
	# disconnects. A freed one compares equal to null.
	if state != State.PATROL and not is_instance_valid(target):
		_forget()
	var seen := _find_target()
	if seen != null:
		if target != seen:
			_seen_for = 0.0
			_engaged_with = null
			_call_out(seen)
		target = seen
		last_seen = seen.global_position
		_lost_for = 0.0
		_seen_for += delta
		state = State.FIGHT
	elif target != null:
		# Ducking out of sight behind cover should not cost the whole aim: it fades.
		_seen_for = maxf(_seen_for - delta * 2.0, 0.0)
		_lost_for += delta
		if _lost_for > float(config["forget_seconds"]):
			_forget()
		elif _lost_for > float(config["chase_seconds"]):
			state = State.PATROL
		else:
			state = State.CHASE
	intent.fire = false
	intent.aim = false
	intent.sprint = false
	_evaluate_fear(delta)
	if surrendered:
		return
	intent.crouch = is_pinned()
	if state == State.PATROL or target == null:
		_drop_cover()
		_decide_in = 0.0
	if state != State.PATROL and mood == Fortitude.FLEE:
		_drop_cover()
		_flee(delta, intent)
		_decide_in = 0.0
	elif _wants_to_suppress():
		_suppress(delta, intent)
		_decide_in = 0.0
	elif state != State.PATROL and target != null and _decide_cover(delta) and _use_cover(delta, intent):
		pass
	else:
		match state:
			State.PATROL:
				_patrol(delta, intent)
			State.CHASE:
				# Only a soldier with fight in it goes looking; the rest hold.
				if mood == Fortitude.FIGHT:
					_walk_toward(last_seen, delta, intent, 1.0)
				else:
					intent.move = Vector2.ZERO
			State.FIGHT:
				_press(delta, intent)
	if not _walking:
		var right := Vector3(cos(_yaw), 0.0, -sin(_yaw))
		var forward := Vector3(-sin(_yaw), 0.0, -cos(_yaw))
		_move_world = right * intent.move.x + forward * intent.move.y
	intent.look_yaw = _yaw
	intent.look_pitch = _pitch
	intent.remote_look = true


## Back to its patrol, post or march with nobody in mind.
func _forget() -> void:
	target = null
	_engaged_with = null
	state = State.PATROL
	if _marching.is_empty():
		_goal = _patrol_point()
	else:
		_next_leg()


func _patrol(delta: float, intent: PlayerIntent) -> void:
	if not _marching.is_empty():
		_march_on(delta, intent)
		return
	if has_post and route.is_empty():
		_hold_post(delta, intent)
		return
	if _pause > 0.0:
		_pause -= delta
		intent.move = Vector2.ZERO
		return
	var flat := Vector2(_goal.x - body.global_position.x, _goal.z - body.global_position.z)
	if flat.length() < ARRIVED:
		var pause: Array = config["patrol_pause_seconds"]
		_pause = _rng.randf_range(float(pause[0]), float(pause[1]))
		_goal = _patrol_point()
		intent.move = Vector2.ZERO
		return
	_walk_toward(_goal, delta, intent, float(config["walk_speed_share"]))


## Walks `points` one after the other without stopping, then stands guard at the last, facing
## `yaw`. A fight on the way interrupts it; afterwards it goes on from the next point. One it
## can't get to in the time the walk should take (something stands there) is passed over.
func march(points: Array[Vector3], yaw: float) -> void:
	if points.is_empty():
		return
	route.clear()
	has_post = true
	post_yaw = yaw
	home = points[points.size() - 1]
	_marching = points.duplicate()
	_pause = 0.0
	_next_leg()


func is_marching() -> bool:
	return not _marching.is_empty()


func _next_leg() -> void:
	_goal = _marching[0]
	_leg_left = body.global_position.distance_to(_goal) / LEG_SLOWEST + LEG_SPARE


func _march_on(delta: float, intent: PlayerIntent) -> void:
	_leg_left -= delta
	var flat := Vector2(_goal.x - body.global_position.x, _goal.z - body.global_position.z)
	if flat.length() < ARRIVED or _leg_left <= 0.0:
		_marching.pop_front()
		if _marching.is_empty():
			return
		_next_leg()
	_walk_toward(_goal, delta, intent, float(config["walk_speed_share"]))


## Back to the post if pushed off it, then stand and look either side of the post's facing.
func _hold_post(delta: float, intent: PlayerIntent) -> void:
	var flat := Vector2(home.x - body.global_position.x, home.z - body.global_position.z)
	if flat.length() > ARRIVED:
		_walk_toward(home, delta, intent, float(config["walk_speed_share"]))
		return
	intent.move = Vector2.ZERO
	_scan_time += delta
	var sweep := deg_to_rad(float(config.get("post_scan_degrees", 60.0))) / 2.0
	var period := maxf(float(config.get("post_scan_seconds", 8.0)), 0.1)
	_turn_to(post_yaw + sin(_scan_time / period * TAU) * sweep, 0.0, delta)


## Takes the part of its step that would carry it into the camp out of the move.
func _hold_out(intent: PlayerIntent) -> void:
	if keep_out == null or intent.move == Vector2.ZERO:
		return
	var right := Vector3(cos(_yaw), 0.0, -sin(_yaw))
	var forward := Vector3(-sin(_yaw), 0.0, -cos(_yaw))
	var way := keep_out.keep_out_step(body.global_position, right * intent.move.x + forward * intent.move.y, STEP_AHEAD)
	intent.move = Vector2(way.dot(right), way.dot(forward))


## Whether walking `way` from `at`, outside the camp, steps into it.
static func blocks_step(camp: CampLayout, at: Vector3, way: Vector3) -> bool:
	if camp == null or way.length() < 0.001 or camp.inside(at):
		return false
	return camp.inside(at + way.normalized() * STEP_AHEAD)


## Turns towards `at` and moves straight at it whatever way it faces yet (forward plus a
## sidestep), so it never circles a spot it is turning too slowly to face.
func _walk_toward(at: Vector3, delta: float, intent: PlayerIntent, speed: float, stop := ARRIVED * 0.5) -> void:
	var want := look_angles(body.global_position, at).x
	_turn_to(want, 0.0, delta)
	_walking = true
	_walk_goal = at
	_walk_speed = speed
	_walk_stop = stop
	var flat := Vector2(at.x - body.global_position.x, at.z - body.global_position.z)
	if flat.length() <= stop:
		intent.move = Vector2.ZERO
		return
	var dir := flat.normalized()
	var forward := Vector2(-sin(_yaw), -cos(_yaw))
	var right := Vector2(cos(_yaw), -sin(_yaw))
	intent.move = Vector2(dir.dot(right), dir.dot(forward)) * speed


## Where to aim for a round to meet the target, who keeps moving while it flies, with the
## sights set to how far off that is.
func _lead(eye: Vector3, chest: Vector3) -> Vector3:
	var gun := HitscanWeapon.drawn_by(body)
	if gun == null:
		return chest
	var flight := RoundFlights.plain_flight(gun.calibre)
	var runner := target as PlayerController
	var pace := runner.velocity if runner != null and runner.can_process() else Vector3.ZERO
	var at := chest + pace * RoundFlights.time_to(flight["speed"], flight["drag"], eye.distance_to(chest))
	# Whole steps, so the angle for each is worked out once.
	gun.zeroed_at = maxf(LEAD_STEP, snappedf(eye.distance_to(at), LEAD_STEP))
	return at


func _fight(delta: float, intent: PlayerIntent) -> void:
	if body.climbing:
		# No shooting with both hands on a ladder: down it first, away from the rungs.
		var away := body.global_basis.inverse() * -body.ladder_into()
		intent.move = Vector2(away.x, -away.z).limit_length(1.0)
		intent.fire = false
		intent.aim = false
		return
	intent.move = Vector2.ZERO
	intent.aim = true
	var eye := _eye()
	var want := look_angles(eye, _lead(eye, target.global_position + Vector3.UP * CHEST))
	var errors: Array = config["aim_error_degrees"]
	var spread := deg_to_rad(aim_error(_seen_for, float(errors[0]), float(errors[1]), float(config["aim_settle_seconds"])))
	if is_pinned():
		spread *= float(_suppression_cfg().get("pinned_aim_scale", 2.5))
	_turn_to(want.x + _error.x * spread, want.y + _error.y * spread, delta)
	if _seen_for < float(config["reaction_seconds"]):
		return
	_engaged_with = target
	var on_target := absf(angle_difference(_yaw, want.x)) < ON_TARGET + spread and absf(_pitch - want.y) < ON_TARGET + spread
	if _burst_pause > 0.0:
		_burst_pause -= delta
		return
	if _burst_left <= 0.0:
		var shots: Array = config["burst_shots"]
		# Seconds of trigger; the gun's own fire rate turns it into shots.
		_burst_left = float(_rng.randi_range(int(shots[0]), int(shots[1]))) * 0.1
		_error = Vector2(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-1.0, 1.0))
	# The burst counts down a tick at a time (`_carry_on`), so it lasts as long at any rate.
	if on_target and clear_shot(target):
		intent.fire = true


## A gunner whose foe, one it was firing on, went out of sight less than `suppress.seconds`
## ago. Not while pinned (it keeps its own head down) or on a ladder.
func _wants_to_suppress() -> bool:
	return gunner and state == State.CHASE and is_instance_valid(target) and target == _engaged_with \
		and not target.get_meta(&"dead", false) and _lost_for <= float(_suppress_cfg().get("seconds", 0.0)) and not is_pinned() and not body.climbing


## Long bursts at where it last saw its foe, each think aimed at a fresh point within
## `suppress.spread_degrees` of their chest there, so the stream walks over the cover. No
## `clear_shot`: hitting the cover is the point.
func _suppress(delta: float, intent: PlayerIntent) -> void:
	var cfg := _suppress_cfg()
	_suppressing = true
	# Standing its ground to fire, it is not the mate on the move.
	if body.get_meta(&"moving_to_cover", false):
		body.set_meta(&"moving_to_cover", false)
	intent.move = Vector2.ZERO
	# Up from behind its own cover, so the rounds go over it.
	intent.crouch = false
	intent.aim = true
	var aim_at := last_seen + Vector3.UP * CHEST
	var want := look_angles(_eye(), aim_at)
	var spread := deg_to_rad(float(cfg.get("spread_degrees", 5.0)))
	# Within a circle, so no round is aimed further off than the spread.
	_error = Vector2.from_angle(_rng.randf() * TAU) * sqrt(_rng.randf())
	_turn_to(want.x + _error.x * spread, want.y + _error.y * spread, delta)
	if _burst_pause > 0.0:
		_burst_pause -= delta
		return
	if _burst_left <= 0.0:
		var shots: Array = cfg.get("burst_shots", config["burst_shots"])
		# Seconds of trigger, as in `_fight`.
		_burst_left = float(_rng.randi_range(int(shots[0]), int(shots[1]))) * 0.1
	var on_target := absf(angle_difference(_yaw, want.x)) < ON_TARGET + spread and absf(_pitch - want.y) < ON_TARGET + spread
	if on_target and muzzle_clear(aim_at):
		intent.fire = true


## Whether the first `suppress.muzzle_clear_metres` past the muzzle towards `at` are open: a
## gunner may fire into its foe's cover, never into the wall it stands at itself. Checked from
## the eye, since the muzzle can already poke through a wall it stands close to.
func muzzle_clear(at: Vector3) -> bool:
	var eye := _eye()
	var reach := minf(float(_suppress_cfg().get("muzzle_clear_metres", 2.0)) + MUZZLE_AHEAD, eye.distance_to(at))
	return not _blocked(eye, eye + (at - eye).normalized() * reach, PhysicsLayers.SOLID)


## Where to look; `_turn` gets there a tick at a time.
func _turn_to(yaw: float, pitch: float, _delta: float) -> void:
	_want_yaw = yaw
	_want_pitch = clampf(pitch, -1.2, 1.2)


## Everyone this soldier might fight: players, and other soldiers (only those of a faction
## hostile to its own count; see `is_hostile`).
func _foes() -> Array[Node]:
	var out := get_tree().get_nodes_in_group(&"players")
	# A rival can be freed (despawned) between scans.
	for rival: Variant in _near_rivals:
		if is_instance_valid(rival):
			out.append(rival)
	return out


## Hostile soldiers within sight range, refreshed every `RIVAL_SCAN_SECONDS` (staggered per
## soldier): looking through every soldier every tick costs the server too much with 200 of
## them, and a rival walking into range is noticed within that time.
func _refresh_rivals(delta: float) -> void:
	_rival_scan_in -= delta
	if _rival_scan_in > 0.0:
		return
	_rival_scan_in = RIVAL_SCAN_SECONDS
	_near_rivals.clear()
	if _factions == null or not is_instance_valid(_factions):
		_factions = get_tree().get_first_node_in_group(&"factions_api")
		if _factions == null:
			return
	var reach := float(config["sight_range"])
	var here := body.global_position
	for node: Node in get_tree().get_nodes_in_group(&"enemies"):
		var other := node as Node3D
		if other == null or other == body or other.get_meta(&"dead", false):
			continue
		if other.global_position.distance_squared_to(here) > reach * reach:
			continue
		if is_hostile(other):
			_near_rivals.append(other)


## Whether `who` is on a side this soldier fights: a player when their standing with this
## soldier's faction is hostile (every player, without the factions module); another soldier
## when the factions module says their factions are hostile.
func is_hostile(who: Node) -> bool:
	var mine := HitscanWeapon.team_of(body)
	var theirs := HitscanWeapon.team_of(who)
	if theirs == "players":
		if _factions == null or not is_instance_valid(_factions):
			_factions = get_tree().get_first_node_in_group(&"factions_api")
		return _factions == null or bool(_factions.call(&"hostile_to_player", mine, who))
	if theirs.is_empty() or theirs == mine:
		return false
	if _factions == null or not is_instance_valid(_factions):
		_factions = get_tree().get_first_node_in_group(&"factions_api")
	return _factions != null and bool(_factions.call(&"hostile", mine, theirs))


## The nearest living foe this soldier can see, or null.
func _find_target() -> Node3D:
	var eye := _eye()
	var best: Node3D = null
	var best_d := float(config["sight_range"])
	var cone := float(config["sight_cone_degrees"])
	for node: Node in _foes():
		var player := node as Node3D
		if player == null:
			continue
		var chest := player.global_position + Vector3.UP * CHEST
		# Something already being fought is tracked all round, not only ahead.
		if player != target and not in_cone(eye, _yaw, chest, cone):
			continue
		if _sees(player, eye, minf(best_d, _spot_range(player, eye))):
			best = player
			best_d = eye.distance_to(chest)
	return best


## Metres `who` can be made out from `eye`: the whole sight range, less for a player down in
## tall grass. Someone it is already fighting is followed further, and firing gives them away.
func _spot_range(who: Node3D, eye: Vector3) -> float:
	var full := float(config["sight_range"])
	var cfg: Dictionary = config.get("grass", {})
	if cfg.is_empty() or not who.is_in_group(&"players") or not who.has_method(&"height"):
		return full
	var fired := int(_gave_away.get(who.get_instance_id(), -1))
	if fired >= 0 and Engine.get_physics_frames() - fired < float(cfg["fired_seconds"]) * Engine.physics_ticks_per_second:
		return full
	var near := float(cfg["tracked_range"] if who == target and state == State.FIGHT else cfg["hidden_range"])
	var away := eye - who.global_position
	var tall := float(who.call(&"height"))
	if away.length() <= near or away.length() > full + CHEST or tall > float(cfg["low_metres"]):
		return full
	var down := rad_to_deg(asin(clampf(away.normalized().y, -1.0, 1.0)))
	var share := _grass_over(who) / tall
	return spot_range(share, down, near, full, cfg)


## How far off someone with `share` of their height in grass is made out, by an eye looking
## `down` degrees at them: `full` metres up to share_from, `near` from share_hidden on.
## Looking down between the two look_down_degrees it hides less and less, then nothing.
static func spot_range(share: float, down: float, near: float, full: float, cfg: Dictionary) -> float:
	var hidden := clampf(inverse_lerp(float(cfg["share_from"]), float(cfg["share_hidden"]), share), 0.0, 1.0)
	var steep: Array = cfg["look_down_degrees"]
	hidden *= 1.0 - clampf(inverse_lerp(float(steep[0]), float(steep[1]), down), 0.0, 1.0)
	return lerpf(full, near, hidden)


## Metres of grass over `who`'s feet, from whatever in the `sight_cover` group knows
## (`grass_cover(feet)`), kept on them so a squad looks it up once.
func _grass_over(who: Node3D) -> float:
	var tick := Engine.get_physics_frames()
	var feet := who.global_position
	var kept: Dictionary = who.get_meta(&"grass_over", {})
	if not kept.is_empty() and tick - int(kept["tick"]) < GRASS_TICKS and (kept["at"] as Vector3).distance_to(feet) < GRASS_STEP:
		return kept["metres"]
	var t := Prof.start()
	var metres := 0.0
	for cover in get_tree().get_nodes_in_group(&"sight_cover"):
		if cover.has_method(&"grass_cover"):
			metres = maxf(metres, float(cover.call(&"grass_cover", feet)))
	who.set_meta(&"grass_over", {"tick": tick, "at": feet, "metres": metres})
	Prof.stop(&"enemies/grass", t)
	return metres


## Whether it sees `who` (a living, hostile foe) from `eye` within `reach` metres.
func _sees(who: Node3D, eye: Vector3, reach: float) -> bool:
	if who == body or who.get_meta(&"dead", false) or not who.is_visible_in_tree() or not is_hostile(who):
		return false
	var chest := who.global_position + Vector3.UP * CHEST
	return eye.distance_to(chest) <= reach and _clear_line(eye, chest, who)


func _clear_line(from: Vector3, to: Vector3, wanted: Node) -> bool:
	# Sight stops at anything solid and at leaves: no shooting at someone hidden in a tree.
	var query := PhysicsRayQueryParameters3D.create(from, to, PhysicsLayers.SOLID | PhysicsLayers.SIGHT)
	query.exclude = [body.get_rid()]
	var hit := body.get_world_3d().direct_space_state.intersect_ray(query)
	var seen := hit.is_empty()
	if not seen:
		var collider: Variant = hit["collider"]
		seen = collider is Node and (collider == wanted or (wanted as Node).is_ancestor_of(collider as Node))
	return seen and not _glass_hides(from, hit.get("position", to)) and not _blocker_hides(from, to)


## Things that hide without being solid (smoke) join the `sight_blockers` group and answer
## `sight_blocked(from, to)`, so this module needn't know which modules are loaded.
func _blocker_hides(from: Vector3, to: Vector3) -> bool:
	for blocker in get_tree().get_nodes_in_group(&"sight_blockers"):
		if blocker.has_method(&"sight_blocked") and bool(blocker.call(&"sight_blocked", from, to)):
			return true
	return false


## Window glass doesn't stop eyes, but a cracked pane can: each look through one is stopped
## with the chance its cracks give (`sight_block_chance` on the pane's body).
func _glass_hides(from: Vector3, to: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(from, to, PhysicsLayers.GLASS)
	var hit := body.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or not (hit["collider"] as Object).has_method(&"sight_block_chance"):
		return false
	var chance := float((hit["collider"] as Object).call(&"sight_block_chance"))
	return chance > 0.0 and _rng.randf() < chance


## Gunfire nearby draws attention to the shooter, even out of sight; bullets passing close
## (or hitting it) build suppression.
func _on_shot_heard(p: Dictionary) -> void:
	var shooter := p.get("holder") as Node3D
	if shooter == null or shooter == body or not is_hostile(shooter) or body.get_meta(&"dead", false):
		return
	if body.global_position.distance_to(shooter.global_position) > float(config["hearing_range"]):
		return
	_gave_away[shooter.get_instance_id()] = Engine.get_physics_frames()
	if target == null or state == State.PATROL:
		target = shooter
		last_seen = shooter.global_position
		_lost_for = 0.0
		state = State.CHASE
		_stir()


## A round passed close by: it pins, and says where its shooter is.
func _on_near_miss(p: Dictionary) -> void:
	if p["body"] != body:
		return
	var shooter := p.get("holder") as Node3D
	if shooter == null or shooter == body or not is_hostile(shooter) or body.get_meta(&"dead", false):
		return
	var sup := _suppression_cfg()
	if float(p["distance"]) >= float(sup.get("near_miss", 2.0)):
		return
	suppression += float(sup.get("per_shot", 0.25))
	_since_shot_at = 0.0
	_gave_away[shooter.get_instance_id()] = Engine.get_physics_frames()
	var new_foe := target == null
	if new_foe:
		target = shooter
		state = State.CHASE
	if new_foe or (target == shooter and state != State.FIGHT):
		# Out of sight, the round says where they are now.
		last_seen = shooter.global_position
	_stir(new_foe)


## Blasts nearby build suppression: a lot close in, less further out.
func _on_explosion(p: Dictionary) -> void:
	if body.get_meta(&"dead", false) or not p.has("position"):
		return
	var reach := float(p.get("radius", 2.0)) * float(_suppression_cfg().get("explosion_reach", 4.0))
	var d := body.global_position.distance_to(p["position"])
	if d < reach:
		suppression += float(_suppression_cfg().get("explosion", 1.5)) * (1.0 - d / reach)
		_since_shot_at = 0.0
		_stir(not is_instance_valid(target))


## Whether a shot from the muzzle would reach `who`: nothing solid and no leaves on the way.
func clear_shot(who: Node3D) -> bool:
	return _clear_line(_muzzle(), who.global_position + Vector3.UP * CHEST, who)


## Roughly where the barrel ends: a little in front of the eye along the look.
func _muzzle() -> Vector3:
	var camera := body.get_node_or_null("Head/Camera") as Node3D
	if camera == null:
		return _eye()
	return camera.global_position - camera.global_basis.z * MUZZLE_AHEAD


## Every `evaluate_seconds` while it has a target: works out the fortitude band from what is
## happening. Submitting is for good.
func _evaluate_fear(delta: float) -> void:
	if target == null:
		mood = Fortitude.FIGHT
		return
	# Soldiers carry only a rifle, and that takes two hands.
	if (body as PlayerController).limits.one_handed:
		server_surrender()
		return
	_evaluate_in -= delta
	if _evaluate_in > 0.0:
		return
	_evaluate_in = float(_fear().get("evaluate_seconds", 0.5))
	var health := body.get_node_or_null("Health") as HealthComponent
	var situation := {
		"ally_in_sight": _ally_in_sight(),
		"pinned": is_pinned(),
		"in_cover": _in_cover(),
		"wounded": health != null and health.health < health.max_health * float(_fear().get("wounded_share", 0.6)),
	}
	mood = Fortitude.band(_fear(), Fortitude.total(_fear(), fortitude_start, situation))
	if mood == Fortitude.SUBMIT:
		server_surrender()


## Server: gives up for good: drops its gun and stays down.
func server_surrender() -> void:
	if surrendered:
		return
	surrendered = true
	mood = Fortitude.SUBMIT
	var intent := body.intent()
	intent.fire = false
	intent.move = Vector2.ZERO
	Net.server_broadcast(&"enemy.surrendered", {"enemy": body})


func _ally_in_sight() -> bool:
	var eye := _eye()
	var reach := float(_fear().get("ally_range", 25.0))
	for node: Node in get_tree().get_nodes_in_group(&"enemies"):
		var ally := node as Node3D
		if ally == null or ally == body or ally.get_meta(&"dead", false) or ally.get_meta(&"surrendered", false):
			continue
		var chest := ally.global_position + Vector3.UP * CHEST
		if eye.distance_to(chest) < reach and _clear_line(eye, chest, ally):
			return true
	return false


## Something solid between the threat and its waist: it is behind cover.
func _in_cover() -> bool:
	if target == null or not is_instance_valid(target):
		return false
	var from := target.global_position + Vector3.UP * 1.5
	var to := body.global_position + Vector3.UP * WAIST
	var query := PhysicsRayQueryParameters3D.create(from, to, PhysicsLayers.SOLID)
	var skip: Array[RID] = [body.get_rid()]
	if target is CollisionObject3D:
		skip.append((target as CollisionObject3D).get_rid())
	query.exclude = skip
	return not body.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## Runs from the threat at full speed; fires back only when cornered (the threat close and
## in sight).
func _flee(delta: float, intent: PlayerIntent) -> void:
	var threat := last_seen if target == null or not is_instance_valid(target) else target.global_position
	var away := body.global_position - threat
	away.y = 0.0
	if away.length() < 0.1:
		away = Vector3.FORWARD
	if state == State.FIGHT and target != null and body.global_position.distance_to(target.global_position) < float(_fear().get("cornered_range", 8.0)):
		_fight(delta, intent)
		return
	_walk_toward(body.global_position + away.normalized() * 10.0, delta, intent, 1.0)
	intent.sprint = true


func _cover_cfg() -> Dictionary:
	return config.get("cover", {})


func has_cover() -> bool:
	return _has_cover


func cover_spot() -> Vector3:
	return _cover


## Runs to cover and fights from it. False when there is no cover to use (it fights where it
## stands instead).
func _use_cover(delta: float, intent: PlayerIntent) -> bool:
	var threat := last_seen
	_cover_search_in -= delta
	if _cover_search_in <= 0.0 and (not _has_cover or not hidden_at(_cover, threat)):
		_cover_search_in = float(_cover_cfg().get("search_every", 1.5))
		var way := find_cover_route(threat)
		_has_cover = not way.is_empty()
		if _has_cover:
			_cover = way[-1]
			way.remove_at(way.size() - 1)
			_cover_via = way
			_settle_for = 0.0
	if not _has_cover:
		return false
	var flat := Vector2(_cover.x - body.global_position.x, _cover.z - body.global_position.z)
	if flat.length() > ARRIVED * 0.6:
		# One at a time: wait (and keep firing) while a squad mate close by is on the move.
		if not is_pinned() and _mate_moving():
			body.set_meta(&"moving_to_cover", false)
			return false
		body.set_meta(&"moving_to_cover", true)
		# Round the corner first when the straight way is blocked.
		if not _cover_via.is_empty():
			var to_corner := Vector2(_cover_via[0].x - body.global_position.x, _cover_via[0].z - body.global_position.z)
			if to_corner.length() <= ARRIVED * 0.4:
				_cover_via.remove_at(0)
		var next := _cover if _cover_via.is_empty() else _cover_via[0]
		# A spot it cannot walk to without entering the camp is no cover: it fights instead.
		if blocks_step(keep_out, body.global_position, next - body.global_position):
			_drop_cover()
			return false
		_walk_toward(next, delta, intent, 1.0, 0.0)
		intent.sprint = true
		return true
	body.set_meta(&"moving_to_cover", false)
	intent.move = Vector2.ZERO
	# Arriving counts from a step short of the spot; at the end of a wall, or once the threat
	# has moved, that step can be in sight, so it edges onto the spot itself.
	# A spot its body cannot get onto (in a wall, against a squad mate) must not hold it there
	# in the open, so after a while it fights from where it got to.
	var settle := float(_cover_cfg().get("settle_distance", 0.2))
	if _settle_for < float(_cover_cfg().get("settle_seconds", 1.0)) and flat.length() > settle and not hidden_at(body.global_position, threat):
		_settle_for += delta
		_walk_toward(_cover, delta, intent, float(config["walk_speed_share"]), settle)
		intent.crouch = true
		return true
	_peek_left -= delta
	if _peek_left <= 0.0:
		_peeking = not _peeking
		var r: Array = _cover_cfg().get("peek_seconds" if _peeking else "hide_seconds", [1.5, 2.0])
		_peek_left = _rng.randf_range(float(r[0]), float(r[1]))
	if is_pinned() or not _peeking:
		intent.crouch = true
		var want := look_angles(_eye(), threat + Vector3.UP * CHEST)
		_turn_to(want.x, want.y, delta)
		return true
	intent.crouch = false
	if state == State.FIGHT:
		_fight(delta, intent)
	else:
		var want := look_angles(_eye(), threat + Vector3.UP * CHEST)
		_turn_to(want.x, want.y, delta)
		intent.aim = true
	return true


func _tactics() -> Dictionary:
	return config.get("tactics", {})


## Whether it is pressing the fight (weighed it and chose not to take cover). Tests read it.
func is_pressing() -> bool:
	return state == State.FIGHT and target != null and not _wants_cover and mood == Fortitude.FIGHT


## Weighs cover against pressing every `tactics.decide_seconds` and says whether to take
## cover. Once in cover it stays until nothing has passed close for `leave_cover_seconds`.
func _decide_cover(delta: float) -> bool:
	_decide_in -= delta
	_held_for += delta
	if _decide_in > 0.0:
		return _wants_cover
	var prof := Prof.start()
	var cfg := _tactics()
	_decide_in = float(cfg.get("decide_seconds", 0.5))
	var was := _wants_cover
	# Settled: in cover (or on its way there) with rounds still coming close, or a choice made
	# too recently to change again, so a threat bobbing in and out of cover is no dither.
	var settled := _held_for < float(cfg.get("hold_seconds", 2.0)) \
		or (_has_cover and _wants_cover and _since_shot_at < float(cfg.get("leave_cover_seconds", 5.0)))
	if body.global_position.distance_to(_threat_at()) <= float(cfg.get("press_range", 10.0)):
		# Close in, cover never wins: it does not turn its back to run, even settled.
		_wants_cover = false
	elif not settled:
		_wants_cover = takes_cover(situation(), _wants_cover)
	if _wants_cover != was:
		_held_for = 0.0
	Prof.stop(&"enemies/enemy_brain:decide_cover", prof)
	if not _wants_cover:
		_drop_cover()
	return _wants_cover


## What it weighs: how far the threat is, and which reasons for cover and for pressing hold.
func situation() -> Dictionary:
	var cfg := _tactics()
	var out := {"distance": INF}
	if target == null or not is_instance_valid(target):
		return out
	var threat := _threat_at()
	out["distance"] = body.global_position.distance_to(threat)
	var health := body.get_node_or_null("Health") as HealthComponent
	var foe_health := target.get_node_or_null("Health") as HealthComponent
	var hurt_share := float(cfg.get("hurt_share", 0.5))
	var allies := 0
	var foes := 0
	var reach_sq := pow(float(cfg.get("numbers_range", 25.0)), 2.0)
	var here := body.global_position
	var side := HitscanWeapon.team_of(body)
	for node: Node in get_tree().get_nodes_in_group(&"enemies"):
		var mate := node as Node3D
		if mate == null or mate.global_position.distance_squared_to(here) > reach_sq:
			continue
		if not mate.get_meta(&"dead", false) and not mate.get_meta(&"surrendered", false) and HitscanWeapon.team_of(mate) == side:
			allies += 1
	for node: Node in _foes():
		var foe := node as Node3D
		if foe != null and is_instance_valid(foe) and foe.global_position.distance_squared_to(threat) <= reach_sq and not foe.get_meta(&"dead", false) and is_hostile(foe):
			foes += 1
	var threat_covered := threat_in_cover(threat)
	out["under_fire"] = _since_shot_at <= float(cfg.get("under_fire_seconds", 3.0)) or is_pinned()
	out["hurt"] = health != null and health.health < health.max_health * float(_fear().get("wounded_share", 0.6))
	out["threat_higher"] = threat.y - body.global_position.y > float(cfg.get("high_ground", 2.0))
	out["threat_in_cover"] = threat_covered
	out["outnumbered"] = foes > allies
	out["outnumber"] = allies > foes
	# Only what it can see: a threat out of sight could be doing anything.
	var seen := state == State.FIGHT
	out["threat_reloading"] = seen and _reloading(target)
	out["threat_hurt"] = seen and foe_health != null and foe_health.health < foe_health.max_health * hurt_share
	out["threat_exposed"] = not threat_covered
	return out


## Where it takes the threat to be: where it sees them, or where it last did.
func _threat_at() -> Vector3:
	if state == State.FIGHT and target != null and is_instance_valid(target):
		return target.global_position
	return last_seen


## Whether the threat at `threat` is in cover from it: something solid on the line between
## them within `tactics.threat_cover_reach` of the threat. Its own wall, nearer to itself, is
## not the threat's cover.
func threat_in_cover(threat: Vector3) -> bool:
	var from := threat + Vector3.UP * float(_cover_cfg().get("threat_eye", 1.5))
	var to := body.global_position + Vector3.UP * CHEST
	var query := PhysicsRayQueryParameters3D.create(from, to, PhysicsLayers.SOLID)
	var skip: Array[RID] = [body.get_rid()]
	if target is CollisionObject3D and is_instance_valid(target):
		skip.append((target as CollisionObject3D).get_rid())
	query.exclude = skip
	var hit := body.get_world_3d().direct_space_state.intersect_ray(query)
	return not hit.is_empty() and from.distance_to(hit["position"]) <= float(_tactics().get("threat_cover_reach", 3.0))


## Cover or press, from `situation()`: always press within `press_range`; otherwise cover
## when the reasons for it (`cover_weights`) outweigh those for pressing (`press_weights`),
## press when they weigh less, and on a tie keep `current`.
func takes_cover(s: Dictionary, current := false) -> bool:
	var cfg := _tactics()
	if float(s.get("distance", INF)) <= float(cfg.get("press_range", 10.0)):
		return false
	var cover := _score(s, cfg.get("cover_weights", {}))
	var press := _score(s, cfg.get("press_weights", {}))
	return current if is_equal_approx(cover, press) else cover > press


static func _score(s: Dictionary, weights: Dictionary) -> float:
	var total := 0.0
	for reason: String in weights:
		if bool(s.get(reason, false)):
			total += float(weights[reason])
	return total


## Whether `who`'s drawn gun is being reloaded.
static func _reloading(who: Node) -> bool:
	var camera := who.get_node_or_null(^"Head/Camera")
	if camera == null:
		return false
	for child in camera.get_children():
		var gun := child as HitscanWeapon
		if gun != null and gun.active:
			return gun.is_reloading()
	return false


## Pressing the fight: fights where it stands and, with fight in it, walks in on the threat
## while firing until `push_to` metres off.
func _press(delta: float, intent: PlayerIntent) -> void:
	_fight(delta, intent)
	# Wanting cover it couldn't get (none near, or waiting its turn), it holds and fires.
	if _wants_cover or body.climbing or mood != Fortitude.FIGHT or is_pinned() or not is_instance_valid(target):
		return
	var push_to := float(_tactics().get("push_to", 8.0))
	var toward := Vector3(target.global_position.x - body.global_position.x, 0.0, target.global_position.z - body.global_position.z)
	if toward.length() > push_to:
		# Walked as a goal, so it stops at `push_to` between thinks too.
		var goal := target.global_position - toward.normalized() * push_to
		var look := Vector2(_want_yaw, _want_pitch)
		_walk_toward(goal, delta, intent, float(_tactics().get("push_speed_share", 0.55)), HALT)
		# Still aiming where the fight put it while walking in.
		_want_yaw = look.x
		_want_pitch = look.y
		_walk_keeps_look = true
		intent.aim = true


func _drop_cover() -> void:
	_has_cover = false
	_cover_via.clear()
	_peeking = false
	if body.get_meta(&"moving_to_cover", false):
		body.set_meta(&"moving_to_cover", false)


## Whether a squad mate close by is on the move, so it waits its turn. Not while a gunner
## close by is laying down suppressing fire: that covers everyone's move at once (its own
## side's gunner; a rival's fire covers nobody here).
func _mate_moving() -> bool:
	var reach := float(_cover_cfg().get("bound_range", 15.0))
	var side := HitscanWeapon.team_of(body)
	var moving := false
	for node: Node in get_tree().get_nodes_in_group(&"enemies"):
		var mate := node as Node3D
		if mate == null or mate == body or mate.get_meta(&"dead", false) or mate.global_position.distance_to(body.global_position) >= reach:
			continue
		if mate.get_meta(&"suppressing", false) and HitscanWeapon.team_of(mate) == side:
			return false
		moving = moving or bool(mate.get_meta(&"moving_to_cover", false))
	return moving


## Whether a body crouched at `spot` is hidden from someone standing at `threat`.
func hidden_at(spot: Vector3, threat: Vector3) -> bool:
	var from := threat + Vector3.UP * float(_cover_cfg().get("threat_eye", 1.5))
	var to := spot + Vector3.UP * float(_cover_cfg().get("crouch_height", 0.9))
	return _blocked(from, to, PhysicsLayers.SOLID)


## The best spot near it that hides it from `threat` (preferring ones it can stand up from to
## fire, and short runs), or null.
func find_cover(threat: Vector3) -> Variant:
	var way := find_cover_route(threat)
	return null if way.is_empty() else way[-1]


## The way to the best cover spot: `[spot]` when it can walk straight there, `[corner, spot]`
## when something is in the way and it goes round by a corner first, or empty when there is
## no spot it can get to. Runs are scored by their walked length, so a spot behind the wall
## it stands in front of loses to one it can reach directly unless going round is short.
func find_cover_route(threat: Vector3) -> Array[Vector3]:
	var cfg := _cover_cfg()
	var reach := float(cfg.get("search_radius", 12.0))
	var rings := int(cfg.get("rings", 4))
	var spokes := int(cfg.get("spokes", 12))
	var keep_off := float(cfg.get("min_threat_distance", 5.0))
	var stand := float(cfg.get("stand_eye", 1.5))
	var margin := float(cfg.get("settle_distance", 0.2))
	var tries := int(cfg.get("detour_tries", 6))
	var here := body.global_position
	var threat_away := Vector2(threat.x - here.x, threat.z - here.z).length()
	# Outside the camp, no spot or corner inside it: it cannot walk in there.
	var kept_out := keep_out != null and not keep_out.inside(here)
	var floors: Array[Vector3] = []
	for c: Vector3 in _cover_candidates(here, reach, rings, spokes):
		var spot: Variant = _floor_at(c)
		if spot is Vector3 and not (kept_out and keep_out.inside(spot)):
			floors.append(spot)
	# Hidden spots with what they are worth before the walk is known.
	var spots: Array[Vector3] = []
	var extra: Array[float] = []
	for at in floors:
		var from_threat := Vector2(at.x - threat.x, at.z - threat.z).length()
		if from_threat < keep_off or not hidden_at(at, threat):
			continue
		# Not worth the run: further than the threat itself.
		if Vector2(at.x - here.x, at.z - here.z).length() > threat_away or _costly_leg(here, at, threat, threat_away):
			continue
		# Not on the very edge of the shadow: it settles within `margin` of the spot.
		var across := Vector3(at.z - threat.z, 0.0, threat.x - at.x).normalized() * margin
		if not hidden_at(at + across, threat) or not hidden_at(at - across, threat):
			continue
		var can_fire := not _blocked(at + Vector3.UP * stand, threat + Vector3.UP * CHEST, PhysicsLayers.SOLID | PhysicsLayers.SIGHT)
		spots.append(at)
		extra.append(0.0 if can_fire else float(cfg.get("no_shot_penalty", 8.0)))
	var order: Array[int] = []
	for i in spots.size():
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool: return spots[a].distance_to(here) + extra[a] < spots[b].distance_to(here) + extra[b])
	# Corners it can walk straight to, worked out only once a spot needs one.
	var corners: Array[Vector3] = []
	var corners_known := false
	var best: Array[Vector3] = []
	var best_score := INF
	for i in order:
		var at := spots[i]
		# Walks are never shorter than the straight line, so nothing later can win.
		if at.distance_to(here) + extra[i] >= best_score:
			break
		if at.distance_to(here) <= ARRIVED * 0.6 or can_walk(here, at):
			best = [at]
			best_score = at.distance_to(here) + extra[i]
			continue
		if not corners_known:
			corners_known = true
			for f in floors:
				if f.distance_to(here) > ARRIVED * 0.6 and not _costly_leg(here, f, threat, threat_away) and can_walk(here, f):
					corners.append(f)
		var via: Array[Vector3] = corners.duplicate()
		via.sort_custom(func(a: Vector3, b: Vector3) -> bool: return here.distance_to(a) + a.distance_to(at) < here.distance_to(b) + b.distance_to(at))
		for k in mini(tries, via.size()):
			var length := here.distance_to(via[k]) + via[k].distance_to(at)
			if length + extra[i] >= best_score:
				break
			if not _costly_leg(via[k], at, threat, threat_away) and can_walk(via[k], at):
				best = [via[k], at]
				best_score = length + extra[i]
				break
	return best


## A leg of a cover run that costs more than it gives: one that comes nearer the threat than
## `threat_away` (how far it is now) less `tactics.max_closing_metres`, or crosses its line of
## fire by more than `tactics.max_across_metres` (sideways to the way the threat sees it).
func _costly_leg(from: Vector3, to: Vector3, threat: Vector3, threat_away: float) -> bool:
	var cfg := _tactics()
	var flat_threat := Vector3(threat.x, 0.0, threat.z)
	var a := Vector3(from.x, 0.0, from.z)
	var b := Vector3(to.x, 0.0, to.z)
	if distance_to_segment(flat_threat, a, b) < threat_away - float(cfg.get("max_closing_metres", 2.0)):
		return true
	var bearing := (a - flat_threat).normalized()
	var across := absf((b - a).cross(bearing).y)
	return across > float(cfg.get("max_across_metres", 6.0))


static func _cover_candidates(here: Vector3, reach: float, rings: int, spokes: int) -> Array[Vector3]:
	var out: Array[Vector3] = [here]
	for ring in rings:
		var r := reach * float(ring + 1) / rings
		for i in spokes:
			var a := TAU * (float(i) + 0.5 * (ring % 2)) / spokes
			out.append(here + Vector3(cos(a), 0.0, sin(a)) * r)
	return out


## Whether its body fits along the straight line from `from` to `to` (floor points): nothing
## solid across the middle or either side of a body-wide lane, above ankle height.
func can_walk(from: Vector3, to: Vector3) -> bool:
	var h := Vector3.UP * float(_cover_cfg().get("sweep_height", 0.6))
	var flat := Vector3(to.x - from.x, 0.0, to.z - from.z)
	if flat.length() < 0.01:
		return true
	var side := flat.normalized().cross(Vector3.UP) * float(_cover_cfg().get("body_radius", 0.5))
	for offset: Vector3 in [Vector3.ZERO, side, -side]:
		if _blocked(from + h + offset, to + h + offset, PhysicsLayers.SOLID):
			return false
	return true


## The floor under `at` (a ray down from a little above), or null where there is none.
func _floor_at(at: Vector3) -> Variant:
	var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 2.0, at + Vector3.DOWN * 6.0, PhysicsLayers.SOLID)
	query.exclude = [body.get_rid()]
	var hit := body.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return null
	return hit["position"]


func _blocked(from: Vector3, to: Vector3, mask: int) -> bool:
	var query := PhysicsRayQueryParameters3D.create(from, to, mask)
	var skip: Array[RID] = [body.get_rid()]
	if target is CollisionObject3D and is_instance_valid(target):
		skip.append((target as CollisionObject3D).get_rid())
	query.exclude = skip
	return not body.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## Tells squad mates within earshot where the one it just spotted is.
func _call_out(who: Node3D) -> void:
	var reach := float(_cover_cfg().get("callout_range", 30.0))
	for node: Node in get_tree().get_nodes_in_group(&"enemies"):
		if node == body or node.get_meta(&"dead", false) or (node as Node3D).global_position.distance_to(body.global_position) > reach:
			continue
		var brain := node.get_node_or_null("Brain") as EnemyBrain
		if brain != null:
			brain.hear_callout(who)


## A squad mate called out `who`: go after them if it has nothing to fight yet.
func hear_callout(who: Node3D) -> void:
	if surrendered or body.get_meta(&"dead", false) or target != null:
		return
	target = who
	last_seen = who.global_position
	_lost_for = 0.0
	state = State.CHASE
	_stir()


func _eye() -> Vector3:
	var camera := body.get_node_or_null("Head/Camera") as Node3D
	return camera.global_position if camera != null else body.global_position + Vector3.UP * 1.6


func _patrol_point() -> Vector3:
	if not route.is_empty():
		_route_index = (_route_index + 1) % route.size()
		return route[_route_index]
	if has_post:
		return home
	var r := float(config["patrol_radius"])
	var a := _rng.randf() * TAU
	return home + Vector3(cos(a), 0.0, sin(a)) * _rng.randf_range(r * 0.3, r)
