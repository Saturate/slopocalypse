class_name BodyWardrobe
extends Node
## Clients: makes every look people can have, each uniform and every civilian's clothes
## (CivilianClothes), while the game loads, so a street filling with people builds nothing (#416).
## They are drawn on worker threads, all at once; the main thread takes one finished look a frame.
## Tells `player.look_made` {skeleton, arrays} for each, wearing it, for modules that work out
## something per body mesh (`arrays`: what each of its meshes was made of, by node name). Goes
## away when it is done.

const BODY := "res://modules/player/scenes/player_body.tscn"
const WORN: Array[String] = ["Mesh", "Arms"]

## What the usual body's meshes are made of, before any dye, and their materials.
static var _plain: Array[Array] = []
static var _cloth: Array[Material] = []
## The usual body in each uniform asked for.
static var _dyed: Dictionary[Color, BodyMeshJob] = {}

## enemies.json's `civilians.wardrobe`.
var wardrobe: Dictionary = {}

## The uniform tints soldiers can wear ([r, g, b] each).
var tints: Array = []

var _body: Node3D
var _waiting: Array[BodyMeshJob] = []


func _ready() -> void:
	_body = (load(BODY) as PackedScene).instantiate() as Node3D
	for tint: Array in tints:
		var job := _uniform(tint)
		if job not in _waiting:
			_waiting.append(job)
	var skeleton := _body.get_node(^"Skeleton") as Skeleton3D
	for look in int(wardrobe.get("looks", 1.0)):
		_waiting.append(CivilianClothes.job(skeleton, look, wardrobe))


func _exit_tree() -> void:
	for job in _waiting:
		job.wait()
	if is_instance_valid(_body):
		_body.free()


func _process(_delta: float) -> void:
	if _waiting.is_empty():
		queue_free()
		set_process(false)
		return
	FrameBudget.expect()
	if not _waiting[0].is_drawn():
		return
	var prof := Prof.start()
	var job: BodyMeshJob = _waiting.pop_front()
	var skeleton := _body.get_node(^"Skeleton") as Skeleton3D
	_put_on(skeleton, job)
	var arrays := {}
	for i in WORN.size():
		arrays[WORN[i]] = job.arrays(i)
	EventBus.publish(&"player.look_made", {"skeleton": skeleton, "arrays": arrays})
	job.let_go()
	Prof.stop(&"enemies/looks", prof)


## Puts the usual body's meshes on `skeleton` with their cloth dyed `tint` ([r, g, b]). Everyone
## in a tint shares one pair, and what others have worked out about them.
static func dye(skeleton: Skeleton3D, tint: Array) -> void:
	if skeleton != null:
		_put_on(skeleton, _uniform(tint))


static func _put_on(skeleton: Skeleton3D, job: BodyMeshJob) -> void:
	var meshes := job.meshes()
	for i in WORN.size():
		(skeleton.get_node(WORN[i]) as MeshInstance3D).mesh = meshes[i]


static func _uniform(tint: Array) -> BodyMeshJob:
	var colour := Color(float(tint[0]), float(tint[1]), float(tint[2]))
	if _plain.is_empty():
		var body := (load(BODY) as PackedScene).instantiate()
		for part in WORN:
			var mesh := (body.get_node("Skeleton/" + part) as MeshInstance3D).mesh
			_plain.append(mesh.surface_get_arrays(0))
			_cloth.append(mesh.surface_get_material(0))
		body.free()
	if not _dyed.has(colour):
		var plain := _plain
		var cloth := _cloth
		_dyed[colour] = BodyMeshJob.start(func() -> Array[ImporterMesh]:
			var out: Array[ImporterMesh] = []
			for i in plain.size():
				out.append(BodyShape.tinted(plain[i], cloth[i], colour))
			return out)
	return _dyed[colour]
