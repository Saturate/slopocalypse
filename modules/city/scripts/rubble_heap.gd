class_name RubbleHeap
extends StaticBody3D
## What came down off a house, piled against it: solid, to climb and to hide behind. The
## server works out where it lies (`VoxelModel.pile`) and sends that, so it is the same for
## everyone; what it looks like in detail is each client's own.

const VOXEL := 0.15
## Millimetres, as in voxkit_core::heap.
const CELL := 300
const STEP := 25
const LOWEST := -500
## Seconds it takes to grow out of the ground, in the dust.
const RISES := 0.7
## Broken lumps lying on it, for each square metre, and their size in metres.
const LUMPS_PER_M2 := 1.6
const LUMP := Vector3(0.62, 0.34, 0.46)
const LUMP_VARIES := 0.55

var _visual := DisplayServer.get_name() != "headless"
var _look: Node3D
var _colours := PackedColorArray()


## `rubble`: {heap (`VoxelModel.pile`), materials, colours, seed}, in the house's space.
## `long_ago`: it lies there already.
func show_heap(rubble: Dictionary, long_ago: bool) -> void:
	var t := Prof.start()
	for child in get_children():
		child.queue_free()
	_colours = rubble["colours"]
	collision_layer = PhysicsLayers.SOLID
	collision_mask = 0
	var faces := VoxelModel.heap_faces(rubble["heap"])
	if not faces.is_empty():
		var surface := ConcavePolygonShape3D.new()
		surface.set_faces(faces)
		var shape := CollisionShape3D.new()
		shape.shape = surface
		add_child(shape)
		if _visual:
			_draw(rubble, long_ago)
	Prof.stop(&"city/rubble_heap", t)


func _draw(rubble: Dictionary, long_ago: bool) -> void:
	var made := VoxelModel.heap_model(rubble["heap"], rubble["materials"], _colours, VOXEL, int(rubble["seed"]))
	if made.is_empty():
		return
	_look = Node3D.new()
	add_child(_look)
	var mesh := VoxelChunkedMesh.new()
	mesh.layered = true
	mesh.model = made["model"]
	mesh.position = made["offset"]
	_look.add_child(mesh)
	mesh.redraw_soon()
	_look.add_child(_lumps(rubble["heap"], int(rubble["seed"])))
	if not long_ago:
		_look.position.y = -1.5
		create_tween().tween_property(_look, ^"position:y", 0.0, RISES).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)


func _lumps(heap: Dictionary, seed: int) -> MultiMeshInstance3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var tops: PackedByteArray = heap["tops"]
	var places: Array[Transform3D] = []
	var share := LUMPS_PER_M2 * pow(CELL / 1000.0, 2.0)
	for i in tops.size():
		if tops[i] == 0 or rng.randf() > share:
			continue
		var at := middle_of(heap, i)
		var size := LUMP * Vector3(_around_one(rng), _around_one(rng), _around_one(rng))
		var turn := Basis.from_euler(Vector3(rng.randf_range(-0.6, 0.6), rng.randf() * TAU, rng.randf_range(-0.6, 0.6)))
		places.append(Transform3D(turn * Basis.from_scale(size), at))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = BrokenPieces.mesh_of("chunk")
	mm.instance_count = places.size()
	for i in places.size():
		mm.set_instance_transform(i, places[i])
		mm.set_instance_color(i, _colours[rng.randi() % _colours.size()].darkened(rng.randf_range(0.0, 0.25)))
	var out := MultiMeshInstance3D.new()
	out.multimesh = mm
	return out


static func _around_one(rng: RandomNumberGenerator) -> float:
	return 1.0 + rng.randf_range(-LUMP_VARIES, LUMP_VARIES)


## The middle of cell `i` of `heap`, on top of it.
static func middle_of(heap: Dictionary, i: int) -> Vector3:
	var corner: Vector2i = heap["at"]
	var nx := int(heap["nx"])
	var tops: PackedByteArray = heap["tops"]
	return Vector3(corner.x + (i % nx + 0.5) * CELL, LOWEST + STEP * tops[i], corner.y + (floori(float(i) / nx) + 0.5) * CELL) / 1000.0


## How high `heap` is at `at` (the house's space), or -INF where nothing lies.
static func height_at(heap: Dictionary, at: Vector3) -> float:
	var nx := int(heap.get("nx", 0))
	if nx == 0:
		return -INF
	var corner: Vector2i = heap["at"]
	var tops: PackedByteArray = heap["tops"]
	var x := floori((at.x * 1000.0 - corner.x) / CELL)
	var z := floori((at.z * 1000.0 - corner.y) / CELL)
	var i := z * nx + x
	if x < 0 or x >= nx or z < 0 or i >= tops.size() or tops[i] == 0:
		return -INF
	return middle_of(heap, i).y


## What a blast on it throws up (ExplosionEffects).
func debris_colour_at(_at: Vector3, _normal: Vector3) -> Color:
	return _colours[randi() % _colours.size()] if not _colours.is_empty() else Color(0.0, 0.0, 0.0, 0.0)
