class_name GablePaint
extends RefCounted
## Pictures painted on the windowless end of a house, as on the bare gables of old towns: flat
## colours, large enough to read from down the street, faded a little into the wall.

const PICTURES: Array[String] = ["None", "Sun over water", "Bicycle", "Arches"]
const SUN := 1
const BICYCLE := 2
const ARCHES := 3
const NOTHING := -1

const PALETTES: Array[Array] = [
	[],
	[Color(0.12, 0.25, 0.33), Color(0.86, 0.53, 0.2), Color(0.88, 0.82, 0.68), Color(0.64, 0.23, 0.15)],
	[Color(0.6, 0.18, 0.14), Color(0.9, 0.84, 0.7), Color(0.16, 0.2, 0.24)],
	[Color(0.15, 0.3, 0.36), Color(0.86, 0.6, 0.25), Color(0.88, 0.82, 0.68), Color(0.66, 0.25, 0.17)],
]
## How far the paint has faded toward the wall under it.
const FADED := 0.16
## Bare wall left beside the picture, and under the eaves.
const MARGIN := 0.45


## Paints `picture` on the face of `m` at `face` (x) looking along `side`: `half` is half the
## wall's width (z), the picture runs from `low` up to `high`.
static func paint(m: VoxelModel, picture: int, face: float, side: float, half: float, low: float, high: float, wall: Color, v: float, seed_value: int) -> void:
	var size := Vector2((half - MARGIN) * 2.0, high - low - MARGIN)
	if picture <= 0 or picture >= PICTURES.size() or size.x < 4.0 or size.y < 4.0:
		return
	var from_x := minf(face, face - side * v)
	var across := floori(size.x / v)
	for row in floori(size.y / v):
		var y := low + row * v
		var began := 0
		var last := NOTHING
		for k in across + 1:
			var here := NOTHING
			if k < across:
				here = at(picture, Vector2((k + 0.5) * v - size.x / 2.0, (row + 0.5) * v), size)
			if k > 0 and (k == across or here != last):
				if last != NOTHING:
					var colour: Color = (PALETTES[picture][last] as Color).lerp(wall, FADED)
					# Read from outside, left to right.
					var a := side * (size.x / 2.0 - began * v)
					var b := side * (size.x / 2.0 - k * v)
					m.paint_box(Vector3(from_x, y, minf(a, b)), Vector3(from_x + v, y + v, maxf(a, b)), colour, 0.05, seed_value + row)
				began = k
			last = here


## The colour (an index into the picture's palette, or NOTHING for bare wall) at `q`: across from
## the picture's middle, and up from its foot.
static func at(picture: int, q: Vector2, size: Vector2) -> int:
	match picture:
		SUN:
			return _sun(q, size)
		BICYCLE:
			return _bicycle(q, size)
		ARCHES:
			return _arches(q, size)
	return NOTHING


static func _sun(q: Vector2, size: Vector2) -> int:
	var sea := size.y * 0.3
	if q.y < sea:
		var wave := floori((q.y + 0.22 * sin(q.x * 1.7)) / 0.55)
		return 2 if posmod(wave, 3) == 0 else (3 if posmod(wave, 6) == 1 else 0)
	var middle := Vector2(0.0, sea + size.x * 0.3)
	if q.distance_to(middle) > size.x * 0.34:
		return 0
	# Slits across the lower half, wider toward the water.
	var down := (middle.y - q.y) / (size.x * 0.3)
	if down > 0.0 and fposmod(down * 5.0, 1.0) < 0.15 + down * 0.35:
		return 0
	return 1


static func _bicycle(q: Vector2, size: Vector2) -> int:
	if q.y < 0.7 or q.y > size.y - 0.5:
		return 2
	var w := size.x
	var axle := maxf(size.y * 0.36, w * 0.26)
	var back := Vector2(-w * 0.24, axle)
	var front := Vector2(w * 0.24, axle)
	for hub: Vector2 in [back, front]:
		var away := q.distance_to(hub)
		if absf(away - w * 0.185) < 0.12 or away < 0.16:
			return 1
	var pedals := Vector2(-w * 0.03, axle - w * 0.01)
	var saddle := Vector2(-w * 0.1, axle + w * 0.27)
	var head := Vector2(w * 0.16, axle + w * 0.27)
	for bar: Array in [
		[back, pedals], [pedals, saddle], [saddle, back], [saddle - Vector2(0.0, w * 0.04), head - Vector2(0.0, w * 0.02)], [pedals, head],
		[head + Vector2(-w * 0.015, w * 0.08), front], [saddle + Vector2(-w * 0.05, w * 0.02), saddle + Vector2(w * 0.05, w * 0.02)],
		[head + Vector2(-w * 0.015, w * 0.08), head + Vector2(w * 0.07, w * 0.09)],
	]:
		if q.distance_to(Geometry2D.get_closest_point_to_segment(q, bar[0], bar[1])) < 0.1:
			return 1
	return 0


static func _arches(q: Vector2, size: Vector2) -> int:
	var ring := size.x / 9.0
	var top := size.y - size.x / 2.0
	var out := q.distance_to(Vector2(0.0, maxf(top, 0.0))) if q.y > top else absf(q.x)
	var k := floori(out / ring)
	return NOTHING if out > size.x / 2.0 - 0.05 else posmod(k, 4)
