class_name VoxTree
extends VoxGenerator
## A tree of one of the kinds in trees.json, drawn as TreeShape grows it: smooth bark and cards
## of leaves, near and far. Only the trunk stops anyone.

## How far up its height the trunk stops people and bullets.
const TRUNK_SOLID := 0.4
## Past this many metres the simpler far tree is drawn.
const DETAIL := 60.0


func title() -> String:
	return "Tree"


func params() -> Array[Dictionary]:
	return [
		seed_param(),
		choice("kind", "Kind", kinds(), 0),
		param("tall", "How tall for its kind", 0.0, 1.0, 0.05, 0.5),
		voxel_param(0.1, 0.45, 0.2),
	]


static func kinds() -> Array[String]:
	var out: Array[String] = []
	out.assign(TreeShape.kinds().keys())
	return out


static func shape_of(values: Dictionary) -> TreeShape:
	var p := VoxTree.new().with_defaults(values)
	return TreeShape.grow(kinds()[int(p["kind"])], int(p["seed"]), float(p["tall"]))


static func collision(values: Dictionary) -> Array[AABB]:
	return [trunk_box(shape_of(values))]


static func trunk_box(shape: TreeShape) -> AABB:
	var wide := shape.trunk * 0.9
	return AABB(Vector3(-wide / 2.0, 0.0, -wide / 2.0), Vector3(wide, shape.height * TRUNK_SOLID, wide))


## Its rough shape in voxels, for whoever needs it without a picture.
func build(values: Dictionary) -> VoxelModel:
	var p := with_defaults(values)
	var shape := VoxTree.shape_of(p)
	var crown := shape.crown()
	var m := new_model()
	m.setup(Vector3(crown.y * 2.0 + 1.0, shape.height + 1.0, crown.y * 2.0 + 1.0), p["voxel"])
	var wide := maxf(shape.trunk, float(p["voxel"]) * 1.5) / 2.0
	m.fill_box(Vector3(-wide, 0.0, -wide), Vector3(wide, shape.height * 0.8, wide), shape.bark_colour(), 0.1, int(p["seed"]))
	if shape.has_leaves():
		m.fill_blob(Vector3(0.0, crown.x, 0.0), Vector3(crown.y, crown.z / 2.0, crown.y), 0.2, 1.0, shape.leaf_colour(), 0.15, int(p["seed"]))
	return m


func looks(values: Dictionary) -> PartedModel:
	var p := with_defaults(values)
	p.erase("voxel")
	var model := PartedModel.of("tree %s" % JSON.stringify(p, "", true), VoxTree._materials, VoxTree._make.bind(p))
	model.shown.connect(func() -> void:
		var near := model.part(&"Near")
		var far := model.part(&"Far")
		near.visibility_range_end = DETAIL + TreeLook.reach(near.get_aabb().get_center().length())
		far.visibility_range_begin = DETAIL - TreeLook.reach(far.get_aabb().get_center().length()))
	return model


static func _materials() -> Array[Material]:
	return [TreeLook.material(false, false, DETAIL), TreeLook.material(true, false, DETAIL), TreeLook.material(false, true, DETAIL), TreeLook.material(true, true, DETAIL)]


## Runs on a worker thread.
static func _make(materials: Array[Material], p: Dictionary) -> Array[Dictionary]:
	var shape := shape_of(p)
	var out: Array[Dictionary] = []
	for far: bool in [false, true]:
		var drawn := shape.whole(far)
		var mesh := ImporterMesh.new()
		for leaves: bool in [false, true]:
			var arrays: Array = drawn["leaves" if leaves else "bark"]
			if not arrays.is_empty():
				mesh.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, materials[(2 if far else 0) + (1 if leaves else 0)])
		out.append({"name": &"Far" if far else &"Near", "at": Transform3D.IDENTITY, "mesh": mesh})
	return out
