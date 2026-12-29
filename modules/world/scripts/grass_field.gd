class_name GrassField
extends Node3D
## The grass round the camera (clients only). Every square of ground near it draws the same
## planting of clumps; the shader stands them on the ground, sizes, colours and thins them
## from the square's `GrassMap`, so a square costs one small texture to put in, however thick
## its grass. Maps are made on worker threads, nearest first.

const REQUIRED := {"clumps_per_m2": TYPE_FLOAT, "near": TYPE_FLOAT, "distance": TYPE_FLOAT, "far_share": TYPE_FLOAT, "light_share": TYPE_FLOAT}
## The player's setting: off draws `light_share` of the clumps, each wider.
const THICK := "thick_grass"
const SHADER := "res://modules/world/shaders/grass.gdshader"
## The first level is the whole planting in blades that bend; the rest are straight blades,
## each level with this share of the clumps of the one before.
const LEVELS := 8
const LEVEL_STEP := 0.7
const BLADES := 6
## Metres from which a blade is one straight piece: too far off to see it bend.
const PLAIN_FROM := 6.0
const MAX_JOBS := 4
## Share of the drawn distance by which it has thinned to `far_share`.
const THIN_BY := 0.5
## Metres the camera moves before the squares round it are looked at again.
const MOVED := 1.0
## Metres past the drawn distance a square is kept.
const KEEP := 16.0
## Headroom over the ground for the tallest blades, metres.
const HEADROOM := 1.6
## How far past its square a blade can reach: a wide clump leaning in a storm, metres.
const LEAN := 2.0

var heights: GroundShape
var maps: GrassMap
## The drawn ground (`VoxelWorld`), or null for the bare map's.
var ground: Node
## (x, z, radius) and rectangles nothing grows in.
var clearings: Array[Vector3] = []
var yards: Array[Rect2] = []
## What bends it, or null where the data leaves that out.
var press: GrassPress

var _cfg: Dictionary
var _material: ShaderMaterial
var _textures: Texture2DArray
var _free: Array[int] = []
var _levels: Array[MultiMesh] = []
## Square -> {layer, node (null where nothing grows)}.
var _cells: Dictionary[Vector2i, Dictionary] = {}
## Square -> {task, result}: maps being made; a stale one is made again before it is shown.
var _jobs: Dictionary[Vector2i, Dictionary] = {}
var _stale: Dictionary[Vector2i, bool] = {}
var _looked_from := Vector3.INF
var _todo: Array[Vector2i] = []


## Null when `cfg` (world.json `grass`) lacks something.
static func create(cfg: Dictionary, shape: GroundShape, biomes: GroundBiomes, seed_value: int, where: String) -> GrassField:
	if not Data.require(where, cfg, REQUIRED) or not Data.require(where, cfg, GrassMap.REQUIRED):
		return null
	var out := GrassField.new()
	out.name = "Grass"
	out._cfg = cfg
	if cfg.get("press") is Dictionary:
		out.press = GrassPress.create(cfg["press"], where + " press")
	out.heights = shape
	out.maps = GrassMap.new(shape, biomes, cfg, seed_value)
	out._make()
	return out


func _ready() -> void:
	_set_thick(bool(Settings.value(THICK)))
	EventBus.subscribe(&"settings.changed", _on_setting)


func _on_setting(p: Dictionary) -> void:
	if p["key"] == THICK:
		_set_thick(bool(p["value"]))


## The clumps of every level lie in the shader's thinning order, so the first of them are the
## ones it would keep: the rest need not be drawn at all.
func _set_thick(thick: bool) -> void:
	var share := 1.0 if thick else clampf(float(_cfg["light_share"]), 0.01, 1.0)
	_material.set_shader_parameter(&"planted", share)
	for mm in _levels:
		mm.visible_instance_count = ceili(mm.instance_count * share)


func _exit_tree() -> void:
	EventBus.unsubscribe(&"settings.changed", _on_setting)
	for cell: Vector2i in _jobs:
		WorkerThreadPool.wait_for_task_completion(int(_jobs[cell]["task"]))
	_jobs.clear()


func _make() -> void:
	var reach := ceili((float(_cfg["distance"]) + KEEP) / GrassMap.CELL) * 2 + 1
	var blank := Image.create_empty(GrassMap.SIDE, GrassMap.SIDE, false, Image.FORMAT_RGBAH)
	var layers: Array[Image] = []
	for layer in reach * reach:
		layers.append(blank)
		_free.append(layer)
	_textures = Texture2DArray.new()
	_textures.create_from_images(layers)
	_material = ShaderMaterial.new()
	_material.shader = load(SHADER)
	_material.set_shader_parameter(&"maps", _textures)
	_material.set_shader_parameter(&"near", _cfg["near"])
	_material.set_shader_parameter(&"reach", _cfg["distance"])
	_material.set_shader_parameter(&"far_share", _cfg["far_share"])
	_material.set_shader_parameter(&"short_grass", _cfg["short"])
	_material.set_shader_parameter(&"tall_grass", _cfg["tall"])
	_material.set_shader_parameter(&"green", _linear(VoxelWorld.GRASS))
	_material.set_shader_parameter(&"straw", _linear(VoxelWorld.STRAW))
	if press != null:
		_material.set_shader_parameter(&"press", press.texture)
		_material.set_shader_parameter(&"blast_seconds", (_cfg["press"] as Dictionary)["blast_seconds"])
	_plant()


static func _linear(c: Color) -> Vector3:
	var l := c.srgb_to_linear()
	return Vector3(l.r, l.g, l.b)


## The planting every square shares: clumps on a jittered grid in random order, so any first
## part of them covers the square evenly. A clump's rank (its place in that order) is what
## the shader thins them by.
func _plant() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 329
	var side := maxi(int(sqrt(float(_cfg["clumps_per_m2"])) * GrassMap.CELL), 1)
	var gap := GrassMap.CELL / side
	var spots: Array[Vector2] = []
	for j in side:
		for i in side:
			spots.append(Vector2((i + rng.randf()) * gap, (j + rng.randf()) * gap))
	for k in range(spots.size() - 1, 0, -1):
		var other := rng.randi_range(0, k)
		var held := spots[k]
		spots[k] = spots[other]
		spots[other] = held
	var shape_seed := rng.randi()
	var clump := _clump(shape_seed, [[0.0, 0.55, 1.0], [0.55, 1.0, 0.55]])
	var plain := _clump(shape_seed, [[0.0, 1.0, 0.8]])
	var buffer := PackedFloat32Array()
	for k in spots.size():
		var turn := rng.randf() * TAU
		buffer.append_array([cos(turn), 0.0, sin(turn), spots[k].x, 0.0, 1.0, 0.0, 0.0, -sin(turn), 0.0, cos(turn), spots[k].y, float(k) / spots.size(), rng.randf(), rng.randf(), rng.randf()])
	for level in LEVELS:
		var count := clampi(ceili(spots.size() * pow(LEVEL_STEP, level - 1)), 1, spots.size())
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = clump if level == 0 else plain
		mm.instance_count = count
		mm.buffer = buffer.slice(0, count * 16)
		_levels.append(mm)


## Square-ended blades in `parts` ([from, to] up the blade, width), the same blades for the
## same `shape_seed`. A vertex holds its place across the blade (x) and up it (y, 0 to 1);
## UV2 is where the blade stands in the clump, UV its lean and its share of the clump's height.
func _clump(shape_seed: int, parts: Array) -> Mesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = shape_seed
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	for b in BLADES:
		var out := TAU * (b + rng.randf_range(-0.3, 0.3)) / BLADES
		var stands := Vector2(cos(out), sin(out)) * rng.randf_range(0.03, 0.17)
		var face := out + rng.randf_range(0.8, 2.2)
		var side := Vector3(cos(face), 0.0, sin(face))
		var share := rng.randf_range(0.55, 1.0)
		for part: Array in parts:
			var low: float = part[0]
			var high: float = part[1]
			var half: Vector3 = side * float(part[2])
			for v: Vector3 in [-half + Vector3.UP * low, half + Vector3.UP * low, half + Vector3.UP * high, -half + Vector3.UP * low, half + Vector3.UP * high, -half + Vector3.UP * high]:
				st.set_uv(Vector2(out, share))
				st.set_uv2(stands)
				st.add_vertex(v)
	var mesh := st.commit()
	mesh.surface_set_material(0, _material)
	return mesh


## What the shader keeps of a full planting `distance` metres away (see `thickness` there).
func share_at(distance: float) -> float:
	return lerpf(1.0, float(_cfg["far_share"]), smoothstep(float(_cfg["near"]), float(_cfg["distance"]) * THIN_BY, distance))


## Clearings or yards changed over `touched` ground, or the ground itself did.
func refresh(touched: Rect2) -> void:
	for cell: Vector2i in _cells.keys() + _jobs.keys():
		if Rect2(Vector2(cell) * GrassMap.CELL, Vector2.ONE * GrassMap.CELL).grow(1.0).intersects(touched):
			_stale[cell] = true
	_looked_from = Vector3.INF


## Grows what is near `eye` and takes away what is far. `all` finishes it right here.
func update_around(eye: Vector3, all := false) -> void:
	for cell: Vector2i in _jobs.keys():
		if all or WorkerThreadPool.is_task_completed(int(_jobs[cell]["task"])):
			_take(cell)
	if all or eye.distance_to(_looked_from) > MOVED:
		_looked_from = eye
		_look_round(eye)
	while not _todo.is_empty():
		var cell := _todo[0]
		if all:
			_stale.erase(cell)
			_put(cell, _baker(cell).call())
		elif _jobs.size() >= MAX_JOBS:
			break
		elif not _jobs.has(cell):
			_start(cell)
		_todo.pop_front()


## Bends the grass round whoever stands or drives in it. Once a frame.
func bend(delta: float, eye: Vector3) -> void:
	if press == null:
		return
	press.step(delta, eye)
	press.press_groups(get_tree(), surface())
	press.upload()
	_material.set_shader_parameter(&"press_corner", press.corner)
	_material.set_shader_parameter(&"press_now", press.now)
	_material.set_shader_parameter(&"blast_count", press.blasts.size())
	if not press.blasts.is_empty():
		_material.set_shader_parameter(&"blasts", press.blasts)


## (x, z) -> the height of the ground as it stands.
func surface() -> Callable:
	return Callable(ground, &"surface_height") if ground != null else heights.height_at


func _look_round(eye: Vector3) -> void:
	var reach := float(_cfg["distance"])
	var here := Vector2(eye.x, eye.z)
	for cell: Vector2i in _cells.keys():
		var away := _away(cell, here)
		if away > reach + KEEP:
			_drop(cell)
		elif _cells[cell]["node"] != null:
			(_cells[cell]["node"] as MultiMeshInstance3D).multimesh = _levels[_level(away)]
	var wanted: Array[Vector3] = []
	var from := Vector2i(((here - Vector2.ONE * reach) / GrassMap.CELL).floor())
	var to := Vector2i(((here + Vector2.ONE * reach) / GrassMap.CELL).floor())
	for cz in range(from.y, to.y + 1):
		for cx in range(from.x, to.x + 1):
			var cell := Vector2i(cx, cz)
			var away := _away(cell, here)
			if away <= reach and (_stale.has(cell) or not _cells.has(cell)) and not _jobs.has(cell):
				wanted.append(Vector3(away, cx, cz))
	wanted.sort()
	_todo.clear()
	for w in wanted:
		_todo.append(Vector2i(int(w.y), int(w.z)))


static func _away(cell: Vector2i, from: Vector2) -> float:
	var low := Vector2(cell) * GrassMap.CELL
	return from.distance_to(from.clamp(low, low + Vector2.ONE * GrassMap.CELL))


func _level(away: float) -> int:
	if away < PLAIN_FROM:
		return 0
	return clampi(1 + floori(log(share_at(away)) / log(LEVEL_STEP) + 0.001), 1, LEVELS - 1)


func _start(cell: Vector2i) -> void:
	_stale.erase(cell)
	var result: Array = []
	var work := _baker(cell)
	_jobs[cell] = {"result": result, "task": WorkerThreadPool.add_task(func() -> void: result.append(work.call()), false, "grass map")}


## The work of making `cell`'s map, with its own copies of all that can change.
func _baker(cell: Vector2i) -> Callable:
	var area := Rect2(Vector2(cell) * GrassMap.CELL, Vector2.ONE * GrassMap.CELL)
	var near_clearings: Array[Vector3] = clearings.filter(func(c: Vector3) -> bool: return area.grow(c.z).has_point(Vector2(c.x, c.y)))
	var near_yards: Array[Rect2] = yards.filter(func(r: Rect2) -> bool: return area.grow(1.0).intersects(r))
	var level: Callable = heights.height_at
	var digs: Array = []
	if ground != null:
		var now: Dictionary = ground.call(&"ground_now", area.get_center())
		level = now["level"]
		digs = (now["digs"] as Array).filter(func(d: Vector4) -> bool: return area.grow(GrassMap.scorch_reach(d.w, float(_cfg["scorch"])) + 1.0).has_point(Vector2(d.x, d.z)))
	return maps.bake.bind(cell, level, digs, near_clearings, near_yards)


func _take(cell: Vector2i) -> void:
	var job := _jobs[cell]
	WorkerThreadPool.wait_for_task_completion(int(job["task"]))
	_jobs.erase(cell)
	_put(cell, (job["result"] as Array)[0])
	if _stale.has(cell):
		_looked_from = Vector3.INF


func _put(cell: Vector2i, map: Dictionary) -> void:
	_drop(cell, true)
	if bool(map["bare"]) or _free.is_empty():
		_cells[cell] = {"layer": -1, "node": null}
		return
	var layer: int = _free.pop_back()
	_textures.update_layer(map["image"], layer)
	var low := float(map["low"])
	var node := MultiMeshInstance3D.new()
	node.multimesh = _levels[_level(_away(cell, Vector2(_looked_from.x, _looked_from.z)))] if _looked_from.is_finite() else _levels[0]
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.position = Vector3(cell.x * GrassMap.CELL, low, cell.y * GrassMap.CELL)
	node.custom_aabb = AABB(Vector3.ZERO, Vector3(GrassMap.CELL, float(map["high"]) - low + HEADROOM, GrassMap.CELL)).grow(LEAN)
	node.set_instance_shader_parameter(&"layer", layer)
	add_child(node)
	_cells[cell] = {"layer": layer, "node": node}


func _drop(cell: Vector2i, keep_stale := false) -> void:
	if not keep_stale:
		_stale.erase(cell)
	if not _cells.has(cell):
		return
	var entry := _cells[cell]
	_cells.erase(cell)
	if entry["node"] != null:
		(entry["node"] as Node).queue_free()
		_free.append(int(entry["layer"]))


## How much of the grass within `radius` of `point` has grown, 0 to 1. Squares past the
## drawn distance are not waited for.
func grown_share(point: Vector3, radius: float) -> float:
	var here := Vector2(point.x, point.z)
	var reach := minf(radius, float(_cfg["distance"]))
	var from := Vector2i(((here - Vector2.ONE * reach) / GrassMap.CELL).floor())
	var to := Vector2i(((here + Vector2.ONE * reach) / GrassMap.CELL).floor())
	var have := 0
	var all := 0
	for cz in range(from.y, to.y + 1):
		for cx in range(from.x, to.x + 1):
			if _away(Vector2i(cx, cz), here) <= reach:
				all += 1
				have += 1 if _cells.has(Vector2i(cx, cz)) else 0
	return float(have) / maxi(all, 1)


func is_busy() -> bool:
	return not _jobs.is_empty() or not _todo.is_empty()
