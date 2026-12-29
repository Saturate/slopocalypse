class_name HealthModel
extends RefCounted
## What a HealthComponent asks when its owner has more to them than one number (the body
## module's parts). Damage and blasts return what was dealt. Without a model the component
## counts for itself.


func damage(_amount: float, _part: StringName, _kind: StringName) -> float:
	return 0.0


func blast(_peak: float, _at: Vector3, _radius: float) -> float:
	return 0.0


## Heals `share` (0 to 1) of everything there is. Returns the share healed.
func heal(_share: float) -> float:
	return 0.0


## Sound again when `share` is 1, otherwise every part at `share` of its health.
func restore(_share: float) -> void:
	pass


## Health left, 0 to 1; 0 exactly when dead.
func share() -> float:
	return 1.0
