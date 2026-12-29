class_name PartedModel
extends Node3D
## A model of named parts, each a MeshInstance3D standing where it hangs or sits, so one can
## be hidden, moved or left off. Its meshes are made once per `key` on a worker thread (a car
## takes too long for one frame) and shared by every copy, so many alike are drawn together,
## until the last copy leaves; the parts are added, and `shown` emitted, when they are ready.
## Never for a server.

signal shown

## Beyond this angle (degrees) the coarser versions seen from afar keep an edge.
const LOD_MERGE := 45.0
## `generate_lods` still asks for a split angle and ignores it.
const NO_SPLIT := 0.0

## By key: {task, places} while it is being made, then {parts} ([{name, at, mesh}]), and how
## many copies stand (`users`).
static var _made: Dictionary[String, Dictionary] = {}

var _key := ""
var _entry: Dictionary = {}


## A model of the parts `make` returns, [{name, at (Transform3D), mesh (ImporterMesh), cast
## (a GeometryInstance3D.ShadowCastingSetting, if not the usual)}], given
## what `materials` returns. Both run once for each `key`: `materials` here, because a shader
## loaded on another thread leaks, and `make` on a worker thread, where it may touch nothing but
## its own values.
static func of(key: String, materials: Callable, make: Callable) -> PartedModel:
	var model := PartedModel.new()
	model._key = key
	if not _made.has(key):
		var entry := {"users": 0}
		var ready_made: Array[Material] = materials.call()
		entry["task"] = WorkerThreadPool.add_task(func() -> void: entry["places"] = make.call(ready_made), false, "parted model")
		_made[key] = entry
	model._entry = _made[key]
	return model


## How many sets of meshes are kept or being made.
static func made_count() -> int:
	return _made.size()


## One part's mesh with its materials, coarser versions for far off included.
static func mesh_from(solid: PanelMesh, glass: PanelMesh, origin: Vector3, solid_material: Material, glass_material: Material) -> ImporterMesh:
	var mesh := ImporterMesh.new()
	mesh.add_surface(Mesh.PRIMITIVE_TRIANGLES, solid.arrays(origin), [], {}, solid_material, "solid", PanelMesh.format())
	if glass != null and not glass.is_empty():
		mesh.add_surface(Mesh.PRIMITIVE_TRIANGLES, glass.arrays(origin), [], {}, glass_material, "glass", PanelMesh.format())
	mesh.generate_lods(LOD_MERGE, NO_SPLIT, [])
	return mesh


func _ready() -> void:
	_show_when_ready()


func _process(_delta: float) -> void:
	_show_when_ready()


func _enter_tree() -> void:
	_entry["users"] = int(_entry["users"]) + 1
	_made[_key] = _entry


func _exit_tree() -> void:
	_entry["users"] = int(_entry["users"]) - 1
	if int(_entry["users"]) == 0:
		# Waited for: leaving the game with a task still running would drop it half done.
		_finish(_entry)
		_made.erase(_key)


## Waits for the parts and adds them now (captures, tests, the asset library).
func show_now() -> void:
	_finish(_entry)
	if is_processing():
		_show_when_ready()


func part(part_name: StringName) -> MeshInstance3D:
	return get_node_or_null(NodePath(part_name)) as MeshInstance3D


func parts() -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for child in get_children():
		if child is MeshInstance3D:
			out.append(child)
	return out


func triangles() -> int:
	var out := 0
	for p in parts():
		for i in p.mesh.get_surface_count():
			out += (p.mesh as ArrayMesh).surface_get_array_index_len(i) / 3
	return out


## What it takes up, in its own frame.
func bounds() -> AABB:
	var out := AABB()
	for p in parts():
		var box := p.transform * p.mesh.get_aabb()
		out = box if out.size == Vector3.ZERO else out.merge(box)
	return out


func _show_when_ready() -> void:
	if not _entry.has("parts"):
		if not WorkerThreadPool.is_task_completed(int(_entry["task"])):
			FrameBudget.expect()
			return
		_finish(_entry)
	set_process(false)
	for p: Dictionary in _entry["parts"]:
		var instance := MeshInstance3D.new()
		instance.name = str(p["name"])
		instance.mesh = p["mesh"]
		instance.transform = p["at"]
		instance.cast_shadow = p["cast"]
		add_child(instance)
	shown.emit()


## Turns what the worker thread left into meshes, waiting for it if it still runs.
static func _finish(entry: Dictionary) -> void:
	if entry.has("parts"):
		return
	WorkerThreadPool.wait_for_task_completion(int(entry["task"]))
	var t := Prof.start()
	var meshes: Dictionary[ImporterMesh, ArrayMesh] = {}
	var out: Array[Dictionary] = []
	for place: Dictionary in entry["places"]:
		var from: ImporterMesh = place["mesh"]
		if not meshes.has(from):
			meshes[from] = from.get_mesh()
		out.append({"name": place["name"], "at": place["at"], "mesh": meshes[from], "cast": place.get("cast", GeometryInstance3D.SHADOW_CASTING_SETTING_ON)})
	entry["parts"] = out
	entry.erase("places")
	Prof.stop(&"voxkit/parted_model", t)
