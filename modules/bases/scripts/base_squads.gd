class_name BaseSquads
extends Node
## Server: the squads each base sends out (#343). They walk by road to the city, go to a house
## there, stay a while and walk home. A squad nobody is near is a record moving along its way
## (SquadTrip), which costs nothing; its soldiers appear where it has got to once a player comes
## within `appear` metres, further off than any client is sent them, and are taken away again
## past `vanish`: at once when they walk in peace, after `fight_seconds` when they are in a
## fight, since one where neither side has a clear shot or the nerve to close in never ends.

const REQUIRED := {"out_at_once": TYPE_FLOAT, "size": TYPE_ARRAY, "every_seconds": TYPE_FLOAT, "stay_seconds": TYPE_ARRAY, "pace": TYPE_FLOAT, "appear": TYPE_FLOAT, "vanish": TYPE_FLOAT, "fight_seconds": TYPE_FLOAT, "beside_road": TYPE_FLOAT, "check_seconds": TYPE_FLOAT}
## A squad has come to the end of its way when the one in front is this near, metres.
const THERE := 6.0
## Metres between two of them on the way.
const APART := 2.5

## bases.json's `squads` block.
var config: Dictionary = {}
## The bases the module keeps ({faction, frame, men}).
var bases: Array[Dictionary] = []
var trips: Array[SquadTrip] = []

## The soldiers of each trip that is in the world.
var _men: Dictionary[SquadTrip, Array] = {}
## Seconds each of those has been past `vanish` from everyone.
var _alone_for: Dictionary[SquadTrip, float] = {}
var _next_in: Array[float] = []
var _since := 0.0
var _rng := RandomNumberGenerator.new()


func _physics_process(delta: float) -> void:
	_since += delta
	if _since < float(config["check_seconds"]):
		return
	var t := Prof.start()
	server_update(_since)
	_since = 0.0
	Prof.stop(&"bases/squads", t)


func server_update(seconds: float) -> void:
	_send_out(seconds)
	var players := _players()
	for trip in trips.duplicate():
		if _men.has(trip):
			_follow(trip, seconds, players)
		else:
			trip.advance(seconds, float(config["pace"]))
			if not trip.over() and _nearest(trip.place(), players) < float(config["appear"]):
				_appear(trip)
		if trip.over() and not _men.has(trip):
			trips.erase(trip)


## The first squads are already somewhere along their way when the world starts.
func _send_out(seconds: float) -> void:
	var starting := _next_in.is_empty()
	for i in bases.size():
		if starting:
			_next_in.append(_rng.randf_range(0.0, float(config["every_seconds"])))
			for k in int(config["out_at_once"]):
				var first := _leave(i)
				if first != null:
					first.advance(_rng.randf() * first.length() / float(config["pace"]), float(config["pace"]))
			continue
		_next_in[i] -= seconds
		if _next_in[i] > 0.0:
			continue
		_next_in[i] = float(config["every_seconds"])
		var out := trips.filter(func(trip: SquadTrip) -> bool: return trip.base == i).size()
		if out < int(config["out_at_once"]):
			_leave(i)


func _leave(base: int) -> SquadTrip:
	var way := _way_from(base)
	if way.size() < 2:
		return null
	var size: Array = config["size"]
	var stay: Array = config["stay_seconds"]
	var trip := SquadTrip.along_way(way, _rng.randi_range(int(size[0]), int(size[1])), _rng.randf_range(float(stay[0]), float(stay[1])))
	trip.faction = bases[base]["faction"]
	trip.base = base
	trips.append(trip)
	return trip


func _way_from(base: int) -> PackedVector3Array:
	var ground := get_tree().get_first_node_in_group(&"ground")
	var city := get_tree().get_first_node_in_group(&"city_api")
	if ground == null or city == null:
		return PackedVector3Array()
	var middle: Dictionary = ground.call(&"map_city")
	if middle.is_empty():
		return PackedVector3Array()
	var from: Vector3 = (bases[base]["frame"] as Transform3D).origin
	var way: PackedVector3Array = ground.call(&"road_way", from, middle["centre"], float(config["beside_road"]))
	if not way.is_empty():
		way.append_array(PackedVector3Array(city.call(&"way_to_a_door", way[way.size() - 1], _rng.randf())))
	return way


func _appear(trip: SquadTrip) -> void:
	var soldiers := get_tree().get_first_node_in_group(&"enemies_api")
	if soldiers == null:
		return
	var spots: Array[Vector3] = []
	for i in trip.strength:
		spots.append(trip.place_at(trip.along - i * APART * (-1.0 if trip.leg == SquadTrip.Leg.HOME else 1.0)))
	var points := trip.ahead()
	_men[trip] = soldiers.call(&"server_spawn_march", trip.faction, spots, points if not points.is_empty() else ([trip.place()] as Array[Vector3]))


## A squad in the world: how many are left and how far it has come follow from its soldiers.
func _follow(trip: SquadTrip, seconds: float, players: Array[Vector3]) -> void:
	var men := _men[trip].filter(func(man: Variant) -> bool:
		return is_instance_valid(man) and not (man as Node).get_meta(&"dead", false) and not (man as Node).get_meta(&"surrendered", false))
	_men[trip] = men
	trip.strength = men.size()
	if men.is_empty():
		_let_go(trip)
		return
	var before := trip.leg
	if trip.leg == SquadTrip.Leg.THERE:
		trip.advance(seconds, 0.0)
	else:
		_measure(trip, men)
	if trip.leg != before and trip.leg == SquadTrip.Leg.HOME:
		_soldiers().call(&"server_march", men, trip.ahead())
	var nearest := INF
	for man: Node3D in men:
		nearest = minf(nearest, _nearest(man.global_position, players))
	_alone_for[trip] = _alone_for.get(trip, 0.0) + seconds if nearest > float(config["vanish"]) else 0.0
	var at_peace := men.all(func(man: Node) -> bool: return bool(_soldiers().call(&"is_patrolling", man)))
	if nearest > float(config["vanish"]) and (at_peace or _alone_for[trip] > float(config["fight_seconds"])):
		for man: Node in men:
			man.queue_free()
		_let_go(trip)


func _let_go(trip: SquadTrip) -> void:
	_men.erase(trip)
	_alone_for.erase(trip)


func _measure(trip: SquadTrip, men: Array) -> void:
	var out := trip.leg == SquadTrip.Leg.OUT
	var lead := 0.0 if out else INF
	for man: Node3D in men:
		var metres := trip.metres_at(man.global_position)
		lead = maxf(lead, metres) if out else minf(lead, metres)
	if out:
		trip.reached(trip.length() if lead > trip.length() - THERE else maxf(lead, trip.along))
	elif trip.leg == SquadTrip.Leg.HOME:
		trip.reached(0.0 if lead < THERE else minf(lead, trip.along))


func _soldiers() -> Node:
	return get_tree().get_first_node_in_group(&"enemies_api")


## The squads as they are now, for the debug API: [{faction, leg, at, along, length, strength,
## men (paths, while they are in the world)}].
func report() -> Array:
	return trips.map(func(trip: SquadTrip) -> Dictionary:
		var men: Array = _men.get(trip, []).filter(func(man: Variant) -> bool: return is_instance_valid(man))
		return {"faction": trip.faction, "leg": (SquadTrip.Leg.keys()[trip.leg] as String).to_lower(), "at": trip.place(), "along": trip.along, "length": trip.length(), "strength": trip.strength,
			"men": men.map(func(man: Node) -> String: return str(man.get_path()))})


func _players() -> Array[Vector3]:
	var out: Array[Vector3] = []
	var cars := PlayerSpot.cars_api(get_tree())
	for p: Node in get_tree().get_nodes_in_group(&"players"):
		if p is Node3D:
			out.append(PlayerSpot.of(p as Node3D, cars))
	return out


static func _nearest(at: Vector3, players: Array[Vector3]) -> float:
	var out := INF
	for p in players:
		out = minf(out, p.distance_to(at))
	return out
