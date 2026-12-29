class_name Treating
extends Node
## Server: people treating wounds, their own or a teammate's in reach. It takes the item's time
## and stops, with the item kept, when the medic moves or fires, the patient moves, or either
## falls or gets out of reach. Severed limbs lie in the world as items that only fit their
## owner, until they spoil.

## A treatment began, ended or was given up: `{medic, patient, item, part, seconds}`, with
## `seconds` 0 when it is over and `done` when it worked.
signal changed(job: Dictionary)

const LIMB_ITEMS := {"left_arm": "limb_arm", "right_arm": "limb_arm", "left_leg": "limb_leg", "right_leg": "limb_leg"}

## Metres behind its owner that a lost leg lands.
const LEG_BEHIND := 1.1

var config: Dictionary
## PlayerController -> BodyModel (the module's).
var model_of: Callable

## Medic -> {patient, item, part, left}.
var _jobs: Dictionary[PlayerController, Dictionary] = {}
var _sweep := 0.0


## Starts `medic` treating `patient` with `item`; `part` empty picks where it is needed most.
## Returns why not, or "" when it has begun.
func start(medic: PlayerController, patient: PlayerController, item: String, part: String) -> String:
	var kind: Dictionary = (config["treatments"] as Dictionary).get(item, {})
	var model: BodyModel = model_of.call(patient) if patient != null else null
	if kind.is_empty() or model == null:
		return "nothing to treat"
	if _unfit(medic) or _unfit(patient):
		return "not now"
	if not patient.is_in_group(&"players"):
		return "not one of yours"
	if medic != patient and not _in_reach(medic, patient):
		return "too far away"
	if int(_inventory().call(&"count", _peer(medic), item)) <= 0:
		return "none left"
	var does := StringName(str(kind["does"]))
	var limbs := _limbs_at_hand(medic, patient)
	# These help the whole body, so it does not matter which part was picked.
	var one_part := does != BodyRules.FIRST_AID and does != BodyRules.PAINKILLERS
	var on := part if one_part and not part.is_empty() else BodyRules.neediest(model.body, does, limbs)
	if on.is_empty() or not (model.body["parts"] as Dictionary).has(on):
		return "not needed"
	if not BodyRules.can_treat(model.body, on, does) and not (does == BodyRules.SURGERY and on in limbs and BodyRules.can_reattach(model.body, on)):
		return "not needed there"
	stop(medic)
	var seconds := float(kind["seconds"])
	if does == BodyRules.SURGERY and medic == patient:
		seconds *= float(config["surgery"]["self_time"])
	_jobs[medic] = {"patient": patient, "item": item, "part": on, "left": seconds}
	changed.emit({"medic": medic, "patient": patient, "item": item, "part": on, "seconds": seconds, "done": false})
	return ""


func stop(medic: PlayerController, done := false) -> void:
	if not _jobs.has(medic):
		return
	var job: Dictionary = _jobs[medic]
	_jobs.erase(medic)
	changed.emit({"medic": medic, "patient": job["patient"], "item": job["item"], "part": job["part"], "seconds": 0.0, "done": done})


## `person` is leaving: a freed medic left in the list would break every treatment after.
func forget(person: PlayerController) -> void:
	stop(person)


func is_treating(medic: PlayerController) -> bool:
	return _jobs.has(medic)


func tick(delta: float) -> void:
	for medic: PlayerController in _jobs.keys():
		if not is_instance_valid(medic):
			_jobs.erase(medic)
			continue
		var job: Dictionary = _jobs[medic]
		var patient: PlayerController = job["patient"] if is_instance_valid(job["patient"]) else null
		if patient == null or _disturbed(medic, patient):
			stop(medic)
			continue
		job["left"] = float(job["left"]) - delta
		if float(job["left"]) <= 0.0:
			stop(medic, _finish(medic, patient, job))
	_sweep -= delta
	if _sweep <= 0.0:
		_sweep = 5.0
		if _inventory() != null:
			_inventory().call(&"server_clear_spoiled", Time.get_unix_time_from_system())


func _finish(medic: PlayerController, patient: PlayerController, job: Dictionary) -> bool:
	var kind: Dictionary = config["treatments"][job["item"]]
	var does := StringName(str(kind["does"]))
	var model: BodyModel = model_of.call(patient)
	var part := str(job["part"])
	var limb := _limb_at_hand(medic, patient, part) if does == BodyRules.SURGERY else {}
	var after := model.body.duplicate(true)
	if not BodyRules.treat(after, part, does, config, not limb.is_empty(), float(kind.get("heal", 0.0))):
		return false
	var inventory := _inventory()
	if not bool(inventory.call(&"server_spend_use", _peer(medic), str(job["item"]), int(kind["uses"]))):
		return false
	if not limb.is_empty():
		inventory.call(&"server_take_uid", int(limb["peer"]), int(limb["uid"]))
	model.body = after
	(patient.get_node(^"Health") as HealthComponent).server_drained()
	return true


## Server: `owner`'s `part` came off: it drops beside them as an item only they can use.
func drop_limb(owner: PlayerController, part: String) -> void:
	var inventory := _inventory()
	if inventory == null:
		return
	var soldier := not owner.is_in_group(&"players")
	var spoils_at := Time.get_unix_time_from_system() + float(config["limb_decay_minutes"]) * 60.0
	var item: String = LIMB_ITEMS[part] + ("_soldier" if soldier else "")
	var side := 0.5 if part.begins_with("right") else -0.5
	# Whoever loses a leg goes down forwards, so it is left behind them.
	var back := LEG_BEHIND if part in BodyRules.LEGS else 0.0
	var at := owner.global_position + owner.global_basis.x * side + owner.global_basis.z * back
	# Not through a wall behind them.
	var from := owner.global_position + Vector3.UP * 0.4
	var ray := PhysicsRayQueryParameters3D.create(from, at + Vector3.UP * 0.4, PhysicsLayers.SOLID, [owner.get_rid()])
	if not owner.get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
		at = owner.global_position
	inventory.call(&"server_drop_loot", item, at, {"owner": owner_id(owner), "part": part, "spoils_at": spoils_at})


## Who a limb belongs to: the player's name, which stays theirs between visits.
static func owner_id(person: PlayerController) -> String:
	var shown := str(person.get_meta(&"player_name", ""))
	# Saves know people by name whatever its case.
	return shown.to_lower() if not shown.is_empty() else str(person.get_meta(&"peer_id", 1))


func _limbs_at_hand(medic: PlayerController, patient: PlayerController) -> Array:
	return LIMB_ITEMS.keys().filter(func(part: String) -> bool: return not _limb_at_hand(medic, patient, part).is_empty())


## The severed `part` of `patient`, carried by them or the medic: `{peer, uid}`, or {}.
func _limb_at_hand(medic: PlayerController, patient: PlayerController, part: String) -> Dictionary:
	if not LIMB_ITEMS.has(part):
		return {}
	var whose := owner_id(patient)
	var fits := func(data: Dictionary) -> bool:
		return str(data.get("owner", "")) == whose and str(data.get("part", "")) == part and not _spoiled(float(data.get("spoils_at", 0.0)))
	for carrier: PlayerController in [medic, patient]:
		var uid := int(_inventory().call(&"server_find", _peer(carrier), LIMB_ITEMS[part], fits))
		if uid >= 0:
			return {"peer": _peer(carrier), "uid": uid}
	return {}


func _disturbed(medic: PlayerController, patient: PlayerController) -> bool:
	var pace := float(config["treating"]["still_speed"])
	return _unfit(medic) or _unfit(patient) or medic.intent().fire \
		or medic.horizontal_speed() > pace or patient.horizontal_speed() > pace \
		or (medic != patient and not _in_reach(medic, patient))


func _in_reach(medic: PlayerController, patient: PlayerController) -> bool:
	return medic.global_position.distance_to(patient.global_position) <= float(config["treating"]["reach"])


static func _unfit(person: PlayerController) -> bool:
	return bool(person.get_meta(&"dead", false)) or not person.can_process() or person.swimming or person.climbing


static func _spoiled(at: float) -> bool:
	return Time.get_unix_time_from_system() >= at


static func _peer(person: PlayerController) -> int:
	return int(person.get_meta(&"peer_id", 1))


func _inventory() -> Node:
	return get_tree().get_first_node_in_group(&"inventory_api")
