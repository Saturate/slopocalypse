class_name TreeShape
extends RefCounted
## A tree grown from one of the kinds in trees.json (#706): a trunk and branches as smooth
## tubes, and leaves as pictures of a handful of them on cards, lit as one round crown. The same
## kind, height and seed grow the same tree on every machine.
##
## `grow` works out where everything is; `whole`, `stump` and `top` draw it. All of it is plain
## numbers, so it runs on any thread. A height on the trunk decides what a cut takes: what
## leaves the trunk above it goes with the top.

const CONFIG := "res://modules/voxkit/data/trees.json"
const KIND := {
	"form": TYPE_STRING, "height": TYPE_ARRAY, "trunk": TYPE_FLOAT, "first": TYPE_FLOAT, "last": TYPE_FLOAT, "reach": TYPE_FLOAT, "outline": TYPE_ARRAY,
	"branches": TYPE_FLOAT, "rise": TYPE_FLOAT, "sheet": TYPE_STRING, "clump": TYPE_FLOAT, "flat": TYPE_FLOAT, "cards": TYPE_FLOAT, "far_cards": TYPE_FLOAT,
	"card": TYPE_FLOAT, "leaves": TYPE_ARRAY, "bark": TYPE_ARRAY, "bark_top": TYPE_ARRAY, "bark_style": TYPE_STRING,
}
## How far a trunk goes into the ground, metres.
const SUNK := 0.35
const GOLDEN := 2.399963
const DEAD_LEAF := Color(0.42, 0.31, 0.16)
const FRESH_WOOD := Color(0.72, 0.56, 0.36)
## What the bark's vertex alpha says it is.
const WOOD := 0.0
const RIDGED := 0.5
const BIRCH := 1.0
## Roots widen the foot by this share, gone this far up.
const FLARE := 0.75
const FLARE_HIGH := 0.9
## A break slants across the trunk by up to this many metres, and its splinters are this long.
const SLANT := 0.4
const SPLINTER := 0.35
## A thin trunk has short ones: at most this many times its radius.
const LONGEST_SPLINTER := 1.5
const SPLINTERS := 7
## How deep a bullet or a blast can eat into a trunk, as a share of its radius.
const DEEPEST_BITE := 0.72
## A conifer's lowest boughs snap off over this many metres above the cut as it lands, and its
## trunk shows there.
const SNAPPED_OFF := 1.6
## How far a bough's needles hang at its sides, over half its width: on top, and underneath.
const BOUGH_DROOP := [0.42, 1.15]
## The needles underneath, over the ones on top.
const UNDER_BOUGH := 0.7
const NEAR_SIDES := 9
const CUT_SIDES := 14
const FAR_SIDES := 5

## One branch, thick end first. `root` is the height at which it leaves the trunk.
class Limb:
	var points := PackedVector3Array()
	var radii := PackedFloat32Array()
	var root := 0.0


## A round clump of leaves.
class Clump:
	var at := Vector3.ZERO
	var half := Vector3.ONE
	var colour := Color.WHITE
	var root := 0.0


## One bough of a conifer: needles along a line that hangs a little.
class Bough:
	var from := Vector3.ZERO
	var along := Vector3.RIGHT
	var length := 1.0
	var width := 1.0
	var colour := Color.WHITE
	var root := 0.0


## How many values a kind's lists hold at least.
const LISTS := {"height": 2, "outline": 2, "leaves": 1, "bark": 3, "bark_top": 3}
const WORDS := {"form": ["crown", "whorls"], "sheet": LeafSheets.NAMES, "bark_style": ["ridged", "birch"]}

static var _kinds: Dictionary = {}
static var _is_read := false

var kind: Dictionary = {}
var height := 10.0
## Width of the trunk above its roots, metres.
var trunk := 0.4

var _seed := 0
var _bend := Vector3.ZERO
var _limbs: Array[Limb] = []
var _clumps: Array[Clump] = []
var _boughs: Array[Bough] = []

var _bark := Surface.new()
var _leaves := Surface.new()


## What a mesh's surface is made of while it is drawn.
class Surface:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var colours := PackedColorArray()
	var uv := PackedVector2Array()
	## x: how much the wind moves it. y: which sheet of leaves.
	var uv2 := PackedVector2Array()
	var indices := PackedInt32Array()

	func put(at: Vector3, normal: Vector3, colour: Color, where: Vector2, more: Vector2) -> int:
		points.append(at)
		normals.append(normal)
		colours.append(colour)
		uv.append(where)
		uv2.append(more)
		return points.size() - 1

	func arrays() -> Array:
		if indices.is_empty():
			return []
		var out := []
		out.resize(Mesh.ARRAY_MAX)
		out[Mesh.ARRAY_VERTEX] = points
		out[Mesh.ARRAY_NORMAL] = normals
		out[Mesh.ARRAY_COLOR] = colours
		out[Mesh.ARRAY_TEX_UV] = uv
		out[Mesh.ARRAY_TEX_UV2] = uv2
		out[Mesh.ARRAY_INDEX] = indices
		return out


## Every kind's values by name, in the file's order; empty when the file can't be read.
static func kinds() -> Dictionary:
	if not _is_read:
		var data: Variant = Data.load_json(CONFIG)
		if data is Dictionary and Data.require(CONFIG, data, {"kinds": TYPE_DICTIONARY}):
			_kinds = sound(data["kinds"])
		_is_read = true
	return _kinds


## `given` with every kind that isn't whole (which is logged) grown as the first one that is. It
## keeps its place, since city blocks name kinds by it.
static func sound(given: Dictionary) -> Dictionary:
	var out := {}
	var first := {}
	for named: String in given:
		var where := "%s %s" % [CONFIG, named]
		var whole_kind: bool = given[named] is Dictionary and Data.require(where, given[named], KIND) and _is_sound(where, given[named])
		out[named] = given[named] if whole_kind else {}
		if whole_kind and first.is_empty():
			first = given[named]
	if first.is_empty():
		return {}
	for named: String in out:
		if (out[named] as Dictionary).is_empty():
			out[named] = first
	return out


static func _is_sound(where: String, values: Dictionary) -> bool:
	for field: String in LISTS:
		if (values[field] as Array).size() < int(LISTS[field]):
			Log.error(&"voxkit", "%s: '%s' needs at least %d values" % [where, field, LISTS[field]])
			return false
	for field: String in WORDS:
		if not str(values[field]) in (WORDS[field] as Array):
			Log.error(&"voxkit", "%s: '%s' is '%s', not one of %s" % [where, field, values[field], ", ".join(PackedStringArray(WORDS[field]))])
			return false
	return true


## A tree of `named` kind; `share` picks its height between the kind's shortest and tallest.
static func grow(named: String, seed_value: int, share: float) -> TreeShape:
	var values: Dictionary = kinds()[named]
	return grown(values, seed_value, lerpf(float(values["height"][0]), float(values["height"][1]), share))


static func grown(values: Dictionary, seed_value: int, tall: float) -> TreeShape:
	var tree := TreeShape.new()
	tree.kind = values
	tree.height = tall
	tree.trunk = tall * float(values["trunk"])
	tree._seed = seed_value
	var rng := tree._rng("grow")
	tree._bend = Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0)) * tall * (0.012 if values["form"] == "whorls" else 0.035)
	if values["form"] == "whorls":
		tree._grow_whorls(rng)
	else:
		tree._grow_crown(rng)
	return tree


## Where its leaves are, as (height of the middle, radius, length): what hides people behind it.
func crown() -> Vector3:
	var first := float(kind["first"])
	return Vector3(height * (first + 1.0) * 0.5, height * float(kind["reach"]) * 0.8, height * (1.0 - first))


## How far from its foot leaves can be, metres.
func widest() -> float:
	var out := trunk / 2.0
	for limb in _limbs:
		out = maxf(out, _from_foot(limb.points[-1]))
	for clump in _clumps:
		out = maxf(out, _from_foot(clump.at) + maxf(clump.half.x, clump.half.z))
	for bough in _boughs:
		out = maxf(out, _from_foot(bough.from + bough.along * bough.length))
	return out


static func _from_foot(at: Vector3) -> float:
	return Vector2(at.x, at.z).length()


## How far off the ground its top branches hold the end of the trunk once it lies, metres.
func propped() -> float:
	return height * float(kind["reach"]) * _outline(1.0) * 0.5


# --- Growing -----------------------------------------------------------------------------

func _rng(what: String) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_seed, what])
	return rng


## How far the trunk leans off its foot at height `y`, sideways.
func lean(y: float) -> Vector3:
	return _trunk_at(y) * Vector3(1.0, 0.0, 1.0)


## The middle of the trunk at height `y`.
func _trunk_at(y: float) -> Vector3:
	var t := clampf(y / height, 0.0, 1.0)
	return Vector3(0.0, y, 0.0) + _bend * (t * t * 1.6 + 0.25 * sin(t * 7.0))


func _trunk_radius(y: float) -> float:
	var t := clampf(y / height, 0.0, 1.0)
	return trunk * 0.5 * maxf(pow(1.0 - t, 0.75), 0.06)


func _outline(t: float) -> float:
	var widths: Array = kind["outline"]
	var at := clampf(t, 0.0, 1.0) * (widths.size() - 1)
	var i := mini(int(at), widths.size() - 2)
	return lerpf(float(widths[i]), float(widths[i + 1]), smoothstep(0.0, 1.0, at - i))


func _leaf(rng: RandomNumberGenerator) -> Color:
	var c: Array = kind["leaves"][rng.randi() % (kind["leaves"] as Array).size()]
	return _colour(c).lightened(rng.randf_range(-0.05, 0.05)) if rng.randf() < 0.5 else _colour(c)


static func _colour(c: Array) -> Color:
	return Color(float(c[0]), float(c[1]), float(c[2]))


## A trunk that runs up through a crown of branches, each ending in clumps of leaves.
func _grow_crown(rng: RandomNumberGenerator) -> void:
	var count := int(kind["branches"])
	var reach := height * float(kind["reach"])
	var clump := reach * float(kind["clump"])
	var first := float(kind["first"])
	var last := float(kind["last"])
	var turn := rng.randf() * TAU
	for i in count:
		var t := (i + rng.randf_range(0.2, 0.8)) / count
		var y := height * lerpf(first, last, t)
		var a := turn + GOLDEN * i + rng.randf_range(-0.35, 0.35)
		var out := Vector3(cos(a), 0.0, sin(a))
		var length := reach * _outline(t) * rng.randf_range(0.82, 1.12)
		var rise := float(kind["rise"]) * lerpf(0.75, 1.35, t)
		var from := _trunk_at(y)
		var to := from + out * length + Vector3.UP * length * rise * rng.randf_range(0.8, 1.2)
		to.y = minf(to.y, height * 0.97)
		var thick := minf(_trunk_radius(y) * 0.62, trunk * 0.24)
		var limb := _limb(from, to, out * length * 0.1 + Vector3.UP * length * 0.16, thick, y, 6, rng)
		if clump <= 0.0:
			_twigs(limb, length, y, rng)
			continue
		_clump(to, clump * rng.randf_range(0.85, 1.15), y, rng)
		# A side branch from halfway along, and leaves on it.
		var side := out.cross(Vector3.UP) * (1.0 if i % 2 == 0 else -1.0)
		var mid := limb.points[3]
		var tip := mid + (out * 0.45 + side * rng.randf_range(0.5, 0.8)).normalized() * length * 0.55 + Vector3.UP * length * rng.randf_range(0.05, 0.3)
		_limb(mid, tip, Vector3.UP * length * 0.05, limb.radii[3] * 0.7, y, 4, rng)
		_clump(tip, clump * rng.randf_range(0.7, 1.0), y, rng)
	if clump > 0.0:
		_clump(_trunk_at(height * 0.96), clump * 0.95, height * 0.9, rng)
		_clump(_trunk_at(height * lerpf(first, last, 0.62)), clump * 1.25, height * lerpf(first, last, 0.4), rng)


## Bare branches fork into thin ones.
func _twigs(limb: Limb, length: float, root: float, rng: RandomNumberGenerator) -> void:
	for k in [2, 3, 4]:
		var from := limb.points[k]
		var way := (limb.points[k + 1] - from).normalized()
		var side := way.cross(Vector3.UP).normalized() * (1.0 if k % 2 == 0 else -1.0)
		var to := from + (way * 0.7 + side * rng.randf_range(0.4, 0.9) + Vector3.UP * rng.randf_range(0.1, 0.6)).normalized() * length * rng.randf_range(0.3, 0.5)
		_limb(from, to, Vector3.UP * length * 0.04, limb.radii[k] * 0.6, root, 3, rng)


## Boughs all the way up a straight trunk, shorter towards the top.
func _grow_whorls(rng: RandomNumberGenerator) -> void:
	var count := int(kind["branches"])
	var reach := height * float(kind["reach"])
	var first := float(kind["first"])
	var last := float(kind["last"])
	# No two alike: slim or broad, fuller on the side the light came from, in uneven tiers.
	reach *= rng.randf_range(0.85, 1.12)
	var sunny := rng.randf() * TAU
	var tiers := rng.randf_range(1.6, 2.6)
	for i in count:
		# Closer together higher up, where they are short.
		var t := 1.0 - pow(1.0 - (i + 0.5) / count, 0.82)
		var y := height * lerpf(first, last, t)
		var a := GOLDEN * i + rng.randf_range(-0.3, 0.3)
		var bough := Bough.new()
		bough.from = _trunk_at(y)
		bough.length = maxf(reach * _outline(t) * rng.randf_range(0.76, 1.08) * (1.0 + 0.13 * cos(a - sunny) + 0.12 * sin(y * tiers + sunny)), 0.3)
		bough.along = Vector3(cos(a), lerpf(float(kind["rise"]), 0.55, pow(t, 3.0)), sin(a)).normalized()
		bough.width = bough.length * float(kind["card"]) + 0.12
		bough.colour = _leaf(rng)
		bough.root = y
		_boughs.append(bough)


func _limb(from: Vector3, to: Vector3, bow: Vector3, thick: float, root: float, steps: int, rng: RandomNumberGenerator) -> Limb:
	var limb := Limb.new()
	limb.root = root
	var wobble := from.distance_to(to) * 0.035
	for k in steps:
		var t := float(k) / (steps - 1)
		var at := from.lerp(to, t) + bow * sin(t * PI)
		if k > 0 and k < steps - 1:
			at += Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * wobble
		limb.points.append(at)
		limb.radii.append(maxf(thick * lerpf(1.0, 0.18, t), 0.008))
	_limbs.append(limb)
	return limb


func _clump(at: Vector3, size: float, root: float, rng: RandomNumberGenerator) -> void:
	var clump := Clump.new()
	clump.at = at + Vector3.UP * size * 0.12
	clump.half = Vector3(size, size * float(kind["flat"]), size) * Vector3(rng.randf_range(0.9, 1.1), 1.0, rng.randf_range(0.9, 1.1))
	clump.colour = _leaf(rng)
	clump.root = root
	_clumps.append(clump)


# --- Drawing -----------------------------------------------------------------------------

## The standing tree: {bark, leaves} as mesh arrays, `far` with far fewer triangles.
func whole(far: bool) -> Dictionary:
	return _to_draw()._whole(far)


## What stands after a cut at `cut` metres: the trunk below it, and the branches that leave it
## there. `bites` (Vector4: middle and radius) are eaten out of the wood.
func stump(cut: float, bites: Array) -> Dictionary:
	return _to_draw()._stump(cut, bites)


## What comes down: everything above `cut`, `wither` (0 to 1) of its leaves gone and the rest
## as brown.
func top(cut: float, bites: Array, wither: float) -> Dictionary:
	return _to_draw()._top(cut, bites, wither)


func bark_colour() -> Color:
	return _colour(kind["bark"])


func has_leaves() -> bool:
	return not (_clumps.is_empty() and _boughs.is_empty())


## A colour its leaves have, for what flies off it.
func leaf_colour() -> Color:
	return _colour(kind["leaves"][0])


## The same tree with empty surfaces to draw on: one tree may be drawn on two threads at once.
func _to_draw() -> TreeShape:
	var out := TreeShape.new()
	out.kind = kind
	out.height = height
	out.trunk = trunk
	out._seed = _seed
	out._bend = _bend
	out._limbs = _limbs
	out._clumps = _clumps
	out._boughs = _boughs
	return out


func _whole(far: bool) -> Dictionary:
	var step := height / (5.0 if far else 16.0)
	_trunk(-SUNK, height, step, FAR_SIDES if far else NEAR_SIDES, [])
	for limb in _limbs:
		# Twigs are too thin to see from far off.
		if not far or limb.radii[0] > trunk * 0.1:
			_tube(limb, 3 if far else 5, far)
	_foliage(far, 0.0, -INF, [])
	return _drawn()


func _stump(cut: float, bites: Array) -> Dictionary:
	_trunk(-SUNK, cut, 0.09, CUT_SIDES, bites, 1.0)
	for limb in _limbs:
		if limb.root < cut and not _is_eaten(limb.points[0], bites):
			_tube(limb, 5, false)
	return _drawn()


func _top(cut: float, bites: Array, wither: float) -> Dictionary:
	_trunk(cut, height, 0.14, CUT_SIDES, bites, -1.0)
	for limb in _limbs:
		if limb.root >= cut and not _is_eaten(limb.points[0], bites):
			_tube(limb, 5, false)
	_foliage(false, wither, cut, bites)
	return _drawn()


func _drawn() -> Dictionary:
	return {"bark": _bark.arrays(), "leaves": _leaves.arrays()}


func _bark_colour(y: float) -> Color:
	var up := smoothstep(0.3, 0.75, y / height)
	return Color(_colour(kind["bark"]).lerp(_colour(kind["bark_top"]), up), BIRCH if kind["bark_style"] == "birch" else RIDGED)


## How much the wind moves something this high and this far out.
func _sway(at: Vector3) -> float:
	var t := clampf(at.y / height, 0.0, 1.2)
	return t * t * 0.6 + Vector2(at.x, at.z).length() / maxf(height * 0.4, 0.1) * t * 0.5


## The trunk between two heights. `broken` 1 breaks its upper end, -1 its lower one.
func _trunk(from: float, to: float, step: float, sides: int, bites: Array, broken := 0.0) -> void:
	var count := maxi(ceili((to - from) / step), 2) + 1
	var rng := _rng("break")
	var slope := Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.35, 1.0) * SLANT
	var cut := to if broken > 0.0 else from
	var radius := _trunk_radius(cut)
	var jags := PackedFloat32Array()
	for i in sides:
		jags.append(rng.randf_range(-0.05, 0.05))
	# The height of the break at a point of it, so both halves fit.
	var edge := func(at: Vector3, i: int) -> float:
		var off := Vector2(at.x, at.z) - Vector2(_trunk_at(cut).x, _trunk_at(cut).z)
		return cut + off.dot(slope) / maxf(radius * 2.0, 0.01) + jags[i % sides]
	var rows: Array[PackedVector3Array] = []
	var tints: Array[PackedColorArray] = []
	var middles := PackedVector3Array()
	for k in count:
		var y := lerpf(from, to, float(k) / (count - 1))
		var middle := _trunk_at(y)
		var row := PackedVector3Array()
		var tint := PackedColorArray()
		for i in sides:
			var a := TAU * i / sides
			var out := Vector3(cos(a), 0.0, sin(a))
			var r := _trunk_radius(y)
			var foot := 1.0 - clampf(y / FLARE_HIGH, 0.0, 1.0)
			# Roots run out in a few ridges.
			r *= 1.0 + FLARE * foot * foot * (0.55 + 0.45 * sin(a * 4.0 + _seed)) + 0.04 * sin(a * 3.0 + y * 1.3)
			var at := middle + out * r
			var colour := _bark_colour(y)
			for bite: Vector4 in bites:
				var d := at.distance_to(Vector3(bite.x, bite.y, bite.z))
				if d < bite.w:
					at -= out * minf(bite.w - d, r * DEEPEST_BITE)
					colour = Color(FRESH_WOOD.darkened(0.1), WOOD)
			var end := (k == count - 1 and broken > 0.0) or (k == 0 and broken < 0.0)
			if end:
				at.y = edge.call(at, i)
			elif broken > 0.0:
				at.y = minf(at.y, float(edge.call(at, i)) - 0.02 * (count - 1 - k))
			elif broken < 0.0:
				at.y = maxf(at.y, float(edge.call(at, i)) + 0.02 * k)
			row.append(at)
			tint.append(colour)
		rows.append(row)
		tints.append(tint)
		middles.append(middle)
	_lay(rows, tints, middles, sides)
	if broken != 0.0:
		_broken_face(rows[-1] if broken > 0.0 else rows[0], broken, radius, rng)


## The pale wood inside a break and the splinters that stick out of it.
func _broken_face(ring: PackedVector3Array, up: float, radius: float, rng: RandomNumberGenerator) -> void:
	var middle := Vector3.ZERO
	for at in ring:
		middle += at / ring.size()
	var wood := Color(FRESH_WOOD, WOOD)
	var facing := Vector3.UP * up
	var hub := _bark.put(middle - facing * 0.04, facing, wood.darkened(0.12), Vector2.ZERO, Vector2.ZERO)
	var first := _bark.points.size()
	for at in ring:
		_bark.put(at, facing, wood, Vector2.ZERO, Vector2.ZERO)
	for i in ring.size():
		var j := (i + 1) % ring.size()
		_bark.indices.append_array(PackedInt32Array([hub, first + i, first + j]) if up > 0.0 else PackedInt32Array([hub, first + j, first + i]))
	for n in SPLINTERS:
		var a := rng.randf() * TAU
		var out := Vector3(cos(a), 0.0, sin(a))
		var limb := Limb.new()
		var base := middle + out * radius * rng.randf_range(0.2, 0.82) - facing * 0.05
		var length := minf(SPLINTER, radius * LONGEST_SPLINTER) * rng.randf_range(0.3, 1.0)
		limb.points = PackedVector3Array([base, base + facing * length * 0.55 + out * length * 0.05, base + facing * length + out * length * rng.randf_range(0.08, 0.3)])
		var thick := maxf(radius * rng.randf_range(0.2, 0.36), 0.02)
		limb.radii = PackedFloat32Array([thick, thick * 0.65, 0.006])
		_tube(limb, 4, false, wood.darkened(rng.randf_range(0.0, 0.15)))


func _tube(limb: Limb, sides: int, far: bool, wood := Color.TRANSPARENT) -> void:
	var rows: Array[PackedVector3Array] = []
	var tints: Array[PackedColorArray] = []
	var middles := PackedVector3Array()
	var steps: Array = [0, limb.points.size() - 1] if far else range(limb.points.size())
	var side := Vector3.ZERO
	for k: int in steps:
		var along := (limb.points[mini(k + 1, limb.points.size() - 1)] - limb.points[maxi(k - 1, 0)]).normalized()
		if side == Vector3.ZERO:
			side = along.cross(Vector3.UP if absf(along.y) < 0.9 else Vector3.RIGHT)
		side = (side - along * side.dot(along)).normalized()
		var other := along.cross(side)
		var row := PackedVector3Array()
		var tint := PackedColorArray()
		for i in sides:
			var a := TAU * i / sides
			row.append(limb.points[k] + (side * cos(a) - other * sin(a)) * limb.radii[k])
			tint.append(wood if wood != Color.TRANSPARENT else _bark_colour(limb.points[k].y))
		rows.append(row)
		tints.append(tint)
		middles.append(limb.points[k])
	_lay(rows, tints, middles, sides)


## Rows of points round a tube as one smooth skin, the seam drawn twice so the bark goes round.
func _lay(rows: Array[PackedVector3Array], tints: Array[PackedColorArray], middles: PackedVector3Array, sides: int) -> void:
	var first := _bark.points.size()
	var gone := 0.0
	for k in rows.size():
		if k > 0:
			gone += middles[k].distance_to(middles[k - 1])
		var next := mini(k + 1, rows.size() - 1)
		var before := maxi(k - 1, 0)
		for i in sides + 1:
			var at := rows[k][i % sides]
			var round := rows[k][(i + 1) % sides] - rows[k][(i + sides - 1) % sides]
			var normal := round.cross(rows[next][i % sides] - rows[before][i % sides]).normalized()
			if normal.dot(at - middles[k]) < 0.0:
				normal = -normal
			_bark.put(at, normal, tints[k][i % sides], Vector2(float(i) / sides, gone), Vector2(_sway(at), 0.0))
	for k in rows.size() - 1:
		for i in sides:
			var a := first + k * (sides + 1) + i
			var b := a + sides + 1
			for v: int in [a, a + 1, b + 1, a, b + 1, b]:
				_bark.indices.append(v)


static func _is_eaten(at: Vector3, bites: Array) -> bool:
	for bite: Vector4 in bites:
		if at.distance_to(Vector3(bite.x, bite.y, bite.z)) < bite.w * 0.8:
			return true
	return false


# --- Leaves ------------------------------------------------------------------------------

func _foliage(far: bool, wither: float, above: float, bites: Array) -> void:
	if wither >= 0.999:
		return
	var rng := _rng("far leaves" if far else "leaves")
	var middle := _trunk_at(crown().x)
	var sheet := float(LeafSheets.NAMES.find(str(kind["sheet"])))
	for clump in _clumps:
		_clump_cards(clump, far, wither, clump.root >= above and not _is_eaten(clump.at, bites), sheet, middle, rng)
	if not _boughs.is_empty() and wither < 0.34:
		_heart(above, far)
	for i in _boughs.size():
		var bough := _boughs[i]
		# The same numbers are drawn whether it shows or not, so a tree keeps its look as it dries.
		var kept := rng.randf() >= wither
		var bend := rng.randf()
		var roll := rng.randf()
		if kept and bough.root >= above + SNAPPED_OFF and not _is_eaten(bough.from + bough.along * 0.3, bites) and (not far or i % 3 == 0):
			_bough_cards(bough, far, wither, sheet, bend, roll)


func _dry(colour: Color, wither: float) -> Color:
	return colour.lerp(DEAD_LEAF, minf(wither * 1.6, 1.0))


## A dark round heart and cards all over it, facing every way but lit as one ball.
func _clump_cards(clump: Clump, far: bool, wither: float, shown: bool, sheet: float, middle: Vector3, rng: RandomNumberGenerator) -> void:
	var count := int(kind["far_cards"] if far else kind["cards"])
	var colour := _dry(clump.colour, wither)
	var low := height * float(kind["first"])
	if shown and wither < 0.34:
		_ball(clump.at, clump.half * 0.52, _shaded(colour, clump.at, middle, low) * 0.62, far)
	var size := float(kind["card"]) * (1.55 if far else 1.0) * 0.5
	if wither > 0.0:
		sheet = LeafSheets.SPARSE
	for n in count:
		# Evenly over a ball, a little thinner underneath.
		var y := 1.0 - 1.75 * (n + 0.5) / count
		var ring := sqrt(maxf(1.0 - y * y, 0.0))
		var a := GOLDEN * n + rng.randf_range(-0.4, 0.4)
		var out := Vector3(cos(a) * ring, y, sin(a) * ring)
		var facing := (out + Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * 0.75).normalized()
		var turn := rng.randf() * TAU
		# What is left as it dries is curled up and hangs closer to its twigs.
		var grown := size * rng.randf_range(0.8, 1.2) * lerpf(1.0, 0.62, wither)
		var kept := rng.randf() >= wither
		if not shown or not kept:
			continue
		var at := clump.at + out * clump.half * lerpf(0.74, 0.45, wither)
		var side := facing.cross(Vector3.UP if absf(facing.y) < 0.95 else Vector3.RIGHT).normalized()
		var up := facing.cross(side)
		var right := side * cos(turn) + up * sin(turn)
		var above := up * cos(turn) - side * sin(turn)
		var normal := (out * 0.6 + (at - middle).normalized() * 0.55 + Vector3.UP * 0.25).normalized()
		_card(at, right * grown, above * grown, normal, _shaded(colour, at, middle, low), sheet)


## Lighter out in the sun at the top, darker inside and underneath.
func _shaded(colour: Color, at: Vector3, middle: Vector3, low: float) -> Color:
	var up := clampf((at.y - low) / maxf(height - low, 0.1), 0.0, 1.0)
	var far_out := clampf(Vector2(at.x - middle.x, at.z - middle.z).length() / maxf(height * float(kind["reach"]), 0.1), 0.0, 1.0)
	return Color(colour * lerpf(0.72, 1.12, clampf(up * 0.65 + far_out * 0.4, 0.0, 1.0)), 1.0)


func _card(at: Vector3, right: Vector3, up: Vector3, normal: Vector3, colour: Color, sheet: float) -> void:
	var first := _leaves.points.size()
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var p := at + right * corner.x + up * corner.y
		_leaves.put(p, normal, colour, corner * 0.5 + Vector2.ONE * 0.5, Vector2(_sway(p), sheet))
	_leaves.indices.append_array(PackedInt32Array([first, first + 1, first + 2, first, first + 2, first + 3]))


## A bough's needles: a card folded along the bough like a roof, and near by a smaller, steeper one
## under it, so it has a body from every side. `bend` and `roll` (0 to 1) are its own.
func _bough_cards(bough: Bough, far: bool, wither: float, sheet: float, bend: float, roll: float) -> void:
	var side := bough.along.cross(Vector3.UP).normalized().rotated(bough.along, lerpf(-0.35, 0.35, roll))
	var over := side.cross(bough.along)
	var colour := _dry(bough.colour, wither) * lerpf(0.86, 1.14, bough.root / height)
	var edges: Array[float] = [-1.0, 0.0, 1.0]
	if far:
		edges = [-1.0, 1.0]
	for card in 1 if far else int(kind["cards"]):
		var share := UNDER_BOUGH if card > 0 else 1.0
		var width := bough.width * (1.8 if far else share) * 0.5
		var droop: float = BOUGH_DROOP[mini(card, 1)]
		var length := bough.length * lerpf(1.0, share, 0.6)
		var sag := Vector3.DOWN * length * lerpf(0.1, 0.24, bend) * (1.0 + card)
		var from := bough.from + bough.along * bough.length * 0.08 * card
		var line: Array[Vector3] = [from, from + bough.along * length * 0.5 + sag * 0.15, from + bough.along * length + sag]
		var first := _leaves.points.size()
		for k in 3:
			# Darker by the trunk, where the light doesn't reach.
			var shade := Color(colour * [0.8, 1.0, 1.16][k] * (1.0 if card == 0 else 0.84), 1.0)
			for edge in edges:
				var at := line[k] + (side * edge - over * absf(edge) * droop) * width
				var normal := (Vector3.UP * 0.55 + bough.along * 0.6 + side * edge * 0.4).normalized()
				_leaves.put(at, normal, shade, Vector2(k * 0.5, edge * 0.5 + 0.5), Vector2(_sway(at), sheet))
		var wide := edges.size()
		for k in 2:
			for e in wide - 1:
				var a := first + k * wide + e
				_leaves.indices.append_array(PackedInt32Array([a, a + 1, a + wide + 1, a, a + wide + 1, a + wide]))


## The dark inside of a conifer: a cone round the trunk that keeps the sky from showing through.
func _heart(above: float, far: bool) -> void:
	var sides := 5 if far else 8
	var reach := height * float(kind["reach"]) * (0.42 if far else 0.24)
	var from := maxf(height * float(kind["first"]) * 1.6, above + SNAPPED_OFF + 0.4)
	var tall := height * 0.97 - from
	if tall < 1.0:
		return
	var colour := Color(_colour(kind["leaves"][0]) * 0.55, 0.0)
	var first := _leaves.points.size()
	var rows := 6
	for k in rows + 1:
		var y := from + tall * k / rows
		var t := clampf((y / height - float(kind["first"])) / (float(kind["last"]) - float(kind["first"])), 0.0, 1.0)
		for i in sides:
			var a := TAU * i / sides
			var out := Vector3(cos(a), 0.0, sin(a))
			var at := _trunk_at(y) + out * reach * _outline(t) * (0.2 if k == 0 else 1.0)
			_leaves.put(at, (out + Vector3.UP * 0.3).normalized(), colour, Vector2.ZERO, Vector2(_sway(at), 0.0))
	for k in rows:
		for i in sides:
			var a := first + k * sides + i
			var b := first + k * sides + (i + 1) % sides
			_leaves.indices.append_array(PackedInt32Array([a, b, b + sides, a, b + sides, a + sides]))


## A lumpy ball without a picture on it (alpha 0): the inside of a clump.
func _ball(at: Vector3, half: Vector3, colour: Color, far: bool) -> void:
	var sides := 5 if far else 7
	var rows := 3 if far else 4
	var first := _leaves.points.size()
	var solid := Color(colour, 0.0)
	for k in rows + 1:
		var up := lerpf(-PI / 2.0, PI / 2.0, float(k) / rows)
		for i in sides:
			var a := TAU * i / sides + k * 0.4
			var out := Vector3(cos(a) * cos(up), sin(up), sin(a) * cos(up))
			var p := at + out * half * (0.92 + 0.16 * sin(i * 2.7 + k * 1.9 + at.x))
			_leaves.put(p, out, solid, Vector2.ZERO, Vector2(_sway(p), 0.0))
	for k in rows:
		for i in sides:
			var a := first + k * sides + i
			var b := first + k * sides + (i + 1) % sides
			_leaves.indices.append_array(PackedInt32Array([a, b, b + sides, a, b + sides, a + sides]))
