class_name ParkedCarParts
extends RefCounted
## The panels of a parked car (`VoxParkedCar`). A car is one line drawn along its middle, from
## the front bumper over the bonnet, screen and roof to the back one. The sides are cut from
## the area under that line and the top is laid along it, as wide as the sides are apart
## there, so they always meet.
##
## Nose toward +Z, left at +X, y up from the ground the tyres stand on.

const DARK := Color(0.045, 0.045, 0.05)
const TRIM := Color(0.075, 0.075, 0.08)
const SEAT := Color(0.16, 0.16, 0.17)
const LENS := Color(0.66, 0.68, 0.66)
const RED := Color(0.55, 0.04, 0.035)
const PLATE := Color(0.88, 0.88, 0.85)
const GLASS := Color(0.12, 0.16, 0.16)
const BRICK := Color(0.42, 0.2, 0.14)
const GAP := 0.008
## How far the middle of a panel swells out past the line its edges follow.
const SWELL := 0.045
## How much further in the side is, for each metre above the windows' lower edge.
const LEAN := 0.24
## The ends of the car close in over this length.
const TAPER := 0.6
const ARCH_ROOM := 0.055
const ARCH_STEPS := 26
const SILL := 0.24
const TYRE_WIDTH := 0.18
const SHADE_INSET := 0.06
const PILLAR := 0.045
## The tallest a lamp or the grille is, on a van's high front too.
const MOST_LAMP := 0.17
const ENGINE := Color(0.2, 0.2, 0.2)

## Each body: `line` runs from the front bumper's lower edge to the back one's as (z, y);
## `at` names its corners by index; `strips` cut the side from back to front.
const SHAPES: Array[Dictionary] = [
	{
		"length": 3.72, "width": 1.62, "height": 1.44, "belt": 0.93, "axle": 1.19, "wheel": 0.29, "cabin": Vector2(-1.7, 0.75),
		"line": [Vector2(1.79, 0.25), Vector2(1.86, 0.36), Vector2(1.855, 0.58), Vector2(1.8, 0.74), Vector2(1.62, 0.81), Vector2(0.86, 0.95), Vector2(0.2, 1.38), Vector2(-0.35, 1.44), Vector2(-1.15, 1.4), Vector2(-1.42, 1.34), Vector2(-1.72, 0.95), Vector2(-1.82, 0.74), Vector2(-1.86, 0.5), Vector2(-1.79, 0.26)],
		"at": {"bonnet": 3, "cowl": 5, "roof": 6, "hatch": 9, "tail": 10, "valance": 12},
		"door": Vector2(-0.38, 0.84), "strips": [Vector2(-3.0, -0.38), Vector2(0.84, 3.0)], "glazed": 1, "lamp": "round",
	},
	{
		"length": 4.5, "width": 1.72, "height": 1.43, "belt": 0.92, "axle": 1.33, "wheel": 0.31, "cabin": Vector2(-2.1, 0.9),
		"line": [Vector2(2.17, 0.25), Vector2(2.25, 0.36), Vector2(2.245, 0.6), Vector2(2.21, 0.75), Vector2(2.05, 0.8), Vector2(1.0, 0.94), Vector2(0.38, 1.37), Vector2(-0.3, 1.43), Vector2(-1.5, 1.41), Vector2(-1.9, 1.35), Vector2(-2.16, 0.93), Vector2(-2.22, 0.75), Vector2(-2.25, 0.5), Vector2(-2.18, 0.26)],
		"at": {"bonnet": 3, "cowl": 5, "roof": 6, "hatch": 9, "tail": 10, "valance": 12},
		"door": Vector2(-0.05, 0.97), "strips": [Vector2(-3.0, -0.96), Vector2(-0.96, -0.05), Vector2(0.97, 3.0)], "glazed": 2, "lamp": "wide",
	},
	{
		"length": 4.7, "width": 1.86, "height": 1.96, "belt": 1.1, "axle": 1.42, "wheel": 0.33, "cabin": Vector2(-2.3, 1.55),
		"line": [Vector2(2.26, 0.28), Vector2(2.35, 0.42), Vector2(2.345, 0.7), Vector2(2.3, 0.88), Vector2(2.16, 0.95), Vector2(1.68, 1.12), Vector2(1.0, 1.82), Vector2(0.55, 1.93), Vector2(-1.7, 1.96), Vector2(-2.18, 1.9), Vector2(-2.3, 1.12), Vector2(-2.33, 0.8), Vector2(-2.35, 0.52), Vector2(-2.28, 0.29)],
		"at": {"bonnet": 3, "cowl": 5, "roof": 6, "hatch": 9, "tail": 10, "valance": 12},
		"door": Vector2(0.62, 1.62), "strips": [Vector2(-3.0, 0.62), Vector2(1.62, 3.0)], "glazed": 0, "lamp": "wide",
	},
]

var _shape: Dictionary
var _state: int
var _paint: Color
var _rng := RandomNumberGenerator.new()
var _hw: float
var _hl: float
var _belt: float
var _axle: float
var _radius: float
var _line := PackedVector2Array()
var _run := PackedFloat32Array()
var _side_area := PackedVector2Array()
var _solid := PanelMesh.new()
var _glass := PanelMesh.new()
var _out: Array[Dictionary] = []


static func shape_of(body: int) -> Dictionary:
	return SHAPES[clampi(body, 0, SHAPES.size() - 1)]


static func paint_of(p: Dictionary) -> Color:
	return VoxParkedCar.CHARRED if int(p["state"]) == VoxParkedCar.BURNT else VoxParkedCar.PAINT[int(p["paint"])]


## How far a car has sunk: a burnt one's tyres are gone and it stands on its rims.
static func drop(p: Dictionary) -> float:
	if int(p["state"]) != VoxParkedCar.BURNT:
		return 0.0
	return float(shape_of(int(p["body"]))["wheel"]) * (1.0 - CarWheel.RIM_SHARE)


## [{name, origin, at, solid, glass, wheel}]: `at` is where the part stands, its points
## measured from `origin`.
static func build(p: Dictionary) -> Array[Dictionary]:
	var parts := ParkedCarParts.new(p)
	parts._body()
	parts._doors()
	parts._bonnet()
	parts._hatch()
	parts._wheels()
	var down := Vector3(0.0, drop(p), 0.0)
	for part in parts._out:
		var at: Transform3D = part["at"]
		at.origin -= down
		part["at"] = at
	return parts._out


## What casts the car's shadow: a shell of few faces just inside its skin, and a block in each
## wheel.
static func shade(p: Dictionary) -> PanelMesh:
	var parts := ParkedCarParts.new(p)
	var out := PanelMesh.new()
	var side: PackedVector2Array = _largest(Geometry2D.offset_polygon(PackedVector2Array(parts._shape["line"]), -SHADE_INSET))
	var down := Vector3(0.0, drop(p), 0.0)
	var corner := func(q: Vector2, to: float) -> Vector3:
		return Vector3(to * (parts._half(q) - SHADE_INSET), q.y, q.x) - down
	var middle := Vector2.ZERO
	for q in side:
		middle += q / side.size()
	var cut := Geometry2D.triangulate_polygon(side)
	for to: float in [-1.0, 1.0]:
		for i in range(0, cut.size(), 3):
			var n := Vector3(to, 0.0, 0.0)
			out.tri(out.add(corner.call(side[cut[i]], to), n), out.add(corner.call(side[cut[i + 1]], to), n), out.add(corner.call(side[cut[i + 2]], to), n))
	for i in side.size():
		var a := side[i]
		var b := side[(i + 1) % side.size()]
		var away := (b - a).orthogonal()
		if away.dot((a + b) / 2.0 - middle) < 0.0:
			away = -away
		var n := Vector3(0.0, away.y, away.x)
		out.quad(out.add(corner.call(a, -1.0), n), out.add(corner.call(b, -1.0), n), out.add(corner.call(b, 1.0), n), out.add(corner.call(a, 1.0), n))
	parts._wheels()
	for part in parts._out:
		if bool(part["wheel"]):
			var tall := parts._radius * 1.5
			out.box((part["at"] as Transform3D).origin - down, Vector3(TYRE_WIDTH * 0.8, tall, tall), 0.0)
	return out


func _init(p: Dictionary) -> void:
	_shape = shape_of(int(p["body"]))
	_state = int(p["state"])
	_paint = paint_of(p)
	_rng.seed = int(p["seed"])
	_hw = float(_shape["width"]) / 2.0
	_hl = float(_shape["length"]) / 2.0
	_belt = _shape["belt"]
	_axle = _shape["axle"]
	_radius = _shape["wheel"]
	var corners := PackedVector3Array()
	for q: Vector2 in _shape["line"]:
		corners.append(Vector3(0.0, q.y, q.x))
	var along := 0.0
	for at in PanelMesh.bent(corners, 0.16, 4):
		var q := Vector2(at.z, at.y)
		if not _line.is_empty():
			along += q.distance_to(_line[-1])
		_line.append(q)
		_run.append(along)
	_side_area = _line.duplicate()
	for end: float in [-1.0, 1.0]:
		var arch := PanelMesh.circle(Vector2(end * _axle, _radius), _radius + ARCH_ROOM, ARCH_STEPS * 2)
		_side_area = _largest(Geometry2D.clip_polygons(_side_area, arch))


func _close(part: StringName, origin := Vector3.ZERO, turn := Basis.IDENTITY, wheel := false) -> void:
	_out.append({"name": part, "origin": origin, "at": Transform3D(turn, origin), "solid": _solid, "glass": _glass, "wheel": wheel})
	_solid = PanelMesh.new()
	_glass = PanelMesh.new()


# --- The skin ---------------------------------------------------------------------------------


## Half the car's width at `q` (along, height).
func _half(q: Vector2) -> float:
	var out := _hw
	if q.y < 0.62:
		out -= 0.05 * pow((0.62 - q.y) / 0.36, 2.0)
	if q.y > _belt - 0.1:
		out -= 0.025 * smoothstep(_belt - 0.1, _belt, q.y)
	out -= LEAN * maxf(q.y - _belt, 0.0)
	var past := clampf((absf(q.x) - _hl + TAPER) / TAPER, 0.0, 1.0)
	return out - 0.13 * past * past * past


func _side(q: Vector2, side: int, lift := 0.0) -> Vector3:
	return Vector3(side * (_half(q) + lift), q.y, q.x)


## The middle line at `s` metres along it, running straight on past its ends.
func _middle(s: float) -> Vector2:
	var i := clampi(_run.bsearch(s) - 1, 0, _run.size() - 2)
	var t := (s - _run[i]) / maxf(_run[i + 1] - _run[i], 0.0001)
	return _line[i] + (_line[i + 1] - _line[i]) * t


## A point of the top: `q` is across, and along the middle line.
func _top(q: Vector2, lift := 0.0) -> Vector3:
	var at := _middle(q.y)
	var ahead := _middle(q.y + 0.07) - _middle(q.y - 0.07)
	var out := Vector2(-ahead.y, ahead.x).normalized() * -1.0
	var across := clampf(q.x / _half(at), -1.2, 1.2)
	at += out * (SWELL * (1.0 - across * across) + lift)
	return Vector3(q.x, at.y, at.x)


## How far along the middle line the corner called `name` is.
func _reach_of(name: String) -> float:
	var corners: Array = _shape["line"]
	var at: Vector2 = corners[int((_shape["at"] as Dictionary)[name])]
	var best := 0
	for i in _line.size():
		if _line[i].distance_squared_to(at) < _line[best].distance_squared_to(at):
			best = i
	return _run[best]


## How far along the line it is at height `y`, at the front or the back.
func _reach_at(y: float, front: bool) -> float:
	for i in _line.size() - 1:
		var k := i if front else _line.size() - 2 - i
		var a := _line[k]
		var b := _line[k + 1]
		if (a.y - y) * (b.y - y) <= 0.0 and a.y != b.y:
			return lerpf(_run[k], _run[k + 1], (y - a.y) / (b.y - a.y))
	return 0.0


static func _largest(areas: Array[PackedVector2Array]) -> PackedVector2Array:
	var best := PackedVector2Array()
	var size := 0.0
	for area in areas:
		var low := Vector2.INF
		var high := -Vector2.INF
		for q in area:
			low = low.min(q)
			high = high.max(q)
		var bounds := high - low
		if bounds.x * bounds.y > size:
			size = bounds.x * bounds.y
			best = area
	return best


## `area` with its real corners rounded and the many small ones of a curve left alone.
static func _softened(area: PackedVector2Array, radius: float) -> PackedVector2Array:
	var clean := PackedVector2Array()
	for q in area:
		if clean.is_empty() or q.distance_to(clean[-1]) > 0.012:
			clean.append(q)
	if clean.size() > 3 and clean[0].distance_to(clean[-1]) <= 0.012:
		clean.remove_at(clean.size() - 1)
	var radii := PackedFloat32Array()
	for i in clean.size():
		var into := clean[i] - clean[(i + clean.size() - 1) % clean.size()]
		var away := clean[(i + 1) % clean.size()] - clean[i]
		radii.append(radius if absf(into.angle_to(away)) > 0.5 else 0.0)
	return PanelMesh.rounded(clean, radii, 3)


static func _strip(from: float, to: float, low := -1.0) -> PackedVector2Array:
	return PackedVector2Array([Vector2(from, low), Vector2(to, low), Vector2(to, 4.0), Vector2(from, 4.0)])


## The side between `from` and `to` along the car, with a window in it if `glazed`.
func _side_panel(side: int, from: float, to: float, glazed: bool) -> void:
	var area := _largest(Geometry2D.intersect_polygons(_side_area, _strip(from + GAP / 2.0, to - GAP / 2.0)))
	var holes: Array[PackedVector2Array] = []
	if glazed:
		var inside := _largest(Geometry2D.offset_polygon(_line, -0.07, Geometry2D.JOIN_MITER))
		var hole := _largest(Geometry2D.intersect_polygons(inside, _strip(from + PILLAR, to - PILLAR, _belt + 0.03)))
		if hole.size() > 2:
			holes.append(_softened(hole, 0.04))
	var cuts := PanelMesh.rows([0.36, 0.5, 0.62, _belt - 0.1, _belt - 0.05, _belt, _belt + 0.2, _belt + 0.5] as Array[float])
	cuts.append_array(PanelMesh.columns([_hl - 0.45, _hl - 0.3, _hl - 0.2, _hl - 0.1, 0.45 - _hl, 0.3 - _hl, 0.2 - _hl, 0.1 - _hl] as Array[float]))
	var out := Vector3(side, 0.0, 0.0)
	_solid.use(PanelMesh.PAINT, _paint)
	_solid.panel(_softened(area, 0.02), holes, cuts, _side.bind(side), out, 0.012, 0.035, 0.008)
	for hole in holes:
		_glaze(hole, cuts, _side.bind(side), out)


## The top between `from` and `to` along the middle line, `holes` in it.
func _top_panel(from: float, to: float, holes: Array[PackedVector2Array], outward: Vector3) -> void:
	var steps := maxi(ceili((to - from) / 0.05), 2)
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	for i in steps + 1:
		var s := lerpf(from + GAP / 2.0, to - GAP / 2.0, float(i) / steps)
		var half := _half(_middle(s)) - 0.003
		left.append(Vector2(half, s))
		right.append(Vector2(-half, s))
	right.reverse()
	left.append_array(right)
	var cuts := _top_cuts(from, to)
	_solid.use(PanelMesh.PAINT, _paint)
	_solid.panel(_softened(left, 0.02), holes, cuts, _top, outward, 0.03, 0.045, 0.008)
	for hole in holes:
		_glaze(hole, cuts, _top, outward)


func _top_cuts(from: float, to: float) -> Array[Vector3]:
	var along: Array[float] = []
	for s in _run:
		if s > from + 0.03 and s < to - 0.03 and (along.is_empty() or s - along[-1] > 0.03):
			along.append(s)
	along.append((from + to) / 2.0)
	var cuts := PanelMesh.rows(along)
	cuts.append_array(PanelMesh.columns([-0.7 * _hw, -0.36 * _hw, 0.0, 0.36 * _hw, 0.7 * _hw] as Array[float]))
	return cuts


## Glass and its rubber seal, or only the seal where the glass is gone.
func _glaze(hole: PackedVector2Array, cuts: Array[Vector3], surface: Callable, outward: Vector3) -> void:
	if _state == VoxParkedCar.PARKED or (_state == VoxParkedCar.STRIPPED and _rng.randf() < 0.3):
		_glass.use(PanelMesh.GLASS, GLASS)
		_glass.sheet(hole, cuts, surface, outward, 0.014)
	if _state == VoxParkedCar.BURNT:
		return
	var seal := PackedVector3Array()
	for q in PanelMesh.close_set(hole, 0.2):
		seal.append((surface.call(q) as Vector3) - PanelMesh.normal_at(surface, q, outward) * 0.006)
	_solid.use(PanelMesh.RUBBER, TRIM)
	_solid.tube(seal, 0.011, 5, true)


## A window hole across the top from `from` to `to`, `inset` from the edges, between `left` and
## `right` as shares of the half width.
func _screen(from: float, to: float, inset: float, left := -1.0, right := 1.0) -> PackedVector2Array:
	var low := _half(_middle(from)) - inset
	var high := _half(_middle(to)) - inset
	return PanelMesh.rounded(PackedVector2Array([Vector2(left * low, from), Vector2(right * low, from), Vector2(right * high, to), Vector2(left * high, to)]), PackedFloat32Array([0.05]), 4)


## Something flat set on the ends of the car: a lamp, a number plate, the grille.
func _set_on(outline: PackedVector2Array, material: int, colour: Color, front: bool, lift := 0.008) -> void:
	_solid.use(material, colour if _state != VoxParkedCar.BURNT else DARK)
	var low := INF
	var high := -INF
	for q in outline:
		low = minf(low, q.y)
		high = maxf(high, q.y)
	_solid.panel(outline, [], _top_cuts(low, high), _top.bind(lift), Vector3(0.0, 0.1, 1.0 if front else -1.0), 0.006, lift + 0.02, 0.004)


# --- Parts ------------------------------------------------------------------------------------


func _body() -> void:
	var strips: Array = _shape["strips"]
	for side: int in [1, -1]:
		for i in strips.size():
			var strip: Vector2 = strips[i]
			_side_panel(side, strip.x, strip.y, i < int(_shape["glazed"]))
	var bonnet := _reach_of("bonnet")
	var cowl := _reach_of("cowl")
	var roof := _reach_of("roof")
	var hatch := _reach_of("hatch")
	var end := _run[-1]
	_top_panel(0.0, bonnet, [], Vector3(0.0, 0.1, 1.0))
	_top_panel(cowl, roof, [_screen(cowl + 0.07, roof - 0.05, 0.07)], Vector3(0.0, 1.0, 0.6))
	_top_panel(roof, hatch, [], Vector3.UP)
	_top_panel(_reach_of("valance"), end, [], Vector3(0.0, 0.0, -1.0))
	_front()
	_bumper(true)
	_bumper(false)
	_under()
	_engine_bay()
	_seats()
	_close(&"Body")


func _front() -> void:
	var low := _reach_at(0.57, true)
	var high := _reach_of("bonnet") - 0.02
	var middle := (low + high) / 2.0
	var tall := minf(high - low, MOST_LAMP)
	for side: float in [1.0, -1.0]:
		var taken := _state == VoxParkedCar.STRIPPED and _rng.randf() < 0.5
		var at := Vector2(side * (_hw - 0.27), middle)
		var outline := PanelMesh.circle(at, tall * 0.48, 18) if str(_shape["lamp"]) == "round" else PanelMesh.rectangle(at - Vector2(0.15, tall * 0.42), at + Vector2(0.13, tall * 0.42), 0.02)
		# Where one was taken, the hole it sat in.
		_set_on(outline, PanelMesh.PLASTIC if taken else PanelMesh.LAMP, DARK if taken else LENS, true, 0.004 if taken else 0.014)
	_set_on(PanelMesh.rectangle(Vector2(-_hw + 0.48, middle - tall * 0.34), Vector2(_hw - 0.48, middle + tall * 0.34), 0.015), PanelMesh.PLASTIC, DARK, true)
	_solid.use(PanelMesh.STEEL, Color(0.4, 0.4, 0.4))
	for i in 3:
		var s := middle + (i - 1) * tall * 0.2
		_solid.box(_top(Vector2(0.0, s), 0.012), Vector3((_hw - 0.5) * 2.0, 0.008, 0.012), 0.002)


## A plastic bumper round one end, with the number plate on it.
func _bumper(front: bool) -> void:
	var end := 1.0 if front else -1.0
	var y := 0.46 if float(_shape["height"]) < 1.7 else 0.54
	var path := PackedVector3Array()
	for i in 5:
		path.append(_side(Vector2(end * (_hl - 0.42 + i * 0.09), y), 1, 0.012))
	var s := _reach_at(y, front)
	for i in 9:
		var at := _top(Vector2(lerpf(0.86, -0.86, i / 8.0) * _half(_middle(s)), s), 0.012)
		path.append(Vector3(at.x, y, at.z))
	for i in range(4, -1, -1):
		path.append(_side(Vector2(end * (_hl - 0.42 + i * 0.09), y), -1, 0.012))
	_solid.use(PanelMesh.PLASTIC, TRIM)
	var profile := PanelMesh.rectangle(Vector2(-0.085, -0.035), Vector2(0.085, 0.035), 0.02)
	_solid.swept(path, profile, Vector3.UP, 0.7, 0.0)
	if _state == VoxParkedCar.PARKED or not front:
		var face := _top(Vector2(0.0, s), 0.052)
		_solid.use(PanelMesh.PLASTIC, PLATE)
		_solid.box(Vector3(0.0, y, face.z), Vector3(0.5, 0.1, 0.012), 0.004)
		_solid.use(PanelMesh.PLASTIC, DARK)
		for i in 7:
			if i == 2:
				continue
			_solid.box(Vector3((i - 3) * 0.058, y, face.z + end * 0.005), Vector3(0.034, 0.06, 0.006), 0.001)


## The floor and what is dark behind the arches.
func _under() -> void:
	_solid.use(PanelMesh.DARK_METAL, DARK)
	_solid.box(Vector3(0.0, SILL + 0.05, 0.0), Vector3((_hw - 0.06) * 2.0, 0.08, (_axle - _radius - 0.08) * 2.0), 0.01)
	_solid.box(Vector3(0.0, SILL + 0.17, 0.0), Vector3((_hw - 0.3) * 2.0, 0.3, (_hl - 0.12) * 2.0), 0.02)
	var cowl := _middle(_reach_of("cowl"))
	_solid.box(Vector3(0.0, _belt - 0.12, cowl.x - 0.22), Vector3((_hw - 0.09) * 2.0, 0.2, 0.3), 0.04)
	for side: float in [1.0, -1.0]:
		_solid.tube(PackedVector3Array([Vector3(side * (_hw - 0.13), _radius, _axle), Vector3(side * (_hw - 0.4), _radius, _axle)]), 0.06, 8)
		_solid.tube(PackedVector3Array([Vector3(side * (_hw - 0.13), _radius, -_axle), Vector3(side * (_hw - 0.4), _radius, -_axle)]), 0.06, 8)


## What an open bonnet shows: an engine between inner wings, a battery, and a wall behind them
## so the seats don't show.
func _engine_bay() -> void:
	var cowl := _middle(_reach_of("cowl")).x
	var nose := _hl - 0.16
	var top := _belt - 0.16
	var low := SILL + 0.02
	_solid.use(PanelMesh.DARK_METAL, TRIM)
	_solid.box(Vector3(0.0, (low + top) / 2.0, cowl - 0.02), Vector3((_hw - 0.1) * 2.0, top - low, 0.03), 0.005)
	_solid.box(Vector3(0.0, low, (cowl + nose) / 2.0), Vector3((_hw - 0.16) * 2.0, 0.04, nose - cowl), 0.005)
	for side: float in [1.0, -1.0]:
		_solid.box(Vector3(side * (_hw - 0.26), (low + top) / 2.0, (cowl + nose) / 2.0), Vector3(0.05, top - low - 0.04, nose - cowl), 0.01)
	_solid.box(Vector3(0.0, low + 0.24, nose - 0.04), Vector3(_hw * 1.1, 0.36, 0.05), 0.008)
	var at := Vector3(-0.04, low + 0.02, (cowl + nose) / 2.0 - 0.02)
	_solid.use(PanelMesh.STEEL, ENGINE)
	_solid.box(at + Vector3(0.0, 0.17, 0.0), Vector3(0.52, 0.34, 0.3), 0.02)
	_solid.box(at + Vector3(0.0, 0.38, 0.0), Vector3(0.46, 0.09, 0.17), 0.025)
	for i in 4:
		_solid.tube(PanelMesh.bent(PackedVector3Array([at + Vector3(-0.17 + i * 0.11, 0.32, 0.1), at + Vector3(-0.17 + i * 0.11, 0.33, 0.21), at + Vector3(-0.17 + i * 0.11, 0.12, 0.23)]), 0.05), 0.02, 6)
	if _state == VoxParkedCar.BURNT:
		return
	_solid.use(PanelMesh.PLASTIC, DARK)
	_solid.box(at + Vector3(-_hw + 0.44, 0.27, -0.12), Vector3(0.17, 0.19, 0.23), 0.012)
	_solid.tube(PanelMesh.bent(PackedVector3Array([at + Vector3(0.2, 0.36, 0.05), at + Vector3(0.36, 0.42, 0.16), at + Vector3(0.3, 0.3, 0.33)]), 0.08), 0.026, 7)


func _seats() -> void:
	var burnt := _state == VoxParkedCar.BURNT
	_solid.use(PanelMesh.STEEL if burnt else PanelMesh.FABRIC, Color(0.2, 0.13, 0.1) if burnt else SEAT)
	var door: Vector2 = _shape["door"]
	var floor_y := SILL + 0.2
	var back := Basis(Vector3.RIGHT, -0.22)
	for side: float in [1.0, -1.0]:
		var at := Vector3(side * _hw * 0.46, floor_y, door.x + 0.38)
		if burnt:
			for x: float in [-0.2, 0.2]:
				_solid.tube(PanelMesh.bent(PackedVector3Array([at + Vector3(x, 0.15, 0.25), at + Vector3(x, 0.15, -0.2), at + Vector3(x, 0.75, -0.34)]), 0.05), 0.014, 6)
			for i in 4:
				var y := 0.25 + i * 0.15
				_solid.tube(PackedVector3Array([at + Vector3(-0.2, y, -0.22 - i * 0.035), at + Vector3(0.2, y, -0.22 - i * 0.035)]), 0.009, 5)
			continue
		_solid.box(at + Vector3(0.0, 0.12, 0.02), Vector3(0.48, 0.18, 0.5), 0.05)
		_solid.box(at + Vector3(0.0, 0.46, -0.26), Vector3(0.46, 0.6, 0.13), 0.05, back)
		_solid.box(at + Vector3(0.0, 0.84, -0.35), Vector3(0.25, 0.16, 0.09), 0.03, back)
	if int(_shape["glazed"]) > 0 and not burnt:
		var rear := Vector3(0.0, floor_y, door.x - 0.5)
		_solid.box(rear + Vector3(0.0, 0.14, 0.0), Vector3(_hw * 1.55, 0.2, 0.46), 0.05)
		_solid.box(rear + Vector3(0.0, 0.46, -0.28), Vector3(_hw * 1.55, 0.56, 0.12), 0.05, back)
	# The steering wheel, on the left.
	_solid.use(PanelMesh.PLASTIC, DARK)
	var hub := Vector3(_hw * 0.46, _belt + 0.02, door.y - 0.3)
	var ring := PackedVector3Array()
	for i in 14:
		var way := Vector2.from_angle(TAU * i / 14.0) * 0.18
		ring.append(hub + Basis(Vector3.RIGHT, -0.4) * Vector3(way.x, way.y, 0.0))
	_solid.tube(ring, 0.013, 6, true)


func _doors() -> void:
	var door: Vector2 = _shape["door"]
	var open := (1 if _rng.randf() < 0.5 else -1) if _state != VoxParkedCar.PARKED else 0
	for side: int in [1, -1]:
		if _state == VoxParkedCar.BURNT and side == open:
			continue
		_side_panel(side, door.x, door.y, true)
		_solid.use(PanelMesh.PLASTIC, TRIM)
		var grip := _side(Vector2(door.x + 0.14, _belt - 0.13), side)
		_solid.box(grip + Vector3(side * 0.012, 0.0, 0.0), Vector3(0.022, 0.026, 0.15), 0.008)
		var foot := _side(Vector2(door.y - 0.14, _belt + 0.02), side)
		_solid.box(foot + Vector3(side * 0.1, 0.05, -0.02), Vector3(0.18, 0.12, 0.07), 0.03, Basis(Vector3.UP, side * 0.15))
		_solid.box(Vector3(side * (_hw - 0.075), (_belt + SILL) / 2.0 + 0.06, (door.x + door.y) / 2.0), Vector3(0.03, _belt - SILL - 0.2, door.y - door.x - 0.2), 0.01)
		var hinge := _side(Vector2(door.y, 0.6), side)
		var turn := Basis(Vector3.UP, side * -1.05) if side == open else Basis.IDENTITY
		_close(&"DoorLeft" if side > 0 else &"DoorRight", hinge, turn)


func _bonnet() -> void:
	var from := _reach_of("bonnet")
	var to := _reach_of("cowl")
	_top_panel(from, to, [], Vector3(0.0, 1.0, 0.3))
	var hinge := _top(Vector2(0.0, to))
	_close(&"Bonnet", hinge, Basis(Vector3.RIGHT, -0.95) if _state == VoxParkedCar.STRIPPED else Basis.IDENTITY)


func _hatch() -> void:
	var from := _reach_of("hatch")
	var tail := _reach_of("tail")
	var to := _reach_of("valance")
	var holes: Array[PackedVector2Array] = []
	if int(_shape["glazed"]) > 0:
		holes.append(_screen(from + 0.06, tail - 0.03, 0.08))
	else:
		holes.append(_screen(from + 0.12, tail - 0.2, 0.12, -1.0, -0.12))
		holes.append(_screen(from + 0.12, tail - 0.2, 0.12, 0.12, 1.0))
	_top_panel(from, to, holes, Vector3(0.0, 0.4, -1.0))
	for side: float in [1.0, -1.0]:
		var x := side * (_hw - 0.2)
		_set_on(PanelMesh.rectangle(Vector2(x - 0.07, tail + 0.05), Vector2(x + 0.07, to - 0.03), 0.02), PanelMesh.LAMP, RED, false, 0.014)
	if holes.size() > 1:
		_solid.use(PanelMesh.PLASTIC, DARK)
		var top := _top(Vector2(0.0, from + 0.05), 0.002)
		var low := _top(Vector2(0.0, to - 0.03), 0.002)
		_solid.tube(PackedVector3Array([top, _top(Vector2(0.0, tail), 0.002), low]), 0.006, 5)
	_close(&"Hatch", _top(Vector2(0.0, from)))


func _wheels() -> void:
	var gone := _rng.randi() % 2
	for side: int in [1, -1]:
		for end: int in [1, -1]:
			var at := Vector3(side * (_hw - 0.02 - TYRE_WIDTH / 2.0), _radius, end * _axle)
			if _state == VoxParkedCar.STRIPPED and (0 if end > 0 else 1) == gone:
				_solid.use(PanelMesh.WOOD, BRICK)
				for i in 2:
					_solid.box(Vector3(at.x - side * 0.12, 0.06 + i * 0.115, at.z - end * (_radius + 0.16)), Vector3(0.24, 0.11, 0.12), 0.008, Basis(Vector3.UP, 0.2 * i))
				_close(StringName("Bricks%d%d" % [side, end]), Vector3.ZERO)
				continue
			_solid = CarWheel.bare(_radius, TYRE_WIDTH) if _state == VoxParkedCar.BURNT else CarWheel.solid(_radius, TYRE_WIDTH)
			_out.append({"name": StringName("Wheel%s%s" % ["F" if end > 0 else "R", "L" if side > 0 else "R"]), "origin": Vector3.ZERO, "at": Transform3D(VoxCar.wheel_turn(side), at), "solid": _solid, "glass": null, "wheel": true})
			_solid = PanelMesh.new()
