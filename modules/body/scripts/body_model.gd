class_name BodyModel
extends HealthModel
## Server: one person's body in parts (BodyRules) behind their HealthComponent. Amounts that
## name no part are out of 100 for the whole body, as they were before there were parts.

## Someone's part came off: `{part}`.
signal severed(part: String)

var body: Dictionary
## Who hurt them last, for a death by bleeding: an instance id, as they may be gone by then.
var last_source := 0
## Something wears off or bleeds. A body at rest, nearly all of them, needs no ticking.
var restless := false

var _cfg: Dictionary
var _rng: RandomNumberGenerator
var _owner: Node3D
var _scale: float


## `scale`: how tough next to a player (a civilian's parts hold less).
func _init(owner: Node3D, cfg: Dictionary, scale: float, rng: RandomNumberGenerator) -> void:
	_owner = owner
	_cfg = cfg
	_scale = scale
	_rng = rng
	restore(1.0)


func damage(amount: float, part: StringName, kind: StringName) -> float:
	if not (body["parts"] as Dictionary).has(String(part)):
		return _whole(amount)
	return _hit(String(part), amount, kind)


## Every part takes the blast by its own distance from it and its size, limbs `blast_on_limbs`
## more: `peak` is out of 100 for the whole body, or a small head would die at any edge.
func blast(peak: float, at: Vector3, radius: float) -> float:
	var dealt := 0.0
	for part: String in body["parts"]:
		if share() <= 0.0:
			break
		var amount := HealthComponent.blast_at(peak, BodyZones.middle_of(_owner, StringName(part)).distance_to(at), radius)
		amount *= float(_cfg["parts"][part]) / 100.0
		if BodyRules.is_limb(part):
			amount *= float(_cfg["blast_on_limbs"])
		dealt += _hit(part, amount, BodyRules.BLAST)
	return dealt


func heal(share_healed: float) -> float:
	var most := _most()
	return BodyRules.heal(body, share_healed * most) / most


func restore(share_left: float) -> void:
	body = BodyRules.fresh(_cfg)
	for part: String in body["parts"]:
		var state: Dictionary = body["parts"][part]
		state["most"] = float(state["most"]) * _scale
		state["health"] = float(state["most"]) * share_left


func share() -> float:
	if BodyRules.is_dead(body, _cfg):
		return 0.0
	# No better than the worst part that can kill, so the one number says how close death is.
	var left := BodyRules.total(body) / _most()
	for part: String in _cfg["vital"]:
		left = minf(left, float(body["parts"][part]["health"]) / (float(_cfg["parts"][part]) * _scale))
	return clampf(left, 0.0, 1.0)


func _hit(part: String, amount: float, kind: StringName) -> float:
	restless = true
	var out := BodyRules.hit(body, part, amount, kind, _cfg, _rng)
	if bool(out["severed"]):
		severed.emit(part)
	return float(out["dealt"])


func _whole(amount: float) -> float:
	var dealt := 0.0
	for part: String in body["parts"]:
		var state: Dictionary = body["parts"][part]
		var taken := minf(float(state["health"]), amount / 100.0 * float(_cfg["parts"][part]))
		state["health"] = float(state["health"]) - taken
		dealt += taken
	return dealt


## What a sound body of this size holds; surgery's losses count as missing.
func _most() -> float:
	var sum := 0.0
	for part: String in _cfg["parts"]:
		sum += float(_cfg["parts"][part]) * _scale
	return sum
