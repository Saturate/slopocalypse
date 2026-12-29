class_name GrassMap
extends RefCounted
## What grows on one square of ground, as a texture the grass shader reads: how high the
## ground is, how tall its grass stands, how dry it is and how thick it grows. Tall and short
## grass lie in patches of their own, and it stays short along roads, on levelled sites and
## in the camp.

## Metres to a side.
const CELL := 16.0
## Metres between texels, and texels to a side: neighbours share their edge.
const STEP := 0.5
const SIDE := 33
## The ground is drawn from heights a metre apart; between them it runs straight.
const HEIGHT_STEP := 2
## Metres past a road, a yard or a crater's rim before anything grows.
const ROAD_GAP := 0.4
const YARD_GAP := 0.5
const DIG_GAP := 0.3
## Smaller craters than this (a bullet's) scorch nothing.
const SCORCH_FROM := 0.8
## How far in or out the edge of scorched grass wanders, in crater radii.
const RAGGED := 0.35
## How tall fully scorched grass stands, as a share.
const STUBBLE := 0.3
## Woods, dryness and the like change slowly: sampled this many texels apart.
const BIOME_STEP := 8
## Beside a road the ground slopes smoothly however steep it is, up to this many metres off.
const BANK := 4.0

const REQUIRED := {"short": TYPE_FLOAT, "tall": TYPE_FLOAT, "patch": TYPE_FLOAT, "patch_from": TYPE_FLOAT, "patch_to": TYPE_FLOAT, "uneven": TYPE_FLOAT, "verge": TYPE_FLOAT, "max_steepness": TYPE_FLOAT, "scorch": TYPE_FLOAT}

var _heights: GroundShape
var _biomes: GroundBiomes
var _cfg: Dictionary
var _patches := FastNoiseLite.new()
var _uneven := FastNoiseLite.new()


func _init(heights: GroundShape, biomes: GroundBiomes, cfg: Dictionary, seed_value: int) -> void:
	_heights = heights
	_biomes = biomes
	_cfg = cfg
	_patches.seed = seed_value
	_patches.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_patches.frequency = 1.0 / float(cfg["patch"])
	_patches.fractal_octaves = 3
	_patches.domain_warp_enabled = true
	_patches.domain_warp_amplitude = float(cfg["patch"]) * 0.35
	_patches.domain_warp_frequency = 3.0 / float(cfg["patch"])
	_uneven.seed = seed_value + 1
	_uneven.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_uneven.frequency = 0.35
	_uneven.fractal_octaves = 2


## Metres the grass stands at (x, z) in open ground, before roads, sites and craters.
func open_height(x: float, z: float) -> float:
	var tall := smoothstep(float(_cfg["patch_from"]), float(_cfg["patch_to"]), _patches.get_noise_2d(x, z) * 0.5 + 0.5)
	var stands := lerpf(float(_cfg["short"]), float(_cfg["tall"]), tall)
	return stands * (1.0 + _uneven.get_noise_2d(x, z) * float(_cfg["uneven"]))


## Cell `cell`'s map: {image (R metres of ground over `low`, G metres of grass, B dryness, and
## over 1 how scorched it is, A thickness), low, high (the ground's), bare (nothing grows)}. `level` gives the ground's
## height as it stands and `digs` its craters; `clearings` ((x, z, radius)) and `yards` stay
## bare. Pure given its own copies: safe on a worker thread.
func bake(cell: Vector2i, level: Callable, digs: Array, clearings: Array[Vector3], yards: Array[Rect2]) -> Dictionary:
	var origin := Vector2(cell) * CELL
	var ground := _ground(origin, level)
	var low := INF
	var high := -INF
	for h in ground:
		low = minf(low, h)
		high = maxf(high, h)
	var country := _country(origin)
	var across := (SIDE - 1) / BIOME_STEP + 1
	var texels := PackedFloat32Array()
	texels.resize(SIDE * SIDE * 4)
	var bare := true
	var scorching := scorchers(digs)
	for j in SIDE:
		for i in SIDE:
			var at := (j * SIDE + i) * 4
			var x := origin.x + i * STEP
			var z := origin.y + j * STEP
			var k := j * SIDE + i
			texels[at] = ground[k] - low
			var ci := mini(i / BIOME_STEP, across - 2)
			var cj := mini(j / BIOME_STEP, across - 2)
			var u := float(i) / BIOME_STEP - ci
			var v := float(j) / BIOME_STEP - cj
			var c := cj * across + ci
			var here := country[c].lerp(country[c + 1], u).lerp(country[c + across].lerp(country[c + across + 1], u), v)
			texels[at + 2] = here.x
			texels[at + 3] = here.y
			# Before anything is left out: the shader reads between texels, and a bare one beside
			# a charred one would pass through straw on the way.
			var burnt := scorched(x, z, scorching, float(_cfg["scorch"]), _uneven.get_noise_2d(x * 3.0, z * 3.0) * RAGGED) if not scorching.is_empty() else 0.0
			if burnt > 0.0:
				texels[at + 2] = 1.0 + burnt
			if here.y <= 0.02:
				continue
			var right := ground[k + 1] if i < SIDE - 1 else ground[k - 1]
			var down := ground[k + SIDE] if j < SIDE - 1 else ground[k - SIDE]
			if Vector2(right - ground[k], down - ground[k]).length() / STEP > float(_cfg["max_steepness"]) and _heights.road_edge_distance(x, z) > BANK:
				continue
			var stands := _height_at(x, z, digs, clearings, yards)
			stands *= lerpf(1.0, STUBBLE, burnt)
			texels[at + 1] = stands
			bare = bare and stands <= 0.0
	var image := Image.create_from_data(SIDE, SIDE, false, Image.FORMAT_RGBAF, texels.to_byte_array())
	image.convert(Image.FORMAT_RGBAH)
	return {"image": image, "low": low, "high": high, "bare": bare}


func _height_at(x: float, z: float, digs: Array, clearings: Array[Vector3], yards: Array[Rect2]) -> float:
	var road := _heights.road_edge_distance(x, z)
	if road < ROAD_GAP or _heights.in_water(x, z):
		return 0.0
	for c in clearings:
		if Vector2(x - c.x, z - c.y).length_squared() < c.z * c.z:
			return 0.0
	for rect in yards:
		if rect.grow(YARD_GAP).has_point(Vector2(x, z)):
			return 0.0
	for d: Vector4 in digs:
		if Vector2(x - d.x, z - d.z).length() < d.w + DIG_GAP:
			return 0.0
	var stands := open_height(x, z)
	var kept := minf(stands, float(_cfg["short"]))
	if _heights.on_site(x, z) or _heights.near_camp(x, z, 0.0):
		return kept
	return lerpf(kept, stands, smoothstep(ROAD_GAP, float(_cfg["verge"]), road))


## Metres of grass someone at (x, z) can hide in, thin grass counting for less: what `bake`
## draws there, for a server that draws nothing. `level`, `digs`, `clearings` and `yards` as
## for `bake`.
func cover_at(x: float, z: float, level: Callable, digs: Array, clearings: Array[Vector3], yards: Array[Rect2]) -> float:
	var thick := _thickness(x, z)
	if thick <= 0.02:
		return 0.0
	var here := float(level.call(x, z))
	var slope := Vector2(float(level.call(x + 1.0, z)) - here, float(level.call(x, z + 1.0)) - here).length()
	if slope > float(_cfg["max_steepness"]) and _heights.road_edge_distance(x, z) > BANK:
		return 0.0
	var burnt := scorched(x, z, digs, float(_cfg["scorch"]), _uneven.get_noise_2d(x * 3.0, z * 3.0) * RAGGED)
	return _height_at(x, z, digs, clearings, yards) * thick * lerpf(1.0, STUBBLE, burnt)


## Those of `digs` big enough to scorch what is round them.
static func scorchers(digs: Array) -> Array:
	return digs.filter(func(d: Vector4) -> bool: return d.w >= SCORCH_FROM)


## Metres from its middle a crater of `radius` changes the ground or the grass, with scorching
## out to `reach` times its radius.
static func scorch_reach(radius: float, reach: float) -> float:
	return radius * (maxf(reach, 1.0) + RAGGED) if radius >= SCORCH_FROM else radius


## How scorched it is at (x, z), 1 at a crater's rim to 0 at `reach` times its radius. `ragged`
## shifts that in and out, as flames catch here and there.
static func scorched(x: float, z: float, digs: Array, reach: float, ragged := 0.0) -> float:
	var most := 0.0
	for d: Vector4 in digs:
		if d.w >= SCORCH_FROM:
			var out := Vector2(x - d.x, z - d.z).length() / d.w + ragged
			most = maxf(most, 1.0 - smoothstep(1.0, maxf(reach, 1.01), out))
	return most


func _ground(origin: Vector2, level: Callable) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(SIDE * SIDE)
	for j in range(0, SIDE, HEIGHT_STEP):
		for i in range(0, SIDE, HEIGHT_STEP):
			out[j * SIDE + i] = float(level.call(origin.x + i * STEP, origin.y + j * STEP))
		for i in range(1, SIDE, HEIGHT_STEP):
			out[j * SIDE + i] = (out[j * SIDE + i - 1] + out[j * SIDE + i + 1]) / 2.0
	for j in range(1, SIDE, HEIGHT_STEP):
		for i in SIDE:
			out[j * SIDE + i] = (out[(j - 1) * SIDE + i] + out[(j + 1) * SIDE + i]) / 2.0
	return out


## (dryness, thickness) every BIOME_STEP texels: thick in meadows, thin on the forest floor
## and on rock, none on a beach.
func _country(origin: Vector2) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for j in range(0, SIDE, BIOME_STEP):
		for i in range(0, SIDE, BIOME_STEP):
			var x := origin.x + i * STEP
			var z := origin.y + j * STEP
			out.append(Vector2(_biomes.dry(x, z), _thickness(x, z)))
	return out


func _thickness(x: float, z: float) -> float:
	return clampf(1.0 - _biomes.forest(x, z) * 0.8 - _biomes.rock(x, z) * 0.6 - _biomes.sand(x, z), 0.0, 1.0)
