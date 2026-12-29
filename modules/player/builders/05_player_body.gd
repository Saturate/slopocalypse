extends SceneTree
## Builds modules/player/scenes/player_body.tscn: a soldier with realistic
## proportions as one skinned mesh on a Skeleton3D, with an AnimationPlayer of clips (idle,
## walk, run, crouch, slide, fall) and an AnimationTree that blends them. Bones use
## humanoid names (Hips, Spine, Chest, Shoulders, Head, UpperArm_R ...) so a rigged model
## from the art teammate can replace this. Feet at the origin, facing -Z, 1.8 m tall.
##
## Real proportions, not cartoon: a head about an eighth of the height, long legs, a torso no
## wider than the shoulders. The shapes are swept along the bones (BodyParts, #705). Gear
## (chest rig, pouches, knee pads) carries the soldier read; armour is worn over it.
##
## Clips are generated from pose functions sampled over the cycle; grounded clips solve
## the hip height per key so the lower boot sole touches the ground.

const OUT := "res://modules/player/scenes/player_body.tscn"
const PLAYER_DATA := "res://modules/player/data/player.json"
const AIM_SCRIPT := "res://modules/player/scripts/body_aim_modifier.gd"
const HAND_IK_SCRIPT := "res://modules/player/scripts/hand_ik_modifier.gd"

## Muted, real-world kit colours.
const SHIRT := Color(0.3, 0.32, 0.25)
const TROUSERS := Color(0.31, 0.33, 0.27)
const VEST := Color(0.4, 0.37, 0.28)
const POUCH := Color(0.35, 0.32, 0.24)
const STRAP := Color(0.13, 0.13, 0.12)
const SKIN := Color(0.7, 0.54, 0.43)
const HAIR := Color(0.2, 0.14, 0.1)
const CAP := Color(0.2, 0.21, 0.22)
const GLOVE := Color(0.14, 0.13, 0.12)
const BOOT := Color(0.21, 0.17, 0.13)
const SOLE := Color(0.09, 0.09, 0.09)
const PAD := Color(0.2, 0.21, 0.18)
## Which of the seeded faces the body every soldier and player wears has.
const FACE := 3

const HIPS_HEIGHT := 1.0
## Leg chain: hip joint below the Hips bone, thigh length, knee to boot sole.
const HIP_JOINT := 0.07
const THIGH := 0.43
const SHIN := 0.5
## Travel per full walk cycle (two steps), so the feet do not skate at the matching speed.
const WALK_STRIDE := 2.6
const RUN_STRIDE := 3.6
const CROUCH_STRIDE := 1.6
const KEYS_PER_CYCLE := 16
## The climb clip's length, seconds; the animator seeks it rather than playing it.
const CLIMB_CYCLE := 1.0

## Rifle hold, in chest space. The rifle sits right of centre with its stock in the right
## shoulder; the hands go where the rifle mesh has its pistol grip and handguard, and the
## elbows are solved from the arm lengths, pointing down and out.
const RIFLE_AT := Vector3(0.12, 0.13, -0.34)
const GRIP := RIFLE_AT + Vector3(0.0, -0.085, 0.12)
const FORE := RIFLE_AT + Vector3(-0.035, -0.005, -0.2)
const R_SHOULDER := Vector3(0.2, 0.17, 0)
# Pushed forward: the support shoulder reaches toward the handguard when shooting.
const L_SHOULDER := Vector3(-0.2, 0.17, -0.03)
const UPPER_ARM := 0.31
const FOREARM := 0.31
## The armband (#447, #595): a strip round the middle of the upper arm, in bone space along
## the arm, standing about 2 cm proud of the sleeve so it reads as cloth up close. A person
## is about 25 pixels tall at 30 m; this is the smallest band whose colour still shows there
## by day (2 to 3 pixels in a blind review of the armbands capture), so slimmer loses it.
## Starts clear of the shoulder cap so the two do not merge into one block.
## How far an ankle bends, degrees.
const TOES_DOWN := -30.0
const TOES_UP := 48.0
## How far the ball of the foot is ahead of the ankle, and the heel behind it.
const BALL := 0.13
const HEEL := 0.07
const BAND_FROM := 0.08
const BAND_TO := 0.23
const BAND_WIDTH := 0.14
const R_ELBOW_POLE := Vector3(1.0, -1.0, 0.3)
const L_ELBOW_POLE := Vector3(-0.6, -1.0, 0.0)

var _skel: Skeleton3D
var _cloth: StandardMaterial3D


func _initialize() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PLAYER_DATA))
	var root := Node3D.new()
	root.name = "PlayerBody"
	_skel = Skeleton3D.new()
	_skel.name = "Skeleton"
	root.add_child(_skel)
	_build_bones()
	_build_mesh()

	var attachment := BoneAttachment3D.new()
	attachment.name = "WeaponAttachment"
	attachment.bone_name = "Shoulders"
	_skel.add_child(attachment)
	# Where the weapons module mounts the third-person rifle: grip in the right hand.
	var socket := Marker3D.new()
	socket.name = "WeaponSocket"
	# The attachment follows the Shoulders bone, so convert from chest space.
	socket.position = RIFLE_AT - Vector3(0, R_SHOULDER.y, 0)
	attachment.add_child(socket)

	# After the animation: tilts spine, chest and head toward the aim.
	var aim := SkeletonModifier3D.new()
	aim.name = "Aim"
	aim.set_script(load(AIM_SCRIPT))
	_skel.add_child(aim)
	# Then the hands reach for the held gun's grip points.
	var hand_ik := SkeletonModifier3D.new()
	hand_ik.name = "HandIK"
	hand_ik.set_script(load(HAND_IK_SCRIPT))
	_skel.add_child(hand_ik)

	var anims := AnimationPlayer.new()
	anims.name = "AnimationPlayer"
	anims.add_animation_library(&"", _build_clips(data))
	root.add_child(anims)
	var tree := AnimationTree.new()
	tree.name = "AnimationTree"
	tree.anim_player = NodePath("../AnimationPlayer")
	tree.tree_root = _build_tree(data)
	root.add_child(tree)

	var result := SceneBuilder.pack_and_save(root, OUT)
	root.free()
	if result.error != OK:
		push_error(result.message)
		quit(1)
		return
	quit(0)


func _build_bones() -> void:
	_bone("Hips", "", _at(Vector3(0, HIPS_HEIGHT, 0)))
	_bone("Spine", "Hips", _at(Vector3(0, 0.1, 0)))
	_bone("Chest", "Spine", _at(Vector3(0, 0.2, 0)))
	# At the top of the neck, so the head nods about the right point.
	_bone("Head", "Chest", _at(Vector3(0, 0.27, 0)))
	# The arms and rifle hang from the shoulder line, so aiming pitches them as one piece
	# around the shoulders instead of bending the whole back.
	_bone("Shoulders", "Chest", _at(Vector3(0, R_SHOULDER.y, 0)))
	# Arm bones point along their limbs (+Y down the bone, as in Blender), resting in the
	# rifle hold so the clips leave the arms alone and the aim moves them with the chest.
	var chest := _skel.get_bone_global_rest(_skel.find_bone("Chest"))
	for arm in [["R", R_SHOULDER, GRIP, R_ELBOW_POLE], ["L", L_SHOULDER, FORE, L_ELBOW_POLE]]:
		var side: String = arm[0]
		var shoulder: Vector3 = chest * (arm[1] as Vector3)
		var hand: Vector3 = chest * (arm[2] as Vector3)
		var elbow := _elbow(shoulder, hand, arm[3])
		_bone_global("UpperArm_" + side, "Shoulders", Transform3D(_along(elbow - shoulder), shoulder))
		_bone_global("LowerArm_" + side, "UpperArm_" + side, Transform3D(_along(hand - elbow), elbow))
		_bone_global("Hand_" + side, "LowerArm_" + side, Transform3D(_along(hand - elbow), hand))
	for side in [["L", -1.0], ["R", 1.0]]:
		_bone("UpperLeg_" + side[0], "Hips", _at(Vector3(side[1] * 0.1, -HIP_JOINT, 0)))
		_bone("LowerLeg_" + side[0], "UpperLeg_" + side[0], _at(Vector3(0, -THIGH, 0)))
		_bone("Foot_" + side[0], "LowerLeg_" + side[0], _at(Vector3(0, -BodyParts.ANKLE, 0)))


func _build_mesh() -> void:
	var parts := BodyParts.on(_skel)
	var shape := parts.shape
	parts.seat(TROUSERS, 1.0, 0.003)
	parts.trunk(SHIRT, 1.0, 1.0, 0.007, 0.035)
	parts.collar(SHIRT.darkened(0.1), Vector2(0.067, 0.064), 0.195, 0.248)
	parts.neck(SKIN)
	_kit(parts)
	parts.head(SKIN, HAIR, FACE)
	parts.shell(BodyParts.bare(HAIR), 0.006, 0.0012)
	# A knit cap, close enough to the head to sit inside any helmet worn over it (WornArmour).
	parts.shell(CAP, 0.0105, 0.0004, 0.0, 0.142)
	parts.shell(CAP.darkened(0.2), 0.0145, 0.0006, 0.0, 0.14, 0.166)
	for side: String in ["L", "R"]:
		parts.leg(side, TROUSERS, 1.0, 0.007, -0.345)
		parts.shoe(side, BOOT, SOLE, 0.085, STRAP)
		var out := -1.0 if side == "L" else 1.0
		shape.pad("UpperLeg_" + side, Vector3(0.034, 0.13, 0.1), 0.012, Vector3(out * 0.078, -0.2, 0.0), TROUSERS.darkened(0.08))
		shape.pad("UpperLeg_" + side, Vector3(0.038, 0.035, 0.106), 0.01, Vector3(out * 0.079, -0.145, 0.0), TROUSERS.darkened(0.14))
		# A knee pad: a shell with a ridge, and the strap that holds it.
		shape.ball("LowerLeg_" + side, Vector3(0.05, 0.068, 0.028), Vector3(0, 0.0, -0.058), PAD, 14, 8)
		shape.ball("LowerLeg_" + side, Vector3(0.03, 0.046, 0.022), Vector3(0, 0.0, -0.072), PAD.lightened(0.06), 12, 6)
		parts.band("LowerLeg_" + side, STRAP, Vector2(0.064, 0.07), -0.045, 0.02, 2.0, 18)
	var body := shape.mesh(_material()).get_mesh()

	# The arms are their own mesh: in first person the player sees their own arms holding
	# the rifle while the rest of the body only casts a shadow.
	shape.clear()
	for side: String in ["R", "L"]:
		parts.sleeve(side, SHIRT, 1.0, 0.006)
	# The right hand closes round the pistol grip, the left lies under the handguard.
	parts.hand("R", BodyParts.bare(GLOVE), Vector3.LEFT, Vector3.BACK, 0.85, 0.022)
	parts.hand("L", BodyParts.bare(GLOVE), Vector3.BACK, Vector3.LEFT, 0.6, 0.02)
	var arms := shape.mesh(_material()).get_mesh()

	# The armband is its own mesh so a uniform's tint leaves it alone, and each body colours
	# it by side (Armband).
	shape.clear()
	for side: String in ["R", "L"]:
		shape.sweep([
			BodyShape.Ring.new("UpperArm_" + side, Vector3(0, BAND_FROM, 0), Vector2.ONE * (BAND_WIDTH / 2.0 - 0.005), Color.WHITE),
			BodyShape.Ring.new("UpperArm_" + side, Vector3(0, BAND_FROM + 0.004, 0), Vector2.ONE * BAND_WIDTH / 2.0, Color.WHITE),
			BodyShape.Ring.new("UpperArm_" + side, Vector3(0, BAND_TO - 0.004, 0), Vector2.ONE * BAND_WIDTH / 2.0, Color.WHITE),
			BodyShape.Ring.new("UpperArm_" + side, Vector3(0, BAND_TO, 0), Vector2.ONE * (BAND_WIDTH / 2.0 - 0.005), Color.WHITE),
		] as Array[BodyShape.Ring], 18)
	var band := shape.mesh(_material()).get_mesh()

	var skin := _skel.create_skin_from_rest_transforms()
	for part: Array in [["Mesh", body], ["Arms", arms], ["Band", band]]:
		var inst := MeshInstance3D.new()
		inst.name = part[0]
		inst.mesh = part[1]
		inst.skin = skin
		inst.skeleton = NodePath("..")
		_skel.add_child(inst)


## A bare chest rig over the shirt: straps and pouches. Vests are worn on top (WornArmour), so
## nothing here may look like one.
func _kit(parts: BodyParts) -> void:
	var shape := parts.shape
	parts.band("Hips", STRAP, Vector2(0.17, 0.115), 0.052, 0.042)
	shape.pad("Hips", Vector3(0.05, 0.036, 0.014), 0.004, Vector3(0, 0.052, -0.117), STRAP.lightened(0.12))
	for side: float in [-1.0, 1.0]:
		shape.pad("Hips", Vector3(0.05, 0.1, 0.085), 0.012, Vector3(side * 0.178, 0.02, -0.02), POUCH)
		shape.pad("Hips", Vector3(0.056, 0.03, 0.092), 0.01, Vector3(side * 0.178, 0.062, -0.02), POUCH.darkened(0.12))
		parts.strap(side * 0.098, 0.022, 1.21, 1.21, STRAP, 0.008)
	parts.band("Chest", VEST, Vector2(0.18, 0.1205), -0.07, 0.048)
	for x: float in [-0.088, 0.0, 0.088]:
		shape.pad("Chest", Vector3(0.079, 0.135, 0.055), 0.012, Vector3(x, -0.075, -0.142), POUCH)
		shape.pad("Chest", Vector3(0.083, 0.045, 0.061), 0.012, Vector3(x, -0.018, -0.143), POUCH.darkened(0.1))
		shape.pad("Chest", Vector3(0.018, 0.04, 0.008), 0.003, Vector3(x, -0.04, -0.176), STRAP)


func _material() -> StandardMaterial3D:
	if _cloth == null:
		_cloth = LowPoly.material(0.85)
		StencilMarks.mark(_cloth, StencilMarks.PERSON)
	return _cloth


# --- Clips -------------------------------------------------------------------------------

func _build_clips(data: Dictionary) -> AnimationLibrary:
	var lib := AnimationLibrary.new()
	lib.add_animation(&"idle", _clip(2.4, _idle, true))
	lib.add_animation(&"walk", _clip(WALK_STRIDE / float(data["walk_speed"]), _stride.bind(30.0, 8.0, 42.0, -6.0, 5.0), true))
	lib.add_animation(&"run", _clip(RUN_STRIDE / float(data["sprint_speed"]), _stride.bind(48.0, 15.0, 95.0, -36.0, 8.0, -35.0), true))
	lib.add_animation(&"crouch_idle", _clip(2.4, _crouch_idle, true))
	lib.add_animation(&"crouch_walk", _clip(CROUCH_STRIDE / float(data["crouch_speed"]), _crouch_walk, true))
	lib.add_animation(&"slide", _clip(1.0, _slide, true))
	lib.add_animation(&"fall", _clip(1.0, _fall, false))
	# One cycle per CLIMB_CYCLE seconds of clip; the animator seeks it by how far the body has
	# climbed, so its pace follows the climb and it holds still when the climber does.
	lib.add_animation(&"climb", _clip(CLIMB_CYCLE, _climb, true))
	return lib


## Pose at cycle phase `p` (0..1): bone -> Euler degrees on top of the rest pose. Positive
## X swings a leg forward (-Z) and tips the spine back; knees bend with negative X.
func _idle(p: float) -> Dictionary:
	var breathe := sin(TAU * p)
	return {"Spine": Vector3(-2, 0, 0), "Chest": Vector3(1.5 * breathe, 0, 0), "Head": Vector3(-0.8 * breathe, 0, 0),
		"UpperLeg_L": Vector3(8, 0, -7), "LowerLeg_L": Vector3(-10, 0, 0), "UpperLeg_R": Vector3(-6, 0, 6), "LowerLeg_R": Vector3(-6, 0, 0)}


## `carry` tips the rifle down from level: 0 while walking, a low-ready carry when sprinting.
func _stride(p: float, swing: float, knee_stance: float, knee_swing: float, lean: float, twist: float, carry: float = 0.0) -> Dictionary:
	var pose := {"Spine": Vector3(lean, 0, 0), "carry": carry}
	for side in [["L", 0.0], ["R", 0.5]]:
		var q := TAU * (p + float(side[1]))
		# Front at q = 0, back at q = PI: stance first (knee nearly straight), then the swing
		# forward with the knee folded to clear the ground.
		pose["UpperLeg_" + side[0]] = Vector3(swing * cos(q), 0, 0)
		var lifted := maxf(0.0, -sin(q))
		pose["LowerLeg_" + side[0]] = Vector3(-(knee_stance + knee_swing * lifted), 0, 0)
		pose["Foot_" + side[0]] = Vector3(lerpf(_flat_foot(pose, side[0], 0.7), -6.0, lifted), 0, 0)
	# Hips turn with the forward leg, the chest turns back against them.
	var hips_twist := twist * cos(TAU * p)
	pose["Hips"] = Vector3(0, -hips_twist, 0)
	# Sprinting folds the chest forward too, so the lean reads from the side.
	pose["Chest"] = Vector3(minf(lean + 6.0, 0.0) * 0.4, hips_twist * 1.4, 0)
	pose["Head"] = Vector3(-lean * 0.6, -hips_twist * 0.4, 0)
	return pose


func _crouch_idle(p: float) -> Dictionary:
	var breathe := sin(TAU * p)
	return {"Spine": Vector3(-28, 0, 0), "Chest": Vector3(-10 + breathe, 0, 0), "Head": Vector3(32, 0, 0),
		"UpperLeg_L": Vector3(72, 0, -6), "LowerLeg_L": Vector3(-112, 0, 0), "UpperLeg_R": Vector3(50, 0, 6), "LowerLeg_R": Vector3(-105, 0, 0)}


func _crouch_walk(p: float) -> Dictionary:
	var pose := {"Spine": Vector3(-28, 0, 0), "Chest": Vector3(-10, 0, 0), "Head": Vector3(32, 0, 0)}
	for side in [["L", 0.0], ["R", 0.5]]:
		var q := TAU * (p + float(side[1]))
		pose["UpperLeg_" + side[0]] = Vector3(58 + 20 * cos(q), 0, 0)
		var lifted := maxf(0.0, -sin(q))
		pose["LowerLeg_" + side[0]] = Vector3(-(95 + 25 * lifted), 0, 0)
		pose["Foot_" + side[0]] = Vector3(_flat_foot(pose, side[0], 1.0 - 0.4 * lifted), 0, 0)
	return pose


func _slide(_p: float) -> Dictionary:
	# Leading leg out straight, the other folded under, leaning back into the slide.
	return {"Spine": Vector3(28, 0, 0), "Chest": Vector3(8, 0, 0), "Head": Vector3(-30, 0, 0),
		"Foot_L": Vector3(-12, 0, 0),
		"UpperLeg_L": Vector3(70, 0, 0), "LowerLeg_L": Vector3(-5, 0, 0), "UpperLeg_R": Vector3(30, 0, 10), "LowerLeg_R": Vector3(-125, 0, 0)}


func _climb(p: float) -> Dictionary:
	# Facing the rungs, leaning in a little, each knee lifting to the next rung in turn; the
	# left foot is highest at p = 0, the right half a cycle later. Hips held where they are
	# (the feet are on rungs, not on the ground).
	var pose := {"Spine": Vector3(-6, 0, 0), "Chest": Vector3(-4, 0, 0), "Head": Vector3(14, 0, 0), "airborne": true}
	for side in [["L", 0.0, -4.0], ["R", 0.5, 4.0]]:
		var lift := 0.5 + 0.5 * cos(TAU * (p + float(side[1])))
		pose["UpperLeg_" + side[0]] = Vector3(12 + 58 * lift, 0, float(side[2]))
		pose["LowerLeg_" + side[0]] = Vector3(-(18 + 82 * lift), 0, 0)
	return pose


func _fall(_p: float) -> Dictionary:
	# Knees pulled up, feet off the ground: in the air, not mid-stride.
	return {"Spine": Vector3(-10, 0, 0), "Head": Vector3(10, 0, 0), "airborne": true,
		"Foot_L": Vector3(-18, 0, 0), "Foot_R": Vector3(-25, 0, 0),
		"UpperLeg_L": Vector3(118, 0, -8), "LowerLeg_L": Vector3(-115, 0, 0), "UpperLeg_R": Vector3(95, 0, 8), "LowerLeg_R": Vector3(-100, 0, 0)}


## Samples `pose` over one cycle into rotation keys, plus a Hips position track. Every clip
## keys the same bones so blends never fall back to rest halfway.
func _clip(length: float, pose: Callable, loop: bool) -> Animation:
	var anim := Animation.new()
	anim.length = length
	anim.loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE
	var bones := ["Hips", "Spine", "Chest", "Shoulders", "Head", "UpperLeg_L", "LowerLeg_L", "Foot_L", "UpperLeg_R", "LowerLeg_R", "Foot_R"]
	var rot_tracks := {}
	for bone: String in bones:
		var t := anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(t, NodePath("Skeleton:" + bone))
		rot_tracks[bone] = t
	var pos_track := anim.add_track(Animation.TYPE_POSITION_3D)
	anim.track_set_path(pos_track, NodePath("Skeleton:Hips"))
	var keys := KEYS_PER_CYCLE if loop else 1
	for k in keys + 1:
		var p := float(k) / float(keys)
		var time := p * length
		var at: Dictionary = pose.call(fmod(p, 1.0))
		# Shoulders undo the torso's pitch so the rifle stays level (on the aim) whatever
		# the legs and back do, then tip by the clip's carry angle.
		for side: String in ["L", "R"]:
			if not at.has("Foot_" + side):
				at["Foot_" + side] = Vector3(_flat_foot(at, side, 1.0), 0, 0)
		var torso := (at.get("Spine", Vector3.ZERO) as Vector3).x + (at.get("Chest", Vector3.ZERO) as Vector3).x
		at["Shoulders"] = Vector3(-torso + float(at.get("carry", 0.0)), 0, 0)
		for bone: String in bones:
			var euler: Vector3 = at.get(bone, Vector3.ZERO)
			var rest := _skel.get_bone_rest(_skel.find_bone(bone))
			var rot := rest.basis.get_rotation_quaternion() * Quaternion.from_euler(euler * (PI / 180.0))
			anim.rotation_track_insert_key(rot_tracks[bone], time, rot)
		var hips_y := HIPS_HEIGHT if at.get("airborne", false) else _grounded_hips(at)
		anim.position_track_insert_key(pos_track, time, Vector3(0, hips_y, 0))
	return anim


## The ankle's pitch that lays the foot flat, or `share` of the way there, as far as one bends.
func _flat_foot(pose: Dictionary, side: String, share: float) -> float:
	var shin := (pose.get("UpperLeg_" + side, Vector3.ZERO) as Vector3).x + (pose.get("LowerLeg_" + side, Vector3.ZERO) as Vector3).x
	return clampf(-shin * share, TOES_DOWN, TOES_UP)


## Hips height that puts the lower boot sole on the ground for this pose.
func _grounded_hips(pose: Dictionary) -> float:
	var drop := 0.0
	for side in ["L", "R"]:
		var thigh := deg_to_rad((pose.get("UpperLeg_" + side, Vector3.ZERO) as Vector3).x)
		var shin := thigh + deg_to_rad((pose.get("LowerLeg_" + side, Vector3.ZERO) as Vector3).x)
		var foot := shin + deg_to_rad((pose.get("Foot_" + side, Vector3.ZERO) as Vector3).x)
		var under := (SHIN - BodyParts.ANKLE) * cos(foot) + maxf(-BALL * sin(foot), HEEL * sin(foot))
		drop = maxf(drop, HIP_JOINT + THIGH * cos(thigh) + BodyParts.ANKLE * cos(shin) + under)
	return drop


# --- Blend tree --------------------------------------------------------------------------

## loco (idle/walk/run by speed) -> crouch blend -> air blend -> slide blend -> climb blend
## -> output. The climb pose sits behind a seek node: the animator sets its phase.
## The animator drives the blend parameters from the player's synced state.
func _build_tree(data: Dictionary) -> AnimationNodeBlendTree:
	var tree := AnimationNodeBlendTree.new()
	var loco := AnimationNodeBlendSpace1D.new()
	loco.min_space = 0.0
	loco.max_space = float(data["sprint_speed"])
	loco.add_blend_point(_play(&"idle"), 0.0)
	loco.add_blend_point(_play(&"walk"), float(data["walk_speed"]))
	loco.add_blend_point(_play(&"run"), float(data["sprint_speed"]))
	tree.add_node(&"loco", loco, Vector2(0, 0))
	var crouch_loco := AnimationNodeBlendSpace1D.new()
	crouch_loco.min_space = 0.0
	crouch_loco.max_space = float(data["crouch_speed"])
	crouch_loco.add_blend_point(_play(&"crouch_idle"), 0.0)
	crouch_loco.add_blend_point(_play(&"crouch_walk"), float(data["crouch_speed"]))
	tree.add_node(&"crouch_loco", crouch_loco, Vector2(0, 200))
	tree.add_node(&"fall", _play(&"fall"), Vector2(200, 300))
	tree.add_node(&"slide_pose", _play(&"slide"), Vector2(400, 300))
	tree.add_node(&"climb_pose", _play(&"climb"), Vector2(600, 300))
	tree.add_node(&"climb_seek", AnimationNodeTimeSeek.new(), Vector2(700, 300))
	tree.connect_node(&"climb_seek", 0, &"climb_pose")
	for blend in [[&"crouch", Vector2(200, 100)], [&"air", Vector2(400, 100)], [&"slide", Vector2(600, 100)], [&"climb", Vector2(800, 100)]]:
		tree.add_node(blend[0], AnimationNodeBlend2.new(), blend[1])
	tree.connect_node(&"crouch", 0, &"loco")
	tree.connect_node(&"crouch", 1, &"crouch_loco")
	tree.connect_node(&"air", 0, &"crouch")
	tree.connect_node(&"air", 1, &"fall")
	tree.connect_node(&"slide", 0, &"air")
	tree.connect_node(&"slide", 1, &"slide_pose")
	tree.connect_node(&"climb", 0, &"slide")
	tree.connect_node(&"climb", 1, &"climb_seek")
	tree.connect_node(&"output", 0, &"climb")
	return tree


func _play(clip: StringName) -> AnimationNodeAnimation:
	var node := AnimationNodeAnimation.new()
	node.animation = clip
	return node


# --- Helpers -----------------------------------------------------------------------------

func _at(pos: Vector3) -> Transform3D:
	return Transform3D(Basis.IDENTITY, pos)


func _bone(bone_name: String, parent: String, local_rest: Transform3D) -> void:
	var i := _skel.add_bone(bone_name)
	if not parent.is_empty():
		_skel.set_bone_parent(i, _skel.find_bone(parent))
	_skel.set_bone_rest(i, local_rest)
	_skel.reset_bone_pose(i)


func _bone_global(bone_name: String, parent: String, global_rest: Transform3D) -> void:
	var parent_global := _skel.get_bone_global_rest(_skel.find_bone(parent))
	_bone(bone_name, parent, parent_global.affine_inverse() * global_rest)


## Two-bone IK: where the elbow goes for a hand at `hand`, bending toward `pole`.
func _elbow(shoulder: Vector3, hand: Vector3, pole: Vector3) -> Vector3:
	var to_hand := hand - shoulder
	var reach := minf(to_hand.length(), UPPER_ARM + FOREARM - 0.001)
	var axis := to_hand.normalized()
	# Distance along the shoulder-hand line to the elbow's foot, and its height off it.
	var along := (UPPER_ARM * UPPER_ARM - FOREARM * FOREARM + reach * reach) / (2.0 * reach)
	var lift := sqrt(maxf(UPPER_ARM * UPPER_ARM - along * along, 0.0))
	var bend := (pole - axis * pole.dot(axis)).normalized()
	return shoulder + axis * along + bend * lift


## A basis whose +Y points along `dir`.
func _along(dir: Vector3) -> Basis:
	var d := dir.normalized()
	var up := Vector3.UP if absf(d.y) < 0.95 else Vector3.FORWARD
	return Basis.looking_at(d, up) * Basis(Vector3.RIGHT, -PI / 2.0)
