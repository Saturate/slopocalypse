class_name BodyZones
extends RefCounted
## Which part of a body a shot lands on (player module's body_zones.json): the head by its own box
## (HeadHitbox), the rest from where the shot's line passes the middle of the body. Bodies
## collide as one capsule, so the point where a shot meets it says little about left and right.

const CONFIG := "res://modules/player/data/body_zones.json"
const REQUIRED := {"stomach": TYPE_FLOAT, "chest": TYPE_FLOAT, "arms": TYPE_FLOAT, "torso_half_width": TYPE_FLOAT}

const HEAD := &"head"
const CHEST := &"chest"
const STOMACH := &"stomach"
const LEFT_ARM := &"left_arm"
const RIGHT_ARM := &"right_arm"
const LEFT_LEG := &"left_leg"
const RIGHT_LEG := &"right_leg"


## The part a shot from `from` that met `body` at `point` lands on.
static func part_of(body: Node3D, from: Vector3, point: Vector3, headshot: bool) -> StringName:
	if headshot:
		return HEAD
	var data: Variant = Data.load_json(CONFIG)
	if not (data is Dictionary and Data.require(CONFIG, data, REQUIRED)):
		return CHEST
	var inverse := body.global_transform.affine_inverse()
	return part_at(nearest_to_axis(inverse * from, inverse * point), _height_of(body), data)


## Where the line through `from` and `point` (in the body's space) comes closest to the upright
## line through its middle; `point` itself when the shot comes straight down.
static func nearest_to_axis(from: Vector3, point: Vector3) -> Vector3:
	var way := point - from
	var flat := Vector2(way.x, way.z)
	if flat.length() < 0.05 * way.length() or way.is_zero_approx():
		return point
	return from + way * (-Vector2(from.x, from.z).dot(flat) / flat.length_squared())


## The part at `at` in the space of a body `tall` metres high that faces -Z.
static func part_at(at: Vector3, tall: float, zones: Dictionary) -> StringName:
	var share := at.y / maxf(tall, 0.1)
	var right := at.x > 0.0
	if share >= float(zones["arms"]) and absf(at.x) > float(zones["torso_half_width"]):
		return RIGHT_ARM if right else LEFT_ARM
	if share >= float(zones["chest"]):
		return CHEST
	if share >= float(zones["stomach"]):
		return STOMACH
	return RIGHT_LEG if right else LEFT_LEG


## The middle of `part` in the world, for how far a blast is from it.
static func middle_of(body: Node3D, part: StringName) -> Vector3:
	var data: Variant = Data.load_json(CONFIG)
	var middle: Array = ((data as Dictionary).get("middles", {}) as Dictionary).get(String(part), [0.0, 0.5]) if data is Dictionary else [0.0, 0.5]
	return body.global_transform * Vector3(float(middle[0]), float(middle[1]) * _height_of(body), 0.0)


static func _height_of(body: Node3D) -> float:
	var controller := body as PlayerController
	return controller.height() if controller != null else 1.8
