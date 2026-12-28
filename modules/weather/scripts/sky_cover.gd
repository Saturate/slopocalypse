class_name SkyCover
extends RefCounted
## The height of the highest solid thing over each cell of a square round a moving point, for
## telling ground under a roof from ground under the sky. Cells keep their place in `heights`
## as the square moves (it wraps round), so a step only asks about the cells it brings in.

## Nothing overhead, as far as is known.
const OPEN := -1.0e6
## The share of each look kept for the sweep, however many cells are new. Once everything is
## known and nothing is new, the whole look is only this.
const SWEEP_SHARE := 0.25
## A move that keeps less than this share of the square starts over, rather than handling
## thousands of new cells at once.
const KEPT_SHARE := 0.75
## Cells thrown away for having left the square, at most, per cell asked for.
const TRIES := 8

var side := 0
var cell := 0.5
var heights := PackedFloat32Array()
var middle := Vector2i.ZERO

## Cells that came in as the square moved, the ones to look at first last.
var _new: Array[Vector2i] = []
var _swept := 0
## Where the sweep under way goes round: moving on during it leaves no gaps.
var _swept_round := Vector2i.ZERO
var _all_known := false
var _placed := false


func _init(width: float, cell_size: float) -> void:
	cell = cell_size
	# Odd, so the square has a middle cell and the sweep goes round it in whole rings.
	side = maxi(1, roundi(width / cell_size / 2.0)) * 2 + 1
	heights.resize(side * side)
	heights.fill(OPEN)


## Metres across.
func size() -> float:
	return side * cell


## The middle of the square on the ground, in metres.
func centre() -> Vector2:
	return cell_middle(middle)


func cell_middle(at: Vector2i) -> Vector2:
	return (Vector2(at) + Vector2(0.5, 0.5)) * cell


func move_to(point: Vector2) -> void:
	var to := Vector2i((point / cell).floor())
	if _placed and to == middle:
		return
	var from := _square()
	middle = to
	var now := _square()
	var kept := from.intersection(now)
	if not _placed or kept.get_area() < now.get_area() * KEPT_SHARE:
		_placed = true
		heights.fill(OPEN)
		_new.clear()
		_swept = 0
		_swept_round = middle
		_all_known = false
		return
	var strips: Array[Rect2i] = [
		Rect2i(now.position.x, now.position.y, now.size.x, kept.position.y - now.position.y),
		Rect2i(now.position.x, kept.end.y, now.size.x, now.end.y - kept.end.y),
		Rect2i(now.position.x, now.position.y, kept.position.x - now.position.x, now.size.y),
		Rect2i(kept.end.x, now.position.y, now.end.x - kept.end.x, now.size.y),
	]
	# Outermost first, so the ground straight ahead is looked at first.
	for away in range(side / 2, -1, -1):
		for i in strips.size():
			var strip := strips[i]
			if strip.has_area():
				_enter(strip, away, i < 2)
	# Moving faster than the rays keep up: the oldest are behind by now, and the sweep has them.
	if _new.size() > heights.size():
		_new = _new.slice(_new.size() - heights.size() / 2)


## The next cells to look over, `count` at most: mostly the ones that just came in, nearest first, and the rest
## in turn from the middle outward, over and over, as buildings go up and get broken.
func next(count: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var now := _square()
	var sweep := ceili(count * SWEEP_SHARE)
	var fresh := count - sweep
	var tries := count * TRIES
	while out.size() < fresh and tries > 0 and not _new.is_empty():
		tries -= 1
		var at: Vector2i = _new.pop_back()
		if now.has_point(at):
			out.append(at)
	var wanted := mini(out.size() + sweep if _all_known else count, heights.size())
	tries = count * TRIES
	while out.size() < wanted and tries > 0:
		tries -= 1
		var at := _swept_round + ring_step(_swept)
		if now.has_point(at):
			out.append(at)
		_swept += 1
		if _swept == heights.size():
			_swept = 0
			_swept_round = middle
			_all_known = true
	return out


## Step `i` of a walk round (0, 0) in ever larger square rings, each cell once.
static func ring_step(i: int) -> Vector2i:
	if i == 0:
		return Vector2i.ZERO
	var ring := ceili((sqrt(i + 1.0) - 1.0) / 2.0)
	var into := i - (2 * ring - 1) * (2 * ring - 1)
	var along := into % (2 * ring)
	match into / (2 * ring):
		0:
			return Vector2i(ring, along + 1 - ring)
		1:
			return Vector2i(ring - 1 - along, ring)
		2:
			return Vector2i(-ring, ring - 1 - along)
	return Vector2i(along + 1 - ring, -ring)


func put(at: Vector2i, height: float) -> void:
	heights[_slot(at)] = height


func height_over(point: Vector2) -> float:
	var at := Vector2i((point / cell).floor())
	return heights[_slot(at)] if _square().has_point(at) else OPEN


## Marks a strip's cells `away` from the middle, either side, as unknown and to be looked at.
func _enter(strip: Rect2i, away: int, along_x: bool) -> void:
	for step: int in ([-away, away] if away > 0 else [0]):
		for depth in (strip.size.y if along_x else strip.size.x):
			var at := Vector2i(middle.x + step, strip.position.y + depth) if along_x else Vector2i(strip.position.x + depth, middle.y + step)
			put(at, OPEN)
			_new.append(at)


func _square() -> Rect2i:
	return Rect2i(middle - Vector2i(side / 2, side / 2), Vector2i(side, side))


func _slot(at: Vector2i) -> int:
	return posmod(at.y, side) * side + posmod(at.x, side)
