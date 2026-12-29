class_name BodyShape
extends RefCounted
## Makes smooth skinned bodies out of code (#705): cross-sections swept along the bones of a
## body's skeleton, with soft normals and joints shared between two bones, so an elbow bends
## and doesn't crease. Positions are given in the rest space of the bone they ride on, metres.
## The body scene's builder and the city people's clothes both draw with it.
##
## A vertex colour's alpha says whether a uniform's tint reaches it: 1 for cloth, 0 for skin,
## eyes and hair (`tinted`).

const FINEST_CORNER := 0.0001
## Cloth is this much darker in a crease and lighter on its ridge, once it folds this deep.
const FOLD_SHADE := 0.11
const DEEP_FOLD := 0.005

## One cross-section: an oval (`square` 2) to a rounded box (`square` 5) of half size `half`.
class Ring:
	var bone := ""
	var at := Vector3.ZERO
	var half := Vector2.ONE
	var colour := Color.WHITE
	var square := 2.0
	## Another bone that carries it too, and that bone's share.
	var other := ""
	var share := 0.0
	## How deep the cloth folds here, metres.
	var folds := 0.0

	func _init(on: String, where: Vector3, size: Vector2, tint: Color) -> void:
		bone = on
		at = where
		half = size
		colour = tint

	func with(bone_too: String, part: float) -> Ring:
		other = bone_too
		share = part
		return self

	func boxy(how: float) -> Ring:
		square = how
		return self

	func folded(deep: float) -> Ring:
		folds = deep
		return self


## The skeleton's bones by name, copied so a body can be drawn away from the main thread.
var _index: Dictionary[String, int] = {}
var _rests: Dictionary[String, Transform3D] = {}
var _verts := PackedVector3Array()
var _normals := PackedVector3Array()
var _colours := PackedColorArray()
var _bones := PackedInt32Array()
var _weights := PackedFloat32Array()
var _indices := PackedInt32Array()


static func on(skeleton: Skeleton3D) -> BodyShape:
	var shape := BodyShape.new()
	for bone in skeleton.get_bone_count():
		shape._index[skeleton.get_bone_name(bone)] = bone
		shape._rests[skeleton.get_bone_name(bone)] = skeleton.get_bone_global_rest(bone)
	return shape


## Forgets what was drawn, for the next mesh of the same body. Fresh arrays, not emptied ones:
## a finished mesh still holds the old.
func clear() -> void:
	_verts = PackedVector3Array()
	_normals = PackedVector3Array()
	_colours = PackedColorArray()
	_bones = PackedInt32Array()
	_weights = PackedFloat32Array()
	_indices = PackedInt32Array()


func triangles() -> int:
	return _indices.size() / 3


## The mesh, with detail steps for distance; `get_mesh` hands it to the GPU.
func mesh(material: Material) -> ImporterMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _verts
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _colours
	arrays[Mesh.ARRAY_BONES] = _bones
	arrays[Mesh.ARRAY_WEIGHTS] = _weights
	arrays[Mesh.ARRAY_INDEX] = _indices
	return _stepped(arrays, material)


## What was drawn as a thing on its own, on nobody: `origin` (in the skeleton's space) becomes
## its origin.
func loose(material: Material, origin: Vector3) -> ImporterMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var moved := PackedVector3Array()
	for at in _verts:
		moved.append(at - origin)
	arrays[Mesh.ARRAY_VERTEX] = moved
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _colours
	arrays[Mesh.ARRAY_INDEX] = _indices
	return _stepped(arrays, material)


## A body's mesh, given as the arrays it was made of, with its cloth dyed `tint`; skin and hair
## stay as they are.
static func tinted(source: Array, material: Material, tint: Color) -> ImporterMesh:
	var arrays := source.duplicate()
	var colours := (source[Mesh.ARRAY_COLOR] as PackedColorArray).duplicate()
	for v in colours.size():
		var c := colours[v]
		if c.a > 0.5:
			colours[v] = Color(c.r * tint.r, c.g * tint.g, c.b * tint.b, c.a)
	arrays[Mesh.ARRAY_COLOR] = colours
	return _stepped(arrays, material)


static func _stepped(arrays: Array, material: Material) -> ImporterMesh:
	var stepped := ImporterMesh.new()
	stepped.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, material)
	stepped.generate_lods(60.0, 25.0, [])
	return stepped


func rest(bone: String) -> Transform3D:
	return _rests[bone]


## A closed skin over `rings`, `sides` points round. The first ring's sideways is its bone's X
## unless `sideways` says otherwise, and is carried along, so a bent limb doesn't twist.
func sweep(rings: Array[Ring], sides: int, sideways := Vector3.ZERO, fold_seed := 0.0) -> void:
	var centres := PackedVector3Array()
	for ring in rings:
		centres.append(rest(ring.bone) * ring.at)
	var x := (rest(rings[0].bone).basis * Vector3.RIGHT if sideways == Vector3.ZERO else sideways).normalized()
	var grid: Array[PackedVector3Array] = []
	var tints: Array[PackedColorArray] = []
	for k in rings.size():
		var ring := rings[k]
		var tint := PackedColorArray()
		var along := _along(centres, k)
		x = (x - along * x.dot(along)).normalized()
		var z := x.cross(along).normalized()
		var row := PackedVector3Array()
		for i in sides:
			var a := TAU * i / sides
			var c := cos(a)
			var s := sin(a)
			var power := 2.0 / ring.square
			var out := x * signf(c) * pow(absf(c), power) * ring.half.x + z * signf(s) * pow(absf(s), power) * ring.half.y
			var colour := ring.colour
			if ring.folds > 0.0:
				var fold := _fold(centres[k], a, fold_seed)
				out += out.normalized() * ring.folds * fold
				colour = Color(colour * (1.0 + FOLD_SHADE * fold * minf(1.0, ring.folds / DEEP_FOLD)), colour.a)
			row.append(centres[k] + out)
			tint.append(colour)
		grid.append(row)
		tints.append(tint)
	skin(grid, tints, rings, true)
	_close(grid[0], centres[0], -_along(centres, 0), rings[0])
	_close(grid[-1], centres[-1], _along(centres, rings.size() - 1), rings[-1])


## Points in rows (each a loop round the shape, the same way round as `sweep`'s) as one smooth
## skin. `riding` gives the bones of each row. Faces whose corners are all clear (alpha below
## zero) are left out; with `trimmed` those with any clear corner are.
func skin(grid: Array[PackedVector3Array], tints: Array[PackedColorArray], riding: Array[Ring], outward: bool, trimmed := false) -> void:
	var first := _verts.size()
	var rows := grid.size()
	var sides := grid[0].size()
	for k in rows:
		var up := grid[mini(k + 1, rows - 1)]
		var down := grid[maxi(k - 1, 0)]
		for i in sides:
			var round := grid[k][(i + 1) % sides] - grid[k][(i + sides - 1) % sides]
			var normal := (up[i] - down[i]).cross(round)
			if not outward:
				normal = -normal
			_put(grid[k][i], normal.normalized(), tints[k][i], riding[k])
	for k in rows - 1:
		for i in sides:
			var j := (i + 1) % sides
			var clear := int(tints[k][i].a < 0.0) + int(tints[k][j].a < 0.0) + int(tints[k + 1][i].a < 0.0) + int(tints[k + 1][j].a < 0.0)
			if clear == 4 or (trimmed and clear > 0):
				continue
			_quad(first + k * sides + i, first + k * sides + j, first + (k + 1) * sides + j, first + (k + 1) * sides + i, outward)


## Points in rows as a smooth sheet with edges all round: a `skin` that isn't a loop.
func sheet(grid: Array[PackedVector3Array], tints: Array[PackedColorArray], riding: Array[Ring]) -> void:
	var first := _verts.size()
	var wide := grid[0].size()
	for k in grid.size():
		var up := grid[mini(k + 1, grid.size() - 1)]
		var down := grid[maxi(k - 1, 0)]
		for i in wide:
			var along := grid[k][mini(i + 1, wide - 1)] - grid[k][maxi(i - 1, 0)]
			_put(grid[k][i], (up[i] - down[i]).cross(along).normalized(), tints[k][i], riding[k])
	for k in grid.size() - 1:
		for i in wide - 1:
			_quad(first + k * wide + i, first + k * wide + i + 1, first + (k + 1) * wide + i + 1, first + (k + 1) * wide + i, true)


## Closes the hole in the middle of `row`, a loop that ends a `skin`, facing `facing`.
func lid(row: PackedVector3Array, facing: Vector3, ring: Ring) -> void:
	var middle := Vector3.ZERO
	for at in row:
		middle += at / row.size()
	_close(row, middle, facing, ring)


## A skirt or coat-tail over both legs, from `from` to `to` (metres over the Hips bone), its half
## widths `top` and `hem`. Each side goes with its own leg and the middle hangs between them.
func skirt(from: float, to: float, top: Vector2, hem: Vector2, colour: Color, folds: float, open := false) -> void:
	const ROWS := 9
	const SIDES := 30
	var hips := rest("Hips")
	var grid: Array[PackedVector3Array] = []
	var tints: Array[PackedColorArray] = []
	var riding: Array[Ring] = []
	var shares := PackedFloat32Array()
	for k in ROWS + 1:
		# The last row turns up inside, so the hem has a thickness.
		var t := minf(1.0, k / float(ROWS - 1))
		var half := top.lerp(hem, t) * (0.96 if k == ROWS else 1.0)
		var row := PackedVector3Array()
		var tint := PackedColorArray()
		for i in SIDES:
			var a := TAU * i / SIDES
			var pleat := sin(a * 7.0 + 0.6) * folds * t
			var at := Vector3(cos(a) * (half.x + pleat), lerpf(from, to, t) + (0.012 if k == ROWS else 0.0), sin(a) * (half.y + pleat))
			if open and at.z < 0.0 and absf(at.x) < 0.05:
				at.z += 0.012 * t
			row.append(hips * at)
			var shade := 1.0 + FOLD_SHADE * sin(a * 7.0 + 0.6) * t
			tint.append(Color(colour * shade * (0.84 if k >= ROWS - 1 else 1.0), colour.a))
			shares.append(smoothstep(0.0, 0.35, t) * 0.92)
		grid.append(row)
		tints.append(tint)
		riding.append(Ring.new("Hips", Vector3.ZERO, half, colour))
	var legs: Array[int] = [_index["UpperLeg_L"], _index["UpperLeg_R"]]
	# The outside, then the lining, for when it swings open.
	for inside: bool in [false, true]:
		var first := _verts.size()
		skin(grid, tints, riding, inside)
		for v in shares.size():
			var right := smoothstep(-0.09, 0.09, (_verts[first + v] - hips.origin).x)
			var at := (first + v) * 4
			_bones[at + 1] = legs[0]
			_bones[at + 2] = legs[1]
			_weights[at] = 1.0 - shares[v]
			_weights[at + 1] = shares[v] * (1.0 - right)
			_weights[at + 2] = shares[v] * right
			if inside:
				_colours[first + v] = _colours[first + v].darkened(0.3)


## A rounded block of `size` on `bone`: pockets, pouches, pads. `corner` is how round it is.
func pad(bone: String, size: Vector3, corner: float, at: Vector3, colour: Color, turned := Basis.IDENTITY, sides := 12) -> void:
	var half := size / 2.0
	var c := minf(corner, minf(half.x, minf(half.y, half.z)) * 0.95)
	var rings: Array[Ring] = []
	for step: Vector2 in [Vector2(-half.y, c * 0.75), Vector2(-half.y + c * 0.3, c * 0.25), Vector2(-half.y + c, 0.0), Vector2(half.y - c, 0.0), Vector2(half.y - c * 0.3, c * 0.25), Vector2(half.y, c * 0.75)]:
		rings.append(Ring.new(bone, at + turned * Vector3(0.0, step.x, 0.0), Vector2(half.x - step.y, half.z - step.y), colour).boxy(5.0))
	sweep(rings, sides, rest(bone).basis * (turned * Vector3.RIGHT))


## An egg on `bone`: eyes, knuckles, bobbles.
func ball(bone: String, half: Vector3, at: Vector3, colour: Color, sides := 10, rows := 6) -> void:
	var rings: Array[Ring] = []
	for k in rows + 1:
		var a := lerpf(-PI / 2.0 + 0.12, PI / 2.0 - 0.12, float(k) / rows)
		rings.append(Ring.new(bone, at + Vector3(0.0, sin(a) * half.y, 0.0), Vector2(half.x, half.z) * cos(a), colour))
	sweep(rings, sides, rest(bone).basis * Vector3.RIGHT)


## A strap or finger of half size `half` along `points` on `bone`, `sideways` its width.
func strand(bone: String, points: PackedVector3Array, half: Array[Vector2], colour: Color, sideways: Vector3, sides := 8, square := 2.0) -> void:
	var rings: Array[Ring] = []
	for i in points.size():
		rings.append(Ring.new(bone, points[i], half[mini(i, half.size() - 1)], colour).boxy(square))
	sweep(rings, sides, rest(bone).basis * sideways)


## Folds lie across the limb and wander as they go round it.
static func _fold(at: Vector3, angle: float, seed: float) -> float:
	var y := at.y * 52.0 + at.z * 23.0 + seed * 7.0
	return 0.6 * sin(y + 1.7 * sin(angle + seed)) + 0.4 * sin(y * 1.9 + 2.3 * cos(angle * 2.0 + seed * 3.0))


static func _along(centres: PackedVector3Array, k: int) -> Vector3:
	var before := centres[maxi(k - 1, 0)]
	var after := centres[mini(k + 1, centres.size() - 1)]
	return (after - before).normalized()


func _close(row: PackedVector3Array, centre: Vector3, facing: Vector3, ring: Ring) -> void:
	if ring.half.length() < FINEST_CORNER:
		return
	var middle := _verts.size()
	_put(centre, facing, ring.colour, ring)
	for at in row:
		_put(at, (facing + (at - centre).normalized() * 0.4).normalized(), ring.colour, ring)
	for i in row.size():
		_facing(middle, middle + 1 + i, middle + 1 + (i + 1) % row.size(), facing)


func _put(at: Vector3, normal: Vector3, colour: Color, ring: Ring) -> void:
	_verts.append(at)
	_normals.append(normal)
	_colours.append(Color(colour, maxf(colour.a, 0.0)))
	var one := _index[ring.bone]
	var two := _index[ring.other] if ring.share > 0.0 else 0
	for bone: int in [one, two, 0, 0]:
		_bones.append(bone)
	for weight: float in [1.0 - ring.share, ring.share, 0.0, 0.0]:
		_weights.append(weight)


func _quad(a: int, b: int, c: int, d: int, outward: bool) -> void:
	# Clockwise from the front is front-facing.
	for v: int in [a, b, c, a, c, d] if outward else [a, c, b, a, d, c]:
		_indices.append(v)


func _facing(a: int, b: int, c: int, facing: Vector3) -> void:
	var out := (_verts[b] - _verts[a]).cross(_verts[c] - _verts[a]).dot(facing) > 0.0
	for v: int in [a, c, b] if out else [a, b, c]:
		_indices.append(v)
