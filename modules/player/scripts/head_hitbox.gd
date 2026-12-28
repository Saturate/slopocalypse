class_name HeadHitbox
extends RefCounted
## Where a body's head is, for headshots (#596). The server never animates bodies, so it
## places a box the size of the ragdoll's head (`ragdoll.json` bones.Head) where the animated
## skeleton draws the head, from what it does know: crouching (or sliding), the lean, the
## look pitch and aiming. `player.json` `head_hit` holds the drawn head's middle standing and
## crouched (from the clips), and how the aim modifier swings it: the lean rolls it sideways
## about a point `lean_radius` below it by `lean_body_degrees`, the pitch tips it back and forth
## about a point `pitch_radius` below by `pitch_share` of the pitch, aiming shifts it onto the
## stock by `aim_offset`. A test poses the real body and checks the box stays on the drawn head.

## Bodies with a head to hit: every PlayerController (players, soldiers, civilians).
const GROUP := &"heads"
const PLAYER_CONFIG := "res://modules/player/data/player.json"
const RAGDOLL_CONFIG := "res://modules/player/data/ragdoll.json"
const REQUIRED := {
	"stand_centre": TYPE_ARRAY,
	"crouch_centre": TYPE_ARRAY,
	"crawl_centre": TYPE_ARRAY,
	"aim_offset": TYPE_ARRAY,
	"lean_radius": TYPE_FLOAT,
	"pitch_radius": TYPE_FLOAT,
	"pitch_share": TYPE_FLOAT,
	"margin": TYPE_FLOAT,
	"near": TYPE_FLOAT,
	"max_bodies": TYPE_FLOAT,
}

static var _cfg: Dictionary = {}
static var _size := Vector3.ZERO
static var _bone_centre := Vector3.ZERO
static var _lean_degrees := 0.0
## Made once and reused: a shot only sets the lane's length and where it lies.
static var _lane := CapsuleShape3D.new()
static var _query := PhysicsShapeQueryParameters3D.new()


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
	var low := "crawl_centre" if controller != null and controller.limits.crawling else "crouch_centre"
	var centre := _vec(_cfg["stand_centre"]).lerp(_vec(_cfg[low]), crouch)
	centre += _vec(_cfg["aim_offset"]) * aim
	# Looking up tips the head back (+Z, the body faces -Z) about a point below it.
	var tip := Basis(Vector3.RIGHT, pitch * float(_cfg["pitch_share"]))
	var pivot := centre + Vector3.DOWN * float(_cfg["pitch_radius"])
	centre = pivot + tip * (centre - pivot)
	# Leaning right (+1) rolls it towards +X.
	var roll := Basis(Vector3.BACK, -lean * deg_to_rad(_lean_degrees))
	pivot = centre + Vector3.DOWN * float(_cfg["lean_radius"])
	centre = pivot + roll * (centre - pivot)
	return body.global_transform * Transform3D(roll * tip, centre)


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


## The first head the segment `from`-`to` passes through, skipping `skip`: {"body", "share"}
## (share of the way along), or {} for none; bodies `ignore` (optional) answers true for are
## passed by. The physics engine picks the people within
## `head_hit.near` of the segment (PhysicsLayers.BODIES), so a shot costs the same however
## many people the world holds.
static func first_on(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, skip: Array[Node], ignore := Callable()) -> Dictionary:
	if not _load() or from.is_equal_approx(to):
		return {}
	var reach := float(_cfg["near"])
	_lane.radius = reach
	_lane.height = from.distance_to(to) + reach * 2.0
	_query.shape = _lane
	# A capsule runs along its Y axis.
	_query.transform = Transform3D(_basis_along(to - from), from.lerp(to, 0.5))
	_query.collision_mask = PhysicsLayers.BODIES
	var exclude: Array[RID] = []
	for node in skip:
		if node is CollisionObject3D:
			exclude.append((node as CollisionObject3D).get_rid())
	_query.exclude = exclude
	var query := _query
	var best := {}
	var best_share := INF
	for found: Dictionary in space.intersect_shape(query, int(_cfg["max_bodies"])):
		var body := found.get("collider") as Node3D
		if body == null or body in skip or not hittable(body) or (ignore.is_valid() and bool(ignore.call(body))):
			continue
		var share := entry(body, from, to)
		if share >= 0.0 and share < best_share:
			best_share = share
			best = {"body": body, "share": share}
	return best


## How far a round may go on through `body`'s capsule to reach its head: the capsule's width.
static func capsule_depth(body: Node3D) -> float:
	var controller := body as PlayerController
	if controller == null or not controller.config.has("radius"):
		return 0.0
	return float(controller.config["radius"]) * 2.0


static func _basis_along(way: Vector3) -> Basis:
	var y := way.normalized()
	var x := y.cross(Vector3.UP if absf(y.y) < 0.99 else Vector3.RIGHT).normalized()
	return Basis(x, y, x.cross(y))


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
