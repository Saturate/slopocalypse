class_name HouseFort
extends Node3D
## What a squad puts up on a house it holds (#343): boards over the street windows of its ground
## floor, sandbags either side of its door and a deck over the ridge for a lookout. The server
## works out the pieces and every machine stands them, since they stop bodies. A piece goes when
## a blast reaches it or what holds it up is gone.

const LOOKS_EVERY := 0.5
const OFF_THE_WALL := 0.02
const SANDBAGS_FROM_DOOR := 2.15
const SANDBAGS_FROM_WALL := 0.9
## Nothing is stood closer than this to a thing that is already there.
const CLEAR := 1.5
## Shares of a blast's radius a piece is torn away in.
const TORN_WITHIN := 0.8
const VOXEL := 0.04

var _house: CityBuilding
## Index in the plan -> {piece, box (house space), holds (points of the house that carry it)}.
var _standing: Dictionary[int, Dictionary] = {}
var _looked := 0.0


## The pieces for a house of `params` held from `posts` (HousePosts.of): [{params (VoxBarricade),
## at, yaw, holds: PackedVector3Array}], all in the house's space.
static func of(params: Dictionary, posts: Dictionary, seed: int, in_the_way: PackedVector3Array) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed, "fort"])
	var out: Array[Dictionary] = []
	var gen := VoxApartment.new()
	var plan := gen.layout(gen.with_defaults(params))
	var s := int(posts["stairwell"])
	var flats: Array = plan["flats"]
	var from := (flats[s * 2] as Vector2).x
	var to := (flats[s * 2 + 1] as Vector2).y
	var half := float(plan["depth"]) / 2.0
	var first_floor := float((plan["levels"] as Array)[1])
	for window in VoxApartment.windows_of(params):
		var at: Vector3 = window["at"]
		if float(window["side"]) != -1.0 or bool(window["stairs"]) or at.y > first_floor or at.x < from or at.x > to:
			continue
		var size: Vector2 = window["size"]
		var beside := Vector3(size.x / 2.0 + 0.2, size.y / 2.0, 0.15)
		out.append({
			"params": {"kind": float(VoxBarricade.WINDOW_BOARDS), "width": size.x, "height": size.y, "slit": float(rng.randi() % 2), "seed": float(rng.randi() % 1000), "voxel": VOXEL},
			"at": at + Vector3.FORWARD * OFF_THE_WALL, "yaw": 0.0,
			"holds": PackedVector3Array([at + beside, at + beside * Vector3(-1.0, 1.0, 1.0)]),
		})
	var door: Vector3 = (plan["doors"] as Array)[s]
	for side: float in [-1.0, 1.0]:
		var at := Vector3(door.x + side * SANDBAGS_FROM_DOOR, 0.0, -half - SANDBAGS_FROM_WALL)
		if Array(in_the_way).any(func(thing: Vector3) -> bool: return Vector2(thing.x - at.x, thing.z - at.z).length() < CLEAR):
			continue
		out.append({"params": {"kind": float(VoxBarricade.SANDBAGS), "seed": float(rng.randi() % 1000), "voxel": VOXEL}, "at": at, "yaw": 0.0, "holds": PackedVector3Array()})
	for post: Dictionary in posts["lookout"]:
		var deck: Vector3 = post["at"]
		# In the tiles themselves: under them the roof is hollow.
		var ridge := deck + Vector3.DOWN * (HousePosts.DECK_OVER_RIDGE + 0.12)
		out.append({
			"params": {"kind": float(VoxBarricade.LOOKOUT), "seed": float(rng.randi() % 1000), "voxel": VOXEL},
			"at": deck + Vector3.DOWN * VoxBarricade.DECK, "yaw": 0.0,
			"holds": PackedVector3Array([ridge + Vector3.LEFT * 0.8, ridge, ridge + Vector3.RIGHT * 0.8]),
		})
	return out


static func on(house: CityBuilding, pieces: Array) -> HouseFort:
	var fort := HouseFort.new()
	fort.name = "HouseFort"
	fort._house = house
	house.add_child(fort)
	for i in pieces.size():
		var plan: Dictionary = pieces[i]
		if plan.is_empty():
			continue
		var piece := VoxPiece.new()
		piece.generator = "VoxBarricade"
		piece.params = plan["params"]
		piece.transform = Transform3D(Basis(Vector3.UP, float(plan["yaw"])), plan["at"])
		fort.add_child(piece)
		var box := AABB()
		for part: AABB in VoxBarricade.collision(plan["params"]):
			box = part if box.size == Vector3.ZERO else box.merge(part)
		fort._standing[i] = {"piece": piece, "box": piece.transform * box, "holds": plan["holds"]}
	return fort


func _process(delta: float) -> void:
	_looked += delta
	if _looked < LOOKS_EVERY:
		return
	_looked = 0.0
	for i: int in _standing.keys():
		var holds: PackedVector3Array = _standing[i]["holds"]
		if not holds.is_empty() and not Array(holds).any(_is_there):
			_drop(i)


## Everywhere: a blast of `radius` at `at` (world).
func blast(at: Vector3, radius: float) -> void:
	var here := _house.global_transform.affine_inverse() * at
	for i: int in _standing.keys():
		var box: AABB = _standing[i]["box"]
		if here.distance_to(here.clamp(box.position, box.end)) < radius * TORN_WITHIN:
			_drop(i)


## `pieces` as they stand now, with an empty one for each that is gone: for who joins later.
func left_of(pieces: Array) -> Array:
	var out := pieces.duplicate()
	for i in out.size():
		if not _standing.has(i):
			out[i] = {}
	return out


func standing() -> int:
	return _standing.size()


func _drop(i: int) -> void:
	(_standing[i]["piece"] as Node).queue_free()
	_standing.erase(i)


func _is_there(at: Vector3) -> bool:
	return _house.model.colour_at(at).a > 0.0
