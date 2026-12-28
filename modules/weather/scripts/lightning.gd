class_name Lightning
extends RefCounted
## When and where lightning strikes, and how bright a flash is as it fades. Pure: the server
## alone picks strikes, and every client draws the ones it hears of.

## However the data is set, flashes are never closer than this, so a storm cannot strobe.
const LEAST_GAP := 3.0
## A storm weaker than this (coming or going) has no lightning.
const STORM_ENOUGH := 0.6

var config: Dictionary = {}
var _wait := 0.0
## Seconds since the last strike, however it came about.
var _since := INF


func _init(settings: Dictionary) -> void:
	config = settings


## Server: the strike due in this tick near one of `centres` as {position, bolt, seed}, or
## empty. The first one waits too, so weather turned to storm does not open with a flash.
func advance(delta: float, storm: float, centres: Array[Vector3], rng: RandomNumberGenerator) -> Dictionary:
	_since += delta
	if storm < STORM_ENOUGH:
		_wait = 0.0
		return {}
	if _wait <= 0.0:
		_wait = gap(rng)
	_wait -= delta
	if _wait > 0.0 or centres.is_empty():
		return {}
	struck()
	var reach: Array = config["distance"]
	return at_distance(centres[rng.randi() % centres.size()], rng.randf_range(float(reach[0]), float(reach[1])), rng.randf() < float(config["bolts"]), rng)


## Whether another flash may come yet.
func may_strike() -> bool:
	return _since >= LEAST_GAP


## Server: lightning has just struck; the wait for the next one starts over.
func struck() -> void:
	_since = 0.0
	_wait = 0.0


func gap(rng: RandomNumberGenerator) -> float:
	var seconds: Array = config["seconds"]
	return maxf(LEAST_GAP, rng.randf_range(float(seconds[0]), float(seconds[1])))


static func at_distance(centre: Vector3, distance: float, bolt: bool, rng: RandomNumberGenerator) -> Dictionary:
	var way := Vector3.RIGHT.rotated(Vector3.UP, rng.randf() * TAU)
	return {"position": Vector3(centre.x, 0.0, centre.z) + way * distance, "bolt": bolt, "seed": rng.randi() & 0xffff}


## How bright a flash is `age` seconds in, 0 to 1: up once, then only down.
static func level(age: float, rise: float, fade: float) -> float:
	if age < 0.0 or age >= rise + fade:
		return 0.0
	if age < rise:
		return age / rise
	return pow(1.0 - (age - rise) / fade, 2.0)


## How strong a flash is from `distance` metres away, 1 when near to `far_share` at the farthest.
func strength(distance: float) -> float:
	var reach: Array = config["distance"]
	return lerpf(1.0, float(config["far_share"]), clampf(inverse_lerp(float(reach[0]), float(reach[1]), distance), 0.0, 1.0))


## The bolt's pieces as [from, to, thickness share], from the cloud down to the ground at the
## origin, with a few branches that end in the air.
static func pieces(seed_value: int, height: float) -> Array[Array]:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var out: Array[Array] = []
	var steps := 16
	var step := height / steps
	var at := Vector3(rng.randf_range(-0.15, 0.15) * height, height, rng.randf_range(-0.15, 0.15) * height)
	for i in steps:
		var next := at + Vector3(rng.randf_range(-0.8, 0.8) * step, -step, rng.randf_range(-0.8, 0.8) * step)
		# Drawn in to the ground point as it comes down.
		var pull := float(i + 1) / steps
		next.x = lerpf(next.x, 0.0, pull * pull)
		next.z = lerpf(next.z, 0.0, pull * pull)
		out.append([at, next, 1.0])
		if i > 2 and i < steps - 3 and rng.randf() < 0.45:
			var lean := Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0)).normalized()
			var tip := next
			for k in rng.randi_range(2, 4):
				var end := tip + (lean * rng.randf_range(0.5, 1.1) + Vector3.DOWN * rng.randf_range(0.4, 0.9)) * step
				out.append([tip, end, 0.5 - k * 0.1])
				tip = end
		at = next
	return out
