class_name SquadTrip
extends RefCounted
## One squad's errand (#343): out along a way from its base, some time there, and home the
## same way. While no player is near it is only this record, moving at walking pace; its
## soldiers stand in the world only when somebody could meet them. Pure; no autoloads.

enum Leg { OUT, THERE, HOME, DONE }

var faction := ""
var base := 0
## How many of them are left.
var strength := 0
var way := PackedVector3Array()
var leg := Leg.OUT
## Metres along the way from its start.
var along := 0.0
## Seconds left at the far end.
var stay := 0.0

var _length := 0.0


static func along_way(points: PackedVector3Array, size: int, seconds_there: float) -> SquadTrip:
	var trip := SquadTrip.new()
	trip.way = points
	trip.strength = size
	trip.stay = seconds_there
	for i in range(1, points.size()):
		trip._length += points[i - 1].distance_to(points[i])
	return trip


## `seconds` pass for a squad nobody is near.
func advance(seconds: float, speed: float) -> void:
	match leg:
		Leg.OUT:
			reached(along + seconds * speed)
		Leg.THERE:
			stay -= seconds
			if stay <= 0.0:
				leg = Leg.HOME
		Leg.HOME:
			reached(along - seconds * speed)


## It has come as far as `metres` along the way.
func reached(metres: float) -> void:
	along = clampf(metres, 0.0, _length)
	if leg == Leg.OUT and along >= _length:
		leg = Leg.THERE
	elif leg == Leg.HOME and along <= 0.0:
		leg = Leg.DONE


func over() -> bool:
	return leg == Leg.DONE or strength <= 0


func length() -> float:
	return _length


func place() -> Vector3:
	return place_at(along)


func place_at(metres: float) -> Vector3:
	var left := clampf(metres, 0.0, _length)
	for i in range(1, way.size()):
		var step := way[i - 1].distance_to(way[i])
		if left <= step:
			return way[i - 1].lerp(way[i], left / maxf(step, 0.001))
		left -= step
	return way[way.size() - 1]


## The points still before it, in the order it walks them: none while it is there.
func ahead() -> Array[Vector3]:
	var out: Array[Vector3] = []
	var at := 0.0
	for i in way.size():
		if i > 0:
			at += way[i - 1].distance_to(way[i])
		if (leg == Leg.OUT and at > along) or (leg == Leg.HOME and at < along):
			out.append(way[i])
	if leg == Leg.HOME:
		out.reverse()
	return out


## How far along the way someone standing at `at` is.
func metres_at(at: Vector3) -> float:
	var best := 0.0
	var least := INF
	var before := 0.0
	for i in range(1, way.size()):
		var near := Geometry3D.get_closest_point_to_segment(at, way[i - 1], way[i])
		var d := Vector2(near.x - at.x, near.z - at.z).length_squared()
		if d < least:
			least = d
			best = before + way[i - 1].distance_to(near)
		before += way[i - 1].distance_to(way[i])
	return best
