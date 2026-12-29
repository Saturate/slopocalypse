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
const DEEP := 1.5
## Whole pieces of wall lying on it at once, places tried for each, and the height step a
## place needs (LOWEST + STEP * n) to have something to lie on.
const MOST_SLABS := 14
const TRIES := 20
const LIES_ON := 34
const SLAB_LIFT := 0.2
## Broken lumps lying on it, for each square metre, and their size in metres.
const LUMPS_PER_M2 := 1.8
const LUMP := Vector3(0.6, 0.2, 0.42)
const LUMP_VARIES := 0.55

var _visual := DisplayServer.get_name() != "headless"
var _look: Node3D
var _shape: CollisionShape3D
var _slabs: Array[Node] = []
var _colours := PackedColorArray()


## `rubble`: {heap (`VoxelModel.pile`), materials, colours, seed}, in the house's space.
## `long_ago`: it lies there already.
func show_heap(rubble: Dictionary, long_ago: bool) -> void:
	var t := Prof.start()
	var first := _shape == null
	_colours = rubble["colours"]
	var heap: Dictionary = rubble["heap"]
	var heights := VoxelModel.heap_heights(heap)
	if heights.is_empty():
		Prof.stop(&"city/rubble_heap", t)
		return
	if first:
		_shape = CollisionShape3D.new()
		_shape.shape = HeightMapShape3D.new()
		collision_layer = PhysicsLayers.SOLID
		collision_mask = 0
		add_child(_shape)
	_set_surface(_shape.shape as HeightMapShape3D, heap, heights)
	if _visual:
		_draw(rubble, long_ago)
	Prof.stop(&"city/rubble_heap", t)


## A heightmap has a corner every metre: scaled to the heap's cells.
func _set_surface(surface: HeightMapShape3D, heap: Dictionary, heights: PackedFloat32Array) -> void:
	var side := CELL / 1000.0
	var wide := int(heap["nx"]) + 1
	var deep := floori(float(heights.size()) / wide)
	for i in heights.size():
		heights[i] /= side
	surface.map_width = wide
	surface.map_depth = deep
	surface.map_data = heights
	var corner: Vector2i = heap["at"]
	_shape.transform = Transform3D(Basis.from_scale(Vector3.ONE * side), Vector3(corner.x / 1000.0 + (wide - 1) * side / 2.0, 0.0, corner.y / 1000.0 + (deep - 1) * side / 2.0))


## What lay there before stays in sight until the new heap has grown out of it.
func _draw(rubble: Dictionary, long_ago: bool) -> void:
	var made := VoxelModel.heap_model(rubble["heap"], rubble["materials"], _colours, VOXEL, int(rubble["seed"]))
	if made.is_empty():
		return
	var before := _look
	_look = Node3D.new()
	add_child(_look)
	var mesh := VoxelChunkedMesh.new()
	mesh.layered = true
	mesh.model = made["model"]
	mesh.position = made["offset"]
	_look.add_child(mesh)
	mesh.redraw_soon()
	_look.add_child(_lumps(rubble["heap"], int(rubble["seed"])))
	if long_ago:
		if before != null:
			before.queue_free()
		return
	_look.position.y = -DEEP
	var rise := create_tween()
	rise.tween_property(_look, ^"position:y", 0.0, RISES).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	if before != null:
		rise.tween_callback(before.queue_free)


## Pieces of the wall itself, still in one, lying on the heap: `slabs` as {model, size
## (metres), out (which way along z its street side was)}, that side up. Looks only, on who saw it fall.
func lay(slabs: Array[Dictionary], heap: Dictionary) -> void:
	var tops: PackedByteArray = heap["tops"]
	for slab in slabs:
		var size: Vector3 = slab["size"]
		for i in TRIES:
			var cell := randi() % maxi(tops.size(), 1)
			if tops.is_empty() or tops[cell] < LIES_ON:
				continue
			var mesh := VoxelChunkedMesh.new()
			mesh.layered = true
			mesh.editable = true
			mesh.model = slab["model"]
			# On its flat side, tipped down the slope or propped up on a lump.
			var turn := Basis.from_euler(Vector3(-float(slab["out"]) * PI / 2.0 + randf_range(-0.45, 0.45), randf() * TAU, 0.0)) * Basis(Vector3.BACK, randf_range(-0.3, 0.3))
			mesh.transform = Transform3D(turn, middle_of(heap, cell) + Vector3.UP * SLAB_LIFT - turn * Vector3(0.0, size.y / 2.0, 0.0))
			add_child(mesh)
			_slabs.append(mesh)
			mesh.redraw_soon()
			break
	while _slabs.size() > MOST_SLABS:
		(_slabs.pop_front() as Node).queue_free()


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


## How high `heap` is at `at` (the house's space), or -INF where nothing lies. `heights` is
## its surface (`VoxelModel.heap_heights`), worked out once for as many places as you like.
static func height_at(heap: Dictionary, heights: PackedFloat32Array, at: Vector3) -> float:
	var nx := int(heap.get("nx", 0))
	if nx == 0:
		return -INF
	var corner: Vector2i = heap["at"]
	var tops: PackedByteArray = heap["tops"]
	var across := (at.x * 1000.0 - corner.x) / CELL
	var along := (at.z * 1000.0 - corner.y) / CELL
	var x := floori(across)
	var z := floori(along)
	var i := z * nx + x
	if x < 0 or x >= nx or z < 0 or i >= tops.size() or tops[i] == 0:
		return -INF
	var c := z * (nx + 1) + x
	var near := lerpf(heights[c], heights[c + 1], across - x)
	return lerpf(near, lerpf(heights[c + nx + 1], heights[c + nx + 2], across - x), along - z)


## The highest `heap` gets within `reach` metres of `at`, or -INF.
static func highest_near(heap: Dictionary, heights: PackedFloat32Array, at: Vector3, reach: float) -> float:
	var out := height_at(heap, heights, at)
	var side := CELL / 1000.0
	var cells := ceili(reach / side)
	for i in range(-cells, cells + 1):
		for k in range(-cells, cells + 1):
			var off := Vector3(i, 0.0, k) * side
			if off.length() <= reach:
				out = maxf(out, height_at(heap, heights, at + off))
	return out


## What a blast on it throws up (ExplosionEffects).
func debris_colour_at(_at: Vector3, _normal: Vector3) -> Color:
	return _colours[randi() % _colours.size()] if not _colours.is_empty() else Color(0.0, 0.0, 0.0, 0.0)
