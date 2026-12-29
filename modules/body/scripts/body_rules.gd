class_name BodyRules
extends RefCounted
## What happens to a body in parts (#567): pure rules over data/body.json. The server decides
## with them. A body is `{parts: {part: {health, most, gone, bleeding, bled, fracture, pain,
## tourniquet}}, painkillers}`; `pain` and `painkillers` are seconds left, `bled` how long a
## bleed has run.

enum Bleeding { NONE, LIGHT, HEAVY }

const ARMS: Array[String] = ["left_arm", "right_arm"]
const LEGS: Array[String] = ["left_leg", "right_leg"]

## What hurt someone. Only a blast or a heavy round severs, and only rounds and blasts bleed.
const ROUND := &"round"
const BLAST := &"blast"
const FALL := &"fall"
const OTHER := &"other"

const BANDAGE := &"bandage"
const TOURNIQUET := &"tourniquet"
const HEMOSTATIC := &"hemostatic"
const SPLINT := &"splint"
const PAINKILLERS := &"painkillers"
const SURGERY := &"surgery"
const FIRST_AID := &"first_aid"
## Seconds are sent in steps this long, so fading pain is not news every moment.
const PACK_SECONDS := 5.0


static func fresh(cfg: Dictionary) -> Dictionary:
	var parts := {}
	for part: String in cfg["parts"]:
		var most := float(cfg["parts"][part])
		parts[part] = {"health": most, "most": most, "gone": false, "bleeding": Bleeding.NONE, "bled": 0.0, "fracture": false, "pain": 0.0, "tourniquet": false}
	return {"parts": parts, "painkillers": 0.0}


## `body` as numbers by field name ("left_arm.health"), as a save keeps it.
static func to_fields(body: Dictionary) -> Dictionary:
	var out := {"painkillers": float(body["painkillers"])}
	for part: String in body["parts"]:
		for key: String in body["parts"][part]:
			out["%s.%s" % [part, key]] = float(body["parts"][part][key])
	return out


## A body as a few bytes for screens, the parts in `cfg` order: health left (rounded up, so it is
## never shown empty while there is some), most, conditions and seconds of pain; then painkillers.
static func pack(body: Dictionary, cfg: Dictionary) -> PackedByteArray:
	var out := PackedByteArray()
	for part: String in cfg["parts"]:
		var state: Dictionary = body["parts"][part]
		var marks := int(state["bleeding"]) | int(state["gone"]) << 2 | int(state["fracture"]) << 3 | int(state["tourniquet"]) << 4
		out.append_array([mini(255, ceili(float(state["health"]))), mini(255, ceili(float(state["most"]))), marks, _steps(float(state["pain"]))])
	out.append(_steps(float(body["painkillers"])))
	return out


## The body `pack` made these bytes of; a sound one when they are not a body's.
static func unpack(bytes: PackedByteArray, cfg: Dictionary) -> Dictionary:
	var body := fresh(cfg)
	if bytes.size() != (cfg["parts"] as Dictionary).size() * 4 + 1:
		return body
	var i := 0
	for part: String in cfg["parts"]:
		var state: Dictionary = body["parts"][part]
		state["health"] = float(bytes[i])
		state["most"] = maxf(1.0, float(bytes[i + 1]))
		state["bleeding"] = bytes[i + 2] & 3
		state["gone"] = bytes[i + 2] & 4 != 0
		state["fracture"] = bytes[i + 2] & 8 != 0
		state["tourniquet"] = bytes[i + 2] & 16 != 0
		state["pain"] = bytes[i + 3] * PACK_SECONDS
		i += 4
	body["painkillers"] = bytes[i] * PACK_SECONDS
	return body


static func _steps(seconds: float) -> int:
	return mini(255, ceili(seconds / PACK_SECONDS))


## Puts saved `fields` over `body`; parts and fields it doesn't know are left out.
static func apply_fields(body: Dictionary, fields: Dictionary) -> void:
	body["painkillers"] = float(fields.get("painkillers", 0.0))
	for part: String in body["parts"]:
		var state: Dictionary = body["parts"][part]
		for key: String in state:
			var name := "%s.%s" % [part, key]
			if fields.has(name):
				var value := float(fields[name])
				match typeof(state[key]):
					TYPE_BOOL:
						state[key] = value > 0.0
					TYPE_INT:
						state[key] = int(value)
					_:
						state[key] = value
		state["health"] = clampf(float(state["health"]), 0.0, float(state["most"]))


static func is_limb(part: String) -> bool:
	return part in ARMS or part in LEGS


static func total(body: Dictionary) -> float:
	var sum := 0.0
	for part: String in body["parts"]:
		sum += float(body["parts"][part]["health"])
	return sum


static func is_dead(body: Dictionary, cfg: Dictionary) -> bool:
	for part: String in cfg["vital"]:
		if float(body["parts"][part]["health"]) <= 0.0:
			return true
	return false


## One hit on `part`, changing `body`: `{dealt, severed}`. What the part can't take spreads
## over the parts that still have health, by their size, times `overflow`.
static func hit(body: Dictionary, part: String, damage: float, kind: StringName, cfg: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var state: Dictionary = body["parts"][part]
	var was_destroyed := float(state["health"]) <= 0.0
	var severed := false
	if was_destroyed and is_limb(part) and not bool(state["gone"]):
		var sever: Dictionary = cfg["sever"]
		var strong := kind == BLAST or (kind == ROUND and damage >= float(sever["round_from"]))
		severed = strong and rng.randf() < float(sever["chance"])
	var dealt := _drain(body, part, damage, cfg)
	if severed:
		state["gone"] = true
		state["fracture"] = false
		state["tourniquet"] = false
		state["pain"] = float(cfg["wounds"]["pain_seconds"])
		_bleed(state, Bleeding.HEAVY)
	elif not bool(state["gone"]):
		_wound(state, part, damage, kind, cfg["wounds"], rng)
	return {"dealt": dealt, "severed": severed}


static func _drain(body: Dictionary, part: String, damage: float, cfg: Dictionary) -> float:
	var state: Dictionary = body["parts"][part]
	var taken := minf(damage, float(state["health"]))
	state["health"] = float(state["health"]) - taken
	var left := (damage - taken) * float(cfg["overflow"])
	if left <= 0.0:
		return taken
	var size := 0.0
	for other: String in body["parts"]:
		if float(body["parts"][other]["health"]) > 0.0:
			size += float(body["parts"][other]["most"])
	for other: String in body["parts"]:
		var next: Dictionary = body["parts"][other]
		if float(next["health"]) <= 0.0:
			continue
		var share := minf(left * float(next["most"]) / size, float(next["health"]))
		next["health"] = float(next["health"]) - share
		taken += share
	return taken


static func _wound(state: Dictionary, part: String, damage: float, kind: StringName, wounds: Dictionary, rng: RandomNumberGenerator) -> void:
	if kind == ROUND or kind == BLAST:
		if damage >= float(wounds["heavy_from"]) and rng.randf() < float(wounds["heavy_chance"]):
			_bleed(state, Bleeding.HEAVY)
		elif damage >= float(wounds["light_from"]) and rng.randf() < float(wounds["light_chance"]):
			_bleed(state, Bleeding.LIGHT)
	if is_limb(part) and kind != OTHER and damage >= float(wounds["fracture_from"]) and rng.randf() < float(wounds["fracture_chance"]):
		state["fracture"] = true
	if damage >= float(wounds["pain_from"]):
		state["pain"] = float(wounds["pain_seconds"])


static func _bleed(state: Dictionary, how: Bleeding) -> void:
	if how > int(state["bleeding"]):
		state["bleeding"] = how
		state["bled"] = 0.0


## `delta` seconds of bleeding and fading pain, changing `body`. Returns the health lost.
static func tick(body: Dictionary, delta: float, cfg: Dictionary) -> float:
	var lost := 0.0
	var bleeding: Dictionary = cfg["bleeding"]
	body["painkillers"] = maxf(0.0, float(body["painkillers"]) - delta)
	for part: String in body["parts"]:
		var state: Dictionary = body["parts"][part]
		state["pain"] = maxf(0.0, float(state["pain"]) - delta)
		var how := int(state["bleeding"])
		if how == Bleeding.NONE or bool(state["tourniquet"]):
			continue
		lost += _drain(body, part, delta * float(bleeding["heavy_per_second" if how == Bleeding.HEAVY else "light_per_second"]), cfg)
		state["bled"] = float(state["bled"]) + delta
		if how == Bleeding.LIGHT and float(state["bled"]) >= float(bleeding["light_stops_after"]):
			state["bleeding"] = Bleeding.NONE
	return lost


## In pain now: a recent wound or a fracture, with no painkillers working.
static func in_pain(body: Dictionary) -> bool:
	if float(body["painkillers"]) > 0.0:
		return false
	for part: String in body["parts"]:
		if float(body["parts"][part]["pain"]) > 0.0 or bool(body["parts"][part]["fracture"]):
			return true
	return false


## Whether time changes this body: bleeding, fading pain, painkillers wearing off.
static func restless(body: Dictionary) -> bool:
	if float(body["painkillers"]) > 0.0:
		return true
	for part: String in body["parts"]:
		if int(body["parts"][part]["bleeding"]) != Bleeding.NONE or float(body["parts"][part]["pain"]) > 0.0:
			return true
	return false


## The limbs that are off.
static func missing(body: Dictionary) -> Array[StringName]:
	var out: Array[StringName] = []
	for limb: String in ARMS + LEGS:
		if bool(body["parts"][limb]["gone"]):
			out.append(StringName(limb))
	return out


## Whether `part` does its job: not destroyed, severed or tied off.
static func works(body: Dictionary, part: String) -> bool:
	var state: Dictionary = body["parts"][part]
	return float(state["health"]) > 0.0 and not bool(state["gone"]) and not bool(state["tourniquet"])


## What the body's state does to its owner: `{sway, handling, speed, sprint, crawl,
## one_handed, drain}`. Multipliers are 1 for a sound body.
static func effects(body: Dictionary, cfg: Dictionary) -> Dictionary:
	var by: Dictionary = cfg["effects"]
	var out := {"sway": 1.0, "handling": 1.0, "speed": 1.0, "sprint": true, "crawl": false, "one_handed": false, "drain": 1.0}
	for arm in ARMS:
		var state: Dictionary = body["parts"][arm]
		if not works(body, arm):
			out["sway"] = maxf(float(out["sway"]), float(by["arm_sway"]))
			out["handling"] = float(by["arm_handling"])
		if bool(state["fracture"]):
			out["sway"] = maxf(float(out["sway"]), float(by["fracture_sway"]))
		if bool(state["gone"]):
			out["one_handed"] = true
	for leg in LEGS:
		var state: Dictionary = body["parts"][leg]
		if bool(state["gone"]):
			out["crawl"] = true
		if not works(body, leg):
			out["speed"] = minf(float(out["speed"]), float(by["leg_speed"]))
			out["sprint"] = false
		elif bool(state["fracture"]) and float(body["painkillers"]) <= 0.0:
			out["speed"] = minf(float(out["speed"]), float(by["fracture_speed"]))
			out["sprint"] = false
	if bool(out["crawl"]):
		out["speed"] = float(by["crawl_speed"])
	if in_pain(body):
		out["sway"] = float(out["sway"]) * float(by["pain_sway"])
	if not works(body, "stomach"):
		out["drain"] = float(by["stomach_drain"])
	return out


## Whether `treatment` does anything for `part` now.
static func can_treat(body: Dictionary, part: String, treatment: StringName) -> bool:
	var state: Dictionary = body["parts"][part]
	var how := int(state["bleeding"])
	match treatment:
		BANDAGE:
			return how == Bleeding.LIGHT or bool(state["tourniquet"])
		TOURNIQUET:
			return how == Bleeding.HEAVY and is_limb(part) and not bool(state["tourniquet"])
		HEMOSTATIC:
			return how != Bleeding.NONE or bool(state["tourniquet"])
		SPLINT:
			return bool(state["fracture"])
		PAINKILLERS:
			return in_pain(body)
		SURGERY:
			return float(state["health"]) <= 0.0 and (not bool(state["gone"]) or how != Bleeding.NONE)
		FIRST_AID:
			return how == Bleeding.LIGHT or (float(state["health"]) > 0.0 and float(state["health"]) < float(state["most"]) - 0.01)
	return false


## The part `treatment` is most needed on: `with_limbs` are the severed limbs at hand. "" when it
## would do nothing anywhere.
static func neediest(body: Dictionary, treatment: StringName, with_limbs: Array = []) -> String:
	var best := ""
	var least := INF
	for part: String in body["parts"]:
		var state: Dictionary = body["parts"][part]
		var reattach := treatment == SURGERY and part in with_limbs and can_reattach(body, part)
		if not reattach and not can_treat(body, part, treatment):
			continue
		var share := float(state["health"]) / float(state["most"]) - float(state["bleeding"]) - (4.0 if reattach else 0.0)
		if share < least:
			least = share
			best = part
	return best


## Whether surgery can put `part` back on: it is off, sealed or not.
static func can_reattach(body: Dictionary, part: String) -> bool:
	return bool(body["parts"][part]["gone"])


## Treats `part`, changing `body`; false when it would do nothing. A tourniquet only holds
## the bleeding, and the limb is no use until a bandage or a dressing replaces it.
## `strength`: the share of the body first aid heals, spread over the parts that need it.
## `with_limb`: the severed limb is at hand, so surgery puts it back on; without it surgery
## only seals the stump.
static func treat(body: Dictionary, part: String, treatment: StringName, cfg: Dictionary, with_limb := false, strength := 0.0) -> bool:
	var state: Dictionary = body["parts"][part]
	var reattach := treatment == SURGERY and with_limb and can_reattach(body, part)
	if not reattach and not can_treat(body, part, treatment):
		return false
	match treatment:
		BANDAGE, HEMOSTATIC:
			state["bleeding"] = Bleeding.NONE
			state["tourniquet"] = false
		TOURNIQUET:
			state["tourniquet"] = true
		SPLINT:
			state["fracture"] = false
		FIRST_AID:
			var most := 0.0
			for other: String in body["parts"]:
				most += float(body["parts"][other]["most"])
				if int(body["parts"][other]["bleeding"]) == Bleeding.LIGHT:
					body["parts"][other]["bleeding"] = Bleeding.NONE
			heal(body, most * strength)
		PAINKILLERS:
			body["painkillers"] = float(cfg["painkiller_seconds"])
		SURGERY:
			state["bleeding"] = Bleeding.NONE
			state["tourniquet"] = false
			if reattach or not bool(state["gone"]):
				var surgery: Dictionary = cfg["surgery"]
				state["gone"] = false
				state["most"] = float(state["most"]) * (1.0 - float(surgery["max_loss"]))
				state["health"] = float(state["most"]) * float(surgery["health_share"])
	return true


## Heals up to `amount` over the parts that still work, the worst off first. Destroyed parts
## need surgery. Returns what was healed.
static func heal(body: Dictionary, amount: float) -> float:
	var left := amount
	while left > 0.001:
		var worst := ""
		var lowest := 1.0
		for part: String in body["parts"]:
			var state: Dictionary = body["parts"][part]
			var share := float(state["health"]) / float(state["most"])
			if share > 0.0 and share < lowest:
				lowest = share
				worst = part
		if worst.is_empty():
			break
		var into: Dictionary = body["parts"][worst]
		var given := minf(left, float(into["most"]) - float(into["health"]))
		into["health"] = float(into["most"]) if given >= float(into["most"]) - float(into["health"]) else float(into["health"]) + given
		left -= given
	return amount - left
