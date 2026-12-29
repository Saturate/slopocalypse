class_name RoundFlights
extends Node
## Every round in the air (#566). The server flies them (`Ballistics`, in Rust), decides what
## each hits and replays it; `weapon.fired` says a round left a gun, `weapon.landed` that it hit
## something or was spent, once for each thing it went through. People are hit where the shooter
## saw them: a shot looks back by the shooter's round trip and the moment others are shown late.

const CONFIG := "res://modules/weapons/data/ballistics.json"
const NET_CONFIG := "res://data/net.json"
const REQUIRED := {"gravity": TYPE_FLOAT, "max_metres": TYPE_FLOAT, "max_seconds": TYPE_FLOAT, "default_speed_mps": TYPE_FLOAT, "zero_metres": TYPE_FLOAT, "zero_sidearm_metres": TYPE_FLOAT, "scope_zeros_metres": TYPE_ARRAY, "max_rewind_ms": TYPE_FLOAT, "far_damage_share": TYPE_FLOAT, "trail_metres": TYPE_FLOAT, "trail_alpha": TYPE_FLOAT, "tracer_metres": TYPE_FLOAT}
const GROUP := &"round_flights"
const TICK := 1.0 / 60.0
## Rounds passing nearer than this to someone's middle are told as `weapon.near_miss`; who
## minds how near is up to them.
const NEAR_MISS := 3.0
## A round can't go through more things than this in its whole flight.
const MOST_LAYERS := 12
## With no round in the air, everyone's place is noted this often: in between is worked out.
const IDLE_TICKS := 3

static var _config: Dictionary = {}
static var _elevations: Dictionary[Vector3, float] = {}
static var _plain: Dictionary[String, Dictionary] = {}
static var _next := 1

## Round id -> what the server needs to judge its hits, or, on a client, who fired it.
var _flights: Dictionary[int, Dictionary] = {}
var _ballistics := Ballistics.new()
var _query := PhysicsRayQueryParameters3D.new()
var _people: Dictionary[int, PlayerController] = {}
var _smooth_delay := 0.0
## The physics frame `_record` last ran in.
var _recorded := -1000


static func config() -> Dictionary:
	if _config.is_empty():
		var data: Variant = Data.load_json(CONFIG)
		if data is Dictionary and Data.require(CONFIG, data, REQUIRED):
			_config = data
	return _config


## The flights `weapon` fires into: the weapons module's, or the gun's own when it is used
## without one.
static func of(weapon: Node) -> RoundFlights:
	for node in weapon.get_tree().get_nodes_in_group(GROUP):
		if node.multiplayer == weapon.multiplayer and not node.is_queued_for_deletion():
			return node as RoundFlights
	var own := RoundFlights.new()
	own.name = "RoundFlights"
	weapon.add_child(own)
	return own


## How far over the line of sight a round leaves to cross it at `zero` metres, radians.
static func elevation(speed: float, drag: float, zero: float) -> float:
	var key := Vector3(speed, drag, zero)
	if not _elevations.has(key):
		_elevations[key] = Ballistics.elevation(speed, drag, float(config()["gravity"]), zero)
	return _elevations[key]


static func time_to(speed: float, drag: float, metres: float) -> float:
	return Ballistics.time_to(speed, drag, float(config()["gravity"]), metres)


func _ready() -> void:
	add_to_group(GROUP)
	# Before any gun fires this tick: a new round has already flown its first stretch.
	process_physics_priority = -100
	var cfg := config()
	var player: Variant = Data.load_json(HeadHitbox.PLAYER_CONFIG)
	var net: Variant = Data.load_json(NET_CONFIG)
	_smooth_delay = float((net as Dictionary).get("smooth_delay", 0.0)) if net is Dictionary else 0.0
	_ballistics.setup(cfg["gravity"], cfg["max_metres"], cfg["max_seconds"], player["radius"], player["head_hit"]["near"], NEAR_MISS, float(cfg["max_rewind_ms"]) / 1000.0)
	_query.collision_mask = PhysicsLayers.BULLETS


func _physics_process(_delta: float) -> void:
	if not multiplayer.is_server():
		_forget_spent()
		return
	# The past only matters to someone who sees it late, or to a round already flying.
	if _ballistics.count() == 0 and (multiplayer.get_peers().is_empty() or Engine.get_physics_frames() - _recorded < IDLE_TICKS):
		return
	var prof := Prof.start()
	_record()
	if _ballistics.count() > 0:
		_judge(_ballistics.step(TICK, _space(), _query))
	Prof.stop(&"weapons/round_flights:physics", prof)


## The ids of the rounds in the air.
func in_flight() -> Array[int]:
	return _flights.keys()


func _space() -> PhysicsDirectSpaceState3D:
	return get_viewport().find_world_3d().direct_space_state


## Where everyone who can be hit stands. The rays skip them: Rust checks them where the
## shooter saw them.
func _record() -> void:
	_recorded = Engine.get_physics_frames()
	_people.clear()
	var ids := PackedInt64Array()
	var feet := PackedVector3Array()
	var heights := PackedFloat32Array()
	var skip: Array[RID] = []
	for node in get_tree().get_nodes_in_group(HeadHitbox.GROUP):
		var person := node as PlayerController
		if person == null or person.multiplayer != multiplayer or not HeadHitbox.hittable(person):
			continue
		var id := person.get_instance_id()
		_people[id] = person
		ids.append(id)
		feet.append(person.global_position)
		heights.append(person.height())
		skip.append(person.get_rid())
	_query.exclude = skip
	_ballistics.record(Engine.get_physics_frames() * TICK, ids, feet, heights)


## Server: a round leaves `weapon` along `direction` (its elevation already in). `shot` is what
## it does: `round` (rounds.json), `damage`, `penetration`, `tracer`.
func server_launch(weapon: HitscanWeapon, from: Vector3, velocity: Vector3, shot: Dictionary) -> int:
	var id := _next
	_next += 1
	var holder := weapon.holder
	var drag := float((shot["round"] as Dictionary).get("drag", 0.0))
	_flights[id] = {"weapon": weapon, "holder": holder, "team": HitscanWeapon.team_of(holder) if holder != null else "", "origin": from, "reach": float(weapon.stats.get("range", 0.0)), "from": from, "scale": 1.0, "passes": 0, "peers": HitscanWeapon.replay_peers(holder), "tracer": shot["tracer"], "round": shot["round"], "damage": shot["damage"], "penetration": shot["penetration"]}
	weapon.replay_fired(id, from, velocity, drag, bool(shot["tracer"]))
	if _recorded != Engine.get_physics_frames():
		_record()
	_ballistics.launch(id, holder.get_instance_id() if holder != null else 0, from, velocity, drag, _lag_of(holder))
	_judge(_ballistics.step_one(id, TICK, _space(), _query))
	return id


## How far behind the server `shooter` sees everyone, seconds: 0 for soldiers and for anyone
## playing on the server itself.
func _lag_of(shooter: PlayerController) -> float:
	if shooter == null or not shooter.is_in_group(&"players"):
		return 0.0
	var peer := int(shooter.get_meta(&"peer_id", 1))
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if enet == null or not multiplayer.get_peers().has(peer):
		return 0.0
	return rewind_seconds(enet.get_peer(peer).get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME), _smooth_delay)


## How far back a shot looks for a shooter whose messages take `trip_ms` there and back and who
## sees others `shown_late` seconds late, up to the most the data allows.
static func rewind_seconds(trip_ms: float, shown_late: float) -> float:
	return minf(trip_ms / 1000.0 + shown_late, float(config()["max_rewind_ms"]) / 1000.0)


## The share of its damage a round still does `flown` metres out: all of it within its gun's
## range, then less, down to `far_damage_share` at twice the range and beyond.
static func damage_share(flown: float, reach: float) -> float:
	if reach <= 0.0:
		return 1.0
	return lerpf(1.0, float(config()["far_damage_share"]), clampf(flown / reach - 1.0, 0.0, 1.0))


## `{speed, drag}` of the plain round of `calibre`, read once.
static func plain_flight(calibre: String) -> Dictionary:
	if not _plain.has(calibre):
		var round := HitscanWeapon.round_data(HitscanWeapon.plain_round_of(calibre))
		_plain[calibre] = {"speed": float(round.get("speed_mps", config()["default_speed_mps"])), "drag": float(round.get("drag", 0.0))}
	return _plain[calibre]


func _judge(events: Array[Dictionary]) -> void:
	for event in events:
		var id := int(event["id"])
		if not _flights.has(id):
			continue
		match str(event["kind"]):
			"near":
				_near_miss(_flights[id], id, event)
			"touch":
				_touch(id, event)
			"gone":
				_land(id, event["to"], null, null, 0.0, {}, true)


func _near_miss(flight: Dictionary, id: int, event: Dictionary) -> void:
	var body: Variant = instance_from_id(int(event["body"]))
	if body is PlayerController and is_instance_valid(flight["holder"]):
		EventBus.publish(&"weapon.near_miss", {"round": id, "holder": flight["holder"], "body": body, "point": event["point"], "distance": event["distance"], "from": flight["from"]})


func _touch(id: int, event: Dictionary) -> void:
	var from: Vector3 = event["from"]
	var to: Vector3 = event["to"]
	var share := float(event["share"])
	var hit: Dictionary = event["hit"]
	var struck: Dictionary = {}
	if not hit.is_empty():
		struck = {"collider": hit["collider"], "point": hit["position"], "shift": Vector3.ZERO, "headshot": false}
	for near: Dictionary in event["bodies"]:
		var person := _people.get(int(near["body"])) as PlayerController
		var found := _meets(person, near, from, to, str(_flights[id]["team"]))
		if not found.is_empty() and float(found["share"]) <= share:
			share = found["share"]
			struck = found
	if struck.is_empty():
		if bool(event["spent"]):
			_land(id, to, null, null, 0.0, {}, true)
		return
	_strike(id, struck, (to - from).normalized(), float(event["seconds"]) * (1.0 - share))


## Whether the round meets `person`: `{collider, point, shift, headshot, share}`, or {}. Bodies
## collide as capsules, which the drawn head pokes out of when leaning or crouched, and whose
## front lies ahead of the head: so the head is checked first, and a round entering the capsule
## level with it goes on through the capsule to the head inside (#596).
func _meets(person: PlayerController, near: Dictionary, from: Vector3, to: Vector3, team: String) -> Dictionary:
	if person == null or not is_instance_valid(person) or not HeadHitbox.hittable(person):
		return {}
	var shift: Vector3 = near["shift"]
	var entry := float(near["entry"])
	var way := to - from
	var found := {"collider": person, "shift": shift, "headshot": true}
	# A teammate's head the round can't hurt doesn't stop it: it passed beside their capsule.
	if HitscanWeapon.spares(team, person):
		return {} if entry < 0.0 else found.merged({"share": entry, "point": from + way * entry, "headshot": false}, true)
	var head := HeadHitbox.entry(person, from + shift, to + shift)
	if head >= 0.0 and (entry < 0.0 or head <= entry):
		return found.merged({"share": head, "point": from + way * head})
	if entry < 0.0:
		return {}
	var skin := from + way * entry
	if HeadHitbox.at_head_level(person, skin + shift):
		var beyond := skin + way.normalized() * HeadHitbox.capsule_depth(person)
		var inside := HeadHitbox.entry(person, skin + shift, beyond + shift)
		if inside >= 0.0:
			return found.merged({"share": entry, "point": skin.lerp(beyond, inside)})
	return found.merged({"share": entry, "point": skin, "headshot": false}, true)


## The round meets something: what it does there, and whether it goes on through. It goes on
## while its penetration beats each layer (`bullet_exit(point, direction, damage, penetration)`
## answers `{exit, scale}`, or {} to stop it) and stops at a person.
func _strike(id: int, struck: Dictionary, way: Vector3, left: float) -> void:
	var flight := _flights[id]
	var collider: Object = struck["collider"]
	var point: Vector3 = struck["point"]
	var health := HealthComponent.find_on(collider as Node) if collider is Node else null
	var holder: PlayerController = flight["holder"] if is_instance_valid(flight["holder"]) else null
	flight["share"] = damage_share((flight["origin"] as Vector3).distance_to(point), float(flight["reach"]))
	if health != null and health.get_parent() != holder and HitscanWeapon.spares(str(flight["team"]), health.get_parent()):
		health = null
	if health != null:
		var hurt := HitscanWeapon.server_hurt(health, holder, flight, point + (struck["shift"] as Vector3), way, bool(struck["headshot"]))
		# Told where they are now, or the blood would hang where they were.
		_land(id, point + (struck["shift"] as Vector3), collider, health.get_parent(), float(hurt["damage"]), hurt, true)
		return
	var carried := float(flight["damage"]) * float(flight["scale"]) * float(flight["share"])
	var exit: Dictionary = {}
	if collider != null and collider.has_method(&"bullet_exit") and int(flight["passes"]) < MOST_LAYERS:
		var answer: Variant = collider.call(&"bullet_exit", point, way, carried, float(flight["penetration"]))
		exit = answer if answer is Dictionary else {}
	_land(id, point, collider, null, 0.0, {"carried": carried}, exit.is_empty())
	if exit.is_empty() or not _flights.has(id):
		return
	flight["from"] = exit["exit"]
	flight["scale"] = float(flight["scale"]) * float(exit.get("scale", 1.0))
	flight["penetration"] = maxf(0.0, float(flight["penetration"]) - float(exit.get("resistance", 0.0)))
	flight["passes"] = int(flight["passes"]) + 1
	_ballistics.carry_on(id, exit["exit"])
	_judge(_ballistics.step_one(id, left, _space(), _query))


## Tells everyone what became of a stretch of the round's way; `last` when it goes no further.
func _land(id: int, to: Vector3, collider: Object, target: Node, damage: float, hurt: Dictionary, last: bool) -> void:
	var flight := _flights[id]
	var told := [id, flight["from"], to, damage, String(target.get_path()) if target != null else "", String((collider as Node).get_path()) if collider is Node else "", int(flight["passes"]) > 0, float(hurt.get("carried", float(flight["damage"]) * float(flight["scale"]))), bool(hurt.get("headshot", false)), int(hurt.get("armour", 0)), last, collider != null]
	if last:
		_ballistics.end(id)
	_replay_landed.callv(told)
	var here := multiplayer.get_peers()
	var peers: Array = (flight["peers"] as Array).filter(func(peer: int) -> bool: return here.has(peer))
	for peer: int in peers:
		_replay_landed.rpc_id.callv([peer] + told)
	NetStats.add(&"rpc/landed", NetStats.size_of(told) * peers.size())


## Everywhere: remembers who fired round `id` until it lands.
func remember(id: int, weapon: HitscanWeapon, tracer: bool) -> void:
	if not _flights.has(id):
		_flights[id] = {"weapon": weapon, "holder": weapon.holder, "tracer": tracer, "until": Time.get_ticks_msec() + int((float(config()["max_seconds"]) + 1.0) * 1000.0)}


## A client forgets rounds whose end it was never told.
func _forget_spent() -> void:
	for id: int in _flights.keys():
		if _flights[id].has("until") and Time.get_ticks_msec() > int(_flights[id]["until"]):
			_flights.erase(id)


## `from`-`to`: the stretch since it left the gun or the last thing it went through (`through`).
## `damage` is what the hit dealt, `round_damage` what the round carried there (gore and walls go
## by it), `armour` what armour made of it (HitscanWeapon.ARMOUR_*). `struck`: it hit something,
## which a client far from there may not have loaded (`collider` is null then).
@rpc("authority", "call_remote", "reliable")
func _replay_landed(id: int, from: Vector3, to: Vector3, damage: float, target_path: String, collider_path: String, through: bool, round_damage: float, headshot: bool, armour: int, last: bool, struck: bool) -> void:
	var flight: Dictionary = _flights.get(id, {})
	var weapon: Variant = flight.get("weapon")
	var holder: Variant = flight.get("holder")
	if last:
		_flights.erase(id)
	EventBus.publish(&"weapon.landed", {
		"round": id,
		"weapon": weapon if is_instance_valid(weapon) else null,
		"holder": holder if is_instance_valid(holder) else null,
		"from": from, "to": to,
		"target": get_node_or_null(target_path) if not target_path.is_empty() else null,
		"collider": get_node_or_null(collider_path) if not collider_path.is_empty() else null,
		"damage": damage, "through": through, "round_damage": round_damage, "headshot": headshot,
		"tracer": bool(flight.get("tracer", false)), "armour": armour, "last": last, "struck": struck,
	})
