class_name RoadWays
extends RefCounted
## The way from one place to another along a map's roads and tracks (#343), for squads on
## foot. Pure: made from RoadNetwork.roads(), without autoloads.

## A road's end within this many metres of another road's line joins it there: half the widest
## road, and the spacing of its samples.
const JOINS := 14.0

var _graph := AStar2D.new()
## Which of the map's separate road nets each point is on: the roads into a city end at its
## edges, so two of them need not meet.
var _net_of := PackedInt32Array()


static func make(roads: Array[Dictionary]) -> RoadWays:
	var out := RoadWays.new()
	var ends: Array[Vector2i] = []
	for r in roads.size():
		var points: PackedVector2Array = roads[r]["points"]
		var last := -1
		for p in points:
			var id := out._graph.get_point_count()
			out._graph.add_point(id, p)
			if last >= 0:
				out._graph.connect_points(last, id)
			else:
				ends.append(Vector2i(r, id))
			last = id
		if last >= 0:
			ends.append(Vector2i(r, last))
	var first := 0
	for r in roads.size():
		var count := (roads[r]["points"] as PackedVector2Array).size()
		for end in ends:
			if end.x != r:
				out._join(end.y, first, count)
		first += count
	out._label()
	return out


func _label() -> void:
	_net_of.resize(_graph.get_point_count())
	_net_of.fill(-1)
	for start in _net_of.size():
		if _net_of[start] >= 0:
			continue
		var open: Array[int] = [start]
		_net_of[start] = start
		while not open.is_empty():
			for next in _graph.get_point_connections(open.pop_back()):
				if _net_of[next] < 0:
					_net_of[next] = start
					open.append(next)


func _join(end: int, first: int, count: int) -> void:
	var at := _graph.get_point_position(end)
	var best := -1
	var least := JOINS
	for id in range(first, first + count):
		var d := _graph.get_point_position(id).distance_to(at)
		if d < least:
			least = d
			best = id
	if best >= 0:
		_graph.connect_points(end, best)


## The way from the road nearest `from` to as near `to` as the roads joined to it lead.
## `from` and `to` themselves are not on it.
func between(from: Vector2, to: Vector2) -> PackedVector2Array:
	if _graph.get_point_count() == 0:
		return PackedVector2Array()
	var start := _graph.get_closest_point(from)
	var end := start
	for id in _net_of.size():
		if _net_of[id] == _net_of[start] and _graph.get_point_position(id).distance_squared_to(to) < _graph.get_point_position(end).distance_squared_to(to):
			end = id
	return _graph.get_point_path(start, end)


## `line` moved `metres` to the right of the way it runs.
static func beside(line: PackedVector2Array, metres: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in line.size():
		var along := (line[mini(i + 1, line.size() - 1)] - line[maxi(i - 1, 0)]).normalized()
		out.append(line[i] + Vector2(-along.y, along.x) * metres)
	return out
