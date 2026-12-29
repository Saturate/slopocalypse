class_name CarWheel
extends RefCounted
## A wheel for the kit's vehicles: an off-road tyre with block tread on a steel rim with holes,
## a hub cap and nuts. It turns about x with its middle on the origin and shows its face
## towards +x; the other side of a car turns it half round.

const TYRE := Color(0.11, 0.11, 0.115)
const RIM := Color(0.5, 0.5, 0.49)
const DRUM := Color(0.1, 0.09, 0.085)
## The rim's share of the wheel's radius.
const RIM_SHARE := 0.6
const SIDES := 30
const LUGS := 16
const HOLES := 8


static func solid(radius: float, width: float, rim: Color = RIM) -> PanelMesh:
	var m := PanelMesh.new()
	_tyre(m, radius, width / 2.0)
	_rim(m, radius * RIM_SHARE, width / 2.0, rim)
	return m


## The rim alone, for a wheel whose tyre has burnt off.
static func bare(radius: float, width: float) -> PanelMesh:
	var m := PanelMesh.new()
	_rim(m, radius * RIM_SHARE, width / 2.0, RIM.darkened(0.5))
	return m


static func _tyre(m: PanelMesh, r: float, half: float) -> void:
	m.use(PanelMesh.RUBBER, TYRE)
	var bead := r * RIM_SHARE
	var deep := r - r * 0.05
	var wall := PackedVector2Array([
		Vector2(bead, half * 0.72), Vector2(bead + r * 0.03, half * 0.84), Vector2(bead + r * 0.1, half * 0.93),
		Vector2(r * 0.79, half), Vector2(r * 0.88, half * 0.95), Vector2(deep, half * 0.8)])
	var profile := PackedVector2Array()
	for p in wall:
		profile.append(Vector2(p.x, -p.y))
	for i in range(wall.size() - 1, -1, -1):
		profile.append(wall[i])
	m.turned(profile, SIDES, 0.5)
	var step := TAU / LUGS
	for i in LUGS:
		var a := step * i
		# Two staggered rows down the middle, and shoulder blocks that wrap onto the sidewall.
		_lug(m, a, step * 0.6, half * 0.04, half * 0.46, deep, r, 0.16)
		_lug(m, a + step * 0.5, step * 0.6, -half * 0.46, -half * 0.04, deep, r, 0.16)
		for side: float in [-1.0, 1.0]:
			var turn := a + (0.5 if side > 0.0 else 0.0) * step
			_shoulder(m, turn, step * (0.62 if i % 2 == 0 else 0.5), side, half, deep, r)


## One tread block between `x0` and `x1`, slanted by `lean`, from `deep` out to `r`.
static func _lug(m: PanelMesh, at: float, wide: float, x0: float, x1: float, deep: float, r: float, lean: float) -> void:
	var foot := PackedVector3Array()
	var top := PackedVector3Array()
	for corner: Vector2 in [Vector2(-1, 0), Vector2(1, 0), Vector2(1, 1), Vector2(-1, 1)]:
		var x := lerpf(x0, x1, corner.y)
		var a := at + corner.x * wide * 0.5 + (corner.y - 0.5) * lean
		foot.append(_round(a, deep - 0.002, x))
		top.append(_round(at + corner.x * wide * 0.42 + (corner.y - 0.5) * lean * 0.9, r, lerpf(x0, x1, 0.06 + corner.y * 0.88)))
	_block(m, foot, top)


## A block at the edge of the tread, turned down over the sidewall.
static func _shoulder(m: PanelMesh, at: float, wide: float, side: float, half: float, deep: float, r: float) -> void:
	var inner := half * 0.54 * side
	var corner := half * 0.9 * side
	var low := half * 1.0 * side
	var rows: Array[PackedVector3Array] = []
	for s: float in [-1.0, 1.0]:
		var a := at + s * wide * 0.5
		var b := at + s * wide * 0.43
		rows.append(PackedVector3Array([
			_round(b, r - 0.001, inner + side * 0.004), _round(b, r - 0.004, corner), _round(b, r * 0.885, low),
			_round(a, deep - 0.002, inner), _round(a, deep - 0.012, half * 0.78 * side), _round(a, r * 0.86, half * 0.93 * side)]))
	var p := rows[0]
	var q := rows[1]
	var middle := Vector3.ZERO
	for i in 6:
		middle += (p[i] + q[i]) / 12.0
	_facet(m, [p[0], p[1], q[1], q[0]], middle, 1.0)
	_facet(m, [p[1], p[2], q[2], q[1]], middle, 0.6)
	_facet(m, [p[0], q[0], q[3], p[3]], middle)
	_facet(m, [p[2], p[5], q[5], q[2]], middle)
	for row in rows:
		_facet(m, [row[0], row[3], row[4], row[1]], middle)
		_facet(m, [row[1], row[4], row[5], row[2]], middle)


static func _block(m: PanelMesh, foot: PackedVector3Array, top: PackedVector3Array) -> void:
	var middle := (foot[0] + foot[2] + top[0] + top[2]) / 4.0
	_facet(m, [top[0], top[1], top[2], top[3]], middle, 1.0)
	for i in 4:
		var j := (i + 1) % 4
		_facet(m, [foot[i], foot[j], top[j], top[i]], middle)


## A flat four-cornered face that looks away from `middle`. The road rubs the tops clean, so
## `rubbed` goes where an edge's wear does.
static func _facet(m: PanelMesh, corners: Array[Vector3], middle: Vector3, rubbed := 0.0) -> void:
	var n := (corners[2] - corners[0]).cross(corners[3] - corners[1]).normalized()
	if n.dot(corners[0] + corners[2] - middle * 2.0) < 0.0:
		n = -n
	m.quad(m.add(corners[0], n, rubbed), m.add(corners[1], n, rubbed), m.add(corners[2], n, rubbed), m.add(corners[3], n, rubbed))


static func _round(a: float, r: float, x: float) -> Vector3:
	return Vector3(x, cos(a) * r, sin(a) * r)


static func _rim(m: PanelMesh, r: float, half: float, paint: Color) -> void:
	m.use(PanelMesh.STEEL, paint)
	var lip := half * 0.8
	var face := half * 0.3
	# The rolled lips and the well between them, seen from the axle.
	m.turned(PackedVector2Array([
		Vector2(r * 1.05, lip - 0.008), Vector2(r * 1.03, lip), Vector2(r * 0.95, lip - 0.002), Vector2(r * 0.9, lip - 0.012),
		Vector2(r * 0.88, face), Vector2(r * 0.86, -lip * 0.6), Vector2(r * 0.9, -lip + 0.012), Vector2(r * 0.95, -lip), Vector2(r * 1.05, -lip + 0.008)]), SIDES, 0.5, 0.8)
	var disc := func(q: Vector2) -> Vector3:
		var d := q.length() / r
		return Vector3(face - 0.012 + 0.03 * smoothstep(0.88, 0.62, d) - 0.02 * smoothstep(0.42, 0.3, d), q.x, q.y)
	var holes: Array[PackedVector2Array] = []
	var cuts: Array[Vector3] = []
	for i in HOLES:
		var a := TAU * i / HOLES
		var hole := PackedVector2Array()
		for q in PanelMesh.circle(Vector2.ZERO, r * 0.11, 9):
			hole.append((Vector2(r * 0.7, 0.0) + q * Vector2(0.85, 1.25)).rotated(a))
		holes.append(hole)
	for i in HOLES / 2:
		var way := Vector2.from_angle(TAU * i / HOLES).orthogonal()
		cuts.append(Vector3(way.x, way.y, 0.0))
	m.panel(PanelMesh.circle(Vector2.ZERO, r * 0.9, SIDES), holes, cuts, disc, Vector3.RIGHT, 0.003, 0.008, 0.008, false)
	# Hub cap, nuts, and the drum seen through the holes.
	var hub := face - 0.006
	m.turned(PackedVector2Array([Vector2(r * 0.27, hub - 0.02), Vector2(r * 0.26, hub + 0.016), Vector2(r * 0.22, hub + 0.03), Vector2(r * 0.1, hub + 0.036), Vector2(0.0, hub + 0.037)]), 16, 0.7, 1.0)
	m.use(PanelMesh.DARK_METAL, Color(0.3, 0.3, 0.3))
	for i in 5:
		var a := TAU * (i + 0.25) / 5.0
		m.frame = Transform3D(Basis.IDENTITY, _round(a, r * 0.39, face - 0.012))
		m.turned(PackedVector2Array([Vector2(0.011, 0.0), Vector2(0.011, 0.02), Vector2(0.007, 0.024), Vector2(0.0, 0.024)]), 6, 0.5, 1.0)
	m.frame = Transform3D.IDENTITY
	m.use(PanelMesh.DARK_METAL, DRUM)
	m.turned(PackedVector2Array([Vector2(0.0, -lip * 0.55), Vector2(r * 0.8, -lip * 0.55), Vector2(r * 0.86, -lip * 0.5), Vector2(r * 0.8, face - 0.045), Vector2(0.0, face - 0.04)]), 18, 0.5)

