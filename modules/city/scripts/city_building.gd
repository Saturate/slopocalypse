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

## Debris bursts a cut throws at most, and the spots looked at for them.
const DEBRIS_BURSTS := 6
const DEBRIS_TRIES := 40
## A cut wider than this, metres, is old damage being caught up on, not a blast to watch.
const MOST_THROWN_FROM := 20.0
## Bodies looked at round a cut for some that need waking.
const MOST_WOKEN := 128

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
var _mesh: VoxelChunkedMesh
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
## that has collision. False when they can't be read.
func apply_edits(bytes: PackedByteArray, around: AABB) -> bool:
	var t := Prof.start()
	var chunks: Array[Dictionary] = _torn_out(around) if _mesh != null else ([] as Array[Dictionary])
	var good := model.apply_edits(bytes)
	if good:
		_edits.append_array(bytes)
		_recut_collision(around)
		if _mesh != null:
			# All at once took 40 ms, in the frame of the blast.
			_mesh.refresh_gradually()
			_put_out_broken_windows()
			for chunk in chunks:
				if model.colour_at(chunk["at"]).a <= 0.0:
					VoxelDebris.burst(self, global_transform * (chunk["at"] as Vector3), global_basis * (chunk["out"] as Vector3), chunk["colour"], &"city_wall")
	Prof.stop(&"city/building_cut", t)
	return good


## Client: some of what stands within `around`, to throw out if the cut takes it. None for a
## whole building's worth of old cuts.
func _torn_out(around: AABB) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if around.size.x > MOST_THROWN_FROM:
		return out
	for i in DEBRIS_TRIES:
		var way := Vector3(randfn(0.0, 1.0), randfn(0.0, 1.0), randfn(0.0, 1.0)).normalized()
		var at := around.get_center() + way * randf() * around.size.x / 4.0
		var colour := model.colour_at(at)
		if colour.a > 0.0 and out.size() < DEBRIS_BURSTS:
			out.append({"at": at, "colour": colour, "out": (way + Vector3.UP * 0.5).normalized()})
	return out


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
func _recut_collision(around: AABB) -> void:
	var touched: Array[AABB] = []
	PhysicsServer3D.body_set_space(_body, RID())
	for i in range(_boxes.size() - 1, -1, -1):
		if not _boxes[i].intersects(around):
			continue
		touched.append(_boxes[i])
		PhysicsServer3D.body_remove_shape(_body, i)
		PhysicsServer3D.free_rid(_shapes[i])
		_shapes.remove_at(i)
		_boxes.remove_at(i)
	for box: AABB in model.collision_boxes_within(touched, _skip):
		_add_box(box)
	PhysicsServer3D.body_set_space(_body, get_world_3d().space)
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
