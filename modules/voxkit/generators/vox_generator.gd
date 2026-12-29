class_name VoxGenerator
extends RefCounted
## A voxel model made by code. Each generator lists its parameters (the asset library turns
## them into sliders) and builds a VoxelModel from a set of values. Shapes are described in
## metres, so the voxel size is just another parameter: a gun wants centimetres, a wall a
## decimetre.
##
## A parameter is `{key, label, min, max, step, default}`; `step` 1 makes it whole numbers,
## and `options` (a list of labels) makes it a choice whose value is the index.

static var _material: StandardMaterial3D
## How much of each generator's per-voxel colour variation to keep (the library's "Colour
## noise"): lower reads cleaner from a distance, where each voxel is only a few pixels.
static var colour_noise := 0.6


func title() -> String:
	return ""


func params() -> Array[Dictionary]:
	return []


func build(_p: Dictionary) -> VoxelModel:
	return null


## What to show instead of the voxels, for a model made of curved parts (a vehicle), or null.
## Such a generator lists its own `collision(params)`, or its voxels are what it collides with.
func looks(_p: Dictionary) -> PartedModel:
	return null


func defaults() -> Dictionary:
	var out := {}
	for p in params():
		out[p["key"]] = p["default"]
	return out


## `params()` values filled in from `p` where given, defaults elsewhere.
func with_defaults(p: Dictionary) -> Dictionary:
	var out := defaults()
	out.merge(p, true)
	return out


## A fresh model with the current colour noise; generators start from this.
static func new_model() -> VoxelModel:
	var m := VoxelModel.new()
	m.set_jitter_scale(colour_noise)
	return m


## A trunk too thin for its voxels slips between their centres and leaves gaps of sky: this
## stands one unbroken column of them from the ground to `top` in its place. Nothing for a
## `trunk` (metres wide) its voxels can draw.
static func thin_column(m: VoxelModel, top: Vector3, trunk: float, voxel: float, colour: Color, seed_value: int) -> void:
	if trunk >= voxel * 1.42:
		return
	# A voxel wide holds one cell centre each way however the grid lies; the nudge settles which
	# when both edges fall on one.
	var low := Vector3(top.x - voxel * 0.49, -0.3, top.z - voxel * 0.49)
	m.fill_box(low, Vector3(low.x + voxel * 0.999, top.y, low.z + voxel * 0.999), colour, 0.15, seed_value)


static func param(key: String, label: String, lo: float, hi: float, step: float, value: float) -> Dictionary:
	return {"key": key, "label": label, "min": lo, "max": hi, "step": step, "default": value}


static func choice(key: String, label: String, options: Array[String], value: int) -> Dictionary:
	return {"key": key, "label": label, "min": 0.0, "max": float(options.size() - 1), "step": 1.0, "default": float(value), "options": options}


static func seed_param(value: int = 1) -> Dictionary:
	return param("seed", "Seed", 0.0, 9999.0, 1.0, float(value))


static func voxel_param(lo: float, hi: float, value: float) -> Dictionary:
	return param("voxel", "Voxel size (m)", lo, hi, 0.005, value)


## The model as a mesh with the shared vertex-colour material, or an empty mesh.
static func to_mesh(model: VoxelModel) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if model == null:
		return mesh
	VoxShading.ensure()
	var t := Prof.start()
	var arrays := model.mesh_arrays()
	Prof.stop(&"voxkit/mesh", t)
	return mesh_of(arrays)


## A mesh of `arrays` (`VoxelModel.mesh_arrays`) with the voxels' material; empty for none.
static func mesh_of(arrays: Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if arrays.is_empty():
		return mesh
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material())
	return mesh


static func material() -> StandardMaterial3D:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.vertex_color_use_as_albedo = true
		# Colours are picked in sRGB; Godot reads vertex colours as linear by default.
		_material.vertex_color_is_srgb = true
		_material.roughness = 0.92
	return _material
