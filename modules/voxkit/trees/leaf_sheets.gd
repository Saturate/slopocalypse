class_name LeafSheets
extends RefCounted
## The pictures of leaves on a tree's cards, drawn by code: one layer of a texture array for each
## name. Red is how light a spot is (the tree's own colour goes over it), alpha is where there
## is a leaf at all.

const NAMES: Array[String] = ["broad", "small", "bough", "tuft", "sparse"]
## The last leaves on a crown that is drying out.
const SPARSE := 4
const SIDE := 256
## How light the empty parts are, so no dark rim shows where a leaf ends.
const EMPTY := 185

static var _task := -1
static var _drawn: Array[Image] = []
static var _texture: Texture2DArray

var _light := PackedByteArray()
var _solid := PackedByteArray()
var _rng := RandomNumberGenerator.new()


## Starts drawing them on worker threads, for who will want them soon.
static func begin() -> void:
	if _texture != null or _task >= 0:
		return
	_drawn.resize(NAMES.size())
	var drawn := _drawn
	_task = WorkerThreadPool.add_group_task(func(i: int) -> void: drawn[i] = picture(NAMES[i]), NAMES.size(), -1, true, "leaf sheets")


static func texture() -> Texture2DArray:
	if _texture == null:
		begin()
		WorkerThreadPool.wait_for_group_task_completion(_task)
		_task = -1
		_texture = Texture2DArray.new()
		_texture.create_from_images(_drawn)
		_drawn = []
	return _texture


static func picture(named: String) -> Image:
	var sheet := LeafSheets.new()
	sheet._light.resize(SIDE * SIDE)
	sheet._light.fill(EMPTY)
	sheet._solid.resize(SIDE * SIDE)
	sheet._rng.seed = hash(named)
	match named:
		"broad":
			sheet._spray(135, 14.5, 8.0, 0.17)
		"small":
			sheet._spray(210, 9.5, 6.0, 0.05)
		"bough":
			sheet._bough()
		"tuft":
			sheet._tufts()
		"sparse":
			sheet._spray(52, 9.5, 5.5, 0.08)
	var bytes := PackedByteArray()
	bytes.resize(SIDE * SIDE * 2)
	for i in SIDE * SIDE:
		bytes[i * 2] = sheet._light[i]
		bytes[i * 2 + 1] = sheet._solid[i]
	var image := Image.create_from_data(SIDE, SIDE, false, Image.FORMAT_LA8, bytes)
	image.generate_mipmaps()
	return image


## `count` leaves `long` by `wide` pixels (half sizes) in a loose round heap, the light ones on top.
func _spray(count: int, long: float, wide: float, lobes: float) -> void:
	var half := SIDE / 2.0
	for n in count:
		var out := sqrt(_rng.randf()) * (half - long * 1.05)
		var a := _rng.randf() * TAU
		var at := Vector2(half, half) + Vector2.from_angle(a) * out
		var way := Vector2.from_angle(a + _rng.randf_range(-1.1, 1.1))
		var light := lerpf(0.5, 0.98, float(n) / count) * _rng.randf_range(0.88, 1.05)
		_leaf(at, way, long * _rng.randf_range(0.75, 1.1), wide * _rng.randf_range(0.8, 1.1), lobes, light)


## One pointed oval leaf with a paler rib, its rim cut into `lobes`.
func _leaf(at: Vector2, way: Vector2, long: float, wide: float, lobes: float, light: float) -> void:
	var across := way.orthogonal()
	var reach := maxf(long, wide) + 2.0
	for y in range(maxi(int(at.y - reach), 0), mini(int(at.y + reach) + 1, SIDE)):
		for x in range(maxi(int(at.x - reach), 0), mini(int(at.x + reach) + 1, SIDE)):
			var from := Vector2(x, y) - at
			var u := from.dot(way) / long
			var v := from.dot(across) / wide
			if absf(u) >= 1.0:
				continue
			# Widest a little before the middle, running out to a point.
			var rim := pow(1.0 - u * u, 0.75) * (1.0 - 0.22 * u) * (1.0 - lobes + lobes * cos(u * 15.0))
			if absf(v) > rim:
				continue
			var rib := 0.1 if absf(v) < 0.09 else 0.0
			var side := 0.07 if v > 0.0 else -0.05
			_dot(x, y, light + rib + side - 0.12 * absf(v))


## A conifer's bough from the left edge (the trunk) to the right (the tip).
func _bough() -> void:
	var mid := SIDE / 2.0
	for x in range(0, SIDE - 8, 9):
		var t := float(x) / SIDE
		# Side twigs, longest a third of the way out.
		var reach := mid * 0.98 * minf(1.0, 0.45 + t * 2.4) * pow(1.0 - t, 0.6)
		for up: float in [-1.0, 1.0]:
			# They point outwards along it, no two as long: a row of even ones looks like a comb.
			var way := Vector2(1.0, up).normalized().rotated(_rng.randf_range(-0.2, 0.2))
			var from := Vector2(x + _rng.randf_range(-3.0, 3.0), mid)
			var length := minf(reach * _rng.randf_range(0.6, 1.4), (SIDE - 4.0 - from.x) / 0.8)
			_needles(from, way, length, 7.5, 0.5 + 0.45 * _rng.randf())
	_needles(Vector2(0, mid), Vector2.RIGHT, SIDE - 10.0, 9.0, 0.75)


## Short needles on both sides of a twig, lighter towards its end.
func _needles(from: Vector2, way: Vector2, length: float, long: float, light: float) -> void:
	_stroke(from, from + way * length, 2.4, 0.5)
	var s := 0.0
	while s < length:
		for side: float in [-0.75, 0.75]:
			var at := from + way * s
			_stroke(at, at + way.rotated(side + _rng.randf_range(-0.15, 0.15)) * long * _rng.randf_range(0.8, 1.15), 1.7, minf(light * lerpf(0.75, 1.15, s / length), 1.0))
		s += 3.4


## Round brushes of long needles.
func _tufts() -> void:
	var half := SIDE / 2.0
	for n in BRUSHES:
		var a := GOLDEN_TURN * n
		var share := float(n) / BRUSHES
		var at := Vector2(half, half) + Vector2.from_angle(a) * sqrt(share) * half * 0.8
		for k in NEEDLES:
			var way := Vector2.from_angle(TAU * k / NEEDLES + _rng.randf_range(-0.1, 0.1))
			_stroke(at, at + way * _rng.randf_range(13.0, 25.0), 1.35, lerpf(0.5, 1.0, share) * _rng.randf_range(0.75, 1.05))


const GOLDEN_TURN := 2.399963
const BRUSHES := 34
const NEEDLES := 30


func _stroke(from: Vector2, to: Vector2, half: float, light: float) -> void:
	var steps := maxi(ceili(from.distance_to(to)), 1)
	for s in steps + 1:
		var t := float(s) / steps
		var at := from.lerp(to, t)
		var thick := half * (1.0 - 0.55 * t)
		for y in range(maxi(floori(at.y - thick), 0), mini(ceili(at.y + thick), SIDE - 1) + 1):
			for x in range(maxi(floori(at.x - thick), 0), mini(ceili(at.x + thick), SIDE - 1) + 1):
				if Vector2(x, y).distance_to(at) <= thick:
					_dot(x, y, light)


func _dot(x: int, y: int, light: float) -> void:
	_light[y * SIDE + x] = int(clampf(light, 0.0, 1.0) * 255.0)
	_solid[y * SIDE + x] = 255
