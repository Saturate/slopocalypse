class_name CityBlockNode
extends Node3D
## A hand-made block (CityBlock) stood on the ground: one VoxPiece per piece, or a CityBuilding
## for an apartment block so it breaks as the rest of the city's do, put up a few a
## frame like the city's generated buildings. `vary` keys on a piece are reseeded per placement
## from `variation_seed`, so the same block looks a little different each place it stands.

## Piece `index` is an apartment block and now stands.
signal house_stands(index: int, house: CityBuilding)

var block: CityBlock
var variation_seed := 0
var builds_per_frame := 2
## city.json `lit_windows`, for its apartment blocks.
var lit_windows: Dictionary = {}

var _queue: Array[Dictionary] = []
## VoxPieces and CityBuildings, in the block's order.
var pieces: Array[Node3D] = []


func _ready() -> void:
	if block == null:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = variation_seed
	var kit := CityBlock.generators()
	for p in block.pieces:
		var params: Dictionary = (p["params"] as Dictionary).duplicate()
		var gen := kit.get(p["generator"]) as VoxGenerator
		for key: Variant in p["vary"]:
			_vary(params, str(key), gen, rng)
		_queue.append({"generator": p["generator"], "params": params, "at": p["at"], "yaw": p["yaw"]})


## A choice gets another of its options; a number another value in its range, on its step.
static func _vary(params: Dictionary, key: String, gen: VoxGenerator, rng: RandomNumberGenerator) -> void:
	for spec in gen.params():
		if spec["key"] != key:
			continue
		var lo := float(spec["min"])
		var hi := float(spec["max"])
		var step := maxf(float(spec["step"]), 0.0001)
		params[key] = lo + floorf(rng.randf() * ((hi - lo) / step + 1.0)) * step
		params[key] = minf(float(params[key]), hi)


func pending() -> int:
	return _queue.size()


func _process(_delta: float) -> void:
	if _queue.is_empty():
		return
	for i in FrameBudget.pieces(builds_per_frame):
		if _queue.is_empty() or not FrameBudget.open(&"city_blocks"):
			break
		_put_up(_queue.pop_front())


func build_all() -> void:
	while not _queue.is_empty():
		_put_up(_queue.pop_front())
	VoxelChunkedMesh.finish_all()


func _put_up(p: Dictionary) -> void:
	var piece: Node3D = _house(p) if p["generator"] == "VoxApartment" else _piece(p)
	piece.name = "Piece%d" % pieces.size()
	piece.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(float(p["yaw"]))), p["at"])
	add_child(piece)
	pieces.append(piece)
	if piece is CityBuilding:
		house_stands.emit(pieces.size() - 1, piece as CityBuilding)


func _house(p: Dictionary) -> CityBuilding:
	var house := CityBuilding.new()
	house.params = p["params"]
	house.lit_windows = lit_windows
	return house


func _piece(p: Dictionary) -> VoxPiece:
	var piece := VoxPiece.new()
	piece.generator = p["generator"]
	piece.params = p["params"]
	return piece
