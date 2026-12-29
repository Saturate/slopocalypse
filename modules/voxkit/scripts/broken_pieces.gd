class_name BrokenPieces
extends Node3D
## What blasts tear out of voxel models, in pieces shaped as each material breaks: whole
## bricks, long splinters, rough concrete with its steel. They fly, bounce off what is solid
## and stay lying where they land. Looks only: each client rolls its own and the server has
## none. Numbers are in `breakage.json`. One of these holds the pieces of a whole city, in one
## MultiMesh per shape, so what lies about costs nothing per frame.

const CONFIG := "res://modules/voxkit/data/breakage.json"
const REQUIRED := {"most_pieces": TYPE_FLOAT, "stays_seconds": TYPE_FLOAT, "seen_within": TYPE_FLOAT, "per_blast": TYPE_FLOAT, "crumbles": TYPE_FLOAT, "lumps": TYPE_FLOAT, "kinds": TYPE_DICTIONARY, "materials": TYPE_DICTIONARY}
const KIND := {"shape": TYPE_STRING, "size": TYPE_ARRAY, "vary": TYPE_FLOAT, "speed": TYPE_FLOAT, "spin": TYPE_FLOAT, "bounce": TYPE_FLOAT, "lighten": TYPE_FLOAT}
## The kind a lump is.
const LUMP := "lump"
const SHAPES: Array[String] = ["block", "chunk", "splinter", "flake", "rod"]
## Slower than this when it lands, metres a second, and a piece lies down.
const RESTS_BELOW := 1.6
## Slower than this, radians a second, and it does not turn.
const SPINS_ABOVE := 0.01
## The share of its speed a piece has that only drops out of the hole.
const CRUMBLING := 0.3
## Seconds a piece takes to lie flat.
const LIES_DOWN := 0.12
## Fallen this far, metres, without landing: it left the world.
const LOST_BELOW := 60.0
## A piece this near something, metres, may lie on it.
const ON_IT := 0.3

## One piece. `slot` is its place in its shape's MultiMesh and in that shape's `_drawn`.
class Piece:
	var shape := 0
	var slot := 0
	var colour := Color.WHITE
	var size := Vector3.ONE
	var at := Vector3.ZERO
	var velocity := Vector3.ZERO
	var turn := Quaternion.IDENTITY
	var spin := Vector3.ZERO
	var bounce := 0.2
	var from_y := 0.0
	## Turned to when it lies down, and how far along it is (below 0: still flying).
	var flat := Quaternion.IDENTITY
	var down := -1.0
	var gone_at := 0.0

static var _config: Dictionary = {}

## Every piece, oldest first; those still moving are in `_moving` too.
var _pieces: Array[Piece] = []
var _moving: Array[Piece] = []
var _meshes: Array[MultiMesh] = []
## Shape -> its pieces by slot, so only as many as there are get drawn.
var _drawn: Array[Array] = []
var _ray := PhysicsRayQueryParameters3D.new()
var _clock := 0.0
var _gravity := Vector3.DOWN * float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))


## The data, or empty after logging what is wrong with it.
static func config() -> Dictionary:
	if not _config.is_empty():
		return _config
	var data: Variant = Data.load_json(CONFIG)
	if not data is Dictionary or not Data.require(CONFIG, data, REQUIRED):
		return {}
	for kind: String in data["kinds"]:
		var entry: Dictionary = data["kinds"][kind]
		if not Data.require("%s kinds.%s" % [CONFIG, kind], entry, KIND):
			return {}
		if not str(entry["shape"]) in SHAPES or (entry["size"] as Array).size() != 3:
			Log.error(&"voxkit", "%s: kind `%s` needs a known shape and a size of three" % [CONFIG, kind])
			return {}
	if not (data["kinds"] as Dictionary).has(LUMP):
		Log.error(&"voxkit", "%s: needs a kind `%s`" % [CONFIG, LUMP])
		return {}
	for material: String in data["materials"]:
		for kind: String in data["materials"][material]:
			if not (data["kinds"] as Dictionary).has(kind):
				Log.error(&"voxkit", "%s: `%s` breaks into `%s`, which is no kind" % [CONFIG, material, kind])
				return {}
	_config = data
	return _config


## The kind a voxel of `material` turns into; `roll` is 0 to 1.
static func kind_for(material: String, roll: float) -> String:
	var materials: Dictionary = config().get("materials", {})
	var kinds: Dictionary = materials.get(material, materials.get("default", {}))
	var total := 0.0
	for kind: String in kinds:
		total += float(kinds[kind])
	var left := roll * total
	for kind: String in kinds:
		left -= float(kinds[kind])
		if left <= 0.0:
			return kind
	return "" if kinds.is_empty() else str(kinds.keys()[-1])


func _ready() -> void:
	set_process(false)
	_ray.collision_mask = PhysicsLayers.SOLID
	var cfg := config()
	if cfg.is_empty() or int(cfg["most_pieces"]) < 1:
		return
	var most := int(cfg["most_pieces"])
	for shape in SHAPES:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = _mesh_of(shape)
		mm.instance_count = most
		mm.visible_instance_count = 0
		_drawn.append([])
		_meshes.append(mm)
		var part := MultiMeshInstance3D.new()
		part.name = shape.capitalize()
		part.multimesh = mm
		part.top_level = true
		add_child(part)


## How many pieces lie and fly now, and how many of them move.
func count() -> int:
	return _pieces.size()


func moving() -> int:
	return _moving.size()


## True when a blast at `at` is near enough to the camera for its pieces to be seen.
func in_view(at: Vector3) -> bool:
	var camera := get_viewport().get_camera_3d()
	return camera != null and not config().is_empty() and camera.global_position.distance_to(at) < float(config()["seen_within"])


## A piece of what `material` breaks into at `at`, in the voxel's `colour`, thrown along `out`.
## `heavy`: from something that fell, some of which stays together in lumps.
func throw(material: String, at: Vector3, out: Vector3, colour: Color, heavy := false) -> void:
	var kind := kind_for(material, randf())
	if heavy and randf() < float(config()["lumps"]):
		kind = LUMP
	if kind.is_empty() or _meshes.is_empty():
		return
	var entry: Dictionary = config()["kinds"][kind]
	while _pieces.size() >= int(config()["most_pieces"]):
		_remove(_pieces[0])
	var p := Piece.new()
	p.shape = SHAPES.find(str(entry["shape"]))
	var size: Array = entry["size"]
	var vary := float(entry["vary"])
	p.size = Vector3(float(size[0]) * _around_one(vary), float(size[1]) * _around_one(vary), float(size[2]) * _around_one(vary))
	p.at = at
	p.from_y = at.y
	var speed := float(entry["speed"])
	if randf() < float(config()["crumbles"]):
		speed *= CRUMBLING
	p.velocity = out.normalized() * speed * randf_range(0.35, 1.2) + Vector3(randfn(0.0, 0.2), randfn(0.0, 0.2), randfn(0.0, 0.2)) * speed
	p.turn = Quaternion.from_euler(Vector3(randf(), randf(), randf()) * TAU)
	var spin := float(entry["spin"])
	p.spin = Vector3(randf_range(-spin, spin), randf_range(-spin, spin), randf_range(-spin, spin))
	p.bounce = float(entry["bounce"])
	p.gone_at = _clock + float(config()["stays_seconds"]) * randf_range(0.8, 1.2)
	var own: Array = entry.get("colour", [])
	var shown := Color(float(own[0]), float(own[1]), float(own[2])) if own.size() == 3 else colour.lightened(float(entry["lighten"]))
	p.colour = shown.darkened(randf_range(0.0, 0.18))
	_draw(p)
	_pieces.append(p)
	_moving.append(p)
	set_process(true)


## Whatever lies within `radius` of `at` flies again: its floor may be gone, and a blast
## there would throw it about anyway.
func disturb(at: Vector3, radius: float) -> void:
	for p in _pieces:
		var away := p.at - at
		if away.length() <= radius:
			_up_again(p, away)
	set_process(not _pieces.is_empty())


## Whatever lies in or on `box` (in the space `where`) loses its hold.
func disturb_box(where: Transform3D, box: AABB) -> void:
	var into := where.affine_inverse()
	var reach := box.grow(ON_IT)
	for p in _pieces:
		if reach.has_point(into * p.at):
			_up_again(p, p.at - where * box.get_center())
	set_process(not _pieces.is_empty())


func _up_again(p: Piece, away: Vector3) -> void:
	if p.down < 0.0:
		return
	if p.down >= 1.0:
		_moving.append(p)
	p.down = -1.0
	p.from_y = p.at.y
	p.velocity = (away.normalized() + Vector3.UP) * randf_range(1.0, 4.0)
	p.spin = Vector3(randf_range(-6.0, 6.0), randf_range(-6.0, 6.0), randf_range(-6.0, 6.0))


func _process(delta: float) -> void:
	var t := Prof.start()
	_clock += delta
	var space := get_world_3d().direct_space_state
	for i in range(_moving.size() - 1, -1, -1):
		var p := _moving[i]
		if p.down >= 0.0:
			p.down += delta / LIES_DOWN
			p.turn = p.turn.slerp(p.flat, clampf(p.down, 0.0, 1.0))
			if p.down >= 1.0:
				_moving.remove_at(i)
		else:
			_fly(p, delta, space)
			if p.at.y < p.from_y - LOST_BELOW:
				_moving.remove_at(i)
				_remove(p)
				continue
		_place(p)
	while not _pieces.is_empty() and _pieces[0].gone_at < _clock:
		_remove(_pieces[0])
	set_process(not _pieces.is_empty())
	Prof.stop(&"voxkit/broken_pieces", t)


func _fly(p: Piece, delta: float, space: PhysicsDirectSpaceState3D) -> void:
	p.velocity += _gravity * delta
	var to := p.at + p.velocity * delta
	_ray.from = p.at
	_ray.to = to
	var hit := space.intersect_ray(_ray)
	if p.spin.length() > SPINS_ABOVE:
		p.turn = (Quaternion(p.spin.normalized(), p.spin.length() * delta) * p.turn).normalized()
	if hit.is_empty():
		p.at = to
		return
	var normal: Vector3 = hit["normal"]
	# Inside something solid to begin with, as in the wall it came from: let it out.
	if normal == Vector3.ZERO:
		p.at = to
		return
	var thinnest := minf(p.size.x, minf(p.size.y, p.size.z))
	p.at = (hit["position"] as Vector3) + normal * thinnest * 0.5
	p.velocity = p.velocity.bounce(normal) * p.bounce
	p.spin *= 0.5
	# On a head or a car it keeps moving, or it would hang there once they are gone.
	var walks_off: bool = hit["collider"] is CharacterBody3D or hit["collider"] is RigidBody3D
	if normal.y > 0.6 and not walks_off and p.velocity.length() < RESTS_BELOW:
		p.flat = _lying(p.turn, normal)
		p.down = 0.0


## `turn` tipped the shortest way that puts the piece's flat side (its y) on `normal`.
static func _lying(turn: Quaternion, normal: Vector3) -> Quaternion:
	var up := turn * Vector3.UP
	if up.dot(normal) < 0.0:
		up = -up
	if up.is_equal_approx(normal):
		return turn
	return (Quaternion(up, normal) * turn).normalized()


func _place(p: Piece) -> void:
	_meshes[p.shape].set_instance_transform(p.slot, Transform3D(Basis(p.turn) * Basis.from_scale(p.size), p.at))


func _draw(p: Piece) -> void:
	p.slot = _drawn[p.shape].size()
	_drawn[p.shape].append(p)
	_meshes[p.shape].visible_instance_count = p.slot + 1
	_meshes[p.shape].set_instance_color(p.slot, p.colour)
	_place(p)


func _remove(p: Piece) -> void:
	# The last one takes its slot.
	var last: Piece = _drawn[p.shape].pop_back()
	_meshes[p.shape].visible_instance_count = _drawn[p.shape].size()
	if last != p:
		last.slot = p.slot
		_drawn[p.shape][p.slot] = last
		_meshes[p.shape].set_instance_color(last.slot, last.colour)
		_place(last)
	_pieces.erase(p)
	_moving.erase(p)


static func _around_one(vary: float) -> float:
	return 1.0 + randf_range(-vary, vary)


## A shape a metre long each way, scaled to its size when placed.
static func _mesh_of(shape: String) -> Mesh:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 0.9
	var mesh: Mesh
	match shape:
		"block":
			mesh = _solid([Vector2(-0.5, 1.0), Vector2(0.5, 1.0)], 0.0)
		"chunk":
			mesh = _solid([Vector2(-0.5, 0.62), Vector2(-0.12, 1.0), Vector2(0.28, 0.9), Vector2(0.5, 0.5)], 0.22)
		"splinter":
			mesh = _solid([Vector2(-0.5, 0.12), Vector2(-0.3, 0.75), Vector2(0.1, 1.0), Vector2(0.36, 0.55), Vector2(0.5, 0.05)], 0.12)
		"flake":
			mesh = _solid([Vector2(-0.5, 0.35), Vector2(-0.2, 1.0), Vector2(0.3, 0.8), Vector2(0.5, 0.25)], 0.16)
		_:
			mesh = _solid([Vector2(-0.5, 0.8), Vector2(0.0, 1.0), Vector2(0.5, 0.8)], 0.0)
	mesh.surface_set_material(0, material)
	return mesh


## A four-sided length along x through `rings` (x, width there), its corners moved by up to
## `rough`: flat faces, so it reads as broken off and not worn round.
static func _solid(rings: Array[Vector2], rough: float) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var corners: Array[PackedVector3Array] = []
	for ring in rings:
		var around := PackedVector3Array()
		for corner: Vector2 in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)]:
			var shift := Vector3(rng.randf_range(-rough, rough) * 0.5, rng.randf_range(-rough, rough), rng.randf_range(-rough, rough))
			around.append(Vector3(ring.x, corner.x * ring.y, corner.y * ring.y) + shift)
		corners.append(around)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	for i in corners.size() - 1:
		for k in 4:
			var next := (k + 1) % 4
			_face(st, corners[i][k], corners[i][next], corners[i + 1][next], corners[i + 1][k])
	_face(st, corners[0][3], corners[0][2], corners[0][1], corners[0][0])
	_face(st, corners[-1][0], corners[-1][1], corners[-1][2], corners[-1][3])
	st.generate_normals()
	return st.commit()


static func _face(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	# Godot draws the side whose corners run clockwise.
	for v: Vector3 in [a, c, b, a, d, c]:
		st.set_color(Color.WHITE)
		st.add_vertex(v)
