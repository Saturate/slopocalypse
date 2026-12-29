class_name TreeLook
extends RefCounted
## Turns what TreeShape draws into meshes with the trees' materials. A tree is two meshes, near
## and far; `faded` ones cross over by themselves at `detail` metres from the camera and end at
## `seen`, each tree by its own distance, however many share a node.

const BARK := preload("res://modules/voxkit/trees/bark.gdshader")
const LEAVES := preload("res://modules/voxkit/trees/leaves.gdshader")
## Half as many metres as a near tree takes to turn into a far one.
const BLEND := 7.0
const FELLED_SWAY := 0.12

static var _materials: Dictionary[String, ShaderMaterial] = {}


## How far either side of the change a node with trees must still be there. Godot measures a
## node's range from the middle of its box and the shader from each tree's foot, up to `off`
## metres from that middle.
static func reach(off: float) -> float:
	return BLEND + off


## The mesh of `drawn` (TreeShape.whole), seen from anywhere.
static func mesh(drawn: Dictionary) -> ArrayMesh:
	return _mesh(drawn, false, 0.0, 0.0, 1.0)


## `drawn` as the near or the `far` one of a pair.
static func faded(drawn: Dictionary, far: bool, detail: float, seen: float) -> ArrayMesh:
	return _mesh(drawn, far, detail, seen, 1.0)


## The mesh of `parts` ("bark", "leaves") of a stump or a fallen top, which the wind hardly
## moves; null when nothing of them is left.
static func felled(drawn: Dictionary, parts: Array[String]) -> ArrayMesh:
	var some := {"bark": [], "leaves": []}
	for part in parts:
		some[part] = drawn[part]
	var out := _mesh(some, false, 0.0, 0.0, FELLED_SWAY)
	return out if out.get_surface_count() > 0 else null


static func _mesh(drawn: Dictionary, far: bool, detail: float, seen: float, sway: float) -> ArrayMesh:
	var out := ArrayMesh.new()
	for part: String in ["bark", "leaves"]:
		var arrays: Array = drawn[part]
		if not arrays.is_empty():
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			out.surface_set_material(out.get_surface_count() - 1, _material(part == "leaves", far, detail, seen, sway))
	return out


## The bark's or the `leaves`' material for the near or the `far` one of a pair that changes over
## at `detail` metres and never ends.
static func material(leaves: bool, far: bool, detail: float) -> ShaderMaterial:
	return _material(leaves, far, detail, 0.0, 1.0)


static func _material(leaves: bool, far: bool, detail: float, seen: float, sway: float) -> ShaderMaterial:
	var key := "%s %s %.1f %.1f %.2f" % [leaves, far, detail, seen, sway]
	if not _materials.has(key):
		var made := ShaderMaterial.new()
		made.shader = LEAVES if leaves else BARK
		made.set_shader_parameter(&"is_far", far)
		made.set_shader_parameter(&"detail", detail)
		made.set_shader_parameter(&"seen", seen)
		made.set_shader_parameter(&"blend", BLEND)
		made.set_shader_parameter(&"sway", sway)
		if leaves:
			made.set_shader_parameter(&"sheets", LeafSheets.texture())
		_materials[key] = made
	return _materials[key]
