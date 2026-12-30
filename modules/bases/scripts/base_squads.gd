class_name BaseSquads
extends Node
## Server: the squads each base sends out (#343). They walk by road to the city, go to a house
## there, stay a while and walk home. A squad nobody is near is a record moving along its way
## (SquadTrip), which costs nothing; its soldiers appear where it has got to once a player comes
## within `appear` metres, further off than any client is sent them, and are taken away again
## past `vanish`: at once when they walk in peace, after `fight_seconds` when they are in a
## fight, since one where neither side has a clear shot or the nerve to close in never ends.

const REQUIRED := {"out_at_once": TYPE_FLOAT, "size": TYPE_ARRAY, "every_seconds": TYPE_FLOAT, "stay_seconds": TYPE_ARRAY, "pace": TYPE_FLOAT, "appear": TYPE_FLOAT, "vanish": TYPE_FLOAT, "fight_seconds": TYPE_FLOAT, "beside_road": TYPE_FLOAT, "check_seconds": TYPE_FLOAT, "muster": TYPE_ARRAY, "carry": TYPE_DICTIONARY}
const CARRY := {"pack": TYPE_STRING, "loot": TYPE_STRING, "rolls": TYPE_FLOAT}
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
## Those still to land, one a tick (setting one up takes milliseconds): {trip, info, place, of}.
var _landing: Array[Dictionary] = []
## Seconds each trip in the world has been past `vanish` from everyone.
var _alone_for: Dictionary[SquadTrip, float] = {}
## Those who gave up: no part of their squad any more, taken away once everyone is far off.
var _gave_up: Array[Node] = []
var _next_in: Array[float] = []
var _since := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	add_to_group(&"squads_api")


func _physics_process(delta: float) -> void:
	var t := Prof.start()
	if not _landing.is_empty():
		_land(_landing.pop_front())
	_since += delta
	if _since >= float(config["check_seconds"]):
		server_update(_since)
		_since = 0.0
	Prof.stop(&"bases/squads", t)


func server_update(seconds: float) -> void:
	var players := _players()
	_send_out(seconds, players)
	for trip in trips.duplicate():
		if _men.has(trip):
			if not _landing.any(func(next: Dictionary) -> bool: return next["trip"] == trip):
				_follow(trip, seconds, players)
		else:
			_count_along(trip, seconds, players)
		if trip.over() and not _men.has(trip):
			trips.erase(trip)
	_clear_those_who_gave_up(players)


## The first squads are already somewhere along their way when the world starts. After that one
## leaves only with nobody near enough to see its soldiers appear in the yard.
func _send_out(seconds: float, players: Array[Vector3]) -> void:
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
		if _next_in[i] > 0.0 or _nearest((bases[i]["frame"] as Transform3D).origin, players) < float(config["appear"]):
			continue
		_next_in[i] = float(config["every_seconds"])
		var out := trips.filter(func(trip: SquadTrip) -> bool: return trip.base == i and trip.leg != SquadTrip.Leg.DONE).size()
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


## From the yard out through the gate, by road to the city and on to a door there.
func _way_from(base: int) -> PackedVector3Array:
	var way := PackedVector3Array()
	var ground := get_tree().get_first_node_in_group(&"ground")
	var city := get_tree().get_first_node_in_group(&"city_api")
	if ground == null or city == null:
		return way
	var middle: Dictionary = ground.call(&"map_city")
	if middle.is_empty():
		return way
	var frame: Transform3D = bases[base]["frame"]
	var road: PackedVector3Array = ground.call(&"road_way", frame.origin, middle["centre"], float(config["beside_road"]))
	if road.is_empty():
		return way
	for at: Array in config["muster"]:
		way.append(frame * BasePlan.point(at))
	way.append_array(road)
	way.append_array(PackedVector3Array(city.call(&"way_to_a_door", road[road.size() - 1], _rng.randf())))
	return way


## Time passes for a squad nobody is near; its soldiers appear when somebody is now.
func _count_along(trip: SquadTrip, seconds: float, players: Array[Vector3]) -> void:
	var before := trip.leg
	trip.advance(seconds, float(config["pace"]))
	if before == SquadTrip.Leg.OUT and trip.leg == SquadTrip.Leg.THERE and _moves_in(trip):
		trips.erase(trip)
	elif not trip.over() and _nearest(trip.place(), players) < float(config["appear"]):
		_appear(trip)


## Whether a squad that has got to the city unseen takes a house there and stays.
func _moves_in(trip: SquadTrip) -> bool:
	var city := get_tree().get_first_node_in_group(&"city_api")
	return city != null and bool(city.call(&"server_move_in", trip.faction, trip.strength, trip.place()))


func _appear(trip: SquadTrip) -> void:
	var soldiers := _soldiers()
	if soldiers == null:
		return
	var plan: Array[Dictionary] = soldiers.call(&"server_plan_march", trip.faction, trip.row(trip.strength, APART))
	for i in plan.size():
		_landing.append({"trip": trip, "info": plan[i], "place": i, "of": plan.size()})
	_men[trip] = []


func _land(next: Dictionary) -> void:
	var trip: SquadTrip = next["trip"]
	var info: Dictionary = next["info"]
	# At the house each stands where he is.
	var points := trip.ahead() if trip.leg != SquadTrip.Leg.THERE else ([info["position"]] as Array[Vector3])
	var man: Node = _soldiers().call(&"server_spawn_marcher", info, points, next["place"] if trip.leg != SquadTrip.Leg.THERE else 0, next["of"])
	_men[trip].append(man)
	if trip.leg == SquadTrip.Leg.HOME:
		_load_up([man])


## What they found in the city is on them on the way home.
func _load_up(men: Array) -> void:
	var inventory := get_tree().get_first_node_in_group(&"inventory_api")
	if inventory == null:
		return
	for man: Node in men:
		inventory.call(&"server_load_up", int(man.get_meta(&"peer_id", 0)), str(config["carry"]["pack"]), str(config["carry"]["loot"]), int(config["carry"]["rolls"]))


## A squad in the world: how many are left and how far it has come follow from its soldiers.
func _follow(trip: SquadTrip, seconds: float, players: Array[Vector3]) -> void:
	var men := []
	for man: Variant in _men[trip]:
		if not is_instance_valid(man) or (man as Node).get_meta(&"dead", false):
			continue
		if (man as Node).get_meta(&"surrendered", false):
			_gave_up.append(man)
		else:
			men.append(man)
	_men[trip] = men
	trip.strength = men.size()
	if men.is_empty():
		_let_go(trip)
		return
	var before := trip.leg
	if trip.leg == SquadTrip.Leg.THERE:
		trip.advance(seconds, 0.0)
	elif trip.leg != SquadTrip.Leg.DONE:
		_measure(trip, men)
	if trip.leg != before and trip.leg == SquadTrip.Leg.HOME:
		_soldiers().call(&"server_march", men, trip.ahead())
		_load_up(men)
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


## How far they have come: as far as the one in front, or all the way once nobody walks any
## more (those in front fell, or something stands in the way).
func _measure(trip: SquadTrip, men: Array) -> void:
	var out := trip.leg == SquadTrip.Leg.OUT
	var lead := trip.along
	for man: Node3D in men:
		var metres := trip.metres_at(man.global_position)
		lead = maxf(lead, metres) if out else minf(lead, metres)
	var stopped := men.all(func(man: Node) -> bool: return not bool(_soldiers().call(&"is_marching", man)) and bool(_soldiers().call(&"is_patrolling", man)))
	if out:
		trip.reached(trip.length() if stopped or lead > trip.length() - THERE else lead)
	else:
		trip.reached(0.0 if stopped or lead < THERE else lead)


func _clear_those_who_gave_up(players: Array[Vector3]) -> void:
	_gave_up = _gave_up.filter(func(man: Variant) -> bool: return is_instance_valid(man) and not (man as Node).is_queued_for_deletion())
	for man: Node3D in _gave_up:
		if _nearest(man.global_position, players) > float(config["vanish"]):
			man.queue_free()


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
