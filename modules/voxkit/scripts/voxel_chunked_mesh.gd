class_name VoxelChunkedMesh
extends Node3D
## Draws a `VoxelModel` as one mesh per section of 4 x 4 x 4 chunks of 16 cells (9.6 m at
## 0.15 m voxels), so a building is a handful of mesh instances rather than hundreds: each
## instance is a draw call per pass, and a city of them was fifteen thousand. An edit (a
## bullet hole, a broken wall piece) still meshes only the chunks it touched; the model keeps
## every chunk's mesh and joins the sections round the edit again. Call `refresh()` after
## editing; it replaces just the changed sections. One mesh instance per section rather than
## one surface per section, because an `ArrayMesh` surface cannot be replaced on its own.
##
## With `far_distance` set, past that many metres the model is drawn as its outside shell
## alone (`VoxelModel.mesh_shell`: faces open to the air round it, glass as a wall, no rooms),
## and the shell is what casts its shadows at any distance, so the rooms, stairs and
## furniture never go through a shadow pass. The shell is rebuilt after edits, at most once
## every `SHELL_REFRESH_SECONDS`, so a building under fire is not reshelled per round.

## Sections and their shell swap this many metres either side of `far_distance`, so a
## player at the line does not see them flicker.
const FAR_MARGIN := 8.0
const SHELL_REFRESH_SECONDS := 1.0

var model: VoxelModel:
	set(value):
		model = value
		_clear()
## True when the model draws some materials see-through (`VoxelModel.set_clear_materials`):
## each section then has a second, see-through mesh for them.
var layered := false
## Metres beyond which only the shell is drawn; 0 draws the sections at any distance and
## lets them cast their own shadows.
var far_distance := 0.0

## The look of see-through voxels (glass): their own colour, mostly transparent, a little shine.
static var _glass: StandardMaterial3D

## Section id -> its mesh instance (sections with nothing to draw have none).
var _parts: Dictionary[int, MeshInstance3D] = {}
## Section id -> its see-through mesh instance.
var _clear_parts: Dictionary[int, MeshInstance3D] = {}
## The shell: shown past `far_distance`, and a shadows-only copy for nearer.
var _far: MeshInstance3D
var _shadow: MeshInstance3D
var _shell_dirty := false
var _shell_wait := 0.0


## Rebuilds the sections changed since the last refresh. Returns how many it rebuilt.
func refresh() -> int:
	if model == null:
		return 0
	VoxShading.ensure()
	var t := Prof.start()
	var rebuilt: Dictionary = model.remesh_dirty_sections()
	for key: Variant in rebuilt:
		var id := int(key)
		var pair: Array = rebuilt[key]
		_show(_parts, id, pair[0], VoxGenerator.material(), "Section%d" % id)
		if layered:
			_show(_clear_parts, id, pair[1], glass_material(), "Glass%d" % id)
	if far_distance > 0.0 and not rebuilt.is_empty():
		if _far == null:
			_reshell()
		else:
			_shell_dirty = true
			_shell_wait = SHELL_REFRESH_SECONDS
			set_process(true)
	Prof.stop(&"voxkit/remesh", t)
	return rebuilt.size()


func _process(delta: float) -> void:
	_shell_wait -= delta
	if _shell_dirty and _shell_wait <= 0.0:
		var t := Prof.start()
		_reshell()
		Prof.stop(&"voxkit/reshell", t)
	if not _shell_dirty:
		set_process(false)


## Builds the shell again from the model and puts it on the far and the shadow instance.
func _reshell() -> void:
	_shell_dirty = false
	var arrays: Array = model.mesh_shell()
	if arrays.is_empty():
		for node in [_far, _shadow]:
			if node != null:
				node.queue_free()
		_far = null
		_shadow = null
		return
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, VoxGenerator.material())
	if _far == null:
		_far = MeshInstance3D.new()
		_far.name = "Far"
		_far.visibility_range_begin = far_distance
		_far.visibility_range_begin_margin = FAR_MARGIN
		add_child(_far)
		_shadow = MeshInstance3D.new()
		_shadow.name = "Shadow"
		_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		_shadow.visibility_range_end = far_distance
		_shadow.visibility_range_end_margin = FAR_MARGIN
		add_child(_shadow)
	_far.mesh = mesh
	_shadow.mesh = mesh


## Puts `arrays` on section `id`'s instance in `parts` (making it), or frees it when empty.
func _show(parts: Dictionary[int, MeshInstance3D], id: int, arrays: Array, material: Material, part_name: String) -> void:
	if arrays.is_empty():
		if parts.has(id):
			parts[id].queue_free()
			parts.erase(id)
		return
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	if not parts.has(id):
		var part := MeshInstance3D.new()
		part.name = part_name
		if far_distance > 0.0:
			part.visibility_range_end = far_distance
			part.visibility_range_end_margin = FAR_MARGIN
			# The shell casts this model's shadows.
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(part)
		parts[id] = part
	parts[id].mesh = mesh


## The see-through look: the voxels' own colour at about a third, with some shine, both sides.
static func glass_material() -> StandardMaterial3D:
	if _glass == null:
		_glass = StandardMaterial3D.new()
		_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_glass.vertex_color_use_as_albedo = true
		_glass.vertex_color_is_srgb = true
		_glass.albedo_color = Color(1.0, 1.0, 1.0, 0.32)
		_glass.metallic = 0.1
		_glass.roughness = 0.08
		_glass.specular = 0.8
		_glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _glass


## The see-through section meshes drawn now, for tests and tools.
func clear_meshes() -> Array[Mesh]:
	var out: Array[Mesh] = []
	for part: MeshInstance3D in _clear_parts.values():
		out.append(part.mesh)
	return out


## The section meshes drawn now, for tests and tools.
func chunk_meshes() -> Array[Mesh]:
	var out: Array[Mesh] = []
	for part: MeshInstance3D in _parts.values():
		out.append(part.mesh)
	return out


## The shell drawn past `far_distance` (null without one).
func far_mesh() -> Mesh:
	return _far.mesh if _far != null else null


## How many mesh instances this model is drawn with (both layers, shell not counted).
func part_count() -> int:
	return _parts.size() + _clear_parts.size()


func _clear() -> void:
	for part: MeshInstance3D in _parts.values():
		part.queue_free()
	_parts.clear()
	for part: MeshInstance3D in _clear_parts.values():
		part.queue_free()
	_clear_parts.clear()
	for node in [_far, _shadow]:
		if node != null:
			node.queue_free()
	_far = null
	_shadow = null
	_shell_dirty = false
