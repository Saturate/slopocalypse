class_name HeadHitbox
extends RefCounted
## Where a body's head is, for headshots (#596). The server never animates bodies, so it
## places a box the size of the ragdoll's head (`ragdoll.json` bones.Head) where the animated
## skeleton draws the head, from what it does know: crouching (or sliding), the lean, the
## look pitch and aiming. `player.json` `head_hit` holds the drawn head's middle standing and
## crouched (from the clips), and how the aim modifier swings it: the lean rolls it sideways
## about a point `lean_radius` below it by `lean_body_degrees`, the pitch tips it back and forth
## about a point `pitch_radius` below by `pitch_share` of the pitch (someone crawling has their
## neck behind the head: `crawl_neck` from it), aiming shifts it onto the stock by `aim_offset`. A test poses the real body and checks the box stays on the drawn head.

## Bodies with a head to hit: every PlayerController (players, soldiers, civilians).
const GROUP := &"heads"
const PLAYER_CONFIG := "res://modules/player/data/player.json"
const RAGDOLL_CONFIG := "res://modules/player/data/ragdoll.json"
const REQUIRED := {
	"stand_centre": TYPE_ARRAY,
	"crouch_centre": TYPE_ARRAY,
	"crawl_centre": TYPE_ARRAY,
	"crawl_neck": TYPE_ARRAY,
	"aim_offset": TYPE_ARRAY,
	"lean_radius": TYPE_FLOAT,
	"pitch_radius": TYPE_FLOAT,
	"pitch_share": TYPE_FLOAT,
	"margin": TYPE_FLOAT,
	"near": TYPE_FLOAT,
}

static var _cfg: Dictionary = {}
static var _size := Vector3.ZERO
static var _bone_centre := Vector3.ZERO
static var _lean_degrees := 0.0
## Made once and reused: a shot only sets the lane's length and where it lies.


## The head box's middle and turn in the world, for `body` (a PlayerController). Crouching
## and aiming ease in as the drawn body does (PlayerController's `crouch_amount`,
## `aim_amount`); a slide counts as crouched; on a ladder the body ignores the look pitch.
static func transform_of(body: Node3D) -> Transform3D:
	if not _load():
		return Transform3D(Basis.IDENTITY, body.global_position)
	var controller := body as PlayerController
	var crouch := 0.0
	var lean := 0.0
	var pitch := 0.0
	var aim := 0.0
	if controller != null:
		crouch = 1.0 if controller.mode == PlayerController.Mode.SLIDE else controller.crouch_amount()
		lean = controller.lean_amount()
		aim = controller.aim_amount()
		var head := controller.get_node_or_null(^"Head") as Node3D
		pitch = head.rotation.x if head != null and not controller.climbing else 0.0
	var crawling := controller != null and controller.limits.crawling
	var centre := _vec(_cfg["stand_centre"]).lerp(_vec(_cfg["crawl_centre" if crawling else "crouch_centre"]), crouch)
	var neck := Vector3.DOWN * float(_cfg["pitch_radius"])
	if crawling:
		neck = neck.lerp(_vec(_cfg["crawl_neck"]), crouch)
	centre += _vec(_cfg["aim_offset"]) * aim
	# Looking up tips the head back (+Z, the body faces -Z) about the neck.
	var tip := Basis(Vector3.RIGHT, pitch * float(_cfg["pitch_share"]))
	var pivot := centre + neck
	centre = pivot + tip * (centre - pivot)
	# Leaning right (+1) rolls it towards +X.
	var roll := Basis(Vector3.BACK, -lean * deg_to_rad(_lean_degrees))
	pivot = centre + Vector3.DOWN * float(_cfg["lean_radius"])
	centre = pivot + roll * (centre - pivot)
	var tall := controller.body_scale if controller != null else 1.0
	return body.global_transform * Transform3D(roll * tip, centre).scaled(Vector3.ONE * tall)


## The head box's full size (ragdoll.json's head), metres.
static func size() -> Vector3:
	_load()
	return _size


## The head box's middle in the head bone's space (ragdoll.json's head `centre`).
static func bone_centre() -> Vector3:
	_load()
	return _bone_centre


## Whether `point` is on or in `body`'s head, within `head_hit.margin`.
static func contains(body: Node3D, point: Vector3) -> bool:
	if not _load():
		return false
	var local := transform_of(body).affine_inverse() * point
	var half := _size / 2.0 + Vector3.ONE * float(_cfg["margin"])
	return absf(local.x) <= half.x and absf(local.y) <= half.y and absf(local.z) <= half.z


## Where the segment `from`-`to` first enters `body`'s head, as a share of the way (0 to 1),
## or -1 when it misses.
static func entry(body: Node3D, from: Vector3, to: Vector3) -> float:
	if not _load():
		return -1.0
	var inverse := transform_of(body).affine_inverse()
	var a := inverse * from
	var d := inverse * to - a
	var half := _size / 2.0
	var near := 0.0
	var far := 1.0
	for axis in 3:
		if absf(d[axis]) < 0.000001:
			if absf(a[axis]) > half[axis]:
				return -1.0
			continue
		var t1 := (-half[axis] - a[axis]) / d[axis]
		var t2 := (half[axis] - a[axis]) / d[axis]
		near = maxf(near, minf(t1, t2))
		far = minf(far, maxf(t1, t2))
		if near > far:
			return -1.0
	return near


## Whether `body` is someone whose head can be hit: in the world, alive and not parked
## (someone in a car stays where they got in, hidden and switched off).
static func hittable(body: Node3D) -> bool:
	return body.is_inside_tree() and body.is_in_group(GROUP) and not body.get_meta(&"dead", false) \
		and body.process_mode != Node.PROCESS_MODE_DISABLED and body.is_visible_in_tree()


## Whether `point`, where a shot met `body`'s capsule, is level with its head (not below its
## chin): only then can the round go on through the capsule into the head.
static func at_head_level(body: Node3D, point: Vector3) -> bool:
	if not _load():
		return false
	var local := transform_of(body).affine_inverse() * point
	return local.y >= -_size.y / 2.0 - float(_cfg["margin"])


## How far a round may go on through `body`'s capsule to reach its head: the capsule's width.
static func capsule_depth(body: Node3D) -> float:
	var controller := body as PlayerController
	if controller == null or not controller.config.has("radius"):
		return 0.0
	return float(controller.config["radius"]) * 2.0


static func _load() -> bool:
	if not _cfg.is_empty():
		return true
	var player: Variant = Data.load_json(PLAYER_CONFIG)
	var ragdoll: Variant = Data.load_json(RAGDOLL_CONFIG)
	if not player is Dictionary or not ragdoll is Dictionary:
		return false
	var cfg: Variant = (player as Dictionary).get("head_hit")
	if not cfg is Dictionary or not Data.require(PLAYER_CONFIG, cfg, REQUIRED):
		return false
	var head: Variant = ((ragdoll as Dictionary).get("bones", {}) as Dictionary).get("Head")
	if not head is Dictionary or not Data.require(RAGDOLL_CONFIG, head, {"size": TYPE_ARRAY, "centre": TYPE_ARRAY}):
		return false
	_size = _vec((head as Dictionary)["size"])
	_bone_centre = _vec((head as Dictionary)["centre"])
	_lean_degrees = float((player as Dictionary).get("lean_body_degrees", 0.0))
	_cfg = cfg
	return true


static func _vec(values: Variant) -> Vector3:
	var a: Array = values
	return Vector3(float(a[0]), float(a[1]), float(a[2]))
