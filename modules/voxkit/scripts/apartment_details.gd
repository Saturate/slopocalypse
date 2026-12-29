class_name ApartmentDetails
extends Node3D
## Client: what is too thin for voxels on an apartment block (VoxApartment): window frames
## and their bars, curtains and blinds, gutters and downpipes. Drawn as shared shapes, a
## handful of draws a house, and each goes when the wall that holds it does.

const FRAME := 0.055
const FRAME_DEEP := 0.08
const BAR := 0.035
## The bar across sits this share of the window's height up, as the lit panes have it.
const TRANSOM := 0.68
const FOLDS := 7
const FOLD_DEEP := 0.035
## Metres a curtain hangs past the opening, and in from the wall's inner face.
const CURTAIN_PAST := 0.12
const CURTAIN_IN := 0.05
const PIPE := 0.05
const GUTTER := 0.075
const PIPE_PIECE := 1.8
## Out of the wall, metres, and how far in the wall it is held by is looked for.
const PIPE_OUT := 0.09
const HELD_IN := 0.2
## Farther than this, metres, nobody makes them out.
const FRAMES_SEEN := 220.0
const CURTAINS_SEEN := 70.0
## Paint on the woodwork, a house has one.
const PAINTS: Array[Color] = [Color(0.8, 0.79, 0.74), Color(0.72, 0.71, 0.66), Color(0.8, 0.79, 0.74), Color(0.23, 0.31, 0.26), Color(0.36, 0.21, 0.15), Color(0.42, 0.47, 0.49)]
const CLOTHS: Array[Color] = [Color(0.72, 0.69, 0.62), Color(0.55, 0.3, 0.24), Color(0.4, 0.47, 0.42), Color(0.66, 0.56, 0.38), Color(0.45, 0.5, 0.58), Color(0.7, 0.67, 0.64)]
const ZINC := Color(0.56, 0.58, 0.58)

static var _shapes: Dictionary[String, Mesh] = {}
static var _paint: StandardMaterial3D
static var _cloth: StandardMaterial3D
static var _metal: StandardMaterial3D

## Shape name -> [{at: Transform3D, colour, held: Array[Vector3] (places in the wall that hold
## it, most of which must be there)}]
var _things: Dictionary[String, Array] = {}
var _stale := false


## On `building`, whose block has these `params`; nothing on a server.
static func add_to(building: Node3D, params: Dictionary) -> ApartmentDetails:
	if DisplayServer.get_name() == "headless":
		return null
	var out := ApartmentDetails.new()
	out.name = "Details"
	out._things = things(params)
	out._show()
	building.add_child(out)
	# Not before the walls, or they hang in mid-air.
	var walls := building.get_node_or_null(^"Mesh") as VoxelChunkedMesh
	if walls != null and walls.is_drawing():
		out.hide()
		walls.drawn.connect(out.show)
	return out


## What the piece `model`, cut out `offset` from the house's middle, takes along as it falls: to
## be put under the piece. Null when that is nothing.
func go_with(model: VoxelModel, offset: Vector3) -> ApartmentDetails:
	var out := ApartmentDetails.new()
	for shape in _things:
		var goes: Array = []
		var stays: Array = []
		for thing: Dictionary in _things[shape]:
			var places := (thing["held"] as Array).map(func(at: Vector3) -> Vector3: return at - offset)
			(goes if _is_held(model, places) else stays).append(thing)
		if goes.is_empty():
			continue
		out._things[shape] = goes
		_things[shape] = stays
		_stale = true
	if out._things.is_empty():
		out.free()
		return null
	out.position = -offset
	out._show()
	return out


## Takes away what `model` no longer holds.
func keep(model: VoxelModel) -> void:
	var gone := _stale
	_stale = false
	for shape in _things:
		var left := _things[shape].filter(func(t: Dictionary) -> bool: return _is_held(model, t["held"]))
		gone = gone or left.size() < _things[shape].size()
		_things[shape] = left
	if gone:
		_show()


static func _is_held(model: VoxelModel, places: Array) -> bool:
	var there := 0
	for at: Vector3 in places:
		there += 1 if model.colour_at(at).a > 0.0 else 0
	return there * 2 > places.size()


## All of them for the block `params` describes, by shape. The same for everyone.
static func things(params: Dictionary) -> Dictionary[String, Array]:
	var gen := VoxApartment.new()
	var plan := gen.layout(params)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(params.get("seed", 0)), "details"])
	var paint: Color = PAINTS[rng.randi() % PAINTS.size()]
	var out: Dictionary[String, Array] = {"frame": [], "small_frame": [], "curtain": [], "blind": [], "pipe": [], "gutter": []}
	for window in gen.windows(params):
		if window.has("across"):
			_dress_end(out, window, plan, paint, rng)
		else:
			_dress(out, window, plan, paint, rng)
	_drain(out, plan, int(params.get("roof", 0)) != 2)
	return out


## As `_dress`, for a window in an end wall: dressed as if that were a front, then turned.
static func _dress_end(out: Dictionary[String, Array], window: Dictionary, plan: Dictionary, paint: Color, rng: RandomNumberGenerator) -> void:
	var front: Dictionary[String, Array] = {"frame": [], "small_frame": [], "curtain": [], "blind": []}
	_dress(front, window.merged({"at": VoxApartment.turned(window["at"]), "side": window["across"]}, true), plan, paint, rng)
	var turn := Basis(Vector3.UP, -PI / 2.0)
	for shape in front:
		for thing: Dictionary in front[shape]:
			var at: Transform3D = thing["at"]
			thing["at"] = Transform3D(turn * at.basis, VoxApartment.turned(at.origin))
			thing["held"] = (thing["held"] as Array).map(func(h: Vector3) -> Vector3: return VoxApartment.turned(h))
			out[shape].append(thing)


static func _dress(out: Dictionary[String, Array], window: Dictionary, plan: Dictionary, paint: Color, rng: RandomNumberGenerator) -> void:
	var at: Vector3 = window["at"]
	var size: Vector2 = window["size"]
	var side: float = window["side"]
	var wall: float = plan["wall"]
	var middle := at.z - side * wall / 2.0
	var half := size.x / 2.0
	var held: Array[Vector3] = [
		Vector3(at.x - half - 0.15, at.y + size.y / 2.0, middle), Vector3(at.x + half + 0.15, at.y + size.y / 2.0, middle), Vector3(at.x, at.y - 0.15, middle),
	]
	var front := middle + side * (float(plan["voxel"]) / 2.0 + FRAME_DEEP / 2.0)
	var stairs := bool(window["stairs"])
	out["small_frame" if stairs else "frame"].append({"at": Transform3D(Basis.from_scale(Vector3(size.x, size.y, 1.0)), Vector3(at.x, at.y, front)), "colour": paint, "held": held})
	# Every window takes its rolls, so one kind more doesn't change the rest.
	var kind := rng.randf()
	var how_far := rng.randf()
	# A flat has one cloth: by its floor and which part of the house it is in.
	var cloth := CLOTHS[absi(hash([roundi(at.y), floori(at.x / 6.0), paint.r])) % CLOTHS.size()]
	if stairs or kind > 0.72:
		return
	var inside := at.z - side * (wall + CURTAIN_IN)
	var tall := size.y + CURTAIN_PAST * 2.0
	if kind > 0.5:
		var drop := lerpf(0.15, 0.85, how_far) * size.y
		out["blind"].append({"at": Transform3D(Basis.from_scale(Vector3(size.x + 0.06, drop, 1.0)), Vector3(at.x, at.y + size.y, inside)), "colour": cloth.lightened(0.25), "held": held})
		return
	var wide := lerpf(0.2, 0.36, how_far) if kind > 0.1 else 0.62
	for way: float in [-1.0, 1.0]:
		out["curtain"].append({"at": Transform3D(Basis.from_scale(Vector3(-way * wide * size.x, tall, 1.0)), Vector3(at.x + way * (half + CURTAIN_PAST), at.y - CURTAIN_PAST, inside)), "colour": cloth, "held": held})


static func _drain(out: Dictionary[String, Array], plan: Dictionary, gutters: bool) -> void:
	var x := float(plan["length"]) / 2.0
	var z := float(plan["depth"]) / 2.0
	var eaves: float = plan["eaves"]
	for way: float in [-1.0, 1.0]:
		var at := way * (x - 0.45)
		var y := 0.25
		while y < eaves - 0.5:
			var tall := minf(PIPE_PIECE, eaves - 0.35 - y)
			out["pipe"].append({"at": Transform3D(Basis.from_scale(Vector3(PIPE, tall, PIPE)), Vector3(at, y, -z - PIPE_OUT)), "colour": ZINC, "held": [Vector3(at, y + tall / 2.0, -z + HELD_IN)]})
			y += tall
	if not gutters:
		return
	var edge := z + VoxApartment.EAVES_OVERHANG
	var low := eaves - VoxApartment.EAVES_OVERHANG * VoxApartment.ROOF_PITCH
	var pieces := ceili(x * 2.0 / PIPE_PIECE)
	var wide := x * 2.0 / pieces
	for side: float in [-1.0, 1.0]:
		for i in pieces:
			var from := -x + i * wide
			out["gutter"].append({
				"at": Transform3D(Basis(Vector3.BACK, -PI / 2.0) * Basis.from_scale(Vector3(GUTTER, wide, GUTTER)), Vector3(from, low - 0.06, side * (edge + GUTTER * 0.5))),
				"colour": ZINC, "held": [Vector3(from + wide / 2.0, low + 0.03, side * (edge - 0.22))],
			})


func _show() -> void:
	for child in get_children():
		child.queue_free()
	for shape in _things:
		var list: Array = _things[shape]
		if list.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = _shape(shape)
		mm.instance_count = list.size()
		for i in list.size():
			mm.set_instance_transform(i, list[i]["at"])
			mm.set_instance_color(i, list[i]["colour"])
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.visibility_range_end = CURTAINS_SEEN if shape in ["curtain", "blind"] else FRAMES_SEEN
		add_child(node)


static func _shape(name: String) -> Mesh:
	if not _shapes.has(name):
		match name:
			"frame":
				_shapes[name] = _frame(VoxApartment.WINDOW, true)
			"small_frame":
				_shapes[name] = _frame(VoxApartment.STAIR_WINDOW, false)
			"curtain":
				_shapes[name] = _curtain()
			"blind":
				_shapes[name] = _blind()
			_:
				_shapes[name] = _pipe()
	return _shapes[name]


## A frame filling a square a metre wide and high, standing on its middle, whose bars are as
## thick as they should be once it is stretched to `size`.
static func _frame(size: Vector2, bars: bool) -> Mesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w := FRAME / size.x
	var h := FRAME / size.y
	_bar(tool, Rect2(-0.5, 0.0, w, 1.0), FRAME_DEEP)
	_bar(tool, Rect2(0.5 - w, 0.0, w, 1.0), FRAME_DEEP)
	_bar(tool, Rect2(-0.5 + w, 0.0, 1.0 - w * 2.0, h), FRAME_DEEP)
	_bar(tool, Rect2(-0.5 + w, 1.0 - h, 1.0 - w * 2.0, h), FRAME_DEEP)
	if bars:
		var thin := BAR / size.x
		_bar(tool, Rect2(-thin, h, thin * 2.0, 1.0 - h * 2.0), FRAME_DEEP * 0.8)
		var across := BAR / size.y
		_bar(tool, Rect2(-0.5 + w, TRANSOM - across / 2.0, 1.0 - w * 2.0, across), FRAME_DEEP * 0.7)
	tool.generate_normals()
	tool.set_material(_painted())
	return tool.commit()


## A bar over `area`, `deep` through, without the ends nobody sees.
static func _bar(tool: SurfaceTool, area: Rect2, deep: float) -> void:
	var a := Vector3(area.position.x, area.position.y, -deep / 2.0)
	var b := Vector3(area.end.x, area.end.y, deep / 2.0)
	var quads: Array[PackedVector3Array] = [
		PackedVector3Array([Vector3(a.x, a.y, b.z), Vector3(a.x, b.y, b.z), Vector3(b.x, b.y, b.z), Vector3(b.x, a.y, b.z)]),
		PackedVector3Array([Vector3(b.x, a.y, a.z), Vector3(b.x, b.y, a.z), Vector3(a.x, b.y, a.z), Vector3(a.x, a.y, a.z)]),
		PackedVector3Array([Vector3(a.x, a.y, a.z), Vector3(a.x, b.y, a.z), Vector3(a.x, b.y, b.z), Vector3(a.x, a.y, b.z)]),
		PackedVector3Array([Vector3(b.x, a.y, b.z), Vector3(b.x, b.y, b.z), Vector3(b.x, b.y, a.z), Vector3(b.x, a.y, a.z)]),
		PackedVector3Array([Vector3(a.x, b.y, b.z), Vector3(a.x, b.y, a.z), Vector3(b.x, b.y, a.z), Vector3(b.x, b.y, b.z)]),
		PackedVector3Array([Vector3(a.x, a.y, a.z), Vector3(a.x, a.y, b.z), Vector3(b.x, a.y, b.z), Vector3(b.x, a.y, a.z)]),
	]
	for q in quads:
		for i: int in [0, 1, 2, 0, 2, 3]:
			tool.set_smooth_group(-1)
			tool.set_color(Color.WHITE)
			tool.add_vertex(q[i])


## Hangs from x 0 to 1 and y 0 to 1 in soft folds.
static func _curtain() -> Mesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := FOLDS * 4
	for i in steps + 1:
		var t := float(i) / steps
		var turn := t * FOLDS * TAU
		var shade := 0.82 + 0.18 * sin(turn)
		for y: float in [0.0, 1.0]:
			tool.set_color(Color(shade, shade, shade))
			tool.set_normal(Vector3(-cos(turn) * 0.7, 0.0, 1.0).normalized())
			tool.add_vertex(Vector3(t, y, sin(turn) * FOLD_DEEP))
	for i in steps:
		for k: int in [0, 1, 2, 2, 1, 3]:
			tool.add_index(i * 2 + k)
	tool.set_material(_woven())
	return tool.commit()


## Hangs down a metre from its top edge.
static func _blind() -> Mesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for v: Vector2 in [Vector2(-0.5, 0.0), Vector2(0.5, 0.0), Vector2(0.5, -1.0), Vector2(-0.5, 0.0), Vector2(0.5, -1.0), Vector2(-0.5, -1.0)]:
		tool.set_color(Color.WHITE)
		tool.set_normal(Vector3.BACK)
		tool.add_vertex(Vector3(v.x, v.y, 0.0))
	tool.set_material(_woven())
	return tool.commit()


## A metre tall from y 0, a metre in radius: stretched to size.
static func _pipe() -> Mesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 8
	for i in sides + 1:
		var turn := TAU * i / sides
		for y: float in [0.0, 1.0]:
			tool.set_color(Color.WHITE)
			tool.set_normal(Vector3(cos(turn), 0.0, sin(turn)))
			tool.add_vertex(Vector3(cos(turn), y, sin(turn)))
	for i in sides:
		for k: int in [0, 1, 2, 2, 1, 3]:
			tool.add_index(i * 2 + k)
	if _metal == null:
		_metal = _material(0.45)
		_metal.cull_mode = BaseMaterial3D.CULL_DISABLED
	tool.set_material(_metal)
	return tool.commit()


static func _painted() -> StandardMaterial3D:
	if _paint == null:
		_paint = _material(0.55)
	return _paint


static func _woven() -> StandardMaterial3D:
	if _cloth == null:
		_cloth = _material(1.0)
		_cloth.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _cloth


static func _material(roughness: float) -> StandardMaterial3D:
	var out := StandardMaterial3D.new()
	out.vertex_color_use_as_albedo = true
	out.vertex_color_is_srgb = true
	out.roughness = roughness
	return out
