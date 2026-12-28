class_name SkyCover
extends RefCounted
## The height of the highest solid thing over each cell of a square round a moving point, for
## telling ground under a roof from ground under the sky. Cells keep their place in `heights`
## as the square moves (it wraps round), so a step only asks about the cells it brings in.

## Nothing overhead, as far as is known.
const OPEN := -1.0e6

var side := 0
var cell := 0.5
var heights := PackedFloat32Array()
var middle := Vector2i.ZERO

var _asked: Array[Vector2i] = []
var _asked_at := 0
var _again := 0
var _placed := false


func _init(size: float, cell_size: float) -> void:
	cell = cell_size
	side = maxi(2, roundi(size / cell_size))
	heights.resize(side * side)
	heights.fill(OPEN)


## Metres across.
func size() -> float:
	return side * cell


## The middle of the square on the ground, in metres.
func centre() -> Vector2:
	return Vector2(middle) * cell


func cell_middle(at: Vector2i) -> Vector2:
	return (Vector2(at) + Vector2(0.5, 0.5)) * cell


func move_to(point: Vector2) -> void:
	var to := Vector2i((point / cell).floor())
	if _placed and to == middle:
		return
	var from := _square()
	middle = to
	var now := _square()
	var kept := from.intersection(now) if _placed else Rect2i()
	_placed = true
	if not kept.has_area():
		_asked.clear()
		_asked_at = 0
		_ask(now)
		return
	_ask(Rect2i(now.position.x, now.position.y, now.size.x, kept.position.y - now.position.y))
	_ask(Rect2i(now.position.x, kept.end.y, now.size.x, now.end.y - kept.end.y))
	_ask(Rect2i(now.position.x, kept.position.y, kept.position.x - now.position.x, kept.size.y))
	_ask(Rect2i(kept.end.x, kept.position.y, now.end.x - kept.end.x, kept.size.y))


## The next cells to look over: the ones that just came in, then every cell in turn again, as
## buildings go up and get broken.
func next(count: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var now := _square()
	while out.size() < count and _asked_at < _asked.size():
		var at := _asked[_asked_at]
		_asked_at += 1
		if now.has_point(at):
			out.append(at)
	if _asked_at >= _asked.size() and _asked_at > 0:
		_asked.clear()
		_asked_at = 0
	while out.size() < mini(count, heights.size()):
		out.append(now.position + Vector2i(_again % side, _again / side))
		_again = (_again + 1) % heights.size()
	return out


func put(at: Vector2i, height: float) -> void:
	heights[_slot(at)] = height


func height_over(point: Vector2) -> float:
	var at := Vector2i((point / cell).floor())
	return heights[_slot(at)] if _square().has_point(at) else OPEN


func _ask(cells: Rect2i) -> void:
	for y in range(cells.position.y, cells.end.y):
		for x in range(cells.position.x, cells.end.x):
			var at := Vector2i(x, y)
			put(at, OPEN)
			_asked.append(at)


func _square() -> Rect2i:
	return Rect2i(middle - Vector2i(side / 2, side / 2), Vector2i(side, side))


func _slot(at: Vector2i) -> int:
	return posmod(at.y, side) * side + posmod(at.x, side)
