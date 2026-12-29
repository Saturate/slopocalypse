class_name CycleTracks
extends RefCounted
## The cycle tracks along a city's avenues, laid out the way Danish streets are: one-way tracks
## between the pavement and the parked cars, a small kerb up from the road and another up to the
## pavement. A track ends at the zebra crossing before each junction; over the junction one of
## them goes on as a blue crossing (more than one tends to make a junction less safe) and the
## one opposite as broken white lines. Cars stop well behind the bicycles.
##
## Planned from the street lines alone, then painted into voxel models.

## From a track's end to the zebra crossing.
const END_GAP := 0.3
const KERB_WIDTH := 0.15
const BLUE := Color(0.17, 0.37, 0.62)
const LINE := 0.3
const DASH := 0.6
const STOP_WIDTH := 0.45
## How far behind the zebra crossing cars wait.
const CAR_STOP_BACK := 5.0
## A bicycle as painted on the ground, a cell a character, seen by who rides over it.
const SYMBOL: Array[String] = [
	"...###....###..",
	"....#......#...",
	"....########...",
	"....##....#.#..",
	".###.#...#.###.",
	"#...#.#.#.#...#",
	"#...###...#...#",
	"#...#.....#...#",
	".###.......###.",
]


## {tracks: [{rect, along_x, out (from the pavement toward the road)}], blue and broken:
## [{rect, along_x}] over junctions, stops: Array[Rect2] (cars' stop lines)} for streets at
## `lines`, `widths` wide, of a city `n` blocks a side. All empty without a `cycle_track` width.
static func plan(lines: Array[Array], widths: Array[float], n: int, cfg: Dictionary) -> Dictionary:
	var tracks: Array[Dictionary] = []
	var blue: Array[Dictionary] = []
	var broken: Array[Dictionary] = []
	var stops: Array[Rect2] = []
	var wide := float(cfg.get("cycle_track", 0.0))
	if wide > 0.0:
		var clear := float(cfg.get("crossing_setback", 0.6)) + float(cfg.get("crossing_width", 3.0))
		for axis in 2:
			var along_x := axis == 1
			for i in range(1, n):
				var near := float(lines[axis][i])
				var far := near + widths[i]
				for k in n:
					var from := float(lines[1 - axis][k]) + widths[k] + clear + END_GAP
					var to := float(lines[1 - axis][k + 1]) - clear - END_GAP
					for side in 2:
						var at := near if side == 0 else far - wide
						var out := (1.0 if side == 0 else -1.0) * (Vector2.DOWN if along_x else Vector2.RIGHT)
						tracks.append({"rect": _strip(along_x, at, from, wide, to - from), "along_x": along_x, "out": out})
					# Traffic keeps right: the half of the road that comes up to each end.
					var middle := (near + far) / 2.0
					for end in 2:
						var ahead := 1.0 if end == 1 else -1.0
						var stop := (to - CAR_STOP_BACK) if end == 1 else (from + CAR_STOP_BACK - STOP_WIDTH)
						var right := ahead if along_x else -ahead
						var lane := Vector2(middle + 0.1, far - wide) if right > 0.0 else Vector2(near + wide, middle - 0.1)
						stops.append(_strip(along_x, lane.x, stop, lane.y - lane.x, STOP_WIDTH))
				for k in range(1, n):
					# At each junction one of the two avenues that meet has the blue crossing.
					if (i + k + axis) % 2 != 0:
						continue
					var start := float(lines[1 - axis][k])
					blue.append({"rect": _strip(along_x, near, start, wide, widths[k]), "along_x": along_x})
					broken.append({"rect": _strip(along_x, far - wide, start, wide, widths[k]), "along_x": along_x})
	return {"tracks": tracks, "blue": blue, "broken": broken, "stops": stops}


static func _strip(along_x: bool, across: float, along: float, wide: float, length: float) -> Rect2:
	return Rect2(along, across, length, wide) if along_x else Rect2(across, along, wide, length)


## One track in voxels as high as it stands over the road, `high`: smooth asphalt, a kerb stone
## toward the road, a stop line and a bicycle at each end, and bars where `boarding` (bus stops,
## in the city's own space) lead over it. Centred on the track's rectangle.
static func build(track: Dictionary, high: float, asphalt: Color, kerb: Color, boarding: Array[Rect2]) -> VoxelModel:
	var rect: Rect2 = track["rect"]
	var out: Vector2 = track["out"]
	var along_x: bool = track["along_x"]
	var half := rect.size / 2.0
	var m := VoxGenerator.new_model()
	m.setup(Vector3(rect.size.x, high, rect.size.y), high)
	m.fill_box(Vector3(-half.x, 0.0, -half.y), Vector3(half.x, high, half.y), asphalt, 0.05, 3)
	for stop in boarding:
		var over := Rect2(stop.position - rect.get_center(), stop.size)
		var bar := 0.45
		var at := over.position.x if along_x else over.position.y
		var last := over.end.x if along_x else over.end.y
		while at + bar <= last:
			_paint(m, Rect2(at, -half.y, bar, rect.size.y) if along_x else Rect2(-half.x, at, rect.size.x, bar), high, VoxRoad.WHITE)
			at += bar * 2.0
	var length := maxf(rect.size.x, rect.size.y)
	var ahead := _riding(out)
	var flat := Vector2(absf(out.x), absf(out.y))
	for end: float in [-1.0, 1.0]:
		var line := ahead * end * (length / 2.0 - 0.45)
		if end > 0.0:
			_paint(m, Rect2(line - (flat * rect.size + ahead.abs() * LINE) / 2.0, flat * rect.size + ahead.abs() * LINE), high, VoxRoad.WHITE)
		_symbol(m, ahead * end * (length / 2.0 - 2.2), ahead, high, high)
	var edge := out * (rect.size.dot(flat) / 2.0 - KERB_WIDTH / 2.0)
	var stone := flat * KERB_WIDTH + ahead.abs() * length
	_paint(m, Rect2(edge - stone / 2.0, stone), high, kerb)
	return m


## Which way people ride on a track with the road on its `out` side: keeping right, they have
## the road on their left.
static func _riding(out: Vector2) -> Vector2:
	return Vector2(-out.y, out.x)


static func _paint(m: VoxelModel, r: Rect2, high: float, colour: Color) -> void:
	m.paint_box(Vector3(r.position.x, 0.0, r.position.y), Vector3(r.end.x, high * 1.5, r.end.y), colour, 0.04, 5)


## The painted bicycle at `at`, upright for someone coming along `ahead`, in cells of `cell`.
static func _symbol(m: VoxelModel, at: Vector2, ahead: Vector2, cell: float, high: float) -> void:
	var right := Vector2(-ahead.y, ahead.x)
	var tall := SYMBOL.size()
	var wide := SYMBOL[0].length()
	for row in tall:
		for column in wide:
			if SYMBOL[row][column] != "#":
				continue
			var c := at + right * (column - (wide - 1) / 2.0) * cell + ahead * ((tall - 1) / 2.0 - row) * cell
			# Off centre: wherever the grid lies, a box this wide then holds one cell's middle.
			_paint(m, Rect2(c - Vector2.ONE * cell * 0.24, Vector2.ONE * cell * 0.98), high, VoxRoad.WHITE)


## Paints what belongs on the piece of street over `rect` into its road `model`, which stands at
## `where`: blue crossings with broken edges, broken edges alone, and cars' stop lines.
static func paint_road(model: VoxelModel, where: Transform3D, rect: Rect2, plan_of_city: Dictionary) -> void:
	var over := rect.grow(0.01)
	var cycle: Dictionary = plan_of_city.get("cycle", {})
	for crossing: Dictionary in cycle.get("blue", []):
		if over.encloses(crossing["rect"]):
			_on_road(model, where, crossing["rect"], BLUE)
			_broken(model, where, crossing)
	for crossing: Dictionary in cycle.get("broken", []):
		if over.encloses(crossing["rect"]):
			_broken(model, where, crossing)
	for stop: Rect2 in cycle.get("stops", []):
		if over.encloses(stop):
			_on_road(model, where, stop, VoxRoad.WHITE)


static func _broken(model: VoxelModel, where: Transform3D, crossing: Dictionary) -> void:
	var r: Rect2 = crossing["rect"]
	var along_x: bool = crossing["along_x"]
	var length := r.size.x if along_x else r.size.y
	var at := DASH / 2.0
	while at + DASH <= length:
		for side in 2:
			var across := 0.0 if side == 0 else (r.size.y if along_x else r.size.x) - LINE
			_on_road(model, where, Rect2(r.position + (Vector2(at, across) if along_x else Vector2(across, at)), Vector2(DASH, LINE) if along_x else Vector2(LINE, DASH)), VoxRoad.WHITE)
		at += DASH * 2.0


static func _on_road(model: VoxelModel, where: Transform3D, r: Rect2, colour: Color) -> void:
	var inverse := where.affine_inverse()
	var a := inverse * Vector3(r.position.x, 0.0, r.position.y)
	var b := inverse * Vector3(r.end.x, 0.0, r.end.y)
	var v := model.voxel_size()
	var top := VoxRoad.BED + VoxRoad.SURFACE
	model.paint_box(Vector3(minf(a.x, b.x), top - v * 0.9, minf(a.z, b.z)), Vector3(maxf(a.x, b.x), top + v, maxf(a.z, b.z)), colour, 0.04, 0)
