class_name CityCollapse
extends Node
## Server: what blasts leave hanging in the city's houses comes down (docs/decisions/0036).
## After every hole the house works out, on a thread, what nothing holds up any more. It
## groans first, so people inside get a moment to run, then the parts are cut out for
## everyone (`city.building_fell`) and whoever is under them is hurt. A fall may leave more
## hanging, so the house is asked again until it stands.

const REQUIRED := {"strength": TYPE_FLOAT, "warns_at": TYPE_FLOAT, "warning_seconds": TYPE_FLOAT, "crush_damage": TYPE_FLOAT, "crush_weight": TYPE_FLOAT, "crush_drop": TYPE_FLOAT, "dust_weight": TYPE_FLOAT, "most_dust": TYPE_FLOAT, "great_weight": TYPE_FLOAT, "crumb_weight": TYPE_FLOAT, "chunk_area": TYPE_FLOAT, "pieces_per_m2": TYPE_FLOAT, "breaks_up_at": TYPE_FLOAT, "rubble_weight": TYPE_FLOAT, "rubble_reach": TYPE_FLOAT, "rubble_dust": TYPE_FLOAT, "dust_colour": TYPE_ARRAY}
## People are looked for this far up from where a part lands, metres.
const PEOPLE_HIGH := 2.0
const MOST_CRUSHED := 32
## Someone this far, metres, from the middle of a 0.6 m column of a part is under it.
const UNDER := 0.6
## What lands higher than this over the street stays up there, in bits.
const ON_THE_STREET := 1.5
## Places in a part looked at for what its rubble is made of, and how many kinds a heap keeps.
const LOOKS := 400
const KINDS_A_PART := 12
## Darker than this it was in the fire, and the share of that which stays so.
const SOOTY := 0.16
const SOOT_KEPT := 0.25
const MOST_KINDS := 24
## Over the heap, metres, where whoever it would have buried is put.
const ON_TOP := 0.1
## How far out into the street its dust starts, metres.
const DUST_OUT := 5.0
## How far round someone, and round the middle of a car, the heap must be under them.
const BODY_REACH := 0.35
const CAR_REACH := 2.4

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
## {at (when), house, part, footprint, hurt (by this fall so far)}, for who is under it then;
## and {at, house, tips, materials, colours} once all of a fall is down, for its rubble.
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
			if entry.has("tips"):
				_pile_up(entry)
			else:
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
	var rubble := {"at": _clock, "house": id, "tips": PackedVector4Array(), "materials": PackedInt32Array(), "colours": PackedColorArray()}
	for part: Dictionary in parts:
		var footprint: PackedVector2Array = part["footprint"]
		# Only for here: nobody else asks who is under it.
		part.erase("footprint")
		if not part["crumb"]:
			_landing.append({"at": _clock + sqrt(2.0 * float(part["drop"]) / _gravity), "house": id, "part": part, "footprint": footprint, "hurt": hurt})
			_add_rubble(rubble, part, footprint)
	if not (rubble["tips"] as PackedVector4Array).is_empty() and not (rubble["colours"] as PackedColorArray).is_empty():
		_landing.append(rubble)
	Net.server_broadcast(&"city.building_fell", {"house": id, "parts": parts})
	shaken(id)


## Adds what `part`, still standing, leaves in the street to `rubble` (as in `_landing`).
func _add_rubble(rubble: Dictionary, part: Dictionary, footprint: PackedVector2Array) -> void:
	var box: AABB = part["box"]
	if box.position.y - float(part["drop"]) > ON_THE_STREET or footprint.is_empty():
		return
	var model := site.houses[rubble["house"]].model
	var litres := 1000.0 * float(part["kilos"]) / float(config["rubble_weight"]) / footprint.size()
	var reach := float(config["rubble_reach"])
	# A wall goes out into its street; what comes straight down goes out on both sides.
	var middle := box.get_center().z
	var one_way := absf(middle) > box.size.z / 2.0
	var tips: PackedVector4Array = rubble["tips"]
	for column in footprint:
		tips.append(Vector4(column.x, column.y, litres, signf(middle if one_way else column.y) * reach))
	rubble["tips"] = tips
	rubble["at"] = maxf(float(rubble["at"]), _clock + sqrt(2.0 * float(part["drop"]) / _gravity))
	var materials: PackedInt32Array = rubble["materials"]
	var colours: PackedColorArray = rubble["colours"]
	var glass := VoxMaterials.index_of("window_glass")
	var tone: Array = config["dust_colour"]
	var dust := Color(float(tone[0]), float(tone[1]), float(tone[2]))
	var found := 0
	for i in LOOKS:
		if found >= KINDS_A_PART or colours.size() >= MOST_KINDS:
			break
		var column := footprint[randi() % footprint.size()]
		var at := Vector3(column.x, box.position.y + randf() * box.size.y, column.y)
		# Every other one from the street side, which is the colour the house is known by.
		if i % 2 == 0:
			at.z = CityBuilding.outer_face(model, box, at.x, at.y, signf(middle))
			if is_nan(at.z):
				continue
		var colour := model.colour_at(at)
		# Most of what a blast blackened broke open as it fell and shows clean inside.
		if colour.a > 0.0 and model.material_at(at) != glass and (colour.get_luminance() > SOOTY or randf() < SOOT_KEPT):
			found += 1
			materials.append(model.material_at(at))
			colours.append(colour.lerp(dust, float(config["rubble_dust"])))
	rubble["materials"] = materials
	rubble["colours"] = colours


## What fell lies round the house, on top of what lay there, and nobody is left under it.
func _pile_up(fallen: Dictionary) -> void:
	var house := site.houses[fallen["house"]]
	var before := house.rubble
	var old_materials: PackedInt32Array = before.get("materials", PackedInt32Array())
	var old_colours: PackedColorArray = before.get("colours", PackedColorArray())
	var materials := (old_materials + (fallen["materials"] as PackedInt32Array)).slice(-MOST_KINDS)
	var colours := (old_colours + (fallen["colours"] as PackedColorArray)).slice(-MOST_KINDS)
	var seed := int(before.get("seed", randi()))
	var heap := house.model.pile(before.get("heap", {}), _houses_beside(house), fallen["tips"], seed)
	Net.server_broadcast(&"city.rubble", {"house": fallen["house"], "rubble": {"heap": heap, "materials": materials, "colours": colours, "seed": seed}})
	var to_house := house.global_transform.affine_inverse()
	var heights := VoxelModel.heap_heights(heap)
	for group: StringName in [&"players", &"enemies", &"civilians", &"vehicles"]:
		for node in get_tree().get_nodes_in_group(group):
			var body := node as Node3D
			if body == null or _is_riding(body):
				continue
			var at := to_house * body.global_position
			var top := RubbleHeap.highest_near(heap, heights, at, CAR_REACH if group == &"vehicles" else BODY_REACH)
			if at.y < top and at.y > -1.0:
				_lift(body, house.global_transform * Vector3(at.x, top + ON_TOP, at.z))


## Someone in a car: they go where it goes, and their own place is where they got in.
func _is_riding(body: Node3D) -> bool:
	for car in get_tree().get_nodes_in_group(&"vehicles"):
		if car.has_method(&"seat_of") and car.call(&"seat_of", body) != &"":
			return true
	return false


## The other houses as `house` sees them from above, for VoxelModel.pile.
func _houses_beside(house: CityBuilding) -> PackedVector4Array:
	var out := PackedVector4Array()
	var to_house := house.global_transform.affine_inverse()
	for id in site.houses:
		var other := site.houses[id]
		if other != house:
			var box := to_house * other.global_transform * other.bounds()
			out.append(Vector4(box.position.x, box.position.z, box.end.x, box.end.z))
	return out


func _lift(body: Node3D, to: Vector3) -> void:
	if body is PlayerController:
		EventBus.publish(&"player.move_requested", {"player": body, "position": to})
	else:
		body.global_position = to


## Everyone `part` lands on is hurt by its weight and how far it fell, once a fall, and it
## raises dust.
func _crush(id: String, part: Dictionary, footprint: PackedVector2Array, hurt: Array[HealthComponent]) -> void:
	var house := site.houses[id]
	var box: AABB = part["box"]
	var floor_y := box.position.y - float(part["drop"])
	var middle := house.global_transform * Vector3(box.get_center().x, floor_y, box.get_center().z)
	var great := float(part["kilos"]) > float(config["great_weight"])
	for i in clampi(ceili(float(part["kilos"]) / float(config["dust_weight"])), 0, int(config["most_dust"])):
		# Rolling out into the street and up the front, not a bank along its foot.
		var out := signf(box.get_center().z) * randf_range(0.0, DUST_OUT)
		if great:
			out = randf_range(-0.6, 0.6) * box.size.z
		var along := Vector3(randf_range(-0.45, 0.45) * box.size.x, 0.5 + randf() * randf() * box.size.y * 0.6, out)
		EventBus.publish(&"smoke.wanted", {"position": middle + house.global_basis * along, "kind": "great_collapse" if great else "collapse"})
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
