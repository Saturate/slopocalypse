class_name CityBuilding
extends Node3D
## One apartment block (VoxApartment) you can walk into: in through the front door, up the
## stairs, along the flats, out onto a flat roof. Its collision is the model's own voxels
## merged into boxes (`VoxelModel.collision_boxes`), so doors, windows and stairs are open
## exactly where they are drawn; glass and furniture are left out, so rounds and eyes pass
## windows. The boxes go straight to the physics server on one static body: a block has a few
## thousand, and a node each would cost far more than the shapes themselves.
##
## Blasts tear holes in it (#161): the server cuts voxels (`server_cut`), and clients apply
## the same integer edits (`apply_edits`), so everyone has the same holes. Only the collision
## boxes a cut touched are merged again.
##
## The street side (front doors) faces -Z.

## Pieces come from this far out, of the box a cut is made in: its corners are rarely torn.
const TORN_SHARE := 0.33
## Places looked at for each piece a blast may throw: most of a house is air.
const TRIES_PER_PIECE := 6
## Bodies looked at round a cut for some that need waking.
const MOST_WOKEN := 128
## Places in a part about to fall looked at for a bit to drop.
const STRAIN_BITS := 60
const CRUMB_BITS := 4

## VoxApartment's parameters.
var params: Dictionary = {}
## city.json `lit_windows`; empty leaves every window dark.
var lit_windows: Dictionary = {}
var model: VoxelModel

var _body := RID()
var _shapes: Array[RID] = []
## The box of each of `_shapes`, in the same order.
var _boxes: Array[AABB] = []
var _skip := PackedInt32Array()
## Every cut so far, for who joins later.
var _edits := PackedByteArray()
## Client: where what a blast tears out goes; whoever puts the building up sets it.
var pieces: BrokenPieces
## city.json `collapse`, for how what falls looks; whoever puts the building up sets it.
var collapse: Dictionary = {}
var _mesh: VoxelChunkedMesh
## What lies round it (RubbleHeap), empty when nothing does.
var rubble: Dictionary = {}
var _heap: RubbleHeap
## VoxApartment.windows, worked out on first use.
var _windows: Array[Dictionary] = []
var _visual := DisplayServer.get_name() != "headless"


func _ready() -> void:
	var t := Prof.start()
	model = VoxApartment.new().build(params)
	_skip = PackedInt32Array([VoxMaterials.index_of("window_glass"), VoxMaterials.index_of("furniture")])
	_body = PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(_body, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_collision_layer(_body, PhysicsLayers.SOLID)
	PhysicsServer3D.body_set_collision_mask(_body, 0)
	# Rays that hit it report this node as their collider.
	PhysicsServer3D.body_attach_object_instance_id(_body, get_instance_id())
	for box: AABB in model.collision_boxes(_skip):
		_add_box(box)
	PhysicsServer3D.body_set_space(_body, get_world_3d().space)
	PhysicsServer3D.body_set_state(_body, PhysicsServer3D.BODY_STATE_TRANSFORM, global_transform)
	set_notify_transform(true)
	if _visual:
		model.set_clear_materials(PackedInt32Array([VoxMaterials.index_of("window_glass")]))
		_mesh = VoxelChunkedMesh.new()
		_mesh.name = "Mesh"
		_mesh.layered = true
		_mesh.model = model
		add_child(_mesh)
		_mesh.refresh_gradually()
		WindowLights.add_to(self, params, lit_windows)
	Prof.stop(&"city/building", t)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and _body.is_valid():
		PhysicsServer3D.body_set_state(_body, PhysicsServer3D.BODY_STATE_TRANSFORM, global_transform)
	elif what == NOTIFICATION_PREDELETE:
		_free_physics()


func _exit_tree() -> void:
	_free_physics()


func _free_physics() -> void:
	if _body.is_valid():
		PhysicsServer3D.free_rid(_body)
		_body = RID()
	for shape in _shapes:
		PhysicsServer3D.free_rid(shape)
	_shapes.clear()


func shape_count() -> int:
	return _shapes.size()


func _add_box(box: AABB) -> void:
	var shape := PhysicsServer3D.box_shape_create()
	PhysicsServer3D.shape_set_data(shape, box.size / 2.0)
	PhysicsServer3D.body_add_shape(_body, shape, Transform3D(Basis.IDENTITY, box.get_center()))
	_shapes.append(shape)
	_boxes.append(box)


## The building's outside, in its own space.
func bounds() -> AABB:
	var size := Vector3(model.cells()) * model.voxel_size()
	return AABB(Vector3(-size.x / 2.0, 0.0, -size.z / 2.0), size)


## Cuts `bytes` (VoxelModel edits) out, `around` (own space) holding all they touch
## that has collision. False when they can't be read. `long_ago`: damage being caught up on,
## which throws nothing out.
func apply_edits(bytes: PackedByteArray, around: AABB, long_ago := false) -> bool:
	var t := Prof.start()
	var chunks: Array[Dictionary] = _about_to_go(around) if pieces != null and not long_ago else ([] as Array[Dictionary])
	var good := model.apply_edits(bytes)
	if good:
		_edits.append_array(bytes)
		_recut_collision([around] as Array[AABB])
		if _mesh != null:
			_mesh.redraw_soon()
			_put_out_broken_windows()
		if pieces != null:
			pieces.disturb(global_transform * around.get_center(), around.size.x / 2.0)
			_throw_out(chunks, around)
	Prof.stop(&"city/building_cut", t)
	return good


## Takes `parts` (CityCollapse's) out; on a screen they are seen coming down. `long_ago`: a
## fall being caught up on.
func fall(parts: Array, long_ago := false) -> bool:
	var t := Prof.start()
	var good := true
	var arounds: Array[AABB] = []
	for part: Dictionary in parts:
		var box := (part["box"] as AABB).grow(model.voxel_size())
		if pieces != null and not long_ago:
			_show_falling(part)
		if not model.apply_edits(part["edits"]):
			good = false
			continue
		_edits.append_array(part["edits"])
		arounds.append(box)
		if pieces != null:
			pieces.disturb_box(global_transform, box)
	if not arounds.is_empty():
		_recut_collision(arounds)
		if _mesh != null:
			_mesh.redraw_soon()
			_put_out_broken_windows()
	Prof.stop(&"city/building_fell", t)
	return good


## Rubble lies round the house now: `heap` as RubbleHeap has it, all of it each time.
func pile_up(heap: Dictionary, long_ago := false) -> void:
	rubble = heap
	if _heap == null:
		_heap = RubbleHeap.new()
		_heap.name = "Rubble"
		add_child(_heap)
	_heap.show_heap(heap, long_ago)


## Client: `part`, still standing, starts to come down: in chunks, or as a few loose bits.
func _show_falling(part: Dictionary) -> void:
	if bool(part["crumb"]):
		_drop_bits(part["box"], CRUMB_BITS)
		return
	var copy := model.copy_of_cut(part["edits"])
	if not copy.is_empty():
		for chunk in FallingPart.chunks_of(part, copy, pieces, collapse):
			add_child(chunk)


## Client: bits come loose over `box` as the house groans.
func strain(box: AABB) -> void:
	if pieces != null:
		_drop_bits(box, STRAIN_BITS)


## Drops a bit from each of `tries` places in `box` where something stands.
func _drop_bits(box: AABB, tries: int) -> void:
	if not pieces.in_view(global_transform * box.get_center()):
		return
	for i in tries:
		var at := box.position + Vector3(randf(), randf(), randf()) * box.size
		var colour := model.colour_at(at)
		if colour.a > 0.0:
			pieces.throw(str(VoxMaterials.at(model.material_at(at))["name"]), global_transform * at, Vector3.DOWN, colour)


## Client: some of what stands within `around`, to throw out if the cut takes it.
func _about_to_go(around: AABB) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not pieces.in_view(global_transform * around.get_center()):
		return out
	var most := int(BrokenPieces.config()["per_blast"])
	for i in most * TRIES_PER_PIECE:
		if out.size() >= most:
			break
		var way := Vector3(randfn(0.0, 1.0), randfn(0.0, 1.0), randfn(0.0, 1.0)).normalized()
		var at := around.get_center() + way * sqrt(randf()) * around.size.x * TORN_SHARE
		var colour := model.colour_at(at)
		if colour.a > 0.0:
			out.append({"at": at, "colour": colour, "material": model.material_at(at)})
	return out


## Those of `chunks` the cut took, flying out of the hole: most of them to the side the
## building is open to, since a blast on a wall throws it off the wall.
func _throw_out(chunks: Array[Dictionary], around: AABB) -> void:
	var middle := around.get_center()
	var outside := Vector3(0.0, 0.0, signf(middle.z))
	for chunk in chunks:
		var at: Vector3 = chunk["at"]
		if model.colour_at(at).a > 0.0:
			continue
		var way := (at - middle).normalized() * 0.6 + outside * 0.8 + Vector3.UP * 0.35
		pieces.throw(str(VoxMaterials.at(int(chunk["material"]))["name"]), global_transform * at, global_basis * way, chunk["colour"])


func edits() -> PackedByteArray:
	return _edits


func windows() -> Array[Dictionary]:
	if _windows.is_empty():
		_windows = VoxApartment.new().windows(params)
	return _windows


func _put_out_broken_windows() -> void:
	var lights := get_node_or_null(^"WindowLights") as WindowLights
	if lights == null:
		return
	var glass := VoxMaterials.index_of("window_glass")
	lights.keep(func(window: Dictionary) -> bool:
		var box := WindowLights.box_of(window)
		return model.count_material(box.position, box.end, glass) > 0)


## Out of the physics space while its shapes change, so the body is put together once and
## not once a shape.
func _recut_collision(arounds: Array[AABB]) -> void:
	var touched: Array[AABB] = []
	var all := arounds[0]
	for around in arounds:
		all = all.merge(around)
	PhysicsServer3D.body_set_space(_body, RID())
	for i in range(_boxes.size() - 1, -1, -1):
		var box := _boxes[i]
		if not box.intersects(all) or not arounds.any(func(around: AABB) -> bool: return box.intersects(around)):
			continue
		touched.append(_boxes[i])
		PhysicsServer3D.body_remove_shape(_body, i)
		PhysicsServer3D.free_rid(_shapes[i])
		_shapes.remove_at(i)
		_boxes.remove_at(i)
	for box: AABB in model.collision_boxes_within(touched, _skip):
		_add_box(box)
	PhysicsServer3D.body_set_space(_body, get_world_3d().space)
	for around in arounds:
		_wake(around)


## Whatever lay asleep on what is gone: nothing else wakes it, and it would hang in the air.
func _wake(around: AABB) -> void:
	var box := BoxShape3D.new()
	box.size = around.size + Vector3.ONE
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.transform = global_transform * Transform3D(Basis.IDENTITY, around.get_center())
	query.exclude = [_body]
	for hit in get_world_3d().direct_space_state.intersect_shape(query, MOST_WOKEN):
		var body: RID = hit["rid"]
		if PhysicsServer3D.body_get_mode(body) >= PhysicsServer3D.BODY_MODE_RIGID:
			PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_SLEEPING, false)


## The plan in metres (VoxApartment.layout), for placing people and checking reach.
func plan() -> Dictionary:
	return VoxApartment.new().layout(params)
