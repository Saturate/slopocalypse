class_name CityCollapse
extends Node
## Server: what blasts leave hanging in the city's houses comes down (docs/decisions/0036).
## After every hole the house works out, on a thread, what nothing holds up any more. It
## groans first, so people inside get a moment to run, then the parts are cut out for
## everyone (`city.building_fell`) and whoever is under them is hurt. A fall may leave more
## hanging, so the house is asked again until it stands.

const REQUIRED := {"strength": TYPE_FLOAT, "warns_at": TYPE_FLOAT, "warning_seconds": TYPE_FLOAT, "crush_damage": TYPE_FLOAT, "crush_weight": TYPE_FLOAT, "crush_drop": TYPE_FLOAT, "dust_weight": TYPE_FLOAT, "most_dust": TYPE_FLOAT, "crumb_weight": TYPE_FLOAT, "chunk_area": TYPE_FLOAT, "pieces_per_m2": TYPE_FLOAT, "breaks_up_at": TYPE_FLOAT}
## People are looked for this far up from where a part lands, metres.
const PEOPLE_HIGH := 2.0
const MOST_CRUSHED := 32
## Someone this far, metres, from the middle of a 0.6 m column of a part is under it.
const UNDER := 0.6

var site: CitySite
## city.json `collapse`.
var config: Dictionary = {}

var _clock := 0.0
var _gravity := float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
## Houses cut since they were last asked, and those working it out now.
var _shaken: Dictionary[String, bool] = {}
var _asked: Dictionary[String, bool] = {}
## House id -> {at (when), parts}.
var _coming: Dictionary[String, Dictionary] = {}
## {at (when), house, part, footprint, hurt (by this fall so far)}, for who is under it then.
var _landing: Array[Dictionary] = []


## House `id` has lost something.
func shaken(id: String) -> void:
	_shaken[id] = true


## Nothing being worked out, on its way down or about to be.
func is_quiet() -> bool:
	return _shaken.is_empty() and _asked.is_empty() and _coming.is_empty() and _landing.is_empty()


func _process(delta: float) -> void:
	if is_quiet():
		return
	var t := Prof.start()
	_clock += delta
	for id: String in _asked.keys():
		if site.houses[id].model.support_ready():
			_asked.erase(id)
			_answered(id, site.houses[id].model.support_take())
	for id: String in _coming.keys():
		if _clock >= float(_coming[id]["at"]):
			_let_go(id, _coming[id]["parts"])
			_coming.erase(id)
	for id: String in _shaken.keys():
		# What is coming down already goes first: a cut can only add to it.
		if _asked.has(id) or _coming.has(id) or not site.houses.has(id):
			continue
		if site.houses[id].model.support_start(int(config["strength"]), int(config["warns_at"])):
			_asked[id] = true
		_shaken.erase(id)
	for entry in _landing.duplicate():
		if _clock >= float(entry["at"]):
			_landing.erase(entry)
			_crush(entry["house"], entry["part"], entry["footprint"], entry["hurt"])
	Prof.stop(&"city/collapse", t)


func _answered(id: String, found: Dictionary) -> void:
	if bool(found.get("unfinished", false)):
		Log.warn(&"city", "house %s: too much to work out what falls, left standing" % id)
		return
	var falls: Array = found.get("falls", [])
	var worst := AABB()
	for part: Dictionary in falls:
		part["crumb"] = float(part["kilos"]) < float(config["crumb_weight"])
		if not worst.has_volume() and not part["crumb"]:
			worst = part["box"]
		# The street, not the basement behind the wall: that is where people and rubble are.
		part["drop"] = minf(float(part["drop"]), maxf((part["box"] as AABB).position.y, 0.0))
	if falls.is_empty() and not (found.get("strained", []) as Array).is_empty():
		worst = found["strained"][0]
	if worst.has_volume():
		Net.server_broadcast(&"city.building_strains", {"house": id, "box": worst, "position": site.houses[id].global_transform * worst.get_center()})
	if not falls.is_empty():
		# Crumbs alone drop without a warning.
		_coming[id] = {"at": _clock + (float(config["warning_seconds"]) if worst.has_volume() else 0.0), "parts": falls}


func _let_go(id: String, parts: Array) -> void:
	var hurt: Array[HealthComponent] = []
	for part: Dictionary in parts:
		var footprint: PackedVector2Array = part["footprint"]
		# Only for here: nobody else asks who is under it.
		part.erase("footprint")
		if not part["crumb"]:
			_landing.append({"at": _clock + sqrt(2.0 * float(part["drop"]) / _gravity), "house": id, "part": part, "footprint": footprint, "hurt": hurt})
	Net.server_broadcast(&"city.building_fell", {"house": id, "parts": parts})
	shaken(id)


## Everyone `part` lands on is hurt by its weight and how far it fell, once a fall, and it
## raises dust.
func _crush(id: String, part: Dictionary, footprint: PackedVector2Array, hurt: Array[HealthComponent]) -> void:
	var house := site.houses[id]
	var box: AABB = part["box"]
	var floor_y := box.position.y - float(part["drop"])
	var middle := house.global_transform * Vector3(box.get_center().x, floor_y, box.get_center().z)
	for i in clampi(ceili(float(part["kilos"]) / float(config["dust_weight"])), 0, int(config["most_dust"])):
		var along := Vector3(randf_range(-0.4, 0.4) * box.size.x, 0.5, randf_range(-0.4, 0.4) * box.size.z)
		EventBus.publish(&"smoke.wanted", {"position": middle + house.global_basis * along, "kind": "collapse"})
	var damage := damage_of(part, config)
	if damage <= 0.0:
		return
	var shape := BoxShape3D.new()
	shape.size = Vector3(box.size.x, PEOPLE_HIGH, box.size.z)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.collision_mask = PhysicsLayers.BODIES
	query.transform = house.global_transform * Transform3D(Basis.IDENTITY, Vector3(box.get_center().x, floor_y + PEOPLE_HIGH / 2.0, box.get_center().z))
	var to_house := house.global_transform.affine_inverse()
	for hit in house.get_world_3d().direct_space_state.intersect_shape(query, MOST_CRUSHED):
		var body := hit["collider"] as Node3D
		var health := HealthComponent.find_on(body)
		if health != null and not health in hurt and _is_under(to_house * body.global_position, footprint):
			hurt.append(health)
			health.server_apply_damage(damage, null, &"", &"crush")


static func _is_under(at: Vector3, footprint: PackedVector2Array) -> bool:
	for column in footprint:
		if column.distance_to(Vector2(at.x, at.z)) < UNDER:
			return true
	return false


## `crush_damage` for a part of `crush_weight` a square metre fallen `crush_drop` metres, as
## much less as it is lighter or falls less far.
static func damage_of(part: Dictionary, cfg: Dictionary) -> float:
	var size: Vector3 = (part["box"] as AABB).size
	var weight := float(part["kilos"]) / maxf(size.x * size.z, 0.01)
	return float(cfg["crush_damage"]) * clampf(weight / float(cfg["crush_weight"]), 0.0, 1.0) * clampf(float(part["drop"]) / float(cfg["crush_drop"]), 0.0, 1.0)
