class_name FoodRules
extends RefCounted
## Energy and hydration (#568): pure rules over data/food.json. The server decides with them.
## A stomach is `{energy, hydration, pep, wobble, later, recent}`: the first two 0 to 100, `pep`
## and `wobble` seconds left, `later` what sugar will still cost (`[{left, hydration}]`), and
## `recent` how many seconds ago each food was eaten.

const FULL := 100.0


static func fresh() -> Dictionary:
	return {"energy": FULL, "hydration": FULL, "pep": 0.0, "wobble": 0.0, "later": [], "recent": {}}


## `delta` seconds go by; `effort` is how much faster than at rest they use things up.
static func tick(stomach: Dictionary, delta: float, effort: float, cfg: Dictionary) -> void:
	for need: String in cfg["drain_per_minute"]:
		add(stomach, need, -float(cfg["drain_per_minute"][need]) / 60.0 * effort * delta)
	stomach["pep"] = maxf(0.0, float(stomach["pep"]) - delta)
	stomach["wobble"] = maxf(0.0, float(stomach["wobble"]) - delta)
	for item: String in stomach["recent"]:
		stomach["recent"][item] = float(stomach["recent"][item]) + delta
	var later: Array = stomach["later"]
	for due: Dictionary in later.duplicate():
		due["left"] = float(due["left"]) - delta
		if float(due["left"]) <= 0.0:
			later.erase(due)
			add(stomach, "hydration", float(due["hydration"]))


static func add(stomach: Dictionary, need: String, amount: float) -> void:
	stomach[need] = clampf(float(stomach[need]) + amount, 0.0, FULL)


static func is_low(stomach: Dictionary, need: String, cfg: Dictionary) -> bool:
	return float(stomach[need]) < float(cfg["low"])


## How many of the two have run out.
static func empty(stomach: Dictionary) -> int:
	return int(float(stomach["energy"]) <= 0.0) + int(float(stomach["hydration"]) <= 0.0)


## What the stomach does to its owner, as BodyLimits takes it.
static func effects(stomach: Dictionary, cfg: Dictionary) -> Dictionary:
	return {
		"exhausted": empty(stomach) > 0,
		"pace": float(cfg["pep_pace"]) if float(stomach["pep"]) > 0.0 else 1.0,
		"unsteady": float(cfg["wobble_spread"]) if float(stomach["wobble"]) > 0.0 else 1.0,
	}


## Eats `pieces` of `item`: what it gives now, what it costs later, and more when it goes with
## something else eaten just before. Returns the extra energy.
static func eat(stomach: Dictionary, item: String, pieces: int, cfg: Dictionary) -> float:
	var eating: Dictionary = cfg["foods"][item]["eat"]
	add(stomach, "energy", float(eating["energy"]) * pieces)
	add(stomach, "hydration", float(eating["hydration"]) * pieces)
	stomach["pep"] = maxf(float(stomach["pep"]), float(eating.get("pep", 0.0)))
	stomach["wobble"] = maxf(float(stomach["wobble"]), float(eating.get("wobble", 0.0)))
	if eating.has("later"):
		(stomach["later"] as Array).append({"left": float(eating["later"]["after"]), "hydration": float(eating["later"]["hydration"])})
	var recent: Dictionary = stomach["recent"]
	recent[item] = 0.0
	var extra := 0.0
	for pair: Dictionary in cfg["pairs"]:
		var both: Array = pair["items"]
		if item in both and both.all(func(one: String) -> bool: return float(recent.get(one, INF)) <= float(pair["within"])):
			extra += float(pair["energy"])
			# Each helping counts towards one pairing.
			for one: String in both:
				recent.erase(one)
	add(stomach, "energy", extra)
	return extra


## How many pieces of a food with `left` in it one sitting eats.
static func bite(eating: Dictionary, left: int) -> int:
	return clampi(int(eating.get("bite", 1)), 1, maxi(1, left))


static func seconds(eating: Dictionary) -> float:
	return float(eating.get("assemble", 0.0)) + float(eating["seconds"])


## `stomach` as numbers by field name, as a save keeps it, and back. What sugar still costs is
## taken off now, so leaving and coming back does not get out of it.
static func to_fields(stomach: Dictionary) -> Dictionary:
	var hydration := float(stomach["hydration"])
	for due: Dictionary in stomach["later"]:
		hydration += float(due["hydration"])
	return {"food.energy": float(stomach["energy"]), "food.hydration": clampf(hydration, 0.0, FULL)}


static func apply_fields(stomach: Dictionary, fields: Dictionary) -> void:
	for need: String in ["energy", "hydration"]:
		stomach[need] = clampf(float(fields.get("food." + need, stomach[need])), 0.0, FULL)
