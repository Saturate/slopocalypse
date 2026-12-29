class_name SquadSpots
extends RefCounted
## How good a spot is for a new squad (#676): nobody should watch soldiers appear out of thin
## air, and ground someone has just fought for stays quiet for a while.

const REQUIRED := {"unseen_range": TYPE_FLOAT, "view_degrees": TYPE_FLOAT, "quiet_metres": TYPE_FLOAT, "quiet_seconds": TYPE_FLOAT}
## Metres between looks at the ground along a line of sight.
const STEP := 8.0
## Eye height of someone standing, and what must stay hidden of a soldier: all of them.
const EYE := 1.7
const HEAD := 1.8

var config: Dictionary
## Ground height at (x, z), or an invalid Callable where there is none to ask: then nothing
## hides a spot but distance and which way someone looks.
var height := Callable()
## Where soldiers died, and until when (seconds) it keeps new squads away.
var _fallen: Array[Dictionary] = []


func _init(from: Dictionary) -> void:
	config = from


func note_death(at: Vector3, now: float) -> void:
	_fallen = _fallen.filter(func(f: Dictionary) -> bool: return float(f["until"]) > now)
	_fallen.append({"at": at, "until": now + float(config["quiet_seconds"])})


func is_quiet_ground(spot: Vector3, now: float) -> bool:
	var reach := float(config["quiet_metres"])
	return _fallen.any(func(f: Dictionary) -> bool:
		return float(f["until"]) > now and _flat(f["at"], spot) < reach)


## Whether someone with their feet at `feet`, looking along `facing`, would see a soldier
## standing at `spot`. Only the ground hides one: trees and houses are not counted, so this
## errs towards seen.
func in_view(spot: Vector3, feet: Vector3, facing: Vector3) -> bool:
	var away := _flat(feet, spot)
	if away > float(config["unseen_range"]):
		return false
	var to := Vector2(spot.x - feet.x, spot.z - feet.z)
	var ahead := Vector2(facing.x, facing.z)
	if ahead.length() > 0.01 and absf(rad_to_deg(ahead.angle_to(to))) > float(config["view_degrees"]) / 2.0:
		return false
	return not _hidden_by_ground(feet, spot, away)


func _hidden_by_ground(feet: Vector3, spot: Vector3, away: float) -> bool:
	if not height.is_valid():
		return false
	var from := feet + Vector3.UP * EYE
	var target := Vector3(spot.x, float(height.call(spot.x, spot.z)) + HEAD, spot.z)
	var steps := int(away / STEP)
	for i in range(1, steps):
		var at := from.lerp(target, float(i) / float(steps))
		if float(height.call(at.x, at.z)) > at.y:
			return true
	return false


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
