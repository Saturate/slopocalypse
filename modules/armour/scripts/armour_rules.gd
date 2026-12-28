class_name ArmourRules
extends RefCounted
## What a round does to someone in armour (#565): pure rules over data/armour.json. The
## server decides with them; screens read the same numbers.

enum Result { NONE, STOPPED, THROUGH }


## How hard armour of `armour_class` is to get through with `left` of its durability (0 to 1):
## worn armour resists less, but never nothing.
static func resistance(armour_class: float, left: float, rules: Dictionary) -> float:
	var kept := lerpf(float(rules["worn_share"]), 1.0, clampf(left, 0.0, 1.0))
	return armour_class * float(rules["per_class"]) * kept


## The chance (0 to 1) a round gets through: even when its penetration equals the resistance,
## none at `spread` under it, certain at `spread` over it.
static func chance(penetration: float, resisted: float, rules: Dictionary) -> float:
	var spread := maxf(float(rules["spread"]), 0.001)
	return clampf(0.5 + (penetration - resisted) / (2.0 * spread), 0.0, 1.0)


## One hit on armour: `{result, damage, wear}`. `damage` is what reaches the body, `wear` the
## durability it costs. `roll` is 0 to 1; armour with nothing left still counts at its worst.
static func hit(damage: float, round: Dictionary, armour_class: float, left: float, roll: float, rules: Dictionary) -> Dictionary:
	var wear := damage * float(round.get("armour_damage", 0.0))
	if roll < chance(float(round.get("penetration", 0.0)), resistance(armour_class, left, rules), rules):
		var kept := maxf(0.0, 1.0 - armour_class * float(rules["through_per_class"]))
		return {"result": Result.THROUGH, "damage": damage * kept, "wear": wear}
	return {"result": Result.STOPPED, "damage": damage * float(rules["blunt_share"]), "wear": wear}


## The zone at `share` of the body's height (0 the feet, 1 the top), given the starts in `zones`.
static func zone_at(share: float, zones: Dictionary) -> String:
	if share >= float(zones["chest"]):
		return "chest"
	return "stomach" if share >= float(zones["stomach"]) else "legs"


## What a full repair of class `armour_class` armour with `left` of `most` durability costs, and its new maximum:
## `{tokens, most}`, or empty when there is nothing to repair.
static func repair(left: float, most: float, armour_class: float, repair_rules: Dictionary) -> Dictionary:
	var after := floorf(most * (1.0 - float(repair_rules["max_lost"])))
	if after <= left or after < 1.0:
		return {}
	return {"tokens": maxi(1, ceili((after - left) * armour_class * float(repair_rules["tokens_per_point"]))), "most": after}


## What a soldier of `faction` that spawned `distance` metres from the camp wears, `{slot:
## item}`: the first band that reaches gives the odds of a vest and of a helmet and the
## classes it can be; the nearest class there is of each is used.
static func soldier_wears(soldiers: Dictionary, items: Dictionary, distance: float, faction: String, rng: RandomNumberGenerator) -> Dictionary:
	for band: Array in soldiers["bands"]:
		if distance > float(band[0]):
			continue
		var shift := float((soldiers["faction_class"] as Dictionary).get(faction, 0.0))
		var out := {}
		var odds := {"armour": float(band[1]), "helmet": float(band[2])}
		for slot: String in odds:
			if rng.randf() < float(odds[slot]):
				out[slot] = nearest_class(items, slot, rng.randi_range(int(band[3]), int(band[4])) + shift)
		return out
	return {}


## The item for `slot` whose class is closest to `wanted` (the lighter of two as close).
static func nearest_class(items: Dictionary, slot: String, wanted: float) -> String:
	var best := ""
	var best_gap := INF
	for item: String in items:
		var gap := absf(float(items[item]["class"]) - wanted)
		if str(items[item]["slot"]) == slot and gap < best_gap:
			best = item
			best_gap = gap
	return best
