class_name PavementPaths
extends RefCounted
## Where people walk in the city (#416): along the pavement round every block, behind the bus
## shelters, over the zebra crossings and up to the front doors. Made from the city's plan, so
## nobody has to look at the walls to walk round them; the server's civilians ask it the way.

## How far in from the kerb people walk: between the street trees and the front steps.
const LANE := 1.65
## A spot on the way at least this often, metres.
const STEP := 4.0
## A door or a crossing this near a stretch of pavement belongs to it.
const BESIDE := 1.7
## Longest way anybody goes for a stroll, as a multiple of how far off the place looks.
const DETOUR := 3.0
## People first met stand at least this far from each other.
const APART := 0.9

var _graph := AStar2D.new()
var _where := Transform3D.IDENTITY
## Points people stop at -> which way the pavement runs there. Not the corners, the ends of the
## crossings or the doors: everybody has to get past those.
var _stops: Dictionary[int, Vector2] = {}


## `where`: the city's place in the world.
static func make(plan: Dictionary, where: Transform3D) -> PavementPaths:
	var out := PavementPaths.new()
	out._where = where
	var ends := _crossing_ends(plan)
	var end_ids: Dictionary[Vector2, int] = {}
	for block: Rect2 in plan["blocks"]:
		out._ring(block, plan, ends, end_ids)
	for i in range(0, ends.size(), 2):
		if end_ids.has(ends[i]) and end_ids.has(ends[i + 1]):
			out._graph.connect_points(end_ids[ends[i]], end_ids[ends[i + 1]])
	return out


## The two ends of each zebra crossing on the way people walk, one pair after another.
static func _crossing_ends(plan: Dictionary) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for crossing: Rect2 in plan["crossings"]:
		var across := Vector2.RIGHT if crossing.size.x > crossing.size.y else Vector2.DOWN
		var reach := across * (maxf(crossing.size.x, crossing.size.y) / 2.0 + LANE)
		out.append(crossing.get_center() - reach)
		out.append(crossing.get_center() + reach)
	return out


func _ring(block: Rect2, plan: Dictionary, ends: Array[Vector2], end_ids: Dictionary[Vector2, int]) -> void:
	var doors: Array[Vector2] = []
	for b: Dictionary in plan["buildings"]:
		for door: Vector2 in b["doors"]:
			if block.has_point(door):
				doors.append(door)
	var way := CityGuards.round_block(block, block.grow(-LANE), plan.get("things", []))
	var first := -1
	var last := -1
	for i in way.size():
		var from := Vector2(way[i].x, way[i].z)
		var next: Vector3 = way[(i + 1) % way.size()]
		var to := Vector2(next.x, next.z)
		var length := from.distance_to(to)
		var along := (to - from) / maxf(length, 0.001)
		# How far along something stands -> what stands there (a door, a crossing's end).
		var stops: Dictionary[float, Array] = {0.0: []}
		for k in range(1, ceili(length / STEP)):
			stops[length * k / ceilf(length / STEP)] = []
		for spot: Vector2 in doors + ends.filter(func(e: Vector2) -> bool: return block.has_point(e)):
			var t := (spot - from).dot(along)
			if t < 0.0 or t >= length or absf((spot - from).cross(along)) > BESIDE:
				continue
			var at := snappedf(t, 0.01)
			if not stops.has(at):
				stops[at] = []
			stops[at].append(spot)
		var order := stops.keys()
		order.sort()
		for t: float in order:
			var id := _add(from + along * t)
			if last >= 0:
				_graph.connect_points(last, id)
			else:
				first = id
			last = id
			if t > 0.0 and (stops[t] as Array).is_empty():
				_stops[id] = along
			for spot: Vector2 in stops[t]:
				var beside := _add(spot)
				_graph.connect_points(id, beside)
				end_ids[spot] = beside
	if first >= 0 and last != first:
		_graph.connect_points(last, first)


func _add(at: Vector2) -> int:
	var id := _graph.get_available_point_id()
	_graph.add_point(id, at)
	return id


func _local(at: Vector3) -> Vector2:
	var here := _where.affine_inverse() * at
	return Vector2(here.x, here.z)


func _world(at: Vector2) -> Vector3:
	return _where * Vector3(at.x, CitySite.KERB, at.y)


## How far `at` is from the nearest place on the pavements.
func off_the_way(at: Vector3) -> float:
	var here := _local(at)
	return here.distance_to(_graph.get_point_position(_graph.get_closest_point(here)))


## The way from `from` to `to`, both in the world, without the place it starts. Ends at `to`.
func route(from: Vector3, to: Vector3) -> Array[Vector3]:
	var here := _local(from)
	var there := _local(to)
	var out: Array[Vector3] = []
	if _graph.get_point_count() == 0:
		return [to]
	var points := _graph.get_point_path(_graph.get_closest_point(here), _graph.get_closest_point(there))
	for i in points.size():
		# The nearest spot may lie behind someone already past it.
		if i == 0 and points.size() > 1 and (points[1] - points[0]).dot(here - points[0]) > 0.0 and here.distance_to(points[0]) < STEP:
			continue
		out.append(_world(points[i]))
	if out.is_empty() or points[points.size() - 1].distance_to(there) > 0.3:
		out.append(to)
	return out


## Somewhere to stroll to at least `near` metres from `from` and within `far` of `home`, that
## isn't a long way round: people keep to the streets round their own door.
func stroll_goal(from: Vector3, home: Vector3, rng: RandomNumberGenerator, near: float, far: float) -> Vector3:
	var here := _local(from)
	var door := _local(home)
	var start := _graph.get_closest_point(here)
	var ids := _stops.keys()
	if ids.is_empty():
		return from
	for tries in 40:
		var id: int = ids[rng.randi() % ids.size()]
		var off := here.distance_to(_graph.get_point_position(id))
		if off < near or door.distance_to(_graph.get_point_position(id)) > far:
			continue
		var length := 0.0
		var way := _graph.get_point_path(start, id)
		for i in range(1, way.size()):
			length += way[i - 1].distance_to(way[i])
		if not way.is_empty() and length <= off * DETOUR:
			return _world(_graph.get_point_position(id) + _stops[id] * rng.randf_range(-STEP, STEP) / 4.0)
	return from


## A spot on the pavement within `reach` metres of `at`, or the nearest one. Never on top of
## one of `taken` (in the world) while there is another.
func spot_near(at: Vector3, rng: RandomNumberGenerator, reach: float, taken: Array[Vector3] = []) -> Vector3:
	var here := _local(at)
	var close: Array[Vector2] = []
	var free: Array[Vector2] = []
	var others := taken.map(_local)
	for id: int in _stops:
		var p := _graph.get_point_position(id)
		if p.distance_to(here) <= reach:
			close.append(p)
			if not others.any(func(other: Vector2) -> bool: return other.distance_to(p) < APART):
				free.append(p)
	if not free.is_empty():
		close = free
	return _world(close[rng.randi() % close.size()] if not close.is_empty() else _graph.get_point_position(_graph.get_closest_point(here)))


## Every stretch people walk, as pairs of places in the world (tests).
func legs() -> Array[Array]:
	var out: Array[Array] = []
	for id in _graph.get_point_ids():
		for other in _graph.get_point_connections(id):
			if other > id:
				out.append([_world(_graph.get_point_position(id)), _world(_graph.get_point_position(other))])
	return out
