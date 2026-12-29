class_name PlayerBodyAnimator
extends Node
## Client-side: feeds the third-person body's AnimationTree from the player's state (speed,
## crouch, slide, airborne, climbing a ladder) and its aim modifier from the look pitch and
## aiming down sights. The clips and the blend tree come from the body builder. Cosmetic only; the
## server never runs it.

## How quickly blends follow the state, per second; high enough to feel immediate, low
## enough that a one-frame flicker (a bump while walking) does not pop the pose.
const BLEND_RATE := PlayerController.POSE_BLEND_RATE
const AIM_RATE := 15.0
## Hand IK side -> the gun's marker for that hand.
const GRIPS := {&"R": &"GripR", &"L": &"GripL"}

## Metres climbed per full climb cycle: each hand and foot one rung (0.3 m apart) up. The
## climb clip and the hands advance by how far the body has risen, so they keep pace with
## any climbing speed, run backwards climbing down and hold when the climber stops.
const CLIMB_STRIDE := 0.6
## Hands on the ladder's rails, in the Shoulders bone's space (+x right, +y up, -z ahead):
## how far out each rail is, how far ahead of the chest, and the lowest and highest grip.
const RAIL_HALF := 0.22
const RAIL_AHEAD := -0.34
const GRIP_LOW := 0.1
const GRIP_HIGH := 0.4
## Share of a cycle each hand holds its rung (sinking past the shoulders as the body rises,
## so it stays put on the ladder); for the rest it reaches up to the next one. With the
## stride, (GRIP_HIGH - GRIP_LOW) equals the climb while holding.
const GRIP_HOLD := 0.5
## How far a reaching hand comes back off the rungs at the top of its arc, metres.
const REACH_CLEAR := 0.08
## How quickly the body turns to face the ladder and back, per second.
const TURN_RATE := 10.0
## Crawling: the body lies forward by this (radians) with its feet this far back and up from
## where it stands, so the head stays by the eye; the back bends up again to aim. The legs drag
## at this share of a walk's swing.
const CRAWL_TILT := deg_to_rad(-88.0)
const CRAWL_BACK := Vector3(0.0, 0.13, 1.5)
const CRAWL_STRIDE := 0.5
const CRAWL_LEGS := preload("res://modules/player/scripts/crawl_legs_modifier.gd")
## How straight the legs lie when still, and how much of that is left at a full crawl.
const CRAWL_STRAIGHT := 0.95
const CRAWL_KICK := 0.35
## Limb that is off -> the bones it takes with it, the cut first, and the bone left above it.
const LIMB_BONES := {
	&"left_arm": [&"LowerArm_L", &"Hand_L", &"UpperArm_L"],
	&"right_arm": [&"LowerArm_R", &"Hand_R", &"UpperArm_R"],
	&"left_leg": [&"LowerLeg_L", &"UpperLeg_L"],
	&"right_leg": [&"LowerLeg_R", &"UpperLeg_R"],
}
const STUMP_RED := Color(0.42, 0.05, 0.04)
## The held gun's turn on its socket while climbing (radians, Euler): muzzle down and across
## the body, so it hangs clear of the rungs while both hands are on the rails.
const SLUNG := Vector3(-1.2, 0.35, 0.0)

## Empty hands, in the Shoulders bone's space: how far each shoulder is out and how much wider
## the hand hangs, how far down it reaches walking and with the elbows bent at a run, how much of
## the leg's swing the arm takes, and how far ahead a runner's hands are carried (radians).
const SHOULDER_OUT := 0.2
const HANG_OUT := 0.05
## How far the shoulders sink with nothing in the hands: the rest pose holds a rifle up.
const RELAXED_DROP := 0.035
const HANG_REACH := 0.585
const RUN_REACH := 0.4
const ARM_SWING := 0.75
const RUN_CARRY := 0.45
## Cowering, the hands go to the sides of the head.
const COWER_HAND := Vector3(0.12, 0.24, -0.06)
const HANG_POLES := {&"R": Vector3(0.35, 0.0, 1.0), &"L": Vector3(-0.35, 0.0, 1.0)}
const COWER_POLES := {&"R": Vector3(1.0, -0.2, -0.5), &"L": Vector3(-1.0, -0.2, -0.5)}

## Never closer to the eye than the camera's near plane plus this, or the sight's rear is cut.
const NEAR_MARGIN := 0.01

var player: PlayerController
## Someone else's body: posed less often when far off or out of view (BodyLod). Off for your
## own, which is posed every frame. Set before adding to the tree.
var lod := false
## Someone who never holds anything: their arms hang and swing with the step instead of holding
## a gun that isn't there. Set before adding to the tree.
var empty_handed := false
## How many times the body has been posed; tests read it.
var poses := 0

## How far from the eye the held gun should sit, as a share of where it was set up to sit:
## below 1 nearer, for a view wider than the default, so the sight picture keeps its size on
## screen; above 1 is not followed (see _update_ads). The local camera feel sets it; everyone
## else's body stays at 1.
var view_scale := 1.0

var _tree: AnimationTree
var _skeleton: Skeleton3D
## Seconds since the body was last posed.
var _since := 0.0
var _posed := false
## Taken off the first wait only, so bodies that arrive together are not all posed on the
## same frames; never counted as time passing.
var _lead := 0.0
var _aim: Node
var _hand_ik: Node
var _crawl_legs: SkeletonModifier3D
var _head: Node3D
var _body: Node3D
var _crouch := 0.0
var _air := 0.0
var _slide := 0.0
var _climb := 0.0
var _crawl := 0.0
## Limb -> the stump drawn where it came off.
var _stumps: Dictionary[StringName, Node3D] = {}
## How far through the climb cycle the body is (whole cycles count up the ladder).
var _climb_phase := 0.0
## The body's height when last posed. A body posed less often climbs by how far it rose since,
## not by its speed at one moment times the whole wait, which drifts the hands off the rungs.
var _climb_y := 0.0
var _climb_length := 1.0
var _ads := 0.0
var _camera: Node3D
## The first-person hip point the body was set up with; zero in third person.
var _default_hip := Vector3.ZERO
var _hip_read := false
var _socket: Node3D
## The held gun's markers (`Sight`, `GripR`, `GripL`), looked up once per gun: a search
## through the gun's parts every frame was a large share of a crowd's cost.
var _markers: Dictionary[StringName, Object] = {}
var _markers_found := false


## How far into aiming down sights the body is, 0 to 1. The camera reads it for its zoom.
func ads_amount() -> float:
	return _ads


## How far into the climb pose the body is, 0 to 1.
func climb_amount() -> float:
	return _climb


## How far into the falling pose the body is, 0 to 1.
func air_amount() -> float:
	return _air


## The held weapon's sight zoom (1 = none), from the `Sight` marker's `zoom` meta.
func sight_zoom() -> float:
	var sight := _sight_marker()
	return float(sight.get_meta(&"zoom", 1.0)) if sight != null else 1.0


## How much the held weapon's scope magnifies (1 for open sights), from the `Sight`
## marker's `magnification` meta. Aiming turns slower through a scope by this much.
func sight_magnification() -> float:
	var sight := _sight_marker()
	return float(sight.get_meta(&"magnification", 1.0)) if sight != null else 1.0


func _ready() -> void:
	_body = player.get_node("Body")
	var body: Node = _body
	_tree = body.get_node("AnimationTree")
	var anims := body.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if anims != null and anims.has_animation(&"climb"):
		_climb_length = anims.get_animation(&"climb").length
	_aim = body.get_node("Skeleton/Aim")
	_hand_ik = body.get_node_or_null("Skeleton/HandIK")
	_head = player.get_node("Head")
	_camera = player.get_node("Head/Camera")
	_skeleton = body.get_node("Skeleton")
	_climb_y = player.global_position.y
	_socket = PlayerBody.weapon_socket(player)
	if _socket != null:
		# A gun is built whole before it goes into the hands, so a change of child is a new gun.
		_socket.child_order_changed.connect(_forget_markers)
	if lod:
		# Posed by hand below, on the frames the body is due.
		_tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		_skeleton.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
	_tree.active = true


func _process(delta: float) -> void:
	var prof := Prof.start()
	if not lod:
		_process_tick(delta)
		poses += 1
	else:
		_since += delta
		# Hidden (a dead soldier until its body goes, someone in a car): nothing to see.
		if not _skeleton.is_visible_in_tree():
			Prof.stop(&"player/player_body_animator:frame", prof)
			return
		var middle := player.global_position + Vector3.UP
		if not _posed or _since + _lead >= BodyLod.shared().interval_at(get_viewport(), middle):
			# Back in view after a long while hidden: one wait's worth, not a jump through every
			# blend and transition at once.
			_pose(minf(_since, 1.0 / BodyLod.shared().off_screen_rate))
	Prof.stop(&"player/player_body_animator:frame", prof)


func _pose(delta: float) -> void:
	_process_tick(delta)
	_tree.advance(delta)
	_skeleton.advance(delta)
	poses += 1
	_since = 0.0
	_lead = 0.0
	if not _posed:
		_posed = true
		_lead = fposmod(float(get_instance_id()) * 0.618034, 1.0) / BodyLod.shared().off_screen_rate


func _process_tick(delta: float) -> void:
	var blend := 1.0 - exp(-BLEND_RATE * delta)
	var speed := player.horizontal_speed()
	var sliding := player.is_sliding()
	var traversing := player.mode == PlayerController.Mode.MANTLE or player.mode == PlayerController.Mode.VAULT
	var on_ladder := player.climbing
	var crawling := player.limits.crawling
	_crouch = lerpf(_crouch, 1.0 if player.intent().crouch and not crawling else 0.0, blend)
	if player.limits.missing.size() != _stumps.size():
		_show_missing_limbs()
	_crawl = lerpf(_crawl, 1.0 if crawling else 0.0, blend)
	_body.rotation.x = CRAWL_TILT * _crawl
	_body.position = CRAWL_BACK * _crawl
	_straighten_legs(speed)
	_air = lerpf(_air, 1.0 if player.airborne() or traversing else 0.0, blend)
	_slide = lerpf(_slide, 1.0 if sliding else 0.0, blend)
	_climb = lerpf(_climb, 1.0 if on_ladder else 0.0, blend)
	if on_ladder:
		_climb_phase += (player.global_position.y - _climb_y if lod else player.velocity.y * delta) / CLIMB_STRIDE
	_climb_y = player.global_position.y
	_tree.set(&"parameters/climb/blend_amount", _climb)
	_tree.set(&"parameters/climb_seek/seek_request", fposmod(_climb_phase, 1.0) * _climb_length)
	_face_ladder(delta)
	if _socket != null:
		_socket.rotation = _socket.rotation.lerp(SLUNG if on_ladder else Vector3.ZERO, blend)
	_tree.set(&"parameters/loco/blend_position", speed * lerpf(1.0, CRAWL_STRIDE, _crawl))
	_tree.set(&"parameters/crouch_loco/blend_position", speed)
	_tree.set(&"parameters/crouch/blend_amount", _crouch)
	_tree.set(&"parameters/air/blend_amount", _air)
	_tree.set(&"parameters/slide/blend_amount", _slide)
	var pitch: float = _aim.get(&"pitch")
	# On a ladder the body faces the rungs whatever the view does.
	var aim_pitch := 0.0 if on_ladder else _head.rotation.x - CRAWL_TILT * _crawl
	_aim.set(&"pitch", lerpf(pitch, aim_pitch, 1.0 - exp(-AIM_RATE * delta)))
	# The body rolls further than the camera so the visible head ends up where the eye went.
	_aim.set(&"lean", player.lean_amount() * deg_to_rad(float(player.config.get("lean_body_degrees", 0.0))))
	_update_ads(delta)
	_update_hands()


## The legs lie flat behind a crawler, kicking a little when they move.
func _straighten_legs(speed: float) -> void:
	if _crawl < 0.01:
		if _crawl_legs != null:
			_crawl_legs.active = false
		return
	if _crawl_legs == null:
		_crawl_legs = CRAWL_LEGS.new()
		_crawl_legs.name = "CrawlLegs"
		_skeleton.add_child(_crawl_legs)
	_crawl_legs.active = true
	_crawl_legs.set(&"amount", _crawl * (CRAWL_STRAIGHT - CRAWL_KICK * minf(speed, 1.0)))


## Hides the limbs that are off, with a stump over each cut. No clip scales bones, so shrinking
## one draws all it carries into the joint; what it shares with the next bone tapers to there.
func _show_missing_limbs() -> void:
	for limb: StringName in LIMB_BONES:
		var off := limb in player.limits.missing
		if off == _stumps.has(limb):
			continue
		var bones: Array = LIMB_BONES[limb]
		for bone: StringName in bones.slice(0, -1):
			_skeleton.set_bone_pose_scale(_skeleton.find_bone(bone), Vector3.ONE * (0.001 if off else 1.0))
		if not off:
			_stumps[limb].queue_free()
			_stumps.erase(limb)
			continue
		var holder := BoneAttachment3D.new()
		holder.bone_name = bones[-1]
		var stump := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.12, 0.05, 0.12) if limb.ends_with("leg") else Vector3(0.085, 0.05, 0.085)
		var red := StandardMaterial3D.new()
		red.albedo_color = STUMP_RED
		red.roughness = 0.6
		mesh.material = red
		stump.mesh = mesh
		stump.position = _skeleton.get_bone_rest(_skeleton.find_bone(bones[0])).origin
		holder.add_child(stump)
		_skeleton.add_child(holder)
		_stumps[limb] = holder


## Eases into and out of aiming over `ads_seconds`, and tells the aim modifier where the
## held weapon's sight is so it can bring it to the eye.
func _update_ads(delta: float) -> void:
	var sight := _sight_marker()
	var aiming := player.intent().aim and sight != null and not player.is_sliding() and not player.climbing
	# The gun's own ADS time (from its parts' ergonomics) when it has one.
	var seconds := float(sight.get_meta(&"ads_seconds", player.config["ads_seconds"])) if sight != null else float(player.config["ads_seconds"])
	var step := delta / maxf(seconds, 0.01)
	_ads = move_toward(_ads, 1.0 if aiming else 0.0, step)
	# Smoothstep, so the sight eases onto the eye instead of arriving at full speed.
	var eased := _ads * _ads * (3.0 - 2.0 * _ads)
	_aim.set(&"ads", eased)
	_aim.set(&"lowered", _climb)
	_aim.set(&"eye", _camera)
	# Scopes sit closer to the eye than open sights; the optic says how close.
	var relief := float(player.config["ads_eye_relief"])
	if sight != null:
		relief = float(sight.get_meta(&"eye_relief", relief))
	var nearest := (_camera as Camera3D).near + NEAR_MARGIN if _camera is Camera3D else 0.0
	# Only ever nearer: the arms already reach as far as the gun was set up to sit (a pistol
	# at arm's length), so a view narrower than the default shows the gun a little bigger.
	# The near-plane floor leaves magnified scopes (eye relief 0.06 against a 0.05 near
	# plane) where they were set up at every field of view. That only shows while raising:
	# once up, ScopeView hides the gun and draws the lens as a fixed share of the screen.
	var scale := minf(view_scale, 1.0)
	_aim.set(&"eye_relief", maxf(relief * scale, minf(relief, nearest)))
	if not _hip_read:
		_hip_read = true
		_default_hip = _aim.get(&"hip_sight")
	# First person only: a gun can ask to be held elsewhere at the hip (a pistol, further out).
	if _default_hip != Vector3.ZERO:
		var hip := _default_hip
		if sight != null and sight.has_meta(&"hip_sight"):
			hip = sight.get_meta(&"hip_sight")
		# Only the distance changes: the same sideways and downward offset then lands on the
		# same spot on screen at any field of view.
		hip.z = minf(hip.z * scale, maxf(hip.z, -nearest))
		_aim.set(&"hip_sight", hip)
	if sight != null:
		# The sight in the space of the bone the weapon hangs from (the socket's parent is
		# that bone's attachment). Both globals are from this frame, so the lag cancels out.
		_aim.set(&"sight", _socket.transform * (_socket.global_transform.affine_inverse() * sight.global_position))


## Tells the hand IK where the held gun wants each hand (its `GripR` / `GripL` markers), in
## the Shoulders bone's space like the sight, so the hands stay on the gun as it moves.
func _update_hands() -> void:
	if _hand_ik == null:
		return
	if player.climbing:
		_hand_ik.set(&"targets", rail_grips(_climb_phase))
		return
	if empty_handed:
		_hang_hands()
		return
	var targets := {}
	if _socket != null:
		for side: StringName in GRIPS:
			var marker := _marker(GRIPS[side])
			if marker != null:
				targets[side] = _socket.transform * (_socket.global_transform.affine_inverse() * marker.global_position)
	_hand_ik.set(&"targets", targets)


## Each arm swings with the opposite leg as the clip has it, so it can't drift out of step.
func _hang_hands() -> void:
	var left := _skeleton.get_bone_pose_rotation(_skeleton.find_bone(&"UpperLeg_L")).get_euler().x
	var right := _skeleton.get_bone_pose_rotation(_skeleton.find_bone(&"UpperLeg_R")).get_euler().x
	var run := clampf(inverse_lerp(float(player.config["walk_speed"]), float(player.config["sprint_speed"]), player.horizontal_speed()), 0.0, 1.0)
	var shoulders := _skeleton.find_bone(&"Shoulders")
	_skeleton.set_bone_pose_position(shoulders, _skeleton.get_bone_rest(shoulders).origin + Vector3.DOWN * RELAXED_DROP * (1.0 - _crouch))
	_hand_ik.set(&"targets", hanging_hands((left - right) / 2.0, run, _crouch))
	_hand_ik.set(&"poles", COWER_POLES if _crouch > 0.5 else HANG_POLES)


## Where empty hands are, in the Shoulders bone's space, with the left leg `swing` radians
## ahead of the right, from walking (`run` 0) to sprinting (1), and cowering by `cower`.
static func hanging_hands(swing: float, run: float, cower: float) -> Dictionary:
	var out := {}
	for side: StringName in [&"R", &"L"]:
		var sign_x := 1.0 if side == &"R" else -1.0
		var ahead := swing * sign_x * ARM_SWING + run * RUN_CARRY
		var reach := lerpf(HANG_REACH, RUN_REACH, run)
		var hang := Vector3(sign_x * (SHOULDER_OUT + HANG_OUT), -cos(ahead) * reach, -sin(ahead) * reach)
		out[side] = hang.lerp(COWER_HAND * Vector3(sign_x, 1.0, 1.0), cower)
	return out


func _sight_marker() -> Node3D:
	return _marker(&"Sight")


func _marker(marker_name: StringName) -> Node3D:
	if _socket == null:
		return null
	if not _markers_found:
		_markers_found = true
		_markers.clear()
		for key: StringName in [&"Sight", &"GripR", &"GripL"]:
			var found := _socket.find_child(String(key), true, false) as Node3D
			if found != null:
				_markers[key] = found
	if not _markers.has(marker_name):
		return null
	# Untyped: a freed marker would error on the way into a typed variable.
	var marker: Variant = _markers[marker_name]
	if not is_instance_valid(marker):
		_forget_markers()
		return _marker(marker_name)
	return marker as Node3D


func _forget_markers() -> void:
	_markers_found = false


## Turns the body (not the view) to face the ladder being climbed, and back once off it.
func _face_ladder(delta: float) -> void:
	var into := player.ladder_into()
	var yaw := 0.0
	if into != Vector3.ZERO:
		var local := player.global_basis.inverse() * into
		# The body faces its -Z.
		yaw = atan2(-local.x, -local.z)
	_body.rotation.y = lerp_angle(_body.rotation.y, yaw, 1.0 - exp(-TURN_RATE * delta))


## Where each hand grips the rails at climb cycle `phase`, in the Shoulders bone's space: one
## holds while the other reaches up, the right reaching as the left foot lifts.
static func rail_grips(phase: float) -> Dictionary:
	return {&"R": _grip(phase + 0.25, RAIL_HALF), &"L": _grip(phase + 0.75, -RAIL_HALF)}


static func _grip(phase: float, x: float) -> Vector3:
	var u := fposmod(phase, 1.0)
	var reach := 1.0 - GRIP_HOLD
	if u < reach:
		var t := u / reach
		var eased := t * t * (3.0 - 2.0 * t)
		return Vector3(x, lerpf(GRIP_LOW, GRIP_HIGH, eased), RAIL_AHEAD + REACH_CLEAR * sin(PI * t))
	return Vector3(x, lerpf(GRIP_HIGH, GRIP_LOW, (u - reach) / GRIP_HOLD), RAIL_AHEAD)
