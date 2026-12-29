class_name BodyMeshJob
extends RefCounted
## A body's meshes drawn on a worker thread. A look takes 20 to 30 ms to draw, so a street
## filling with people must not wait for one; only handing it to the GPU is left for the main
## thread, which `meshes` does.

var _task := -1
var _drawn: Array[ImporterMesh] = []
var _meshes: Array[ArrayMesh] = []


## Starts `draw`, which returns an Array[ImporterMesh] and touches nothing that isn't its own.
static func start(draw: Callable) -> BodyMeshJob:
	var job := BodyMeshJob.new()
	var drawn := job._drawn
	job._task = WorkerThreadPool.add_task(func() -> void: drawn.assign(draw.call()), true, "body meshes")
	return job


func is_drawn() -> bool:
	return _task < 0 or WorkerThreadPool.is_task_completed(_task)


## The finished meshes, waiting for the thread if it is still drawing them.
func meshes() -> Array[ArrayMesh]:
	wait()
	if _meshes.is_empty():
		for one in _drawn:
			_meshes.append(one.get_mesh())
	return _meshes


## What mesh `i` was made of, without asking the GPU for it back. Empty after `let_go`.
func arrays(i: int) -> Array:
	wait()
	return _drawn[i].get_surface_arrays(0) if i < _drawn.size() else []


func wait() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


## Keeps only the finished meshes.
func let_go() -> void:
	meshes()
	_drawn.clear()
