class_name BodyScreen
extends RefCounted
## A body (BodyRules) in the words and signs the screens use.

const NAMES := {"head": "Head", "chest": "Chest", "stomach": "Stomach", "left_arm": "Left arm", "right_arm": "Right arm", "left_leg": "Left leg", "right_leg": "Right leg"}


## The signs `part` shows, worst first.
static func signs_of(body: Dictionary, part: String) -> Array[StringName]:
	var state: Dictionary = body["parts"][part]
	var out: Array[StringName] = []
	if not bool(state["tourniquet"]):
		match int(state["bleeding"]):
			BodyRules.Bleeding.HEAVY:
				out.append(ConditionIcons.HEAVY_BLEEDING)
			BodyRules.Bleeding.LIGHT:
				out.append(ConditionIcons.LIGHT_BLEEDING)
	if bool(state["fracture"]):
		out.append(ConditionIcons.FRACTURE)
	if float(state["pain"]) > 0.0 and float(body["painkillers"]) <= 0.0:
		out.append(ConditionIcons.PAIN)
	return out


## Every sign the body shows once, worst first, for the HUD.
static func all_signs(body: Dictionary) -> Array[StringName]:
	var out: Array[StringName] = []
	for sign: StringName in [ConditionIcons.HEAVY_BLEEDING, ConditionIcons.LIGHT_BLEEDING, ConditionIcons.FRACTURE]:
		for part: String in body["parts"]:
			if sign in signs_of(body, part):
				out.append(sign)
				break
	if BodyRules.in_pain(body):
		out.append(ConditionIcons.PAIN)
	if not BodyRules.missing(body).is_empty():
		out.append(ConditionIcons.LOST_LIMB)
	return out


static func is_bleeding(body: Dictionary) -> bool:
	var signs := all_signs(body)
	return ConditionIcons.HEAVY_BLEEDING in signs or ConditionIcons.LIGHT_BLEEDING in signs


## `body` as BodyFigure.state takes it.
static func figure_state(body: Dictionary, cfg: Dictionary) -> Dictionary:
	var out := {}
	for part: String in body["parts"]:
		var state: Dictionary = body["parts"][part]
		out[StringName(part)] = {"left": float(state["health"]) / float(cfg["parts"][part]), "gone": state["gone"], "conditions": signs_of(body, part)}
	return out


## What is wrong with `part` and what helps.
static func describe(body: Dictionary, part: String, cfg: Dictionary) -> String:
	var state: Dictionary = body["parts"][part]
	var limb := BodyRules.is_limb(part)
	var lines := PackedStringArray(["%s  %d / %d" % [NAMES[part], int(state["health"]), int(state["most"])]])
	if bool(state["gone"]):
		lines[0] = "%s  severed" % NAMES[part]
		lines.append("Surgery kit, with the %s" % ("arm" if part in BodyRules.ARMS else "leg"))
	elif float(state["health"]) <= 0.0:
		lines.append("Destroyed: surgery kit")
	if bool(state["tourniquet"]):
		lines.append("Tied off: bandage")
	elif int(state["bleeding"]) == BodyRules.Bleeding.HEAVY:
		lines.append("Heavy bleeding: hemostatic%s" % (" or tourniquet" if limb else ""))
	elif int(state["bleeding"]) == BodyRules.Bleeding.LIGHT:
		lines.append("Light bleeding: bandage")
	if bool(state["fracture"]):
		lines.append("Broken: splint")
	if lines.size() == 1 and float(state["health"]) < float(cfg["parts"][part]):
		lines.append("Hurt: first-aid kit" if float(state["health"]) < float(state["most"]) else "Weakened by surgery")
	return "\n".join(lines)


static func summary(body: Dictionary) -> String:
	if all_signs(body).is_empty() and BodyRules.missing(body).is_empty():
		return "Click a part, then right click a medical item. Or drop the item on the part."
	return "Hurt. Click a part to see what helps, then right click a medical item or drop it on the part."
