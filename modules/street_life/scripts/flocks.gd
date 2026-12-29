class_name Flocks
extends RefCounted
## The server's side of the city's pigeons: where each flock sits, what sends it up and where
## it lands. Pure. A flock going up tells everyone who sees it that somebody is there, so it is
## the same flock, at the same moment, for every player.
##
## A perch is {from, to, reach}: the ground round `from` within `reach` metres (`to` is the same
## place), or the ridge of a roof between `from` and `to` (`reach` 0).

const REQUIRED := {
	"count": TYPE_FLOAT, "birds": TYPE_ARRAY, "near_walk": TYPE_FLOAT, "near_run": TYPE_FLOAT, "run_speed": TYPE_FLOAT,
	"noise_range": TYPE_FLOAT, "check_seconds": TYPE_FLOAT, "flight": TYPE_ARRAY, "flight_seconds": TYPE_FLOAT,
	"height": TYPE_FLOAT, "roof_share": TYPE_FLOAT, "distance": TYPE_FLOAT,
}

## street_life.json's `flocks`.
var config: Dictionary = {}
## Every flock: {perch, birds, seed, up (seconds until it is down again)}.
var flocks: Array[Dictionary] = []

## How high over both perches a flight from one place to another has to go to clear what
## stands between: (from, to) -> metres. `height` when nobody says.
var clears: Callable

var _open: Array[Dictionary] = []
var _roofs: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()


func _init(flocks_config: Dictionary, seed_value: int) -> void:
	config = flocks_config
	_rng.seed = seed_value


## Where flocks may sit from now on. The first time, they settle; later, one whose perch is
## gone is told by `homeless`.
func set_perches(open: Array[Dictionary], roofs: Array[Dictionary]) -> void:
	_open = open
	_roofs = roofs
	if not flocks.is_empty():
		return
	var birds: Array = config["birds"]
	for i in int(config["count"]):
		var perch := _free_perch(Vector3.ZERO, 0.0, INF, false)
		if perch.is_empty():
			return
		flocks.append({"perch": perch, "birds": _rng.randi_range(int(birds[0]), int(birds[1])), "seed": _rng.randi() & 0xFFFF, "up": 0.0})


func advance(delta: float) -> void:
	for flock in flocks:
		flock["up"] = maxf(0.0, float(flock["up"]) - delta)


## Flocks that `people` ({at, speed}) come too close to.
func disturbed(people: Array[Dictionary]) -> Array[int]:
	var out: Array[int] = []
	for i in flocks.size():
		if float(flocks[i]["up"]) > 0.0:
			continue
		for person in people:
			var near := float(config["near_run"] if float(person["speed"]) >= float(config["run_speed"]) else config["near_walk"])
			if distance_to(flocks[i]["perch"], person["at"]) < near:
				out.append(i)
				break
	return out


## Flocks that hear something loud at `at`.
func startled(at: Vector3) -> Array[int]:
	var out: Array[int] = []
	for i in flocks.size():
		if float(flocks[i]["up"]) <= 0.0 and distance_to(flocks[i]["perch"], at) < float(config["noise_range"]):
			out.append(i)
	return out


## Flocks sitting where there is no longer anything to sit on.
func homeless() -> Array[int]:
	var out: Array[int] = []
	for i in flocks.size():
		if not _open.has(flocks[i]["perch"]) and not _roofs.has(flocks[i]["perch"]):
			out.append(i)
	return out


## Sends flock `i` up. What everyone is told: {flock, from, to, over (metres
## it climbs over the higher perch), birds, seed}, perches as above; empty when there is nowhere to go.
func fly(i: int) -> Dictionary:
	var flock := flocks[i]
	var from: Dictionary = flock["perch"]
	var reach: Array = config["flight"]
	var to := _free_perch(from["from"], float(reach[0]), float(reach[1]), _rng.randf() < float(config["roof_share"]))
	if to.is_empty():
		return {}
	var over := float(clears.call(from["from"], to["from"])) if clears.is_valid() else float(config["height"])
	flock["perch"] = to
	flock["seed"] = _rng.randi() & 0xFFFF
	flock["up"] = float(config["flight_seconds"])
	return {"flock": i, "from": from, "to": to, "over": over, "birds": flock["birds"], "seed": flock["seed"]}


## Where every flock sits, for who joins: [{flock, to, birds, seed}].
func sitting() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in flocks.size():
		out.append({"flock": i, "to": flocks[i]["perch"], "birds": flocks[i]["birds"], "seed": flocks[i]["seed"]})
	return out


static func distance_to(perch: Dictionary, at: Vector3) -> float:
	return Geometry3D.get_closest_point_to_segment(at, perch["from"], perch["to"]).distance_to(at)


func _free_perch(from: Vector3, near: float, far: float, on_roof: bool) -> Dictionary:
	for kind: Array[Dictionary] in ([_roofs, _open] if on_roof else [_open]):
		var free: Array[Dictionary] = kind.filter(func(perch: Dictionary) -> bool:
			var off := (perch["from"] as Vector3).distance_to(from)
			return (far == INF or (off >= near and off <= far)) and not flocks.any(func(f: Dictionary) -> bool: return f["perch"] == perch))
		if not free.is_empty():
			return free[_rng.randi() % free.size()]
	return {}
