class_name WeatherClock
extends RefCounted
## The weather and how it moves on: which kind it is, how far the cloud, the rain and the wet
## ground have come toward it. Pure, so the server and every client run the same one; only the
## server picks what comes next (`choose`).

var kinds: Dictionary = {}
var pace: Dictionary = {}

var kind := ""
## All 0 to 1.
var cloud := 0.0
var rain := 0.0
var wetness := 0.0
## How much of a storm it is: wind, dark cloud and, near 1, lightning.
var storm := 0.0
## Seconds of this kind left; the server's alone.
var left := 0.0


func _init(config: Dictionary) -> void:
	kinds = config["kinds"]
	pace = config["pace"]


## Turns to `to`; the sky follows over the next minutes, or right away with `at_once`.
func turn(to: String, at_once := false) -> void:
	if not kinds.has(to):
		return
	kind = to
	if at_once:
		cloud = _wanted("cloud")
		rain = _wanted("rain")
		storm = _wanted("storm")


func advance(delta: float) -> void:
	left -= delta
	cloud = move_toward(cloud, _wanted("cloud"), delta / float(pace["cloud_seconds"]))
	storm = move_toward(storm, _wanted("storm"), delta / float(pace["storm_seconds"]))
	# Rain waits for the cloud to close, and stops before it opens.
	var falls := _wanted("rain") if cloud >= float(pace["rain_cloud"]) else 0.0
	rain = move_toward(rain, falls, delta / float(pace["rain_seconds"]))
	if rain > 0.0:
		# Light rain wets the ground without ever soaking it.
		var most := minf(1.0, rain * float(pace["soak_per_rain"]))
		if wetness < most:
			wetness = minf(most, wetness + rain * delta / float(pace["soak_seconds"]))
	else:
		wetness = maxf(0.0, wetness - delta / float(pace["dry_seconds"]))


## Server: turns to the next kind when this one's time is up. True when it did.
func choose(rng: RandomNumberGenerator) -> bool:
	if left > 0.0:
		return false
	var after: Dictionary = (kinds[kind] as Dictionary)["next"]
	var roll := rng.randf() * float(after.values().reduce(func(sum: float, w: float) -> float: return sum + w, 0.0))
	for to: String in after:
		roll -= float(after[to])
		if roll <= 0.0:
			turn(to)
			break
	stay(rng)
	return true


## Server: rolls how long this kind lasts.
func stay(rng: RandomNumberGenerator) -> void:
	var minutes: Array = (kinds[kind] as Dictionary)["minutes"]
	left = rng.randf_range(float(minutes[0]), float(minutes[1])) * 60.0


## What clients need to run the same weather.
func state() -> Array:
	return [kind, cloud, rain, wetness, storm]


func take(from: Array) -> void:
	if from.size() != 5 or not from[0] is String or not kinds.has(from[0]) or not from.slice(1).all(func(v: Variant) -> bool: return v is float and is_finite(v)):
		return
	kind = from[0]
	cloud = clampf(from[1], 0.0, 1.0)
	rain = clampf(from[2], 0.0, 1.0)
	wetness = clampf(from[3], 0.0, 1.0)
	storm = clampf(from[4], 0.0, 1.0)


func _wanted(what: String) -> float:
	return float((kinds[kind] as Dictionary)[what])
