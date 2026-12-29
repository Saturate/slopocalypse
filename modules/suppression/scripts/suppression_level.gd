class_name SuppressionLevel
extends RefCounted
## One player's suppression, 0 to 1: each near miss adds `per_near_miss`, it falls by
## `decay_per_second`, and it never goes past 1. Pure rules, the same on the server (which
## decides it) and the owning client (which follows it between the server's updates).

var value := 0.0
var per_near_miss := 0.1
var decay_per_second := 0.25


static func from_config(config: Dictionary) -> SuppressionLevel:
	var level := SuppressionLevel.new()
	level.per_near_miss = float(config.get("per_near_miss", level.per_near_miss))
	level.decay_per_second = float(config.get("decay_per_second", level.decay_per_second))
	return level


func add_near_miss() -> void:
	value = minf(value + per_near_miss, 1.0)


func tick(delta: float) -> void:
	value = maxf(value - decay_per_second * delta, 0.0)


func reset() -> void:
	value = 0.0
