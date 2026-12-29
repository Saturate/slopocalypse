class_name TreeDamage
extends Node
## Trees taking damage and coming down, for SceneryScatter (which owns where trees stand).
##
## The server counts bullets per trunk and decides when a tree falls and where it is cut:
## at the average height of the shots, or low down for an explosion. Every machine then
## cuts it there: the trunk's collision becomes a stump, and clients draw that one tree again
## from its own shape (TreeShape) in two parts, a stump left standing and the top that tips
## over from the cut, both notched where the bullets went in. They are drawn on worker threads,
## as each takes several milliseconds, and the standing tree stays until they are ready.
##
## Shots throw bark splinters on clients; the bites they leave are remembered per tree so
## the notch shows when it falls.
##
## The top's crown squashes as it lands, then dries out over `tree_wither_seconds`: the top
## is drawn again a few times with its leaves browner and thinner until only the bare trunk and
## branches are left. Its age travels with it, so a late joiner sees it as dry as everyone.

const BARK := Color(0.33, 0.24, 0.16)
## A bullet's bite out of a trunk, in metres.
const BITE := 0.22
## How far a felled top tips: not quite flat, as if it came to rest on its branches.
const FALL_ANGLE := PI * 0.47
## Explosions cut trees between these heights above the foot.
const BLAST_CUT_MIN := 0.3
const BLAST_CUT_MAX := 1.6
## Bullet cuts never go higher than this share of the trunk's collision height.
const CUT_MAX_SHARE := 0.9
## The top is drawn again this many times as it withers.
const WITHER_STEPS := 3
## How long the crown takes to squash once the top has landed.
const COLLAPSE_SECONDS := 0.35
## The crown spreads sideways by this share of how much it squashes.
const COLLAPSE_SPREAD := 0.25

var scatter: SceneryScatter
var visual := false
var config: Dictionary = {}

## Felled trees for good: id -> {direction, cut, blast (Vector4: local centre, radius),
## since (Time.get_ticks_msec() when it fell here, minus any age it arrived with)}.
var _felled: Dictionary[Vector2i, Dictionary] = {}
## Server: local heights of the bullets each standing tree has taken.
var _hits: Dictionary[Vector2i, PackedFloat32Array] = {}
## Clients: bullet bites per tree in the tree model's own space (x, y, z, radius).
var _bites: Dictionary[Vector2i, Array] = {}
## Clients: trees being drawn again, oldest first: {id, animate, wither, task, drawn (what the
## task leaves: {top, and stump the first time})}.
var _jobs: Array[Dictionary] = []
## Clients: the fallen top of each felled tree in a loaded chunk (meta `wither`: how dry it is).
var _tops: Dictionary[Vector2i, MeshInstance3D] = {}


func is_felled(id: Vector2i) -> bool:
	return _felled.has(id)


func felled() -> Dictionary[Vector2i, Dictionary]:
	return _felled


## Seconds since tree `id` fell (0 if it is standing).
func age(id: Vector2i) -> float:
	if not _felled.has(id):
		return 0.0
	return (Time.get_ticks_msec() - int(_felled[id]["since"])) / 1000.0


## How withered tree `id`'s top is by now, in WITHER_STEPS steps from 0 (green) to 1 (bare).
func wither_of(id: Vector2i) -> float:
	var t := clampf(age(id) / maxf(float(config["tree_wither_seconds"]), 0.001), 0.0, 1.0)
	return floorf(t * WITHER_STEPS) / WITHER_STEPS


## Server: a bullet hit the trunk `id` at `point`. Once it has taken `tree_hits`, returns
## {cut} for felling it there; otherwise null.
func server_shoot(id: Vector2i, point: Vector3) -> Variant:
	if _felled.has(id):
		return null
	var heights: PackedFloat32Array = _hits.get(id, PackedFloat32Array())
	heights.append(_local(id, point).y)
	_hits[id] = heights
	if heights.size() < int(config["tree_hits"]):
		return null
	_hits.erase(id)
	var sum := 0.0
	for h in heights:
		sum += h
	var top := float(scatter.tree_record(id)["trunk_height"]) * CUT_MAX_SHARE
	return {"cut": clampf(sum / heights.size(), BLAST_CUT_MIN, top)}


## Server: what an explosion at `center` does to tree `id`: where it is cut, and the chunk
## of tree the blast takes with it (local centre and radius).
func server_blast(id: Vector2i, center: Vector3, radius: float) -> Dictionary:
	var local := _local(id, center)
	var scale := _scale(id)
	return {"cut": clampf(local.y, BLAST_CUT_MIN, BLAST_CUT_MAX), "blast": Vector4(local.x, local.y, local.z, radius * 0.6 / scale)}


## Clients: a bullet bit the trunk `id` at `point`: splinters fly, and the bite is kept
## for when the tree comes down.
func bite(id: Vector2i, point: Vector3, from: Vector3) -> void:
	if not visual or _felled.has(id):
		return
	VoxelDebris.burst(scatter, point, (from - point).normalized(), BARK, &"tree")
	if scatter.is_outdated(id.x):
		return
	var local := _local(id, point)
	var bites: Array = _bites.get(id, [])
	bites.append(Vector4(local.x, local.y, local.z, BITE / _scale(id)))
	_bites[id] = bites


## Drops the bites in chunk `chunk`'s trees, whose ids are about to mean other trees.
func forget_bites(chunk: int) -> void:
	for id: Vector2i in _bites.keys():
		if id.x == chunk:
			_bites.erase(id)


## Drops what is being drawn for chunk `chunk`, which is going: it would go to the trees of the
## one that takes its place, which asks for its own.
func drop_jobs(chunk: int) -> void:
	for job in _jobs.duplicate():
		if (job["id"] as Vector2i).x == chunk:
			_let_go(job)


## The worker pool wants every task waited for, wanted or not.
func _let_go(job: Dictionary) -> void:
	WorkerThreadPool.wait_for_task_completion(int(job["task"]))
	_jobs.erase(job)


func _exit_tree() -> void:
	for job in _jobs.duplicate():
		_let_go(job)


## Every machine: tree `id` is cut at `cut` (metres above its foot) and the top falls
## towards `direction`. Remembered, so its chunk comes back with it down. `seconds_ago` is
## for trees a late joiner hears about: those lie still, already as dry as they are by now.
func fell(id: Vector2i, direction: Vector3, cut: float, blast: Vector4 = Vector4.ZERO, seconds_ago: float = 0.0) -> void:
	if _felled.has(id):
		return
	var flat := Vector3(direction.x, 0.0, direction.z)
	var since := Time.get_ticks_msec() - int(seconds_ago * 1000.0)
	_felled[id] = {"direction": flat.normalized() if flat.length() > 0.01 else Vector3.FORWARD, "cut": cut, "blast": blast, "since": since}
	_hits.erase(id)
	# Its chunk takes it down when it is built.
	if scatter.tree_record(id).is_empty() or scatter.is_outdated(id.x):
		return
	apply(id, seconds_ago <= 0.0)
	if visual:
		var at := scatter.tree_record(id)["xform"] as Transform3D
		VoxelDebris.burst(scatter, at * Vector3(0.0, cut, 0.0), Vector3.UP, BARK, &"tree_cut")
		if blast.w > 0.0:
			VoxelDebris.burst(scatter, at * Vector3(blast.x, blast.y, blast.z), Vector3.UP, _leaf_colour(id), &"tree_blast")


## A felled tree in a loaded chunk: its trunk collision becomes the stump, its sight blocker
## goes, and on clients its two parts are queued for building.
func apply(id: Vector2i, animate: bool) -> void:
	var tree := scatter.tree_record(id)
	var info := _felled[id]
	var leaves := tree["leaves"] as CollisionShape3D
	if is_instance_valid(leaves):
		# Disabled now, so the same physics step stops hitting it; freed after.
		leaves.disabled = true
		leaves.queue_free()
	var trunk := tree["trunk"] as CollisionShape3D
	if is_instance_valid(trunk):
		var capsule := (trunk.shape as CapsuleShape3D).duplicate() as CapsuleShape3D
		var stump := maxf(float(info["cut"]) * _scale(id), capsule.radius * 2.0)
		capsule.height = stump
		trunk.shape = capsule
		trunk.position = (tree["at"] as Vector3) + Vector3.UP * stump * 0.5
		trunk.set_meta(&"stump", true)
	if visual:
		_draw(id, true, animate)


## Has tree `id` drawn as it is now, with its stump when that isn't standing yet.
func _draw(id: Vector2i, with_stump: bool, animate: bool) -> void:
	var shape: TreeShape = scatter.tree_variant(id)["shape"]
	var cut: float = _felled[id]["cut"]
	var bites := (_bites.get(id, []) as Array).duplicate()
	var blast: Vector4 = _felled[id]["blast"]
	if blast.w > 0.0:
		bites.append(blast)
	var wither := wither_of(id)
	var drawn := {}
	var task := WorkerThreadPool.add_task(func() -> void:
		if with_stump:
			drawn["stump"] = shape.stump(cut, bites)
		drawn["top"] = shape.top(cut, bites, wither), true, "felled tree")
	_jobs.append({"id": id, "animate": animate, "wither": wither, "task": task, "drawn": drawn})


## Puts in one drawn tree a frame, hiding the standing one at that moment, so nothing flickers.
func _process(_delta: float) -> void:
	var prof := Prof.start()
	_process_tick(_delta)
	Prof.stop(&"world/tree_damage:frame", prof)


func _process_tick(_delta: float) -> void:
	if visual:
		_queue_withering()
	if _jobs.is_empty() or not WorkerThreadPool.is_task_completed(int(_jobs[0]["task"])):
		return
	var job := _jobs[0]
	_let_go(job)
	var id: Vector2i = job["id"]
	if scatter.tree_record(id).is_empty():
		return
	var drawn: Dictionary = job["drawn"]
	if drawn.has("stump"):
		_add_stump(id, TreeLook.felled(drawn["stump"]))
		_add_top(id, TreeLook.felled(drawn["top"]), job["wither"], bool(job["animate"]))
		return
	var top: MeshInstance3D = _tops.get(id)
	if is_instance_valid(top):
		top.mesh = TreeLook.felled(drawn["top"])
		top.set_meta(&"wither", job["wither"])


## A fallen top that has dried out a step further is drawn again, drier.
func _queue_withering() -> void:
	for id: Vector2i in _tops.keys():
		var top := _tops[id]
		if not is_instance_valid(top):
			_tops.erase(id)
			continue
		if wither_of(id) <= float(top.get_meta(&"wither", 0.0)):
			continue
		if _jobs.any(func(j: Dictionary) -> bool: return j["id"] == id):
			continue
		_draw(id, false, false)


func _add_stump(id: Vector2i, mesh: Mesh) -> void:
	var stump := MeshInstance3D.new()
	stump.name = "Stump%d" % id.y
	stump.mesh = mesh
	stump.transform = scatter.tree_record(id)["xform"]
	stump.visibility_range_end = float(config["load_distance"])
	scatter.chunk_node(id.x).add_child(stump)


## The top hangs from a pivot at the cut, tips over and slides down to lie on the ground,
## then its crown squashes under its own weight and sheds leaves.
func _add_top(id: Vector2i, mesh: Mesh, wither: float, animate: bool) -> void:
	var tree := scatter.tree_record(id)
	var info := _felled[id]
	var xform: Transform3D = tree["xform"]
	var cut: float = info["cut"]
	var pivot := Node3D.new()
	pivot.name = "Felled%d" % id.y
	var top := MeshInstance3D.new()
	top.mesh = mesh
	top.transform = Transform3D(xform.basis, xform.basis * Vector3(0.0, -cut, 0.0))
	top.visibility_range_end = float(config["load_distance"])
	top.set_meta(&"wither", wither)
	pivot.add_child(top)
	scatter.chunk_node(id.x).add_child(pivot)
	scatter.hide_standing_tree(id)
	_tops[id] = top
	var start := xform * Vector3(0.0, cut, 0.0)
	var rest := (tree["at"] as Vector3) + Vector3.UP * float(tree["radius"])
	var axis := Vector3.UP.cross(info["direction"] as Vector3).normalized()
	var collapse := float(config["tree_collapse"])
	# t: how far it has tipped; s: how far the crown has squashed (flatter, a little wider).
	var pose := func(t: float, s: float) -> void:
		var k := collapse * s
		var squash := Basis.from_scale(Vector3(1.0 + k * COLLAPSE_SPREAD, 1.0 - k, 1.0 + k * COLLAPSE_SPREAD))
		pivot.transform = Transform3D(squash * Basis(axis, FALL_ANGLE * t), start.lerp(rest, t * t))
	if not animate:
		pose.call(1.0, 1.0)
		return
	pose.call(0.0, 0.0)
	var leaves := _leaf_colour(id)
	# Slow to start, then faster: it leans, then goes; on landing the crown gives way.
	var tween := pivot.create_tween()
	tween.tween_method(func(t: float) -> void: pose.call(t, 0.0), 0.0, 1.0, float(config["tree_fall_seconds"])).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_callback(func() -> void:
		var crown := pivot.global_transform * top.transform * top.mesh.get_aabb().get_center()
		VoxelDebris.burst(scatter, crown, Vector3.UP, leaves, &"tree_crown"))
	tween.tween_method(func(s: float) -> void: pose.call(1.0, s), 0.0, 1.0, COLLAPSE_SECONDS).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _leaf_colour(id: Vector2i) -> Color:
	return (scatter.tree_variant(id)["shape"] as TreeShape).leaf_colour()


func _local(id: Vector2i, point: Vector3) -> Vector3:
	return (scatter.tree_record(id)["xform"] as Transform3D).affine_inverse() * point


func _scale(id: Vector2i) -> float:
	return (scatter.tree_record(id)["xform"] as Transform3D).basis.get_scale().x
