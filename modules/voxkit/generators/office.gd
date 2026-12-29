class_name VoxOffice
extends VoxGenerator
## An office tower of 6 to 20 storeys for the middle of a city. The street side is -Z.
##
## It stands on a cast frame: columns on a grid, beams from column to column, a thin slab on
## them, and a core with the stairs and a dead lift shaft. The outside walls are only hung on
## the floors' edges (material `cladding`, which carries little more than itself), so a tower
## stands and falls by its columns: a bay whose columns are gone is more than the beams of
## the next one hold (docs/decisions/0036).
##
## Three faces look nothing like each other: bands of windows between white concrete, dark
## glass behind thin mullions, and precast panels with deep square windows. A tower can stand
## on a wider podium with another of the faces, and step back near its top. The seed picks
## colours, piers, ends, which bays the steps take, blinds, rooms and what stands on the roof.
##
## Everything is laid out in whole voxels (`Plan`), so walls are as thick on one side as on
## the other and every stair rises the same at any voxel size.

const FACES: Array[String] = ["White concrete bands", "Dark glass", "Precast panels"]
enum Face { BANDS, GLASS, PANELS }
const TOPS: Array[String] = ["Flat", "Stepped"]
const INTERIORS: Array[String] = ["Empty", "Rooms"]

const BAND_COLOURS := [Color(0.76, 0.74, 0.69), Color(0.66, 0.67, 0.66), Color(0.73, 0.67, 0.57), Color(0.6, 0.66, 0.65)]
const PANEL_COLOURS := [Color(0.6, 0.51, 0.4), Color(0.52, 0.52, 0.51), Color(0.5, 0.39, 0.33), Color(0.66, 0.6, 0.5)]
## Dark glass: what covers the floors' edges, the panes and the mullions, by seed.
const GLASS_SKINS := [
	[Color(0.12, 0.16, 0.2), Color(0.1, 0.17, 0.23), Color(0.09, 0.1, 0.11)],
	[Color(0.2, 0.15, 0.11), Color(0.22, 0.15, 0.08), Color(0.13, 0.1, 0.08)],
	[Color(0.11, 0.18, 0.17), Color(0.08, 0.2, 0.18), Color(0.5, 0.52, 0.52)],
]
const PANE := Color(0.15, 0.2, 0.25)
const FRAMES := [Color(0.14, 0.15, 0.16), Color(0.42, 0.43, 0.43), Color(0.27, 0.2, 0.15)]
## The street storey's stone.
const BASES := [Color(0.27, 0.26, 0.26), Color(0.4, 0.37, 0.33), Color(0.33, 0.23, 0.19)]
const CONCRETE := Color(0.57, 0.56, 0.53)
## The walls round the stairs, one colour the whole way up: they are what stands bare when the
## rest has come down.
const CORES := [Color(0.62, 0.61, 0.57), Color(0.56, 0.57, 0.56), Color(0.64, 0.6, 0.52), Color(0.53, 0.56, 0.56)]
const CORE_VARIES := 0.05
const STAIR := Color(0.62, 0.6, 0.56)
const CARPETS := [Color(0.4, 0.41, 0.43), Color(0.45, 0.42, 0.37), Color(0.35, 0.41, 0.42), Color(0.44, 0.38, 0.36)]
const LOBBY_FLOOR := Color(0.58, 0.55, 0.49)
const FELT := Color(0.29, 0.29, 0.3)
const STEEL := Color(0.3, 0.32, 0.33)
const LIFT := Color(0.47, 0.49, 0.5)
const PLANT := Color(0.52, 0.54, 0.54)
const BLIND := Color(0.72, 0.69, 0.61)
const DESK := Color(0.42, 0.28, 0.17)

## Floor to floor, metres; the lobby is two of these high behind its glass.
const STOREY := 3.6
const RISE := 0.2
const TREAD := 0.28
const SLAB := 0.2
## Beams, below the slab.
const BEAM := Vector2(0.4, 0.4)
## Columns are thicker in towers higher than `SLIM_FLOORS`.
const COLUMN := 0.6
const TALL_COLUMN := 0.8
const SLIM_FLOORS := 10
## Bays are at least this wide: beams are made to hold half of one, and not a whole one.
const BAY := 5.2
const LANDING := 1.6
const HALF_LANDING := 1.4
const FLIGHT := 1.2
const SHAFT := 2.0
const DOOR := Vector2(1.2, 2.2)
const ENTRANCE := Vector2(2.4, 2.4)
## Its posts stand this far out: close in, so people walking along the front pass outside them.
const CANOPY := 1.0
const WALKWAY := 1.8
const PARAPET := 0.6
const RAILING := 0.6
const HEADHOUSE := 2.8
const CROWN := 2.6
const MAST := 7.0
const BAND_WINDOW := Vector2(0.8, 1.8)
## Windows in the solid ends of a banded tower, one a bay.
const END_WINDOW := 1.6
const SQUARE_WINDOW := Vector2(0.8, 1.8)
const SHOP_WINDOW := Vector2(0.6, 2.4)
const HIGH_WINDOW := Vector2(1.8, 0.8)
const PANE_WIDTH := 1.4
## The share of panes with a blind down, and how far down at most, metres.
const BLINDS := 0.22
const BLIND_DROP := 1.2
## How far in front of its glass a window's place is given: a lit pane goes there.
const LIT_GAP := 0.04
const MAX_CELLS := 15 * 1024 * 1024
const MARGIN := 2.2


## The building in whole voxels. x and z are 0 in its middle, y is 0 at the street.
class Plan:
	var v := 0.2
	var floors := 0
	var storey := 0
	var rise := 0
	var tread := 0
	## Steps in one of a storey's two flights.
	var flight := 0
	var slab := 0
	var ground := 0
	var column := 0
	var beam := Vector2i.ZERO
	var size := Vector2i.ZERO
	## The low corner of each line of columns.
	var gx := PackedInt32Array()
	var gz := PackedInt32Array()
	## Per storey: the bays it covers (from line `position` to line `end`), and its face.
	var spans: Array[Rect2i] = []
	var faces := PackedInt32Array()
	## The core's outside, its long side along x: landing, flights, half landing, lift.
	var core := Rect2i()
	var landing := 0
	var half := 0
	var lane := 0
	var shaft := 0
	## The first line of columns of the lobby and its last.
	var lobby := Vector2i.ZERO

	func u(metres: float) -> int:
		return maxi(roundi(metres / v), 1)

	func level(k: int) -> int:
		return ground + k * storey

	func thick(k: int) -> int:
		return 3 if faces[k] == Face.PANELS else 2

	## The outside of storey `k`, x and z.
	func outline(k: int) -> Rect2i:
		var s := spans[k]
		var t := thick(k)
		var lo := Vector2i(gx[s.position.x] - t, gz[s.position.y] - t)
		return Rect2i(lo, Vector2i(gx[s.end.x] + column + t, gz[s.end.y] + column + t) - lo)

	func inside(k: int) -> Rect2i:
		return outline(k).grow(-thick(k))

	func is_step(k: int) -> bool:
		return k > 0 and k < floors and spans[k] != spans[k - 1]

	func stair_x0() -> int:
		return core.position.x + 1 + landing

	func stair_x1() -> int:
		return stair_x0() + flight * tread

	func shaft_x0() -> int:
		return stair_x1() + half + 1

	## Whether a column on line `i`, `j` would stand in the core.
	func in_core(i: int, j: int) -> bool:
		return core.intersects(Rect2i(gx[i], gz[j], column, column))

	## The middle of the bay the way in goes through.
	func door_x() -> int:
		var i := (gx.size() - 1) / 2
		return (gx[i] + column + gx[i + 1]) / 2


## A row of glass in the wall on one side: along the wall, up, and the posts dividing it.
class Strip:
	var from := Vector2i.ZERO
	var to := Vector2i.ZERO
	var posts := PackedInt32Array()

	func _init(lo: Vector2i, hi: Vector2i, count: int) -> void:
		from = lo
		to = hi
		for i in range(1, count):
			posts.append(lo.x + roundi(float(i) * (hi.x - lo.x) / count))

	## The panes between the posts, along the wall and up.
	func panes() -> Array[Rect2i]:
		var out: Array[Rect2i] = []
		var at := from.x
		for i in posts.size() + 1:
			var end := posts[i] if i < posts.size() else to.x
			if end > at:
				out.append(Rect2i(at, from.y, end - at, to.y - from.y))
			at = end + 1
		return out


## The look of one building: rolled once, so its colours don't hang on what is drawn first.
class Look:
	var main := Color.WHITE
	var skin: Array = []
	var frame := Color.BLACK
	var base := Color.BLACK
	var piers := false
	var solid_ends := false
	## Precast panels with the columns and floors standing out from them.
	var crate := false
	## Dark glass whose mullions run on up past the roof.
	var crown := false
	var mast := false


## Draws boxes given in whole voxels.
class Brush:
	var m: VoxelModel
	var v := 0.2

	func _init(model: VoxelModel) -> void:
		m = model
		v = model.voxel_size()

	func box(lo: Vector3i, hi: Vector3i, colour: Color, material: int) -> void:
		if hi.x <= lo.x or hi.y <= lo.y or hi.z <= lo.z:
			return
		m.set_material(material)
		m.fill_box((Vector3(lo) + Vector3.ONE * 0.25) * v, (Vector3(hi) - Vector3.ONE * 0.25) * v, colour, 0.0, 0)

	func carve(lo: Vector3i, hi: Vector3i) -> void:
		m.carve_box((Vector3(lo) + Vector3.ONE * 0.25) * v, (Vector3(hi) - Vector3.ONE * 0.25) * v)

	func paint(lo: Vector3i, hi: Vector3i, colour: Color) -> void:
		m.paint_box((Vector3(lo) + Vector3.ONE * 0.25) * v, (Vector3(hi) - Vector3.ONE * 0.25) * v, colour, 0.0, 0)


func title() -> String:
	return "Office tower"


func params() -> Array[Dictionary]:
	return [
		seed_param(),
		param("floors", "Floors", 6.0, 20.0, 1.0, 10.0),
		choice("face", "Face", FACES, 0),
		choice("podium", "Podium", ["No", "Yes"], 0),
		choice("top", "Top", TOPS, 0),
		param("length", "Length (m)", 18.0, 40.0, 0.5, 26.0),
		param("depth", "Depth (m)", 16.0, 26.0, 0.5, 18.0),
		choice("interior", "Inside", INTERIORS, 1),
		voxel_param(0.15, 0.25, 0.2),
	]


static func _rng(p: Dictionary, about: String) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(p["seed"]), about])
	return rng


static func _look(p: Dictionary, face: int) -> Look:
	var rng := _rng(p, "look")
	var look := Look.new()
	var pick := rng.randi()
	look.skin = GLASS_SKINS[pick % GLASS_SKINS.size()]
	look.frame = FRAMES[rng.randi() % FRAMES.size()]
	look.base = BASES[rng.randi() % BASES.size()]
	look.piers = rng.randf() < 0.4
	look.solid_ends = rng.randf() < 0.5
	look.mast = rng.randf() < 0.45
	look.crate = rng.randf() < 0.5
	look.crown = face == Face.GLASS and rng.randf() < 0.6
	match face:
		Face.BANDS:
			look.main = BAND_COLOURS[pick % BAND_COLOURS.size()]
		Face.GLASS:
			look.main = look.skin[0]
			look.frame = look.skin[2]
		_:
			look.main = PANEL_COLOURS[pick % PANEL_COLOURS.size()]
	return look


## The voxel size asked for, or coarser if the tower would not fit in the grid.
static func _voxel(p: Dictionary) -> float:
	var v: float = p["voxel"]
	var room := (float(p["length"]) + 1.0) * (float(p["depth"]) + 2.0 * MARGIN) * (int(p["floors"]) * STOREY + HEADHOUSE + MAST + 1.0)
	return maxf(v, pow(room / MAX_CELLS, 1.0 / 3.0))


static func _plan(p: Dictionary) -> Plan:
	var plan := Plan.new()
	plan.v = _voxel(p)
	plan.floors = int(p["floors"])
	plan.rise = plan.u(RISE)
	plan.flight = maxi(roundi(STOREY / (2.0 * plan.rise * plan.v)), 1)
	plan.storey = plan.flight * 2 * plan.rise
	plan.tread = ceili(TREAD / plan.v - 0.001)
	plan.slab = plan.u(SLAB)
	plan.ground = plan.slab
	plan.beam = Vector2i(plan.u(BEAM.x), plan.u(BEAM.y))
	plan.column = maxi(plan.u(COLUMN if plan.floors <= SLIM_FLOORS else TALL_COLUMN), plan.beam.x)
	_mass(p, plan)
	_place_core(plan)
	return plan


## Which bays each storey covers: a podium under a smaller tower, and steps near its top.
static func _mass(p: Dictionary, plan: Plan) -> void:
	var rng := _rng(p, "mass")
	var face := int(p["face"])
	var podium := int(p["podium"]) == 1
	var low := (3 if plan.floors >= 12 else 2) if podium else 0
	var base := posmod(face + 1 + rng.randi() % 2, FACES.size()) if podium else face
	for k in plan.floors:
		plan.faces.append(base if k < low else face)
	plan.size = Vector2i(plan.u(float(p["length"]) / 2.0) * 2, plan.u(float(p["depth"]) / 2.0) * 2)
	plan.gx = _lines(plan, plan.size.x)
	plan.gz = _lines(plan, plan.size.y)
	var whole := Rect2i(0, 0, plan.gx.size() - 1, plan.gz.size() - 1)
	var tower := whole
	var right := rng.randf() < 0.5
	if podium:
		if whole.size.y >= 3:
			tower = Rect2i(tower.position.x, 1, tower.size.x, tower.size.y - 1)
		if whole.size.x >= 5:
			tower = Rect2i(1, tower.position.y, tower.size.x - 2, tower.size.y)
		elif whole.size.x >= 3:
			tower = _without_end(tower, right)
	var steps: Array[int] = []
	if int(p["top"]) == 1:
		steps.append(plan.floors - maxi(plan.floors / 5, 2))
		if plan.floors >= 12:
			steps.push_front(roundi(plan.floors * 0.55))
	for k in plan.floors:
		if k == low:
			whole = tower
		if steps.has(k) and k > low and whole.size.x >= 3:
			right = not right
			whole = _without_end(whole, right)
		plan.spans.append(whole)
	var bays := plan.gx.size() - 1
	plan.lobby = Vector2i(1, bays - 1) if bays >= 3 else Vector2i(0, bays)


static func _without_end(bays: Rect2i, right: bool) -> Rect2i:
	return Rect2i(bays.position.x + (0 if right else 1), bays.position.y, bays.size.x - 1, bays.size.y)


## Lines of columns along a side `size` long, `BAY` apart or a little more.
static func _lines(plan: Plan, size: int) -> PackedInt32Array:
	var t := plan.thick(0)
	var run := size - 2 * t - plan.column
	var bays := maxi(floori(run * plan.v / BAY), 2)
	var out := PackedInt32Array()
	for i in bays + 1:
		out.append(-size / 2 + t + roundi(float(i) * run / bays))
	return out


## The core goes in the middle of the top storey, which every storey under it reaches past.
static func _place_core(plan: Plan) -> void:
	plan.landing = plan.u(LANDING)
	plan.half = plan.u(HALF_LANDING)
	plan.lane = plan.u(FLIGHT)
	plan.shaft = plan.u(SHAFT)
	var size := Vector2i(3 + plan.landing + plan.flight * plan.tread + plan.half + plan.shaft, 2 + plan.lane * 2)
	var top := plan.inside(plan.floors - 1)
	plan.core = Rect2i(top.position + (top.size - size) / 2, size)


## The plan in metres, model space (x and z centred, y up from the street), named as
## VoxApartment.layout names it where it means the same: `length`, `depth`, `floors`,
## `levels` (walking height of each floor), `eaves` (the main roof), `wall`, `ground`,
## `voxel`, `doors` (middle of the entrance), `steps` (every stair as a box, its top the
## tread, floor by floor up to the roof) and `gateway` (always empty). Its own: `outlines`
## (each storey's outside as x and z), `columns` (those at street level), `core`, `shaft`,
## `roof_doors` (middles of the ways out onto the roof) and `lobby`.
func layout(values: Dictionary) -> Dictionary:
	var plan := _plan(with_defaults(values))
	var v := plan.v
	var levels: Array[float] = []
	var outlines: Array[Rect2] = []
	for k in plan.floors:
		levels.append(plan.level(k) * v)
		var o := plan.outline(k)
		outlines.append(Rect2(Vector2(o.position) * v, Vector2(o.size) * v))
	var steps: Array[AABB] = []
	for step in _steps(plan):
		steps.append(AABB(Vector3(step.position) * v, Vector3(step.size) * v))
	var columns: Array[AABB] = []
	for i in plan.gx.size():
		for j in plan.gz.size():
			if not plan.in_core(i, j):
				columns.append(AABB(Vector3(plan.gx[i], 0, plan.gz[j]) * v, Vector3(plan.column, plan.storey, plan.column) * v))
	var eaves := plan.level(plan.floors) * v
	var core := plan.core
	var way := core.position.x + 2
	var roof_doors: Array[Vector3] = []
	for z: int in [core.position.y, core.end.y - 1]:
		roof_doors.append(Vector3((way + plan.u(DOOR.x) / 2.0) * v, eaves + DOOR.y / 2.0, (z + 0.5) * v))
	var front := outlines[0].position.y
	return {
		"length": plan.size.x * v, "depth": plan.size.y * v, "floors": plan.floors, "levels": levels, "eaves": eaves,
		"wall": plan.thick(0) * v, "voxel": v, "ground": plan.ground * v, "gateway": AABB(), "steps": steps,
		"doors": [Vector3(plan.door_x() * v, plan.ground * v + ENTRANCE.y / 2.0, front)] as Array[Vector3],
		"outlines": outlines, "columns": columns, "roof_doors": roof_doors,
		"core": AABB(Vector3(core.position.x, 0, core.position.y) * v, Vector3(core.size.x, plan.level(plan.floors) + plan.u(HEADHOUSE), core.size.y) * v),
		"shaft": AABB(Vector3(plan.shaft_x0(), plan.ground, core.position.y + 1) * v, Vector3(plan.shaft, plan.floors * plan.storey, core.size.y - 2) * v),
		"lobby": Vector2(plan.gx[plan.lobby.x] + plan.column, plan.gx[plan.lobby.y]) * v,
	}


## Two flights a storey, up away from the landing and back over it, each thick enough that a
## step rests on the one below as well as on the wall.
static func _steps(plan: Plan) -> Array[AABB]:
	var out: Array[AABB] = []
	var deep := plan.rise + plan.slab
	var z := plan.core.position.y + 1
	for k in plan.floors:
		for back: bool in [false, true]:
			for i in plan.flight:
				var top := plan.level(k) + (i + 1 + (plan.flight if back else 0)) * plan.rise
				var x := plan.stair_x1() - (i + 1) * plan.tread if back else plan.stair_x0() + i * plan.tread
				out.append(AABB(Vector3(x, top - deep, z + (plan.lane if back else 0)), Vector3(plan.tread, deep, plan.lane)))
	return out


## Every pane, as VoxApartment.windows gives its windows: `at` (bottom middle, just in front of
## the glass), `size`, `side` (-1 street, +1 courtyard, 0 the ends), `stairs` (never: these
## stairs have no windows) and `plain` (no bars). Those in the ends also have `across`, the way
## along x they look, and are as wide along z.
func windows(values: Dictionary) -> Array[Dictionary]:
	var p := with_defaults(values)
	var plan := _plan(p)
	var v := plan.v
	var out: Array[Dictionary] = []
	for k in plan.floors:
		var look := _look(p, plan.faces[k])
		var o := plan.outline(k)
		for side in 2:
			var out_way := -1.0 if side == 0 else 1.0
			var deep := _glass_depth(plan, k)
			var z := (o.position.y + deep if side == 0 else o.end.y - deep) * v + out_way * LIT_GAP
			for strip in _strips(plan, look, k, side):
				for pane in strip.panes():
					out.append({
						"at": Vector3((pane.position.x + pane.size.x / 2.0) * v, pane.position.y * v, z),
						"size": Vector2(pane.size) * v, "side": out_way, "stairs": false, "plain": true,
					})
		for side in [2, 3]:
			var out_way := -1.0 if side == 2 else 1.0
			var deep := _glass_depth(plan, k)
			var x := (o.position.x + deep if side == 2 else o.end.x - deep) * v + out_way * LIT_GAP
			for strip in _strips(plan, look, k, side):
				for pane in strip.panes():
					out.append({
						"at": Vector3(x, pane.position.y * v, (pane.position.x + pane.size.x / 2.0) * v),
						"size": Vector2(pane.size) * v, "side": 0.0, "stairs": false, "plain": true, "across": out_way,
					})
	return out


func build(values: Dictionary) -> VoxelModel:
	var p := with_defaults(values)
	var plan := _plan(p)
	var m := new_model()
	var top := plan.level(plan.floors) + plan.u(HEADHOUSE + MAST) + 2
	var wide := plan.size + Vector2i(4, 2 * plan.u(MARGIN))
	# Half a voxel short, so rounding never adds one and moves the middle off a voxel's edge.
	m.setup((Vector3(wide.x, top, wide.y) - Vector3.ONE * 0.5) * plan.v, plan.v)
	var b := Brush.new(m)
	var look := _look(p, int(p["face"]))
	_ground(b, plan)
	for k in plan.floors:
		_blinds(b, p, plan, k)
		_frame(b, plan, k)
		if k + 1 == plan.floors:
			_roof_edge(b, plan, look, k)
		elif plan.is_step(k + 1):
			_roof_edge(b, plan, _look(p, plan.faces[k]), k)
			_make_room(b, plan, k + 1)
	for k in plan.floors:
		_face(b, p, plan, k)
	_core(b, p, plan)
	_lobby(b, plan, _look(p, plan.faces[0]))
	for way in _ways_out(plan):
		_door_in(b, plan, _look(p, plan.faces[way.x]), way.x, way.y, way.z)
	if int(p["interior"]) == 1:
		_rooms(b, p, plan)
	_on_the_roof(b, p, plan, look)
	return m


static func _ground(b: Brush, plan: Plan) -> void:
	var o := plan.outline(0)
	b.box(Vector3i(o.position.x, 0, o.position.y), Vector3i(o.end.x, plan.ground, o.end.y), LOBBY_FLOOR, VoxMaterials.index_of("concrete"))


## Storey `k`'s columns, and the beams and slab over it.
static func _frame(b: Brush, plan: Plan, k: int) -> void:
	var cast := VoxMaterials.index_of("reinforced_concrete")
	var s := plan.spans[k]
	var y0 := plan.level(k) if k > 0 else 0
	var y1 := plan.level(k + 1)
	var under := y1 - plan.slab - plan.beam.y
	var inside := plan.inside(k)
	var floor_colour := FELT if k + 1 == plan.floors else _carpet(plan, k + 1)
	b.box(Vector3i(inside.position.x, y1 - plan.slab, inside.position.y), Vector3i(inside.end.x, y1, inside.end.y), floor_colour, VoxMaterials.index_of("concrete"))
	var spare := plan.column - plan.beam.x
	for i in range(s.position.x, s.end.x + 1):
		var x := plan.gx[i] + (0 if i == s.position.x else (spare if i == s.end.x else spare / 2))
		b.box(Vector3i(x, under, inside.position.y), Vector3i(x + plan.beam.x, y1 - plan.slab, inside.end.y), CONCRETE, cast)
		b.box(Vector3i(x, y1 - plan.slab, inside.position.y), Vector3i(x + plan.beam.x, y1, inside.end.y), floor_colour, cast)
	for j in range(s.position.y, s.end.y + 1):
		var z := plan.gz[j] + (0 if j == s.position.y else (spare if j == s.end.y else spare / 2))
		b.box(Vector3i(inside.position.x, under, z), Vector3i(inside.end.x, y1 - plan.slab, z + plan.beam.x), CONCRETE, cast)
		b.box(Vector3i(inside.position.x, y1 - plan.slab, z), Vector3i(inside.end.x, y1, z + plan.beam.x), floor_colour, cast)
	if k == 0:
		# The lobby goes up through the first floor along its front.
		var hall := _void(plan)
		b.carve(Vector3i(hall.position.x, under, hall.position.y), Vector3i(hall.end.x, y1, hall.end.y))
	for i in range(s.position.x, s.end.x + 1):
		for j in range(s.position.y, s.end.y + 1):
			if not plan.in_core(i, j):
				b.box(Vector3i(plan.gx[i], y0, plan.gz[j]), Vector3i(plan.gx[i] + plan.column, y1, plan.gz[j] + plan.column), CONCRETE, cast)


static func _carpet(plan: Plan, k: int) -> Color:
	return CARPETS[(k * 7 + plan.size.x) % CARPETS.size()]


## Takes the edge of the roof below away where storey `k` stands on that roof.
static func _make_room(b: Brush, plan: Plan, k: int) -> void:
	var g := plan.outline(k).grow(1)
	var level := plan.level(k)
	b.carve(Vector3i(g.position.x, level, g.position.y), Vector3i(g.end.x, level + plan.u(PARAPET + RAILING) + 1, g.end.y))
	var inside := plan.inside(k)
	b.paint(Vector3i(inside.position.x, level - 1, inside.position.y), Vector3i(inside.end.x, level, inside.end.y), _carpet(plan, k))


## Where the first floor is left out over the lobby: its bays' front, as far as the first
## beam behind it or a walkway in front of the core.
static func _void(plan: Plan) -> Rect2i:
	var lo := Vector2i(plan.gx[plan.lobby.x] + plan.column, plan.inside(0).position.y)
	return Rect2i(lo, Vector2i(plan.gx[plan.lobby.y], mini(plan.gz[1], plan.core.position.y - plan.u(WALKWAY))) - lo)


## A box on the wall of side `side` (0 street, 1 courtyard, 2 left end, 3 right end) of the
## outline `o`: `along` it, `up`, and `deep` in from its face.
static func _on(b: Brush, o: Rect2i, side: int, along: Vector2i, up: Vector2i, deep: Vector2i, colour: Color, material: int) -> void:
	var box := _place(o, side, along, up, deep)
	b.box(box[0], box[1], colour, material)


static func _open(b: Brush, o: Rect2i, side: int, along: Vector2i, up: Vector2i, deep: Vector2i) -> void:
	var box := _place(o, side, along, up, deep)
	b.carve(box[0], box[1])


static func _place(o: Rect2i, side: int, along: Vector2i, up: Vector2i, deep: Vector2i) -> Array[Vector3i]:
	match side:
		0:
			return [Vector3i(along.x, up.x, o.position.y + deep.x), Vector3i(along.y, up.y, o.position.y + deep.y)]
		1:
			return [Vector3i(along.x, up.x, o.end.y - deep.y), Vector3i(along.y, up.y, o.end.y - deep.x)]
		2:
			return [Vector3i(o.position.x + deep.x, up.x, along.x), Vector3i(o.position.x + deep.y, up.y, along.y)]
		_:
			return [Vector3i(o.end.x - deep.y, up.x, along.x), Vector3i(o.end.x - deep.x, up.y, along.y)]


## How far along side `side` the outline `o` goes.
static func _run(o: Rect2i, side: int) -> Vector2i:
	return Vector2i(o.position.x, o.end.x) if side < 2 else Vector2i(o.position.y, o.end.y)


## The lines of columns behind side `side` of storey `k`.
static func _behind(plan: Plan, k: int, side: int) -> PackedInt32Array:
	var s := plan.spans[k]
	return plan.gx.slice(s.position.x, s.end.x + 1) if side < 2 else plan.gz.slice(s.position.y, s.end.y + 1)


## How deep in the wall the glass is set: deep-set panels show how thick they are.
static func _glass_depth(plan: Plan, k: int) -> int:
	return plan.thick(k) - 1


## The rows of glass in side `side` of storey `k`, parted where a door goes out.
static func _strips(plan: Plan, look: Look, k: int, side: int) -> Array[Strip]:
	var rows := _rows(plan, look, k, side)
	for way in _ways_out(plan):
		if way.x != k or way.y != side:
			continue
		var half := plan.u(DOOR.x / 2.0) + 1
		var gap := Vector2i(way.z - half, way.z + half)
		var parted: Array[Strip] = []
		for row in rows:
			if row.to.x <= gap.x or row.from.x >= gap.y:
				parted.append(row)
				continue
			for part: Vector2i in [Vector2i(row.from.x, gap.x), Vector2i(gap.y, row.to.x)]:
				if part.y - part.x > 1:
					parted.append(Strip.new(Vector2i(part.x, row.from.y), Vector2i(part.y, row.to.y), maxi(roundi((part.y - part.x) * plan.v / PANE_WIDTH), 1)))
		rows = parted
	return rows


static func _rows(plan: Plan, look: Look, k: int, side: int) -> Array[Strip]:
	var out: Array[Strip] = []
	var level := plan.level(k)
	var lines := _behind(plan, k, side)
	var run := _run(plan.outline(k), side)
	var panes := func(width: int) -> int: return maxi(roundi(width * plan.v / PANE_WIDTH), 1)
	if k == 0:
		var shape := HIGH_WINDOW if side == 1 else SHOP_WINDOW
		for i in lines.size() - 1:
			var lo := lines[i] + plan.column
			var hi := lines[i + 1]
			if side == 0 and i >= plan.lobby.x and i < plan.lobby.y:
				_lobby_glass(plan, out, lo, hi)
			else:
				out.append(Strip.new(Vector2i(lo, level + plan.u(shape.x)), Vector2i(hi, level + plan.u(shape.x) + plan.u(shape.y)), panes.call(hi - lo)))
		return out
	if k == 1 and side == 0 and plan.faces[1] != Face.GLASS:
		# Not over the lobby: its glass runs on up through this storey.
		for i in lines.size() - 1:
			if i < plan.lobby.x or i >= plan.lobby.y:
				_bay_strips(plan, out, k, lines[i], lines[i + 1])
		return out
	match plan.faces[k]:
		Face.GLASS:
			var hi := plan.level(k + 1) - plan.slab - plan.beam.y
			if k == 1 and side == 0:
				var left := plan.gx[plan.lobby.x]
				var right := plan.gx[plan.lobby.y] + plan.column
				for part: Vector2i in [Vector2i(run.x + 2, left), Vector2i(right, run.y - 2)]:
					if part.y - part.x > 2:
						out.append(Strip.new(Vector2i(part.x, level + plan.slab), Vector2i(part.y, hi), panes.call(part.y - part.x)))
			else:
				out.append(Strip.new(Vector2i(run.x + 2, level + plan.slab), Vector2i(run.y - 2, hi), panes.call(run.y - run.x - 4)))
		Face.BANDS:
			var y := Vector2i(level + plan.u(BAND_WINDOW.x), level + plan.u(BAND_WINDOW.x) + plan.u(BAND_WINDOW.y))
			if side >= 2 and look.solid_ends:
				for i in lines.size() - 1:
					var middle := (lines[i] + plan.column + lines[i + 1]) / 2
					var half := plan.u(END_WINDOW / 2.0)
					out.append(Strip.new(Vector2i(middle - half, y.x), Vector2i(middle + half, y.y), 1))
			elif look.piers:
				for i in lines.size() - 1:
					_bay_strips(plan, out, k, lines[i], lines[i + 1])
			else:
				var lo := lines[0] + plan.column
				var hi := lines[lines.size() - 1]
				out.append(Strip.new(Vector2i(lo, y.x), Vector2i(hi, y.y), panes.call(hi - lo)))
		_:
			for i in lines.size() - 1:
				_bay_strips(plan, out, k, lines[i], lines[i + 1])
	return out


## The glass of one bay of a wall with something solid at every column.
static func _bay_strips(plan: Plan, out: Array[Strip], k: int, line: int, next: int) -> void:
	var level := plan.level(k)
	if plan.faces[k] == Face.PANELS:
		var width := plan.u(SQUARE_WINDOW.y)
		for h in 2:
			var middle := lerpf(line, next, 0.25 + h * 0.5) + plan.column / 2.0
			var lo := roundi(middle - width / 2.0)
			var sill := level + plan.u(SQUARE_WINDOW.x)
			out.append(Strip.new(Vector2i(lo, sill), Vector2i(lo + width, sill + width), 1))
		return
	var sill := level + plan.u(BAND_WINDOW.x)
	var clear := Vector2i(line + plan.column, next)
	out.append(Strip.new(Vector2i(clear.x, sill), Vector2i(clear.y, sill + plan.u(BAND_WINDOW.y)), maxi(roundi((clear.y - clear.x) * plan.v / PANE_WIDTH), 1)))


## The lobby's front between two columns: over the entrance, a lower row and an upper one.
static func _lobby_glass(plan: Plan, out: Array[Strip], lo: int, hi: int) -> void:
	var head := plan.ground + plan.u(ENTRANCE.y)
	var count := maxi(roundi((hi - lo) * plan.v / PANE_WIDTH), 1)
	var way := _entrance(plan)
	if way.x > lo and way.x < hi:
		for part: Vector2i in [Vector2i(lo, way.x - 1), Vector2i(way.y + 1, hi)]:
			out.append(Strip.new(Vector2i(part.x, plan.ground), Vector2i(part.y, head), 1))
	else:
		out.append(Strip.new(Vector2i(lo, plan.ground), Vector2i(hi, head), count))
	var middle := plan.level(1) + plan.u(0.8)
	var top := plan.level(2) - plan.slab - plan.beam.y
	out.append(Strip.new(Vector2i(lo, head + 1), Vector2i(hi, middle), count))
	out.append(Strip.new(Vector2i(lo, middle + 1), Vector2i(hi, top), count))


static func _entrance(plan: Plan) -> Vector2i:
	var half := plan.u(ENTRANCE.x / 2.0)
	return Vector2i(plan.door_x() - half, plan.door_x() + half)


## The outside walls of storey `k`: solid first, then its rows of glass cut in.
static func _face(b: Brush, p: Dictionary, plan: Plan, k: int) -> void:
	var look := _look(p, plan.faces[k])
	var o := plan.outline(k)
	var t := plan.thick(k)
	var stepped := plan.is_step(k)
	var up := Vector2i(0 if k == 0 else (plan.level(k) if stepped else plan.level(k) - plan.slab), plan.level(k + 1) - plan.slab)
	var clad := VoxMaterials.index_of("cladding")
	var metal := VoxMaterials.index_of("sheet_metal")
	var face := plan.faces[k]
	var within := paint_of(p, k)
	var rng := _rng(p, "panels %d" % k)
	for side in 4:
		var run := _run(o, side)
		var lines := _behind(plan, k, side)
		if k == 0:
			_on(b, o, side, run, up, Vector2i(0, t), look.base, clad)
			_on(b, o, side, run, Vector2i(up.x, plan.ground + plan.u(0.4)), Vector2i(0, 1), look.base.darkened(0.25), clad)
			_on(b, o, side, Vector2i(run.x + t, run.y - t), up, Vector2i(t - 1, t), ApartmentRooms.PLASTER, clad)
		elif face == Face.GLASS:
			_on(b, o, side, Vector2i(run.x + 1, run.y - 1), up, Vector2i(1, 2), look.main, clad)
		else:
			_on(b, o, side, run, up, Vector2i(0, t - 1), look.main, clad)
			_on(b, o, side, Vector2i(run.x + t, run.y - t), up, Vector2i(t - 1, t), within, clad)
			_panel_joints(b, plan, look, k, side, up, rng)
		for strip in _strips(plan, look, k, side):
			_glaze(b, plan, look, k, side, strip)
		if face == Face.GLASS and k > 0:
			for end: int in [run.x, run.y - 2]:
				_on(b, o, side, Vector2i(end, end + 2), up, Vector2i(0, 2), look.frame, metal)
		if k == 0 and side != 1:
			for line in lines:
				_on(b, o, side, Vector2i(line, line + plan.column), Vector2i(0, up.y), Vector2i(0, 1), look.base.lightened(0.06), clad)


## Cuts `strip` out of the wall and sets its glass and posts. Dark glass has its posts proud
## of it, running on over the floors' edges.
static func _glaze(b: Brush, plan: Plan, look: Look, k: int, side: int, strip: Strip) -> void:
	var o := plan.outline(k)
	var skin := plan.faces[k] == Face.GLASS and k > 0
	var along := Vector2i(strip.from.x, strip.to.x)
	var high := Vector2i(strip.from.y, strip.to.y)
	var deep := _glass_depth(plan, k)
	_open(b, o, side, along, high, Vector2i(0, plan.thick(k)))
	_on(b, o, side, along, high, Vector2i(deep, deep + 1), look.skin[1] if skin else PANE, VoxMaterials.index_of("window_glass"))
	var posts := Vector2i(plan.level(k) - plan.slab, plan.level(k + 1) - plan.slab) if skin else high
	for post in strip.posts:
		_on(b, o, side, Vector2i(post, post + 1), posts, Vector2i(0 if skin else deep, deep + 1), look.frame, VoxMaterials.index_of("sheet_metal"))


## Slabs of precast wall differ a little from each other, and end in a joint at each floor.
static func _panel_joints(b: Brush, plan: Plan, look: Look, k: int, side: int, up: Vector2i, rng: RandomNumberGenerator) -> void:
	var o := plan.outline(k)
	var run := _run(o, side)
	var lines := _behind(plan, k, side)
	var clad := VoxMaterials.index_of("cladding")
	if plan.faces[k] == Face.BANDS:
		if side >= 2 and look.solid_ends:
			_on(b, o, side, run, Vector2i(up.x, up.x + 1), Vector2i(0, 1), look.main.darkened(0.14), clad)
		return
	for i in range(-1, lines.size() * 2 - 1):
		var from := lerpf(lines[0], lines[lines.size() - 1], float(i) / (lines.size() * 2 - 2)) + plan.column / 2.0
		var to := lerpf(lines[0], lines[lines.size() - 1], float(i + 1) / (lines.size() * 2 - 2)) + plan.column / 2.0
		var along := Vector2i(maxi(roundi(from), run.x), mini(roundi(to), run.y))
		var shade := rng.randf_range(-0.05, 0.05)
		_on(b, o, side, along, up, Vector2i(0, plan.thick(k) - 1), look.main.lightened(shade) if shade > 0.0 else look.main.darkened(-shade), clad)
	if not look.crate:
		_on(b, o, side, run, Vector2i(up.x, up.x + 1), Vector2i(0, 1), look.main.darkened(0.22), clad)
		return
	# Between the columns the wall stands back, from over one floor's edge to under the next.
	for i in lines.size() - 1:
		_open(b, o, side, Vector2i(lines[i] + plan.column, lines[i + 1]), Vector2i(up.x + plan.slab * 2, up.y), Vector2i(0, 1))


## What the people on storey `k` had their walls painted.
static func paint_of(p: Dictionary, k: int) -> Color:
	return ApartmentRooms.PAINTS[absi(hash([int(p["seed"]), "paint", k])) % ApartmentRooms.PAINTS.size()]


## Blinds let down behind some of the glass, hung from over the window.
static func _blinds(b: Brush, p: Dictionary, plan: Plan, k: int) -> void:
	if k == 0:
		return
	var rng := _rng(p, "blinds %d" % k)
	var look := _look(p, plan.faces[k])
	var cloth := VoxMaterials.index_of("furniture")
	var o := plan.outline(k)
	var t := plan.thick(k)
	for side in 4:
		for strip in _strips(plan, look, k, side):
			for pane in strip.panes():
				var drop := rng.randf_range(0.3, BLIND_DROP)
				if rng.randf() < BLINDS:
					_on(b, o, side, Vector2i(pane.position.x, pane.end.x), Vector2i(pane.end.y - plan.u(drop), pane.end.y + 1), Vector2i(t, t + 1), BLIND, cloth)


## The core up through the building: its walls, landings, flights
## with a way through every floor, and the lift shaft beside them.
static func _core(b: Brush, p: Dictionary, plan: Plan) -> void:
	var cast := VoxMaterials.index_of("reinforced_concrete")
	var core := plan.core
	var roof := plan.level(plan.floors)
	var top := roof + plan.u(HEADHOUSE)
	var lo := core.position
	var hi := core.end
	var shades := _rng(p, "core")
	var walls: Color = CORES[shades.randi() % CORES.size()]
	for k in plan.floors + 1:
		var y0 := plan.level(k) if k > 0 else 0
		var y1 := plan.level(k + 1) if k < plan.floors else top
		b.box(Vector3i(lo.x, y0, lo.y), Vector3i(hi.x, y1, hi.y), walls.darkened(shades.randf() * CORE_VARIES), cast)
		b.carve(Vector3i(lo.x + 1, maxi(y0, plan.ground), lo.y + 1), Vector3i(hi.x - 1, y1, hi.y - 1))
	b.box(Vector3i(lo.x - 1, top, lo.y - 1), Vector3i(hi.x + 1, top + plan.slab, hi.y + 1), FELT, cast)
	b.box(Vector3i(plan.shaft_x0() - 1, plan.ground, lo.y + 1), Vector3i(plan.shaft_x0(), top, hi.y - 1), CONCRETE, cast)
	var rng := _rng(p, "lift")
	var door := Vector2i(plan.u(DOOR.x), plan.u(DOOR.y))
	var metal := VoxMaterials.index_of("sheet_metal")
	for k in plan.floors + 1:
		var level := plan.level(k)
		if k > 0:
			b.box(Vector3i(lo.x + 1, level - plan.slab, lo.y + 1), Vector3i(plan.stair_x0(), level, hi.y - 1), STAIR, cast)
		if k < plan.floors:
			var turn := level + plan.flight * plan.rise
			b.box(Vector3i(plan.stair_x1(), turn - plan.slab, lo.y + 1), Vector3i(plan.stair_x1() + plan.half, turn, hi.y - 1), STAIR, cast)
		for z: int in [lo.y, hi.y - 1]:
			b.carve(Vector3i(lo.x + 2, level, z), Vector3i(lo.x + 2 + door.x, level + door.y, z + 1))
		if k == plan.floors:
			continue
		# Most of the lift's doors stay shut; some were pried open over the drop.
		var x := plan.shaft_x0() + (plan.shaft - door.x) / 2
		var gap := door.x if k == 0 else (door.x / 2 if rng.randf() < 0.2 else 0)
		b.carve(Vector3i(x, level, lo.y), Vector3i(x + door.x, level + door.y, lo.y + 1))
		b.box(Vector3i(x + gap, level, lo.y), Vector3i(x + door.x, level + door.y, lo.y + 1), LIFT, metal)
	for step in _steps(plan):
		b.box(Vector3i(step.position), Vector3i(step.end), STAIR, cast)
	# Over the last flight up there is nothing to walk on.
	b.box(Vector3i(plan.stair_x0(), roof - plan.slab, lo.y + 1), Vector3i(plan.stair_x0() + 1, roof + plan.u(1.0), lo.y + 1 + plan.lane), STEEL, metal)
	_lift_car(b, plan)


## The lift came to rest at the bottom, its doors open.
static func _lift_car(b: Brush, plan: Plan) -> void:
	var metal := VoxMaterials.index_of("sheet_metal")
	var lo := Vector3i(plan.shaft_x0() + 1, plan.ground, plan.core.position.y + 1)
	var hi := Vector3i(plan.shaft_x0() + plan.shaft - 1, plan.ground + plan.u(2.6), plan.core.end.y - 2)
	b.box(lo, hi, LIFT, metal)
	b.carve(lo + Vector3i(1, 0, 0), hi - Vector3i.ONE)


## The entrance: leaves folded back, a canopy on posts, a desk, and a rail along the edge of
## the first floor over the hall.
static func _lobby(b: Brush, plan: Plan, look: Look) -> void:
	var metal := VoxMaterials.index_of("sheet_metal")
	var glass := VoxMaterials.index_of("window_glass")
	var o := plan.outline(0)
	var t := plan.thick(0)
	for i in range(plan.lobby.x, plan.lobby.y + 1):
		_on(b, o, 0, Vector2i(plan.gx[i], plan.gx[i] + plan.column), Vector2i(0, plan.level(2) - plan.slab), Vector2i(0, t), look.base.lightened(0.06), VoxMaterials.index_of("cladding"))
	# Again, now that the first floor's wall is there: the hall's glass goes up through it.
	for strip in _strips(plan, look, 0, 0):
		_glaze(b, plan, look, 0, 0, strip)
	var way := _entrance(plan)
	var head := plan.ground + plan.u(ENTRANCE.y)
	_open(b, o, 0, way, Vector2i(plan.ground, head), Vector2i(0, t))
	for x: int in [way.x - 1, way.y]:
		_on(b, o, 0, Vector2i(x, x + 1), Vector2i(plan.ground, head), Vector2i(t - 1, t), look.frame, metal)
		_on(b, o, 0, Vector2i(x, x + 1), Vector2i(plan.ground, head), Vector2i(t, t + plan.u(1.0)), PANE, glass)
	var out := plan.u(CANOPY)
	var half := plan.u(ENTRANCE.x / 2.0 + 0.8)
	var over := Vector2i(plan.door_x() - half, plan.door_x() + half)
	_on(b, o, 0, over, Vector2i(head, head + 1), Vector2i(-out, t), look.frame, metal)
	for x: int in [over.x, over.y - 1]:
		_on(b, o, 0, Vector2i(x, x + 1), Vector2i(0, head), Vector2i(-out, 1 - out), look.frame, metal)
	var hall := _void(plan)
	var rail := plan.level(1) + plan.u(1.0)
	b.box(Vector3i(hall.position.x, plan.level(1), hall.end.y), Vector3i(hall.end.x, rail, hall.end.y + 1), look.frame, metal)
	b.carve(Vector3i(hall.position.x, plan.level(1) + 1, hall.end.y), Vector3i(hall.end.x, rail - 1, hall.end.y + 1))
	b.box(Vector3i(hall.position.x, plan.level(1) + 1, hall.end.y), Vector3i(hall.end.x, rail - 1, hall.end.y + 1), PANE, glass)
	var desk := Vector2i(hall.end.x - plan.u(3.4), hall.end.y - plan.u(1.2))
	b.box(Vector3i(desk.x, plan.ground, desk.y), Vector3i(desk.x + plan.u(2.6), plan.ground + plan.u(1.0), desk.y + plan.u(0.6)), DESK, VoxMaterials.index_of("wood"))


## The doors other than the entrance, as storey, side and place along it: one to the
## courtyard, and one out onto every roof a step leaves.
static func _ways_out(plan: Plan) -> Array[Vector3i]:
	var out: Array[Vector3i] = [Vector3i(0, 1, plan.door_x())]
	for k in range(1, plan.floors):
		if not plan.is_step(k):
			continue
		var below := plan.spans[k - 1]
		var s := plan.spans[k]
		var i := s.position.x
		var j := s.position.y
		var x := (plan.gx[i] + plan.column + plan.gx[i + 1]) / 2
		var z := (plan.gz[j] + plan.column + plan.gz[j + 1]) / 2
		if s.position.y > below.position.y:
			out.append(Vector3i(k, 0, x))
		if s.position.x > below.position.x:
			out.append(Vector3i(k, 2, z))
		if s.end.x < below.end.x:
			out.append(Vector3i(k, 3, z))
	return out


static func _door_in(b: Brush, plan: Plan, look: Look, k: int, side: int, middle: int) -> void:
	var o := plan.outline(k)
	var half := plan.u(DOOR.x / 2.0)
	var level := plan.level(k)
	var t := plan.thick(k)
	var along := Vector2i(middle - half, middle + half)
	var up := Vector2i(level, level + plan.u(DOOR.y))
	_on(b, o, side, along + Vector2i(-1, 1), up + Vector2i(0, 1), Vector2i(t - 1, t), look.frame, VoxMaterials.index_of("sheet_metal"))
	_open(b, o, side, along, up, Vector2i(0, t + 1))


## A few rooms walled off in the corners and along the outside of the open floors, some with
## glass over a low wall. Their walls stand under the beams, from column to column.
static func _rooms(b: Brush, p: Dictionary, plan: Plan) -> void:
	for k in range(1, plan.floors):
		var rng := _rng(p, "rooms %d" % k)
		var s := plan.spans[k]
		var free: Array[Vector2i] = []
		for i in range(s.position.x, s.end.x):
			for j in range(s.position.y, s.end.y):
				if _is_free(plan, k, Vector2i(i, j)):
					free.append(Vector2i(i, j))
		for n in mini(rng.randi_range(0, 3), free.size()):
			var at: Vector2i = free.pop_at(rng.randi() % free.size())
			_room(b, plan, k, at, paint_of(p, k + 5 + n), rng)


## Whether bay `at` can be shut off without closing in the core, the lobby's edge or a door.
static func _is_free(plan: Plan, k: int, at: Vector2i) -> bool:
	var lo := Vector2i(plan.gx[at.x], plan.gz[at.y])
	var bay := Rect2i(lo, Vector2i(plan.gx[at.x + 1], plan.gz[at.y + 1]) + Vector2i.ONE * plan.column - lo)
	if bay.intersects(plan.core.grow(plan.u(1.2))) or plan.is_step(k):
		return false
	return k > 1 or at.y > 0


static func _room(b: Brush, plan: Plan, k: int, at: Vector2i, paint: Color, rng: RandomNumberGenerator) -> void:
	var lath := VoxMaterials.index_of("lath")
	var glass := VoxMaterials.index_of("window_glass")
	var s := plan.spans[k]
	var level := plan.level(k)
	var top := plan.level(k + 1) - plan.slab - plan.beam.y
	var see_through := rng.randf() < 0.5
	var door := plan.u(DOOR.x)
	var middle := plan.column / 2
	for wall in 4:
		var along_x := wall < 2
		var line := (at.y if along_x else at.x) + wall % 2
		var edge := s.position.y if along_x else s.position.x
		var far := s.end.y if along_x else s.end.x
		if line == edge or line == far:
			continue
		var from := (plan.gx[at.x] if along_x else plan.gz[at.y]) + plan.column
		var to := plan.gx[at.x + 1] if along_x else plan.gz[at.y + 1]
		var across := (plan.gz[line] if along_x else plan.gx[line]) + middle
		var put := func(a: int, z: int, y0: int, y1: int, colour: Color, material: int) -> void:
			if along_x:
				b.box(Vector3i(a, y0, across), Vector3i(z, y1, across + 1), colour, material)
			else:
				b.box(Vector3i(across, y0, a), Vector3i(across + 1, y1, z), colour, material)
		put.call(from, to, level, top, paint, lath)
		if see_through:
			put.call(from + 1, to - 1, level + plan.u(0.8), level + plan.u(2.2), PANE, glass)
		var way := from + rng.randi_range(1, maxi(to - from - door - 1, 1))
		put.call(way - 1, way + door + 1, level, top, paint, lath)
		if along_x:
			b.carve(Vector3i(way, level, across), Vector3i(way + door, level + plan.u(DOOR.y), across + 1))
		else:
			b.carve(Vector3i(across, level, way), Vector3i(across + 1, level + plan.u(DOOR.y), way + door))


## The wall round the roof over storey `k`, with a rail on it.
static func _roof_edge(b: Brush, plan: Plan, look: Look, k: int) -> void:
	var clad := VoxMaterials.index_of("cladding")
	var metal := VoxMaterials.index_of("sheet_metal")
	var o := plan.outline(k)
	var inside := plan.inside(k)
	var level := plan.level(k + 1)
	var top := level + plan.u(PARAPET)
	var rail := top + plan.u(RAILING)
	b.paint(Vector3i(inside.position.x, level - 1, inside.position.y), Vector3i(inside.end.x, level, inside.end.y), FELT)
	var glazed := plan.faces[k] == Face.GLASS
	var crowned := look.crown and k + 1 == plan.floors
	if crowned:
		rail = level + plan.u(CROWN)
	for side in 4:
		var run := _run(o, side)
		_on(b, o, side, run, Vector2i(level - plan.slab, top), Vector2i(0, 2), look.main, clad)
		_on(b, o, side, run, Vector2i(top - 1, top), Vector2i(0, 2), look.frame if glazed else look.main.darkened(0.2), clad)
		var posts := maxi(roundi((run.y - run.x) * plan.v / (PANE_WIDTH if crowned else 2.0)), 1)
		for i in posts + 1:
			var at := run.x + roundi(float(i) * (run.y - run.x - 1) / posts)
			_on(b, o, side, Vector2i(at, at + 1), Vector2i(top, rail), Vector2i(0 if crowned else 1, 2), look.frame if crowned else STEEL, metal)
		_on(b, o, side, Vector2i(run.x + 1, run.y - 1), Vector2i(rail - 1, rail), Vector2i(1, 2), look.frame if crowned else STEEL, metal)


## Plant rooms at the ends of the stairs' head, fans, and on some towers a mast.
static func _on_the_roof(b: Brush, p: Dictionary, plan: Plan, look: Look) -> void:
	var rng := _rng(p, "roof")
	var metal := VoxMaterials.index_of("sheet_metal")
	var roof := plan.level(plan.floors)
	var area := plan.inside(plan.floors - 1).grow(-plan.u(1.4))
	var core := plan.core
	var gap := plan.u(1.0)
	for right: bool in [false, true]:
		var from := core.end.x + gap if right else area.position.x
		var to := area.end.x if right else core.position.x - gap
		var wide := mini(to - from, plan.u(rng.randf_range(3.0, 6.0)))
		if wide < plan.u(1.6):
			continue
		var x := from if right else to - wide
		var deep := plan.u(rng.randf_range(3.0, 5.0))
		var z := clampi(core.get_center().y - deep / 2 + rng.randi_range(-6, 6), area.position.y, area.end.y - deep)
		var high := plan.u(rng.randf_range(1.8, 3.4))
		b.box(Vector3i(x, roof, z), Vector3i(x + wide, roof + high, z + deep), PLANT, metal)
		for y in range(roof + 1, roof + high - 1, 2):
			b.paint(Vector3i(x, y, z), Vector3i(x + wide, y + 1, z + deep), PLANT.darkened(0.35))
		b.carve(Vector3i(x + 1, roof, z + 1), Vector3i(x + wide - 1, roof + high - 1, z + deep - 1))
	for i in rng.randi_range(2, 5):
		var side := plan.u(1.2)
		var at := Vector2i(rng.randi_range(area.position.x, area.end.x - side), area.position.y if rng.randf() < 0.5 else area.end.y - side)
		b.box(Vector3i(at.x, roof, at.y), Vector3i(at.x + side, roof + plan.u(0.8), at.y + side), PLANT.lightened(0.08), metal)
	if look.mast:
		var foot := Vector2i(plan.shaft_x0() + plan.shaft / 2, core.get_center().y)
		var from := roof + plan.u(HEADHOUSE) + plan.slab
		var top := from + plan.u(MAST) - plan.slab
		b.box(Vector3i(foot.x, from, foot.y), Vector3i(foot.x + 1, top, foot.y + 1), STEEL, metal)
		for share: float in [0.45, 0.75]:
			var y := from + roundi((top - from) * share)
			var arm := plan.u(0.6)
			b.box(Vector3i(foot.x - arm, y, foot.y), Vector3i(foot.x + arm + 1, y + 1, foot.y + 1), STEEL, metal)
