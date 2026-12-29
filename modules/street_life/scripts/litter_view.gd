class_name LitterView
extends Node3D
## Client: newspaper sheets and carrier bags sliding down the streets round you with the wind.
## They lie still between gusts, and a strong one lifts them. Nobody else sees the same ones.

const KINDS: Array[int] = [VoxTownLife.NEWSPAPER, VoxTownLife.BAG]
## Metres kept from a street's edge, where the cars stand.
const FROM_EDGE := 3.2
## Winds under this don't move anything.
const LEAST_WIND := 0.9
const GROW_SECONDS := 0.6
## How often it looks whether any street is near at all.
const LOOK_SECONDS := 0.5
## A bag lies on its side; a sheet lies as it was made.
const LAID: Array[float] = [0.0, 1.45]
const LIES_AT: Array[float] = [0.0, 0.08]

## street_life.json's `litter`.
var config: Dictionary = {}
## m/s along x and z.
var wind := Vector2.ZERO
var streets: Array = []

var _pieces: Array[Dictionary] = []
var _views: Array[MultiMeshInstance3D] = []
var _rng := RandomNumberGenerator.new()
var _time := 0.0
var _look_in := 0.0


func _ready() -> void:
	_rng.randomize()
	var count := int(config["count"])
	for kind in KINDS.size():
		var view := MultiMeshInstance3D.new()
		view.top_level = true
		view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		view.multimesh = MultiMesh.new()
		view.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		view.multimesh.mesh = VoxGenerator.to_mesh(VoxTownLife.new().build({"kind": KINDS[kind], "voxel": 0.03}))
		view.multimesh.instance_count = ceili(count / float(KINDS.size()))
		add_child(view)
		_views.append(view)
	for i in count:
		_pieces.append({"at": Vector3.INF, "yaw": 0.0, "age": 0.0, "own": _rng.randf() * 100.0, "lift": 0.0})


func _process(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or streets.is_empty():
		return
	var prof := Prof.start()
	_time += delta
	_look_in -= delta
	if _look_in <= 0.0:
		_look_in = LOOK_SECONDS
		visible = _in_town(camera.global_position)
	if not visible:
		Prof.stop(&"street_life/litter:frame", prof)
		return
	for i in _pieces.size():
		var piece := _pieces[i]
		if piece["at"] == Vector3.INF or (piece["at"] as Vector3).distance_to(camera.global_position) > float(config["distance"]):
			_drop(piece, camera.global_position)
		_blow(piece, delta)
		var view := _views[i % KINDS.size()]
		var here: bool = piece["at"] != Vector3.INF
		var size := minf(float(piece["age"]) / GROW_SECONDS, 1.0) if here else 0.0
		var turned := Basis.from_euler(Vector3(float(piece["lift"]) * 1.4 * sin(_time * 3.0 + float(piece["own"])), piece["yaw"], float(piece["lift"]) * 1.1)) * Basis(Vector3.RIGHT, LAID[i % KINDS.size()]) * maxf(size, 0.0001)
		view.multimesh.set_instance_transform(i / KINDS.size(), Transform3D(turned, (piece["at"] as Vector3) + Vector3.UP * (float(piece["lift"]) + LIES_AT[i % KINDS.size()]) if here else Vector3.ZERO))
	Prof.stop(&"street_life/litter:frame", prof)


func _in_town(eye: Vector3) -> bool:
	return streets.any(func(street: Dictionary) -> bool:
		var here := (street["where"] as Transform3D).affine_inverse() * eye
		var half: Vector2 = (street["size"] as Vector2) / 2.0
		return Vector3(maxf(absf(here.x) - half.x, 0.0), here.y, maxf(absf(here.z) - half.y, 0.0)).length() < float(config["distance"]))


## How hard it blows on `piece` now, 0 to about 1.6: gusts come down the street, so pieces
## near each other go together.
func _gust(piece: Dictionary) -> float:
	var at: Vector3 = piece["at"]
	var along := at.x * 0.03 + at.z * 0.05 - _time * 0.45
	return maxf(0.0, 0.35 + 0.8 * sin(along) + 0.5 * sin(along * 2.7 + 1.3) + 0.15 * sin(_time * 2.0 + float(piece["own"])))


func _blow(piece: Dictionary, delta: float) -> void:
	if piece["at"] == Vector3.INF:
		return
	piece["age"] = float(piece["age"]) + delta
	var street: Dictionary = piece["street"]
	var where: Transform3D = street["where"]
	var long := _along(street)
	var hard := wind.length() * _gust(piece)
	var push := 0.0
	if hard > LEAST_WIND:
		var way := where.basis * long
		push = Vector2(way.x, way.z).dot(wind.normalized()) * hard * float(config["drag"])
	piece["at"] = (piece["at"] as Vector3) + where.basis * long * push * delta
	piece["yaw"] = float(piece["yaw"]) + push * delta * (0.6 + 0.6 * sin(float(piece["own"])))
	piece["lift"] = lerpf(float(piece["lift"]), clampf((hard - 4.0) / 4.0, 0.0, 1.0) * float(config["lift"]) * (0.6 + 0.4 * sin(_time * 2.2 + float(piece["own"]))), minf(delta * 2.0, 1.0))
	var local := where.affine_inverse() * (piece["at"] as Vector3)
	if absf(local.dot(long)) > (street["size"] as Vector2).dot(Vector2(long.x, long.z)) / 2.0:
		piece["at"] = Vector3.INF


static func _along(street: Dictionary) -> Vector3:
	var size: Vector2 = street["size"]
	return Vector3.RIGHT if size.x > size.y else Vector3.BACK


## How far `eye` is from the middle of `street`, sideways.
static func _off(street: Dictionary, eye: Vector3) -> float:
	var here := (street["where"] as Transform3D).affine_inverse() * eye
	var long := _along(street)
	return absf(here.dot(Vector3(long.z, 0.0, long.x)))


## Puts `piece` down in a street near `eye`, or nowhere when there is none in reach.
func _drop(piece: Dictionary, eye: Vector3) -> void:
	piece["at"] = Vector3.INF
	piece["age"] = 0.0
	# The nearer of a few, so most of them are where they can be seen.
	var street: Dictionary = {}
	for tries in 3:
		var one: Dictionary = streets[_rng.randi() % streets.size()]
		if street.is_empty() or _off(one, eye) < _off(street, eye):
			street = one
	var where: Transform3D = street["where"]
	var size: Vector2 = street["size"]
	var long := _along(street)
	var here := where.affine_inverse() * eye
	var half := size.dot(Vector2(long.x, long.z)) / 2.0
	var reach := float(config["distance"]) * 0.9
	var t := clampf(here.dot(long), -half, half) + _rng.randf_range(-reach, reach)
	var room := maxf(0.0, minf(size.x, size.y) / 2.0 - FROM_EDGE)
	var at := where * (long * clampf(t, -half, half) + Vector3(long.z, 0.0, long.x) * _rng.randf_range(-room, room))
	if at.distance_to(eye) < reach:
		piece["at"] = at
		piece["street"] = street
		piece["yaw"] = _rng.randf() * TAU
