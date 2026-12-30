class_name SquadTrip
extends RefCounted
## One squad's errand (#343): out along a way from its base, some time there, and home the
## same way. While no player is near it is only this record, moving at walking pace; its
## soldiers stand in the world only when somebody could meet them. Pure; no autoloads.

enum Leg { OUT, THERE, HOME, DONE }

## Someone's place on the way is looked for within this many metres of where the squad was last:
## a way is hundreds of points long, and where it doubles back another part of it may be nearer.
const LOOK := 40.0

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
## Metres along the way of each of its points.
var _marks := PackedFloat32Array()


static func along_way(points: PackedVector3Array, size: int, seconds_there: float) -> SquadTrip:
	var trip := SquadTrip.new()
	trip.way = points
	trip.strength = size
	trip.stay = seconds_there
	for i in points.size():
		if i > 0:
			trip._length += points[i - 1].distance_to(points[i])
		trip._marks.append(trip._length)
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
	var at := clampf(metres, 0.0, _length)
	var i := clampi(_marks.bsearch(at), 1, way.size() - 1)
	return way[i - 1].lerp(way[i], clampf((at - _marks[i - 1]) / maxf(_marks[i] - _marks[i - 1], 0.001), 0.0, 1.0))


## Where `count` of them stand, `gap` metres apart, the first one in front. Near an end of the
## way the whole row moves in from it, so no two share a spot.
func row(count: int, gap: float) -> Array[Vector3]:
	var behind := 1.0 if leg == Leg.HOME else -1.0
	var last := (count - 1) * gap
	var first := minf(along, maxf(_length - last, 0.0)) if leg == Leg.HOME else maxf(along, minf(last, _length))
	var out: Array[Vector3] = []
	for i in count:
		out.append(place_at(first + behind * i * gap))
	return out


## The points still before it, in the order it walks them: none while it is there.
func ahead() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for i in way.size():
		if (leg == Leg.OUT and _marks[i] > along) or (leg == Leg.HOME and _marks[i] < along):
			out.append(way[i])
	if leg == Leg.HOME:
		out.reverse()
	return out


## How far along the way someone standing at `at` is.
func metres_at(at: Vector3) -> float:
	var best := along
	var least := INF
	for i in range(maxi(_marks.bsearch(along - LOOK), 1), way.size()):
		if _marks[i - 1] > along + LOOK:
			break
		var near := Geometry3D.get_closest_point_to_segment(at, way[i - 1], way[i])
		var d := Vector2(near.x - at.x, near.z - at.z).length_squared()
		if d < least:
			least = d
			best = _marks[i - 1] + way[i - 1].distance_to(near)
	return best
