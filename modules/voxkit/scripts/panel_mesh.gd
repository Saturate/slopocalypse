class_name PanelMesh
extends RefCounted
## Builds a curved, bevelled model out of a few shapes: panels cut from a surface with a rolled
## edge all round, turned shapes, bent tubes, swept profiles and bevelled boxes. Everything a
## vehicle is made of (docs/decisions/0035); buildings and props stay voxels.
##
## `use()` picks the material and colour of what comes next. Each vertex carries its colour with
## the material in alpha (1 - index / 255, as the voxel mesher writes it), how close it is to an
## edge in UV.x (1 on it), which is where paint wears off, and where it sits on the whole
## vehicle in CUSTOM0, so rust and mud run on across parts and stay put when one is moved.

enum { PAINT, STEEL, DARK_METAL, RUBBER, PLASTIC, FABRIC, WOOD, MIRROR, LAMP, GLASS }

## Steps in a rolled edge's quarter turn: enough for a few millimetres, and for a roof.
const ROLL_STEPS := 1
const WIDE_ROLL := 0.025
const WIDE_ROLL_STEPS := 4
## A wide roll is no sharp edge: it wears only so much.
const WIDE_WEAR := 0.6
## How far apart the surface is sampled for its slope.
const SAMPLE := 0.002
const FAR := 40.0
## Paint wears this far in from the sharp corner of a turned or swept shape.
const CORNER_WEAR := 0.012

var points := PackedVector3Array()
var normals := PackedVector3Array()
var colours := PackedColorArray()
var edges := PackedVector2Array()
var indices := PackedInt32Array()
## Applied to everything added while it is set.
var frame := Transform3D.IDENTITY

var _colour := Color.WHITE


func use(material: int, colour: Color) -> void:
	_colour = Color(colour.r, colour.g, colour.b, 1.0 - material / 255.0)


func is_empty() -> bool:
	return indices.is_empty()


func triangles() -> int:
	return indices.size() / 3


## Everything in `other`, moved by `at`.
func append(other: PanelMesh, at: Transform3D) -> void:
	var first := points.size()
	points.append_array(at * other.points)
	for n in other.normals:
		normals.append(at.basis * n)
	colours.append_array(other.colours)
	edges.append_array(other.edges)
	for i in other.indices:
		indices.append(first + i)


## Surface arrays with the points measured from `origin` (a hinge, an axle), for
## `ArrayMesh.add_surface_from_arrays` with `format()`.
func arrays(origin := Vector3.ZERO) -> Array:
	var moved := PackedVector3Array()
	moved.resize(points.size())
	var whole := PackedFloat32Array()
	whole.resize(points.size() * 3)
	for i in points.size():
		var p := points[i]
		moved[i] = p - origin
		whole[i * 3] = p.x
		whole[i * 3 + 1] = p.y
		whole[i * 3 + 2] = p.z
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = moved
	out[Mesh.ARRAY_NORMAL] = normals
	out[Mesh.ARRAY_COLOR] = colours
	out[Mesh.ARRAY_TEX_UV] = edges
	out[Mesh.ARRAY_CUSTOM0] = whole
	out[Mesh.ARRAY_INDEX] = indices
	return out


static func format() -> int:
	return Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT


func add(p: Vector3, n: Vector3, edge := 0.0) -> int:
	points.append(frame * p)
	normals.append((frame.basis * n).normalized())
	colours.append(_colour)
	edges.append(Vector2(edge, 0.0))
	return points.size() - 1


## A triangle wound so it faces the way its corners' normals point.
func tri(a: int, b: int, c: int) -> void:
	if a == b or b == c or a == c:
		return
	var facing := (points[b] - points[a]).cross(points[c] - points[a])
	if facing.length_squared() < 1e-14:
		return
	if facing.dot(normals[a] + normals[b] + normals[c]) > 0.0:
		indices.append_array([a, c, b])
	else:
		indices.append_array([a, b, c])


func quad(a: int, b: int, c: int, d: int) -> void:
	tri(a, b, c)
	tri(a, c, d)


# --- Outlines -------------------------------------------------------------------------------


## `corners` joined up with each corner rounded to its radius in `radii` (the last one repeats).
static func rounded(corners: PackedVector2Array, radii: PackedFloat32Array, steps := 3) -> PackedVector2Array:
	var out := PackedVector2Array()
	var count := corners.size()
	for i in count:
		var at := corners[i]
		var before := corners[(i + count - 1) % count]
		var after := corners[(i + 1) % count]
		var radius := radii[mini(i, radii.size() - 1)]
		var into := (before - at).normalized()
		var away := (after - at).normalized()
		var half := into.angle_to(away) / 2.0
		var reach := radius / maxf(absf(tan(half)), 0.001)
		reach = minf(reach, minf(at.distance_to(before), at.distance_to(after)) * 0.49)
		if reach < 0.001 or absf(absf(half) - PI / 2.0) < 0.02:
			out.append(at)
			continue
		var a := at + into * reach
		var b := at + away * reach
		var centre := at + (into + away).normalized() * reach / cos(half)
		var from := (a - centre).angle()
		var turn := wrapf((b - centre).angle() - from, -PI, PI)
		var r := a.distance_to(centre)
		for s in steps + 1:
			out.append(centre + Vector2.from_angle(from + turn * s / steps) * r)
	return out


static func rectangle(low: Vector2, high: Vector2, radius: float, steps := 3) -> PackedVector2Array:
	return rounded(PackedVector2Array([low, Vector2(high.x, low.y), high, Vector2(low.x, high.y)]), PackedFloat32Array([radius]), steps)


static func circle(centre: Vector2, radius: float, steps: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in steps:
		out.append(centre + Vector2.from_angle(TAU * i / steps) * radius)
	return out


## Lines to cut a panel along so it bends there: across the outline's y at each of `at`.
static func rows(at: Array[float]) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for y in at:
		out.append(Vector3(0.0, 1.0, y))
	return out


## The same across the outline's x.
static func columns(at: Array[float]) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for x in at:
		out.append(Vector3(1.0, 0.0, x))
	return out


# --- Panels ---------------------------------------------------------------------------------


## Sheet cut to `outline` with `holes` in it, laid on `surface` (a point in the outline's plane
## to one in space), its edges rolled over at radius `roll` and turned back to `depth`.
## `outward` is roughly the way it faces. It bends along `cuts`; every hole needs one through it.
## Paint wears `reach` in from the edge. With `back`, the inside is closed too.
func panel(outline: PackedVector2Array, holes: Array[PackedVector2Array], cuts: Array[Vector3], surface: Callable, outward: Vector3, roll: float, depth: float, reach := 0.02, back := true) -> void:
	var loops: Array[PackedVector2Array] = [_wound(outline, false)]
	for hole in holes:
		loops.append(_wound(hole, true))
	var flat: Array[PackedVector2Array] = []
	var rims: Array[Array] = []
	for loop in loops:
		var rim := _rim(loop, cuts, roll + reach)
		rims.append(rim)
		var inner := PackedVector2Array()
		var base: PackedVector2Array = rim[0]
		var inwards: PackedVector2Array = rim[1]
		for i in base.size():
			inner.append(base[i] + inwards[i] * (roll + reach))
		flat.append(inner)
	_fill(flat, cuts, surface, outward, 0.0)
	if back:
		_fill(flat, cuts, surface, outward, depth)
	for rim in rims:
		_edge(rim[0], rim[1], surface, outward, roll, depth, reach, back)


## A sheet with no thickness (window glass), `depth` behind `surface`.
func sheet(outline: PackedVector2Array, cuts: Array[Vector3], surface: Callable, outward: Vector3, depth := 0.0) -> void:
	_fill([_wound(outline, false)], cuts, surface, outward, depth)


static func _wound(loop: PackedVector2Array, clockwise: bool) -> PackedVector2Array:
	var out := loop.duplicate()
	if Geometry2D.is_polygon_clockwise(out) != clockwise:
		out.reverse()
	return out


## [points, way in] of a loop: the way in is long enough at a corner to keep the offset even.
## Points are added where the inner edge, `inset` in, crosses a cut, so the edge bends where
## the face does and no gap opens between them.
static func _rim(loop: PackedVector2Array, cuts: Array[Vector3], inset: float) -> Array:
	var count := loop.size()
	var inwards := PackedVector2Array()
	for i in count:
		var a := (loop[i] - loop[(i + count - 1) % count]).normalized().orthogonal()
		var b := (loop[(i + 1) % count] - loop[i]).normalized().orthogonal()
		var sum := a + b
		# orthogonal() turns clockwise; the inside is on the left of a loop wound this way.
		inwards.append(-sum / maxf(1.0 + a.dot(b), 0.35))
	var base := PackedVector2Array()
	var ways := PackedVector2Array()
	for i in count:
		var j := (i + 1) % count
		base.append(loop[i])
		ways.append(inwards[i])
		var from := loop[i] + inwards[i] * inset
		var to := loop[j] + inwards[j] * inset
		var crossings := PackedFloat32Array()
		for cut in cuts:
			var line := Vector2(cut.x, cut.y)
			var d0 := line.dot(from) - cut.z
			var d1 := line.dot(to) - cut.z
			if d0 * d1 < 0.0:
				var t := d0 / (d0 - d1)
				if t > 0.01 and t < 0.99:
					crossings.append(t)
		crossings.sort()
		for t in crossings:
			base.append(loop[i].lerp(loop[j], t))
			ways.append(inwards[i].lerp(inwards[j], t))
	return [base, ways]


## The face inside `loops` (the outline, then holes), cut along `cuts`, `depth` behind the
## surface and turned round when that is more than nothing.
func _fill(loops: Array[PackedVector2Array], cuts: Array[Vector3], surface: Callable, outward: Vector3, depth: float) -> void:
	var pieces: Array[PackedVector2Array] = [loops[0]]
	for cut in cuts:
		var line := Vector2(cut.x, cut.y)
		var on := line * cut.z
		var along := line.orthogonal() * FAR
		var above := PackedVector2Array([on - along, on + along, on + along + line * FAR, on - along + line * FAR])
		var below := PackedVector2Array([on - along, on + along, on + along - line * FAR, on - along - line * FAR])
		var next: Array[PackedVector2Array] = []
		for piece in pieces:
			var lowest := INF
			var highest := -INF
			for p in piece:
				var d := line.dot(p) - cut.z
				lowest = minf(lowest, d)
				highest = maxf(highest, d)
			if lowest > -0.0005 or highest < 0.0005:
				next.append(piece)
				continue
			next.append_array(Geometry2D.intersect_polygons(piece, above))
			next.append_array(Geometry2D.intersect_polygons(piece, below))
		pieces = next
	for i in range(1, loops.size()):
		var next: Array[PackedVector2Array] = []
		for piece in pieces:
			next.append_array(Geometry2D.clip_polygons(piece, loops[i]))
		pieces = next
	var made: Dictionary[Vector2i, int] = {}
	for piece in pieces:
		var corners := Geometry2D.triangulate_polygon(piece)
		for i in range(0, corners.size(), 3):
			var ids := PackedInt32Array()
			for k in 3:
				var q := piece[corners[i + k]]
				var key := Vector2i((q * 20000.0).round())
				if not made.has(key):
					var n := normal_at(surface, q, outward)
					var at: Vector3 = surface.call(q)
					made[key] = add(at - n * depth, -n if depth > 0.0 else n)
				ids.append(made[key])
			tri(ids[0], ids[1], ids[2])


func _edge(base: PackedVector2Array, inwards: PackedVector2Array, surface: Callable, outward: Vector3, roll: float, depth: float, reach: float, back: bool) -> void:
	var count := base.size()
	var wide := roll >= WIDE_ROLL
	# [way in from the outline, down from the face, turn from facing out to facing sideways, wear]
	var rings: Array[Vector4] = [Vector4(roll + reach, 0.0, 0.0, 0.0), Vector4(roll, 0.0, 0.0, 0.1 if wide else 0.7)]
	var steps := WIDE_ROLL_STEPS if wide else ROLL_STEPS
	for s in range(1, steps + 1):
		var a := PI / 2.0 * s / steps
		rings.append(Vector4(roll * (1.0 - sin(a)), roll * (1.0 - cos(a)), a, WIDE_WEAR * sin(a) if wide else 1.0))
	rings.append(Vector4(0.0, depth, PI / 2.0, 0.4))
	var ids: Array[PackedInt32Array] = []
	for ring in rings:
		ids.append(PackedInt32Array())
	var behind := PackedInt32Array()
	var inside := PackedInt32Array()
	for i in count:
		var q := base[i] + inwards[i] * (roll + reach)
		var n := normal_at(surface, q, outward)
		var middle: Vector3 = surface.call(q)
		var side: Vector3 = ((surface.call(q - inwards[i].normalized() * SAMPLE) as Vector3) - middle).normalized()
		for r in rings.size():
			var ring := rings[r]
			var at: Vector3 = surface.call(base[i] + inwards[i] * ring.x)
			ids[r].append(add(at - n * ring.y, n * cos(ring.z) + side * sin(ring.z), ring.w))
		if back:
			behind.append(add((surface.call(base[i]) as Vector3) - n * depth, -n, 0.4))
			inside.append(add(middle - n * depth, -n))
	for i in count:
		var j := (i + 1) % count
		for r in rings.size() - 1:
			quad(ids[r][i], ids[r][j], ids[r + 1][j], ids[r + 1][i])
		if back:
			quad(behind[i], behind[j], inside[j], inside[i])


## The way `surface` faces at `q`, on the side `outward` is on.
static func normal_at(surface: Callable, q: Vector2, outward: Vector3) -> Vector3:
	var across: Vector3 = (surface.call(q + Vector2(SAMPLE, 0.0)) as Vector3) - (surface.call(q - Vector2(SAMPLE, 0.0)) as Vector3)
	var up: Vector3 = (surface.call(q + Vector2(0.0, SAMPLE)) as Vector3) - (surface.call(q - Vector2(0.0, SAMPLE)) as Vector3)
	var n := across.cross(up).normalized()
	return -n if n.dot(outward) < 0.0 else n


# --- Turned, bent and swept shapes ----------------------------------------------------------


## `profile` ([distance from the axle, place along it]) turned round the x axis. Corners sharper
## than `crease` stay sharp; the profile runs so its outside is on the left. `worn` marks the
## sharp corners as edges.
func turned(profile: PackedVector2Array, sides: int, crease := 0.6, worn := 0.0, from := 0.0, sweep := TAU) -> void:
	var rings := _profile_rings(profile, crease, false, worn > 0.0)
	var columns_made := sides if sweep >= TAU - 0.001 else sides + 1
	var first := points.size()
	for ring: Array in rings:
		var at: Vector2 = ring[0]
		var n: Vector2 = ring[1]
		for i in columns_made:
			var a := from + sweep * i / sides
			var round_it := Vector3(0.0, cos(a), sin(a))
			add(round_it * at.x + Vector3.RIGHT * at.y, round_it * n.x + Vector3.RIGHT * n.y, worn if bool(ring[2]) else 0.0)
	_join_rings(rings, first, columns_made, sweep >= TAU - 0.001)


## Part of a flat disc round `centre`, across the x axis, facing `n`.
func fan(centre: Vector3, n: Vector3, radius: float, sides: int, from: float, sweep: float) -> void:
	var middle := add(centre, n)
	var last := -1
	for i in sides + 1:
		var a := from + sweep * i / sides
		var here := add(centre + Vector3(0.0, cos(a), sin(a)) * radius, n)
		if last >= 0:
			tri(middle, last, here)
		last = here


## [point, normal, sharp, joined to the next] along a profile, points doubled at sharp corners,
## with another beside each where `fading`, so wear stays at the corner.
static func _profile_rings(profile: PackedVector2Array, crease: float, closed: bool, fading: bool) -> Array[Array]:
	var out: Array[Array] = []
	var count := profile.size()
	for i in count:
		var has_before := closed or i > 0
		var has_after := closed or i < count - 1
		var before := (profile[i] - profile[(i + count - 1) % count]).normalized().orthogonal() if has_before else Vector2.ZERO
		var after := (profile[(i + 1) % count] - profile[i]).normalized().orthogonal() if has_after else Vector2.ZERO
		if has_before and has_after and absf(before.angle_to(after)) > crease:
			var last := profile[(i + count - 1) % count]
			var next := profile[(i + 1) % count]
			if fading and profile[i].distance_to(last) > CORNER_WEAR * 2.5:
				out.append([profile[i].move_toward(last, CORNER_WEAR), before, false, true])
			out.append([profile[i], before, true, false])
			out.append([profile[i], after, true, true])
			if fading and profile[i].distance_to(next) > CORNER_WEAR * 2.5:
				out.append([profile[i].move_toward(next, CORNER_WEAR), after, false, true])
		else:
			out.append([profile[i], (before + after).normalized(), false, has_after])
	return out


func _join_rings(rings: Array[Array], first: int, wide: int, closed_round: bool) -> void:
	for r in rings.size():
		if not bool(rings[r][3]):
			continue
		var next := (r + 1) % rings.size()
		for i in (wide if closed_round else wide - 1):
			var j := (i + 1) % wide
			quad(first + r * wide + i, first + r * wide + j, first + next * wide + j, first + next * wide + i)


## `loop` with points added so none are further apart than `apart`, to follow a curved surface.
static func close_set(loop: PackedVector2Array, apart: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in loop.size():
		var next := loop[(i + 1) % loop.size()]
		var pieces := maxi(ceili(loop[i].distance_to(next) / apart), 1)
		for k in pieces:
			out.append(loop[i].lerp(next, float(k) / pieces))
	return out


## `path` with its corners bent round at `radius`.
static func bent(path: PackedVector3Array, radius: float, steps := 4, closed := false) -> PackedVector3Array:
	var out := PackedVector3Array()
	var count := path.size()
	for i in count:
		if not closed and (i == 0 or i == count - 1):
			out.append(path[i])
			continue
		var at := path[i]
		var into := path[(i + count - 1) % count] - at
		var away := path[(i + 1) % count] - at
		var reach := minf(radius, minf(into.length(), away.length()) * 0.49)
		var a := at + into.normalized() * reach
		var b := at + away.normalized() * reach
		for s in steps + 1:
			var t := float(s) / steps
			out.append(a.lerp(at, t).lerp(at.lerp(b, t), t))
	return out


## A round tube along `path`, its ends closed.
func tube(path: PackedVector3Array, radius: float, sides := 8, closed := false) -> void:
	var count := path.size()
	var first := points.size()
	var up := Vector3.UP
	for i in count:
		var before := path[(i + count - 1) % count] if closed or i > 0 else path[i]
		var after := path[(i + 1) % count] if closed or i < count - 1 else path[i]
		var along := (after - before).normalized()
		if i == 0 and absf(along.dot(up)) > 0.9:
			up = Vector3.RIGHT
		# Carried along from the last ring, so the tube doesn't twist.
		up = (up - along * up.dot(along)).normalized()
		var right := along.cross(up)
		for s in sides:
			var a := TAU * s / sides
			var n := up * cos(a) + right * sin(a)
			add(path[i] + n * radius, n, 0.45)
	for i in (count if closed else count - 1):
		var j := (i + 1) % count
		for s in sides:
			var t := (s + 1) % sides
			quad(first + i * sides + s, first + i * sides + t, first + j * sides + t, first + j * sides + s)
	if closed:
		return
	for end: int in [0, count - 1]:
		var n := (path[0] - path[1]).normalized() if end == 0 else (path[end] - path[end - 1]).normalized()
		var rim := PackedInt32Array()
		for s in sides:
			rim.append(add(frame.affine_inverse() * points[first + end * sides + s], n, 1.0))
		for s in range(1, sides - 1):
			tri(rim[0], rim[s], rim[s + 1])


## A closed `profile` ([along `side`, away from the path to its left]) drawn along a flat `path`
## square to `side`, corners sharper than `crease` kept, ends closed.
func swept(path: PackedVector3Array, profile: PackedVector2Array, side: Vector3, crease := 0.6, worn := 1.0) -> void:
	var shape := _wound(profile, false)
	var rings := _profile_rings(shape, crease, true, worn > 0.0)
	var count := path.size()
	var first := points.size()
	var ways := PackedVector3Array()
	for i in count:
		var into := (path[i] - path[maxi(i - 1, 0)]).normalized()
		var away := (path[mini(i + 1, count - 1)] - path[i]).normalized()
		var a := into.cross(side) if i > 0 else away.cross(side)
		var b := away.cross(side) if i < count - 1 else a
		ways.append((a + b) / maxf(1.0 + a.dot(b), 0.35))
	for ring: Array in rings:
		var at: Vector2 = ring[0]
		var n: Vector2 = ring[1]
		for i in count:
			add(path[i] + side * at.x + ways[i] * at.y, side * n.x + ways[i].normalized() * n.y, worn if bool(ring[2]) else 0.0)
	_join_rings(rings, first, count, false)
	var faces := Geometry2D.triangulate_polygon(shape)
	for end: int in [0, count - 1]:
		var n := (path[0] - path[1]).normalized() if end == 0 else (path[end] - path[end - 1]).normalized()
		var rim := PackedInt32Array()
		for q in shape:
			rim.append(add(path[end] + side * q.x + ways[end] * q.y, n))
		for i in range(0, faces.size(), 3):
			tri(rim[faces[i]], rim[faces[i + 1]], rim[faces[i + 2]])


## A box round `centre` with its edges bevelled by `bevel`, turned by `turn`.
func box(centre: Vector3, size: Vector3, bevel := 0.008, turn := Basis.IDENTITY) -> void:
	var held := frame
	frame = frame * Transform3D(turn, centre)
	var half := size / 2.0
	var cut := minf(bevel, minf(half.x, minf(half.y, half.z)) * 0.9)
	# Each corner once per face it touches, flat on that face, and again for the bevel between.
	var face: Dictionary[Vector4i, int] = {}
	var ridge: Dictionary[Vector4i, int] = {}
	for sx: int in [-1, 1]:
		for sy: int in [-1, 1]:
			for sz: int in [-1, 1]:
				var s := Vector3(sx, sy, sz)
				for axis in 3:
					var p := (half - Vector3.ONE * cut) * s
					p[axis] = half[axis] * s[axis]
					var n := Vector3.ZERO
					n[axis] = s[axis]
					face[Vector4i(sx, sy, sz, axis)] = add(p, n)
					ridge[Vector4i(sx, sy, sz, axis)] = add(p, n, 1.0)
				tri(ridge[Vector4i(sx, sy, sz, 0)], ridge[Vector4i(sx, sy, sz, 1)], ridge[Vector4i(sx, sy, sz, 2)])
	for axis in 3:
		var u := (axis + 1) % 3
		var v := (axis + 2) % 3
		for s: int in [-1, 1]:
			var ids := PackedInt32Array()
			for pair: Vector2i in [Vector2i(-1, -1), Vector2i(1, -1), Vector2i(1, 1), Vector2i(-1, 1)]:
				ids.append(face[_corner(axis, s, u, pair.x, v, pair.y)])
			quad(ids[0], ids[1], ids[2], ids[3])
		# The four bevels that run along this axis.
		for a: int in [-1, 1]:
			for b: int in [-1, 1]:
				var low := _corner(axis, -1, u, a, v, b)
				var high := _corner(axis, 1, u, a, v, b)
				quad(ridge[Vector4i(low.x, low.y, low.z, u)], ridge[Vector4i(high.x, high.y, high.z, u)], ridge[Vector4i(high.x, high.y, high.z, v)], ridge[Vector4i(low.x, low.y, low.z, v)])
	frame = held


static func _corner(a: int, at_a: int, b: int, at_b: int, c: int, at_c: int) -> Vector4i:
	var out := Vector4i(0, 0, 0, a)
	out[a] = at_a
	out[b] = at_b
	out[c] = at_c
	return out


## A domed bolt head at `at`, standing on a surface that faces `up`.
func bolt(at: Vector3, up: Vector3, radius: float) -> void:
	var held := frame
	frame = frame * Transform3D(_from_x(up), at)
	turned(PackedVector2Array([Vector2(radius, 0.0), Vector2(radius * 0.8, radius * 0.45), Vector2(0.0, radius * 0.6)]), 6, 0.9, 1.0)
	frame = held


## A basis whose x points along `way`, for `turned` shapes that stand another way.
static func _from_x(way: Vector3) -> Basis:
	var x := way.normalized()
	var y := Vector3.UP if absf(x.y) < 0.9 else Vector3.BACK
	var z := x.cross(y).normalized()
	return Basis(x, z.cross(x), z)
