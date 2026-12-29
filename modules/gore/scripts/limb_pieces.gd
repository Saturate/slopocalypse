class_name LimbPieces
extends RefCounted
## Cuts limbs out of a body's skinned meshes (#387). A point near a joint is shared by two bones
## and belongs to the one that carries most of it, so a limb is the triangles whose vertices all
## belong to its bones, and the cut runs through the middle of the joint. A piece
## is laid out in the bind space of the bone it is cut at (the joint at its origin), as the
## body stands at rest. Pieces and per-bone boxes are worked out once per mesh and kept, so a
## death never builds a mesh.

## Filed by the mesh's instance id, which is only safe while that mesh stays loaded:
## LimbSevering holds the body scene for as long as it runs, so its meshes (and these ids)
## live as long as the caches do.
## Mesh instance id + limb -> the piece (or null when that mesh has none of the limb).
static var _pieces: Dictionary = {}
## Distances within this many metres of each other count as a tie.
const TIE := 0.005
## A point further than this from every part is not on the body (a bullet stops on its
## capsule, which stands no further off any part than this).
const REACH := 0.4
## Mesh instance id -> {bone index: AABB of its own vertices in its bind space}.
static var _boxes: Dictionary = {}


## Mesh instance id -> {task, cut (what `_cut` gave, once done), material}: meshes being cut up
## on worker threads.
static var _jobs: Dictionary = {}


## The part of `source` (a skinned MeshInstance3D on `skeleton`) belonging to `limb`'s bones,
## in the bind space of its root bone; null when this mesh has none of it.
static func piece(source: MeshInstance3D, skeleton: Skeleton3D, limb: String) -> ArrayMesh:
	_ensure(source, skeleton)
	return _pieces.get(_key(source.mesh.get_instance_id(), limb))


## For each bone of `skeleton` that `source` has vertices on: the box round them in that
## bone's own space, to tell which bone a point on the body is nearest.
static func bone_boxes(source: MeshInstance3D, skeleton: Skeleton3D) -> Dictionary:
	_ensure(source, skeleton)
	return _boxes[source.mesh.get_instance_id()]


## Starts cutting `source`'s mesh up on a worker thread. `arrays` is what the mesh was made of;
## left empty it is read back from the mesh.
static func begin(source: MeshInstance3D, skeleton: Skeleton3D, arrays: Array = []) -> void:
	var id := source.mesh.get_instance_id()
	if _boxes.has(id) or _jobs.has(id):
		return
	var made_of := arrays if not arrays.is_empty() else source.mesh.surface_get_arrays(0)
	var plan := _plan(source.skin, skeleton)
	var cut := {}
	var task := WorkerThreadPool.add_task(func() -> void: cut.merge(_cut(plan, made_of)), false, "limb pieces")
	_jobs[id] = {"task": task, "cut": cut, "material": source.mesh.surface_get_material(0)}


## Takes in one mesh a call that has been cut up, or every one, waiting for them, when `all`.
static func collect(all := false) -> void:
	for id: int in _jobs.keys():
		if all or WorkerThreadPool.is_task_completed(int(_jobs[id]["task"])):
			_take(id)
			if not all:
				return


static func _ensure(source: MeshInstance3D, skeleton: Skeleton3D) -> void:
	var id := source.mesh.get_instance_id()
	if _jobs.has(id):
		_take(id)
	elif not _boxes.has(id):
		_file(id, _cut(_plan(source.skin, skeleton), source.mesh.surface_get_arrays(0)), source.mesh.surface_get_material(0))


static func _take(id: int) -> void:
	var job: Dictionary = _jobs[id]
	WorkerThreadPool.wait_for_task_completion(int(job["task"]))
	_jobs.erase(id)
	_file(id, job["cut"], job["material"])


static func _file(id: int, cut: Dictionary, material: Material) -> void:
	_boxes[id] = cut["boxes"]
	var parts: Dictionary = cut["parts"]
	for limb: String in LimbRules.LIMBS:
		var mesh: ArrayMesh = null
		if parts.has(limb):
			mesh = ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, parts[limb])
			mesh.surface_set_material(0, material)
		_pieces[_key(id, limb)] = mesh


## The bone of `skeleton` nearest `point` (world space) by the meshes in `sources`, posed as
## the skeleton stands now; -1 without any, or when the point is off the body.
static func nearest_bone(sources: Array[MeshInstance3D], skeleton: Skeleton3D, point: Vector3) -> int:
	var best := -1
	var best_d := INF
	var best_centre := INF
	for source in sources:
		var boxes := bone_boxes(source, skeleton)
		for bone: int in boxes:
			var pose := skeleton.global_transform * skeleton.get_bone_global_pose(bone)
			var local := pose.affine_inverse() * point
			var box: AABB = boxes[bone]
			var d := local.distance_to(local.clamp(box.position, box.end))
			# Inside more than one box (a hand held against the chest's pouches): the part whose
			# middle it is nearest.
			var centre := local.distance_to(box.get_center())
			if d < best_d - TIE or (d <= best_d + TIE and centre < best_centre):
				best_d = d
				best_centre = centre
				best = bone
	return best if best_d <= REACH else -1


## What cutting needs to know of the body: its limbs, and per skin bind a bit for each limb its
## bone goes with, the bone, and the way into that bone's space.
static func _plan(skin: Skin, skeleton: Skeleton3D) -> Dictionary:
	var limbs: Array[String] = []
	limbs.assign(LimbRules.LIMBS.keys())
	var goes_with := PackedInt32Array()
	goes_with.resize(skin.get_bind_count())
	var bones := PackedInt32Array()
	var into: Array[Transform3D] = []
	for bind in skin.get_bind_count():
		bones.append(_bone_of(skin, skeleton, bind))
		into.append(skin.get_bind_pose(bind))
	var to_root: Array[Transform3D] = []
	for l in limbs.size():
		var root := bones.find(skeleton.find_bone(LimbRules.root_bone(limbs[l])))
		to_root.append(into[root] if root >= 0 else Transform3D.IDENTITY)
		if root < 0:
			continue
		for bone_name: String in LimbRules.bones(limbs[l]):
			var bind := bones.find(skeleton.find_bone(bone_name))
			if bind >= 0:
				goes_with[bind] |= 1 << l
	return {"limbs": limbs, "goes_with": goes_with, "bones": bones, "into": into, "to_root": to_root}


## Cuts every limb off in one pass over a mesh: {boxes (as `bone_boxes`), parts (limb -> the
## arrays of its piece)}. Touches nothing but what it is given, so it can run on any thread.
static func _cut(plan: Dictionary, arrays: Array) -> Dictionary:
	var limbs: Array[String] = plan["limbs"]
	var goes_with: PackedInt32Array = plan["goes_with"]
	var bones: PackedInt32Array = plan["bones"]
	var into: Array[Transform3D] = plan["into"]
	var to_root: Array[Transform3D] = plan["to_root"]
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var colours: PackedColorArray = arrays[Mesh.ARRAY_COLOR] if arrays[Mesh.ARRAY_COLOR] != null else PackedColorArray()
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(verts.size()))
	var boxes := {}
	var limbs_of := _vertex_binds(arrays)
	for v in limbs_of.size():
		var bind := limbs_of[v]
		var bone := bones[bind]
		if bone >= 0:
			var at := into[bind] * verts[v]
			boxes[bone] = (boxes[bone] as AABB).expand(at) if boxes.has(bone) else AABB(at, Vector3.ZERO)
		limbs_of[v] = goes_with[bind]
	var corners: Array[PackedInt32Array] = []
	corners.resize(limbs.size())
	for t in range(0, indices.size() - 2, 3):
		var a := indices[t]
		var b := indices[t + 1]
		var c := indices[t + 2]
		var whole := limbs_of[a] & limbs_of[b] & limbs_of[c]
		var l := 0
		while whole != 0:
			if whole & 1:
				corners[l].append(a)
				corners[l].append(b)
				corners[l].append(c)
			whole >>= 1
			l += 1
	var parts := {}
	for l in limbs.size():
		if not corners[l].is_empty():
			parts[limbs[l]] = _part_of(corners[l], to_root[l], verts, normals, colours)
	return {"boxes": boxes, "parts": parts}


static func _part_of(corners: PackedInt32Array, to_root: Transform3D, verts: PackedVector3Array, normals: PackedVector3Array, colours: PackedColorArray) -> Array:
	var place: Dictionary[int, int] = {}
	var out_v := PackedVector3Array()
	var out_n := PackedVector3Array()
	var out_c := PackedColorArray()
	for i in corners.size():
		var v := corners[i]
		var at: int = place.get(v, -1)
		if at < 0:
			at = out_v.size()
			place[v] = at
			out_v.append(verts[v])
			out_n.append(normals[v])
			out_c.append(colours[v] if not colours.is_empty() else Color.WHITE)
		corners[i] = at
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = to_root * out_v
	# Bind poses turn and move but never scale, so normals turn with the basis alone.
	out[Mesh.ARRAY_NORMAL] = Transform3D(to_root.basis, Vector3.ZERO) * out_n
	out[Mesh.ARRAY_COLOR] = out_c
	out[Mesh.ARRAY_INDEX] = corners
	return out


static func _key(mesh_id: int, limb: String) -> String:
	return "%d:%s" % [mesh_id, limb]


## Per vertex: the skin bind it is weighted to most.
static func _vertex_binds(arrays: Array) -> PackedInt32Array:
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	@warning_ignore("integer_division")
	var per := bones.size() / maxi(verts.size(), 1)
	var out := PackedInt32Array()
	out.resize(verts.size())
	for v in verts.size():
		var best := 0
		for k in per:
			if weights[v * per + k] > weights[v * per + best]:
				best = k
		out[v] = bones[v * per + best]
	return out


static func _bone_of(skin: Skin, skeleton: Skeleton3D, bind: int) -> int:
	var bone := skin.get_bind_bone(bind)
	return bone if bone >= 0 else skeleton.find_bone(skin.get_bind_name(bind))
