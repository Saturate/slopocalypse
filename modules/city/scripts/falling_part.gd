class_name FallingPart
extends Node3D
## Client: a chunk of what falls off a house on its way down. A part cracks into several of
## these, which let go one after another and tip as they drop. Each goes on down through where
## it lands and breaks up there from the foot, so a tall front pours into its own rubble and
## does not blink out. Looks only.

## Radians a second it tips: outward, and either way along the wall.
const TIPS_OUT := 0.28
const TIPS_ALONG := 0.3
const MOST_CHUNKS := 12
## Voxels the cracks wander.
const JAG := 5.0
## The highest chunk lets go this many seconds after the lowest, and each up to LAG late.
const CLIMBS := 0.25
const LAG := 0.18
## It hangs until it and the house without it are on screen, at most this many seconds.
const HANGS := 1.0
## One chunk in so many is heard landing.
const HEARD := 4
## Places looked at for each piece thrown.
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
var mesh: VoxelChunkedMesh
## What draws the house it came off.
var house_mesh: VoxelChunkedMesh
## city.json `collapse`.
var config: Dictionary = {}

var _fallen := 0.0
var _speed := 0.0
var _landed := false
var _broken_to := 0.0
var _hung := 0.0
var _rest := Vector3.ZERO
## Radians a second round the house's axes.
var _tips := Vector3.ZERO
var _tipped := Vector3.ZERO
var _gravity := float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))


## The chunks `part` ({box, drop, kilos}, CityCollapse's) comes down in; `copy` is what
## `VoxelModel.copy_of_cut` gave for it.
static func chunks_of(part: Dictionary, copy: Dictionary, with: BrokenPieces, cfg: Dictionary) -> Array[FallingPart]:
	var out: Array[FallingPart] = []
	var whole: AABB = part["box"]
	var from: VoxelModel = copy["model"]
	var rest: Vector3 = copy["offset"]
	var count := clampi(roundi(whole.size.y * maxf(whole.size.x, whole.size.z) / float(cfg["chunk_area"])), 1, MOST_CHUNKS)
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
		chunk.config = cfg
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
	mesh = VoxelChunkedMesh.new()
	mesh.layered = true
	# Gone before it is ever far off.
	mesh.editable = true
	mesh.model = model
	add_child(mesh)
	mesh.draw_soon()


func _is_up() -> bool:
	return mesh == null or (mesh.is_up() and (house_mesh == null or house_mesh.is_up()))


func _process(delta: float) -> void:
	if _hung < HANGS and not _is_up():
		_hung += delta
		return
	_hung = HANGS
	waits -= delta
	if waits > 0.0:
		return
	var t := Prof.start()
	_speed += _gravity * delta
	if _landed:
		_speed = minf(_speed, float(config["breaks_up_at"]))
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


## Window frames, curtains and pipes on it come down with it.
func take(details: ApartmentDetails) -> void:
	var along := details.go_with(model, _rest)
	if along != null:
		add_child(along)


## Pieces of the slice `up` metres from the chunk's foot, thrown out where it lands.
func _break_slice(up: float) -> void:
	var house := (get_parent() as Node3D).global_transform
	if pieces == null or not pieces.in_view(house * box.get_center()):
		return
	var wanted := ceili(float(config["pieces_per_m2"]) * SLICE * maxf(box.size.x, box.size.z))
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
