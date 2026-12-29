class_name FallingPart
extends Node3D
## Client: a chunk of what falls off a house on its way down. A part cracks into several of
## these, which let go one after another and tip as they drop. Each goes on down through where
## it lands and breaks up there from the foot, so a tall front pours into its own rubble and
## does not blink out. Looks only.

## No faster than this once it is breaking up, metres a second.
const BREAKS_UP_AT := 7.0
## Radians a second it tips: outward, and either way along the wall.
const TIPS_OUT := 0.28
const TIPS_ALONG := 0.3
## A part cracks into one chunk for this many square metres of its larger side.
const CHUNK_AREA := 11.0
const MOST_CHUNKS := 12
## Voxels the cracks wander.
const JAG := 5.0
## The highest chunk lets go this many seconds after the lowest, and each up to LAG late.
const CLIMBS := 0.25
const LAG := 0.18
## One chunk in so many is heard landing.
const HEARD := 4
## Pieces thrown for each square metre of the part that breaks, and tries for each.
const PIECES_PER_M2 := 5.0
const TRIES := 5
## A part is looked through for pieces in slices this high, metres.
const SLICE := 0.5

## The chunk in the house's space, how far its foot is above where it lands, and its weight.
var box := AABB()
var drop := 0.0
var kilos := 0.0
var heard := true
## Seconds until it lets go.
var waits := 0.0
var model: VoxelModel
var pieces: BrokenPieces

var _fallen := 0.0
var _speed := 0.0
var _landed := false
var _broken_to := 0.0
var _mesh: VoxelChunkedMesh
var _rest := Vector3.ZERO
## Radians a second round the house's axes.
var _tips := Vector3.ZERO
var _tipped := Vector3.ZERO
var _gravity := float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))


## The chunks `part` ({box, drop, kilos}, CityCollapse's) comes down in; `copy` is what
## `VoxelModel.copy_of_cut` gave for it.
static func chunks_of(part: Dictionary, copy: Dictionary, with: BrokenPieces) -> Array[FallingPart]:
	var out: Array[FallingPart] = []
	var whole: AABB = part["box"]
	var from: VoxelModel = copy["model"]
	var rest: Vector3 = copy["offset"]
	var count := clampi(roundi(whole.size.y * maxf(whole.size.x, whole.size.z) / CHUNK_AREA), 1, MOST_CHUNKS)
	var seeds := PackedVector3Array()
	for i in count:
		# Spread along the part, so no chunk is a sliver.
		var along := (float(i) + randf()) / float(count)
		var place := Vector3(along, randf(), randf()) if whole.size.x >= whole.size.z else Vector3(randf(), randf(), along)
		seeds.append(whole.position - rest + whole.size * place)
	for piece: Dictionary in from.fracture(whole.position - rest, whole.end - rest, seeds, 0, JAG, randi()):
		var chunk := FallingPart.new()
		var lo: Vector3 = piece["lo"]
		chunk.model = piece["model"]
		chunk.pieces = with
		chunk._rest = rest + (piece["offset"] as Vector3)
		chunk.box = AABB(chunk._rest + lo, (piece["hi"] as Vector3) - lo)
		var up := chunk.box.position.y - whole.position.y
		chunk.drop = float(part["drop"]) + up
		chunk.kilos = float(part["kilos"]) * chunk.box.get_volume() / maxf(whole.get_volume(), 0.001)
		chunk.waits = CLIMBS * up / maxf(whole.size.y, 0.001) + randf() * LAG
		chunk.heard = out.size() % HEARD == 0
		chunk.position = chunk._rest
		chunk._tips = Vector3(signf(whole.get_center().z) * randf_range(0.2, 1.0) * TIPS_OUT, 0.0, randf_range(-1.0, 1.0) * TIPS_ALONG)
		out.append(chunk)
	return out


func _ready() -> void:
	model.set_clear_materials(PackedInt32Array([VoxMaterials.index_of("window_glass")]))
	_mesh = VoxelChunkedMesh.new()
	_mesh.layered = true
	_mesh.model = model
	add_child(_mesh)
	_mesh.redraw_soon()


func _process(delta: float) -> void:
	waits -= delta
	if waits > 0.0:
		return
	var t := Prof.start()
	_speed += _gravity * delta
	if _landed:
		_speed = minf(_speed, BREAKS_UP_AT)
	_fallen += _speed * delta
	_tipped += _tips * delta
	if not _landed and _fallen >= drop:
		_landed = true
		if heard:
			var at := (get_parent() as Node3D).global_transform * (box.get_center() - Vector3(0.0, box.size.y / 2.0 + drop, 0.0))
			EventBus.publish(&"city.part_landed", {"position": at, "kilos": kilos, "size": box.size})
	var gone := _fallen - drop
	while _landed and _broken_to < minf(gone, box.size.y):
		_break_slice(_broken_to)
		_broken_to += SLICE
	# Round its own middle, so it tips where it is.
	var turn := Basis.from_euler(_tipped)
	var middle := box.get_center() - _rest
	transform = Transform3D(turn, _rest + middle - turn * middle + Vector3.DOWN * _fallen)
	Prof.stop(&"city/falling_part", t)
	if _landed and gone >= box.size.y:
		queue_free()


## Pieces of the slice `up` metres from the chunk's foot, thrown out where it lands.
func _break_slice(up: float) -> void:
	var house := (get_parent() as Node3D).global_transform
	if pieces == null or not pieces.in_view(house * box.get_center()):
		return
	var wanted := ceili(PIECES_PER_M2 * SLICE * maxf(box.size.x, box.size.z))
	var lands := box.position.y - drop + 0.2
	for i in wanted * TRIES:
		if wanted <= 0:
			break
		var at := box.position + Vector3(randf() * box.size.x, up + randf() * SLICE, randf() * box.size.z)
		var colour := model.colour_at(at - _rest)
		if colour.a <= 0.0:
			continue
		wanted -= 1
		var way := Vector3(randfn(0.0, 0.5), 0.5, randfn(0.0, 0.5) + signf(box.get_center().z) * 0.8)
		pieces.throw(str(VoxMaterials.at(model.material_at(at - _rest))["name"]), house * Vector3(at.x, lands, at.z), house.basis * way, colour, true)
