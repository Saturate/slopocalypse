class_name VoxelChunkedMesh
extends Node3D
## Draws a `VoxelModel` as one mesh per section of chunks of 16 cells, 4 x 4 x 4 chunks
## (9.6 m at 0.15 m voxels) unless told otherwise, so a building is a handful of mesh
## instances rather than hundreds: each instance is a draw call per pass, and a city of them
## was fifteen thousand. Models that get shot at (`editable`, set before the first
## `refresh()`) use `sections.editable_chunks` from voxkit.json (1: a chunk each, as cheap
## per bullet hole as meshing one chunk), because an edit re-joins its whole section. Once a section is edited the model keeps its
## chunks' meshes, so later edits mesh only the chunks they touch; sections never edited keep
## nothing. Call `refresh()` after editing; it replaces just the changed sections. One mesh
## instance per section rather than one surface per section, because an `ArrayMesh` surface
## cannot be replaced on its own.
##
## Models that are not `editable` get a stand-in, made on voxkit's mesher threads
## (docs/decisions/0033): past `sections.far_distance` metres only their outside is drawn,
## neighbours of about one colour as one face, and their shadow comes at any distance from a
## mesh of the same walls and rooms without their colours. One drawn gradually asks for it
## first, so a town far off stands before the insides of its houses do.

## A model drawn with `refresh_gradually` is all there.
signal drawn

const CONFIG := "res://modules/voxkit/data/voxkit.json"
## Editable section size when the data leaves it out.
const FALLBACK_EDITABLE_CHUNKS := 1

var model: VoxelModel:
	set(value):
		model = value
		_clear()
		_sized = false
## True for a model that gets shot at or broken: drawn in smaller sections.
var editable := false

static var _config := {}
## True when the model draws some materials see-through (`VoxelModel.set_clear_materials`):
## each section then has a second, see-through mesh for them.
var layered := false

## The look of see-through voxels (glass): their own colour, mostly clear, with the sky in it.
static var _glass: ShaderMaterial
static var _surfaces: ShaderMaterial

## The stand-in's looks: walls, and panes over a room's dim colour.
static var _far_walls: StandardMaterial3D
static var _far_glass: ShaderMaterial

## Drawn before lit panes (-1) and smoke (0): sorted by distance alone, whole sections of glass
## behind a cloud showed through it.
const BEHIND_SMOKE := -2
## Share of the far distance by which near panes look like the stand-in's.
const SOLID_BY := 0.95
## Metres from a house's corners at which its panes are still quite clear, and the share of
## `SOLID_BY` past which even a big house's have begun to turn solid.
const CLEAR_ROUND := 15.0
const TURNS_BY := 0.8
## Chunks meshed between looks at the clock while drawing gradually: a few ms at most.
const CHUNKS_A_STEP := 4
## The loading screen waits for the sections of models this many far distances round the camera.
const LOADED_ROUND := 1.5
## Everything still drawing a section at a time (`refresh_gradually`), all in the tree.
static var _drawing: Array[VoxelChunkedMesh] = []
static var _drawn_frame := -1
## Whether a stand-in is wanted that no job has been started for yet.
var _far_wanted := false
## How its panes look once it has had a stand-in, kept while a new one is made.
var _panes: ShaderMaterial
## Whether the model has changed since its stand-in was asked for.
var _far_stale := true
## Mesher jobs for the stand-in: walls, glass, shadow. Empty when none are out.
var _far_jobs := PackedInt64Array()
## Changed sections being meshed again on the mesher threads: section id -> its jobs, walls and
## glass.
var _edited: Dictionary[int, PackedInt64Array] = {}
## Others drawing what this model has just lost (`redraw_after`).
var _instead: Array[VoxelChunkedMesh] = []
## What is drawn past the far distance; its walls decide for the rest whether that is now.
var _far: Array[MeshInstance3D] = []
## Whether the section size has been set on the model yet.
var _sized := false
## Section id -> its mesh instance (sections with nothing to draw have none).
var _parts: Dictionary[int, MeshInstance3D] = {}
## Section id -> its see-through mesh instance.
var _clear_parts: Dictionary[int, MeshInstance3D] = {}


## Rebuilds the sections changed since the last refresh. Returns how many it rebuilt.
func refresh() -> int:
	var rebuilt := _rebuild(func() -> Dictionary: return model.remesh_dirty_sections())
	_far_stale = true
	_finish()
	return rebuilt


## Draws the model a section at a time as `FrameBudget` allows, for one nobody is waiting to
## see change: a whole building at once took a quarter of a second. Of all the models drawing
## like this the one nearest the camera goes first. Edits meanwhile go
## through `redraw()`. Not for one replacing something that stands: its walls would be gone for a while.
func refresh_gradually() -> void:
	if not FrameBudget.limited:
		refresh()
		return
	if not _drawing.has(self):
		_drawing.append(self)
	_want_far()
	set_process(true)


## Shows an edit: at once, or when its turn comes for a model still drawing gradually. A
## `refresh()` would draw all the rest of that one with it.
func redraw() -> void:
	if is_drawing():
		_outdate_far()
	else:
		refresh()


## Shows an edit once the mesher threads have it, a few frames on: for a model in large
## sections, where joining one again takes longer than a frame has. What stood there is drawn
## until then.
func redraw_soon() -> void:
	if model == null or is_drawing():
		_outdate_far()
		return
	_far_stale = true
	if not FrameBudget.limited:
		refresh()
		return
	VoxShading.ensure()
	var t := Prof.start()
	var started := model.remesh_edited_start()
	for id: int in started:
		_drop(_edited.get(id, PackedInt64Array()))
		_edited[id] = started[id]
	Prof.stop(&"voxkit/remesh_start", t)
	set_process(true)
	if not model.is_drawn():
		refresh_gradually()


## As `redraw_soon`, for a model never drawn: all of it is meshed on the mesher threads.
func draw_soon() -> void:
	if model == null:
		return
	if not FrameBudget.limited:
		refresh()
		return
	VoxShading.ensure()
	if editable and not _sized:
		model.set_section_chunks(editable_chunks())
	_sized = true
	var t := Prof.start()
	_edited = {}
	var started := model.remesh_undrawn_start()
	for id: int in started:
		_edited[id] = started[id]
	Prof.stop(&"voxkit/remesh_start", t)
	set_process(true)


## As `redraw_soon`, for a model that lost something `instead` now draws in the same place: what
## stood there stays until all of those are up, or there would be a gap. The stand-in goes then
## too, since from far off it would show the lost part standing until the next one is made.
func redraw_after(instead: Array[VoxelChunkedMesh]) -> void:
	_instead.append_array(instead)
	redraw_soon()


## Whether all of the model as it is now is on screen, near by.
func is_up() -> bool:
	return not is_drawing() and _edited.is_empty()


func _waits_for_others() -> bool:
	for other: Variant in _instead:
		if is_instance_valid(other) and not (other as VoxelChunkedMesh).is_up():
			return true
	return false


## Puts up the changed sections whose jobs are done, as the frame allows.
func _take_edited() -> void:
	if _waits_for_others():
		FrameBudget.expect()
		return
	for id: int in _edited.keys():
		var jobs := _edited[id]
		if not VoxelModel.mesh_ready(jobs[0]) or not VoxelModel.mesh_ready(jobs[1]):
			FrameBudget.expect()
			continue
		if not FrameBudget.open(&"mesh_sections"):
			return
		var t := Prof.start()
		_edited.erase(id)
		_show(_parts, id, VoxelModel.mesh_take(jobs[0]), surface_material() if layered else VoxGenerator.material(), "Section%d" % id)
		var glass := VoxelModel.mesh_take(jobs[1])
		if layered:
			_show(_clear_parts, id, glass, _panes if _panes != null else glass_material(), "Glass%d" % id)
		Prof.stop(&"voxkit/remesh_take", t)
	if _edited.is_empty():
		if not _instead.is_empty():
			_instead.clear()
			_clear_far()
		_want_far()


static func _drop(jobs: PackedInt64Array) -> void:
	for job in jobs:
		VoxelModel.mesh_drop(job)


## Whether sections are still to come (`drawn` fires when the last is in).
func is_drawing() -> bool:
	return _drawing.has(self)


## Draws everything still drawing gradually now, for tools that put a place up at once.
static func finish_all() -> void:
	for mesh: VoxelChunkedMesh in _drawing.duplicate():
		mesh.refresh()


func _ready() -> void:
	set_process(is_drawing() or _far_wanted or not _edited.is_empty())


func _enter_tree() -> void:
	if model != null and model.is_drawn() and _far.is_empty() and part_count() > 0:
		_want_far()


func _exit_tree() -> void:
	_drawing.erase(self)
	_drop_far_jobs()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for jobs: PackedInt64Array in _edited.values():
			_drop(jobs)


## The first of them to run in a frame draws for all.
func _process(_delta: float) -> void:
	if not is_drawing():
		if _edited.is_empty():
			_step_far()
		else:
			_take_edited()
		return
	_step_far()
	var frame := Engine.get_process_frames()
	if frame == _drawn_frame:
		return
	_drawn_frame = frame
	var camera := get_viewport().get_camera_3d()
	var eye := camera.global_position if camera != null else global_position
	while not _drawing.is_empty():
		var next := _nearest(eye)
		# The loading screen need not wait for the inside of a house that shows as its stand-in.
		if FrameBudget.is_rushing() and not next._shows_inside(eye):
			return
		if not FrameBudget.open(&"mesh_sections"):
			return
		next._rebuild(func() -> Dictionary: return next.model.remesh_some(CHUNKS_A_STEP))
		if next.model == null or next.model.is_drawn():
			next._finish()


## Whether someone at `eye` can see its sections, or could after a few steps.
func _shows_inside(eye: Vector3) -> bool:
	return editable or far_distance() <= 0.0 or global_position.distance_to(eye) < far_distance() * LOADED_ROUND


## The next to draw a piece of: the nearest of those with nothing else to show, then the nearest
## of the rest.
static func _nearest(to: Vector3) -> VoxelChunkedMesh:
	var best: VoxelChunkedMesh = null
	var best_d := INF
	var best_shows := false
	for mesh in _drawing:
		var shows := mesh._shows_inside(to)
		if best_shows and not shows:
			continue
		var d := mesh.global_position.distance_squared_to(to)
		if best == null or d < best_d or (shows and not best_shows):
			best = mesh
			best_d = d
			best_shows = shows
	return best


func _finish() -> void:
	var was_drawing := is_drawing()
	_drawing.erase(self)
	set_process(not _edited.is_empty() or _far_wanted or not _far_jobs.is_empty())
	if _far_stale:
		_want_far()
	if was_drawing:
		drawn.emit()


## The model changed while it is still being drawn: its stand-in may be all there is to see, so
## it gets a new one now. One not started yet will have the change in it.
func _outdate_far() -> void:
	if is_drawing() and not _far_wanted:
		_want_far()


## Asks for a stand-in of the model as it is now. Only in the tree: a mesh made elsewhere (a
## lamp's look) is never seen from far off.
func _want_far() -> void:
	_drop_far_jobs()
	if editable or model == null or not is_inside_tree() or far_distance() <= 0.0 or not FrameBudget.limited:
		return
	_far_wanted = true
	_far_stale = false
	set_process(true)


func _step_far() -> void:
	if _far_wanted:
		# Starting copies the model's cells.
		if FrameBudget.open(&"mesh_far"):
			_far_wanted = false
			var t := Prof.start()
			_far_jobs = model.mesh_far_start()
			Prof.stop(&"voxkit/far_start", t)
	elif _far_jobs.is_empty():
		set_process(is_drawing())
	else:
		_take_far()


func _drop_far_jobs() -> void:
	_far_wanted = false
	for job in _far_jobs:
		VoxelModel.mesh_drop(job)
	_far_jobs.clear()


## Puts the stand-in up once all of it is meshed.
func _take_far() -> void:
	for job in _far_jobs:
		if not VoxelModel.mesh_ready(job):
			FrameBudget.expect()
			return
	if not FrameBudget.open(&"mesh_far"):
		return
	set_process(is_drawing())
	var t := Prof.start()
	var arrays: Array[Array] = []
	for job in _far_jobs:
		arrays.append(VoxelModel.mesh_take(job))
	_far_jobs.clear()
	show_far(arrays[0], arrays[1], arrays[2])
	Prof.stop(&"voxkit/far", t)


## Draws `walls` and `glass` past the far distance in place of the sections, and has `shadow`
## cast the shadow of both. Lamps draw the shadow of everything near them whatever its
## distance from the camera, so only one mesh may cast. All of it hangs on the walls' own distance
## (`visibility_parent`): sections measuring for themselves would leave gaps at the change.
func show_far(walls: Array, glass: Array, shadow: Array) -> void:
	_clear_far()
	if walls.is_empty() or shadow.is_empty():
		return
	var outside := _far_part("Far", walls, far_wall_material())
	outside.visibility_range_begin = far_distance()
	outside.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if not glass.is_empty():
		var panes := _far_part("FarGlass", glass, far_glass_material())
		panes.visibility_range_begin = far_distance()
		panes.custom_aabb = outside.mesh.get_aabb()
		panes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var caster := _far_part("Shadow", shadow, VoxGenerator.material())
	caster.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	_panes = _turning_panes(outside.mesh.get_aabb())
	for part: MeshInstance3D in _clear_parts.values():
		(part.mesh as ArrayMesh).surface_set_material(0, _panes)
	for part: MeshInstance3D in _parts.values() + _clear_parts.values():
		_near_only(part)


func _far_part(part_name: String, arrays: Array, material: Material) -> MeshInstance3D:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	var part := MeshInstance3D.new()
	part.name = part_name
	part.mesh = mesh
	add_child(part)
	_far.append(part)
	return part


## Hides `part` while the stand-in is drawn, and leaves its shadow to the shadow mesh.
func _near_only(part: MeshInstance3D) -> void:
	part.visibility_parent = part.get_path_to(_far[0])
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _clear_far() -> void:
	for part: MeshInstance3D in _parts.values() + _clear_parts.values():
		part.visibility_parent = NodePath()
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for part in _far:
		part.queue_free()
	_far.clear()


## Both sides, so nobody behind the house shows through its panes and its missing rooms.
static func far_wall_material() -> StandardMaterial3D:
	if _far_walls == null:
		_far_walls = VoxGenerator.material().duplicate()
		_far_walls.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _far_walls


## Mirrors the sky as the near panes do, but solid: there is no room behind it. People show
## through (see the shader).
static func far_glass_material() -> ShaderMaterial:
	if _far_glass == null:
		_far_glass = ShaderMaterial.new()
		_far_glass.shader = load("res://modules/voxkit/shaders/far_glass.gdshader")
		_far_glass.render_priority = Material.RENDER_PRIORITY_MIN
	return _far_glass


func _rebuild(remesh: Callable) -> int:
	if model == null:
		return 0
	VoxShading.ensure()
	if editable and not _sized:
		model.set_section_chunks(editable_chunks())
	_sized = true
	var t := Prof.start()
	var rebuilt: Dictionary = remesh.call()
	for key: Variant in rebuilt:
		var id := int(key)
		var pair: Array = rebuilt[key]
		# What its jobs would give is older than this.
		if _edited.has(id):
			_drop(_edited[id])
			_edited.erase(id)
		_show(_parts, id, pair[0], surface_material() if layered else VoxGenerator.material(), "Section%d" % id)
		if layered:
			_show(_clear_parts, id, pair[1], _panes if _panes != null else glass_material(), "Glass%d" % id)
	Prof.stop(&"voxkit/remesh", t)
	return rebuilt.size()


## Section side in chunks for models that get edited (voxkit.json `sections.editable_chunks`).
static func editable_chunks() -> int:
	return maxi(1, int(_sections()["editable_chunks"]))


## Metres past which a model is drawn as its stand-in (voxkit.json `sections.far_distance`; 0
## draws every model whole at any distance).
static func far_distance() -> float:
	return float(_sections()["far_distance"])


static func _sections() -> Dictionary:
	if _config.is_empty():
		_config = {"editable_chunks": FALLBACK_EDITABLE_CHUNKS, "far_distance": 0.0}
		var data: Variant = Data.load_json(CONFIG)
		var sections: Variant = (data as Dictionary).get("sections") if data is Dictionary else null
		if sections is Dictionary and Data.require(CONFIG + " sections", sections, {"editable_chunks": TYPE_FLOAT, "far_distance": TYPE_FLOAT}):
			_config = sections
	return _config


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
		add_child(part)
		parts[id] = part
		if not _far.is_empty():
			_near_only(part)
	parts[id].mesh = mesh


## Walls drawn with what they are made of: bricks, plaster, tiles, boards.
static func surface_material() -> ShaderMaterial:
	if _surfaces == null:
		_surfaces = ShaderMaterial.new()
		_surfaces.shader = load("res://modules/voxkit/shaders/voxel_surface.gdshader")
		for name: String in ["brick", "concrete", "reinforced_concrete", "cladding", "plaster", "lath", "roof_tile", "wood"]:
			_surfaces.set_shader_parameter(name, VoxMaterials.index_of(name))
	return _surfaces


## The see-through look: the voxels' own colour at about a third, with the sky in it.
static func glass_material() -> ShaderMaterial:
	if _glass == null:
		_glass = ShaderMaterial.new()
		_glass.shader = load("res://modules/voxkit/shaders/glass.gdshader")
		_glass.render_priority = BEHIND_SMOKE
	return _glass


## The see-through look of a house whose stand-in fills `box`: solid by the distance at which the
## stand-in takes over, which is measured to the box's middle.
static func _turning_panes(box: AABB) -> ShaderMaterial:
	var made: ShaderMaterial = glass_material().duplicate()
	var solid_by := far_distance() * SOLID_BY
	made.set_shader_parameter(&"house", box.get_center())
	made.set_shader_parameter(&"solid_by", solid_by)
	made.set_shader_parameter(&"clear_to", minf(box.size.length() / 2.0 + CLEAR_ROUND, solid_by * TURNS_BY))
	return made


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


## How many mesh instances this model is drawn with (both layers).
func part_count() -> int:
	return _parts.size() + _clear_parts.size()


func _clear() -> void:
	_drop_far_jobs()
	_panes = null
	for jobs: PackedInt64Array in _edited.values():
		_drop(jobs)
	_edited.clear()
	_clear_far()
	for part: MeshInstance3D in _parts.values():
		part.queue_free()
	_parts.clear()
	for part: MeshInstance3D in _clear_parts.values():
		part.queue_free()
	_clear_parts.clear()
