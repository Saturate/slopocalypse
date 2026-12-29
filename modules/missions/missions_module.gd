extends Node
## Home base and the mission run. The players' camp is home: a mission board inside the
## fence offers a few missions, and the transport parked by the gate rides everyone at home
## out to the chosen mission's drop-off; the car waiting there rides them back. Board and
## transport stand on their spots in the camp's layout (CampLayout, carried by
## `world.ready`). The server owns the run (`home`, then `in_mission` until nobody is out
## any more) and tells everyone through `missions.*` topics.
##
## Each mission goes to one of the map's sites (a farm, a cabin, a mast; MissionSites) or,
## where none fits, a spot beside the highway. Its zone centres on that place with mission
## buildings round it (MissionLayout); the drop-off is beside the road where the site's
## track meets it, so the group walks or drives up the track. Each mission is of one kind,
## a MissionType script named in data (Smash & Grab, Clean Sweep, ...). The kind lays
## out its content and decides when the job is done; riding home then pays everyone who rode
## home in tokens. This module only knows the run, the zone, the buildings, crates, pay and
## markers, plus hazards any mission can ask for in its data: buried mines around the
## buildings (`mines`) and tripwires across their doors (`tripwires`), with warning signs.

const CONFIG := "res://modules/missions/data/missions.json"
## Draws before `random_spot` settles for a claimed spot: with a site's pad or the city
## covering at most half a zone, the chance all of them land on it is under one in a thousand.
const RANDOM_SPOT_TRIES := 10
## Draws for a patrol or mine spot off claimed ground before giving up on it.
const OPEN_SPOT_TRIES := 6
const REQUIRED := {
	"home_radius": TYPE_FLOAT, "reach": TYPE_FLOAT, "ride_fade_seconds": TYPE_FLOAT,
	"ride_home_reach": TYPE_FLOAT, "drop_spread": TYPE_FLOAT, "dropoff_side": TYPE_FLOAT, "dropoff": TYPE_DICTIONARY, "offered": TYPE_FLOAT,
	"seed": TYPE_FLOAT, "missions": TYPE_ARRAY, "zone": TYPE_DICTIONARY, "types": TYPE_DICTIONARY,
	"codenames": TYPE_DICTIONARY, "buildings": TYPE_DICTIONARY, "starting_tokens": TYPE_FLOAT,
}
## How squarely you must face the board or a car to use it.
const FACING := 0.7
## How high the board's middle is, and how much further off than the reach it can be read.
const BOARD_MIDDLE := 1.2
const BOARD_ROOM := 1.5
## The first row of riders is set down this far ahead of the drop-off, clear of the lorry's nose.
const SET_DOWN := TruckParts.NOSE + 1.0
const MARKER_COLOUR := Color(1.0, 0.85, 0.5)
const MARKER_PIXEL_SIZE := 0.0008
## Markers are faint, and fade out over `MARKER_FADE` metres as you come within
## `MARKER_NEAR` of them: they point the way, the last bit you find yourself.
const MARKER_ALPHA := 0.55
const MARKER_NEAR := 10.0
const MARKER_FADE := 8.0
## Trees are cleared this far around a building's footprint.
const CLEARING_MARGIN := 4.0
## Without a camp layout: board and transport this far off the spawn (the trader's stall
## stands on the other side), so nothing stands on the spawn or in each other.
const FALLBACK_SPOTS := {"board": Vector3(0.0, 0.0, 4.0), "transport": Vector3(0.0, 0.0, -6.0)}
const HOME := "home"
const IN_MISSION := "in_mission"

var config: Dictionary = {}
## Everywhere: the offered missions, the chosen one (or empty) and the run state, as the
## server last said.
var offers: Array = []
var current: Dictionary = {}
var state := HOME
## Everywhere: the zone's centre and its buildings as layout entries while a run is on.
var zone := Vector3.ZERO
## Server: how far the zone reaches from `zone`, set when it opens.
var _zone_radius := 0.0
## Server: the map's sites (VoxelWorld.map_site_list), read when the world is ready; empty
## on the flat test world.
var sites: Array = []
var buildings: Array = []
## This instance's own player's tokens, as the server last said.
var my_tokens := 0
## Server: rolls for the run (strike spots, guard posts), seeded per run.
var rng := RandomNumberGenerator.new()

var _spawn := Vector3.ZERO
## The players' camp (home), from `world.ready`; null until then or without a usable config.
var _camp: CampLayout
var _board: MissionBoard
var _transport: TransportCar
var _dropoff_car: TransportCar
## The mission the drop-off car stands for (the server sets `current` before it hears its
## own broadcast, so compare with this instead).
var _placed_for: Dictionary = {}
var _building_nodes: Array[MissionBuilding] = []
## Everywhere: the fence round a mission at a site (MissionLayout.fence), and which mission
## and layout it was put up for, so a broadcast of the same buildings leaves it standing.
var _fence_nodes: Array[VoxPiece] = []
var _fenced_for := ""
## Everywhere while a run is on: the kind of mission being run.
var _type: MissionType
## Server: peers out on the mission; how many runs have ended (rolls the next offers);
## crates the run put in the zone; peer -> tokens.
var _out: Dictionary = {}
var _runs := 0
var _crates: Array[Node3D] = []
var _mine_spawner := MultiplayerSpawner.new()
var _mines_spawned := 0
var _tokens: Dictionary = {}


func _ready() -> void:
	add_to_group(&"missions_api")
	var parsed: Variant = Data.load_json(CONFIG)
	if not parsed is Dictionary or not Data.require(CONFIG, parsed, REQUIRED):
		return
	config = parsed
	offers = roll_offers(config, int(config["seed"]))
	# Mines and wires are made by the server and replicated, so everyone sees the same ones.
	_mine_spawner.name = "MineSpawner"
	_mine_spawner.spawn_path = NodePath("..")
	_mine_spawner.spawn_function = _make_mine
	add_child(_mine_spawner)
	EventBus.subscribe(&"weapon.landed", _on_weapon_fired)
	EventBus.subscribe(&"explosion", _on_explosion)
	EventBus.subscribe(&"missions.building_broken", _on_building_broken)
	EventBus.subscribe(&"missions.panes_broken", _on_panes_broken)
	EventBus.subscribe(&"missions.bricks_knocked", _on_bricks_knocked)
	EventBus.subscribe(&"missions.voxel_edits", _on_voxel_edits)
	EventBus.subscribe(&"world.ready", _on_world_ready)
	EventBus.subscribe(&"player.interact", _on_player_interact)
	EventBus.subscribe(&"player.spawned", _on_player_spawned)
	EventBus.subscribe(&"player.respawned", _on_player_respawned)
	EventBus.subscribe(&"missions.changed", _on_changed)
	Net.peer_joined.connect(_on_peer_joined)
	Net.peer_left.connect(_on_peer_left)


func _exit_tree() -> void:
	EventBus.unsubscribe(&"world.ready", _on_world_ready)
	EventBus.unsubscribe(&"player.interact", _on_player_interact)
	EventBus.unsubscribe(&"player.spawned", _on_player_spawned)
	EventBus.unsubscribe(&"player.respawned", _on_player_respawned)
	EventBus.unsubscribe(&"missions.changed", _on_changed)
	EventBus.unsubscribe(&"weapon.landed", _on_weapon_fired)
	EventBus.unsubscribe(&"explosion", _on_explosion)
	EventBus.unsubscribe(&"missions.building_broken", _on_building_broken)
	EventBus.unsubscribe(&"missions.panes_broken", _on_panes_broken)
	EventBus.unsubscribe(&"missions.bricks_knocked", _on_bricks_knocked)
	EventBus.unsubscribe(&"missions.voxel_edits", _on_voxel_edits)
	if Net.peer_joined.is_connected(_on_peer_joined):
		Net.peer_joined.disconnect(_on_peer_joined)
	if Net.peer_left.is_connected(_on_peer_left):
		Net.peer_left.disconnect(_on_peer_left)


## `offered` missions rolled from the config with `seed`: each picks a template (no repeats
## while there are enough) and a place for it among `sites` (MissionSites.pick: of the
## template's kinds, within its distance of `home`, never a site another offer has), keeps
## the template's own fields, rolls its payout and any other `[min, max]` count (guards), and
## gets a codename. `site` is the place's MissionSites.describe, or empty for a roadside
## spot; `distance` is the site's from `home`, or for a roadside spot rolled from the
## template's range as metres along the highway. A template with no place this time is
## passed over.
static func roll_offers(cfg: Dictionary, seed_value: int, map_sites: Array = [], home := Vector3.ZERO) -> Array:
	var rng_ := RandomNumberGenerator.new()
	rng_.seed = seed_value
	var templates: Array = (cfg.get("missions", []) as Array).duplicate()
	var names: Dictionary = cfg.get("codenames", {})
	var first: Array = names.get("first", ["Grey"])
	var second: Array = names.get("second", ["Fox"])
	var types: Dictionary = cfg.get("types", {})
	var out := []
	var used := {}
	var tries := 0
	# Every template twice over: enough to fill the board when some have no place this time.
	var most := ((cfg.get("missions", []) as Array).size() + 1) * 2
	while out.size() < int(cfg.get("offered", 3)) and tries < most:
		tries += 1
		if templates.is_empty():
			templates = (cfg.get("missions", []) as Array).duplicate()
		if templates.is_empty():
			break
		var t: Dictionary = templates.pop_at(rng_.randi_range(0, templates.size() - 1))
		var where := MissionSites.pick(t, map_sites, home, used, rng_)
		if where == MissionSites.NOWHERE:
			continue
		var offer := t.duplicate(true)
		var kind: Dictionary = types.get(str(t.get("type", "")), {})
		offer.merge(kind.get("defaults", {}), false)
		offer["type_name"] = str(kind.get("name", t.get("type", "")))
		offer["codename"] = "Operation %s %s" % [first[rng_.randi_range(0, first.size() - 1)], second[rng_.randi_range(0, second.size() - 1)]]
		offer["id"] = "%s:%s" % [t.get("type", ""), t.get("place", "")]
		for key: String in ["distance", "payout"]:
			var r: Array = t.get(key, [100.0, 200.0])
			offer[key] = snappedf(rng_.randf_range(float(r[0]), float(r[1])), 10.0)
		offer["site"] = {}
		if where >= 0:
			used[where] = true
			offer["site"] = MissionSites.describe(map_sites[where], where, cfg)
			offer["distance"] = snappedf(MissionSites.distance(map_sites[where], home), 10.0)
		for key: String in ["guards", "patrols", "mines", "tripwires"]:
			if t.get(key) is Array:
				offer[key] = rng_.randi_range(int(t[key][0]), int(t[key][1]))
		out.append(offer)
	return out


## Server: the board's offers for `seed_value`, at the map's sites. A roadside offer further
## out than the highway runs (less the zone's way on past the drop-off) is brought back onto
## it, and one whose spot is claimed ground (a warehouse by the road) moves along to clear ground.
func _roll(seed_value: int) -> Array:
	var rolled := roll_offers(config, seed_value, sites, _spawn)
	var ground := get_tree().get_first_node_in_group(&"ground")
	var length := float(ground.call(&"road_length")) if ground != null and ground.has_method(&"road_length") else INF
	var roadside: Dictionary = config.get("roadside", {})
	var ahead := float(roadside.get("ahead", 0.0))
	var clear := float(roadside.get("clear", 20.0))
	for offer: Dictionary in rolled:
		if (offer["site"] as Dictionary).is_empty():
			var most := maxf(length - ahead, 0.0)
			var is_clear := func(metres: float) -> bool: return not claimed(place_of(offer.merged({"distance": metres}, true))["centre"], clear)
			offer["distance"] = MissionSites.clear_distance(snappedf(clampf(float(offer["distance"]), 0.0, most), 10.0), most, float(roadside.get("step", 20.0)), is_clear)
	return rolled


## Where `mission` happens (MissionSites): its site's place, or a spot beside the highway
## `distance` metres out when it has none. {centre, footprint, toward, dropoff, up, across,
## car_off, facing}.
func place_of(mission: Dictionary) -> Dictionary:
	var site: Dictionary = mission.get("site", {})
	if not site.is_empty():
		return MissionSites.at_site(site, config)
	var roadside: Dictionary = config.get("roadside", {})
	var off := float(mission.get("roadside_off", roadside.get("off_road", 45.0)))
	var ahead := float(mission.get("roadside_ahead", roadside.get("ahead", 40.0)))
	return MissionSites.roadside(_road_at, float(mission.get("distance", 0.0)), ahead, off, config)


## Where a mission sets the group down: on its site's own track a short walk out of the zone
## (see MissionSites), or beside the highway.
func dropoff_of(mission: Dictionary) -> Vector3:
	var at: Vector3 = place_of(mission)["dropoff"]
	at.y = ground_y(at.x, at.z)
	return at


func _on_world_ready(payload: Dictionary) -> void:
	_spawn = payload.get("spawn", Vector3.ZERO)
	var ground := get_tree().get_first_node_in_group(&"ground")
	sites = ground.call(&"map_site_list") if ground != null and ground.has_method(&"map_site_list") else []
	# Offers rolled before the map was there knew no sites; the server rolls them again.
	if multiplayer.is_server() and state == HOME and current.is_empty():
		offers = _roll(int(config["seed"]) + _runs)
		_broadcast()
	_camp = CampLayout.of_ready(payload)
	var camp := _camp
	_board = MissionBoard.new()
	_board.name = "MissionBoard"
	add_child(_board)
	_board.global_transform = _home_spot(camp, "board")
	_transport = TransportCar.new()
	_transport.name = "Transport"
	add_child(_transport)
	_transport.global_transform = _home_spot(camp, "transport")
	_place_dropoff_car()


## Where `name` stands in the camp. Without one (world.json's camp is broken, which the
## world logs) a few metres off the spawn, apart from each other and the trader's stall.
func _home_spot(camp: CampLayout, name: String) -> Transform3D:
	if camp != null:
		return camp.spot(name)
	var off: Vector3 = FALLBACK_SPOTS.get(name, Vector3.ZERO)
	# The spawn marker floats a metre over the floor.
	var at := _spawn + Vector3.DOWN + off
	return Transform3D(Basis.looking_at(Vector3(_spawn.x - at.x, 0.0, _spawn.z - at.z) if off != Vector3.ZERO else Vector3.FORWARD, Vector3.UP), at)


func _place_dropoff_car() -> void:
	_placed_for = current
	if _dropoff_car != null:
		_dropoff_car.queue_free()
		_dropoff_car = null
	if current.is_empty() or not is_inside_tree():
		return
	_dropoff_car = TransportCar.new()
	_dropoff_car.name = "DropoffCar"
	add_child(_dropoff_car)
	var place := place_of(current)
	_dropoff_car.global_position = car_spot(place)
	# Its nose is +Z.
	var facing: Vector3 = place["facing"]
	_dropoff_car.rotation.y = atan2(facing.x, facing.z)


## Where the drop-off car stands for `place`: `car_off` metres to one side of the drop-off,
## beside the way rather than on it, on whichever side the ground is nearer the way's level
## (the same on every machine: it is the map's ground).
func car_spot(place: Dictionary) -> Vector3:
	var drop: Vector3 = place["dropoff"]
	drop.y = ground_y(drop.x, drop.z)
	var off := float(place["car_off"])
	if off <= 0.0:
		return drop
	var best := drop
	var best_step := INF
	for side: Vector3 in [place["across"] as Vector3, -(place["across"] as Vector3)]:
		var at := drop + side * off
		at.y = ground_y(at.x, at.z)
		if absf(at.y - drop.y) < best_step:
			best_step = absf(at.y - drop.y)
			best = at
	return best


## What `player` is looking at among the board and the two cars: "board", "ride_out",
## "ride_home" or "".
func facing(player: Node3D) -> String:
	var head := player.get_node_or_null("Head/Camera") as Node3D
	var eye := head.global_position if head != null else player.global_position + Vector3.UP * 1.6
	var forward := -head.global_transform.basis.z if head != null else -player.global_transform.basis.z
	var reach := float(config.get("reach", 2.6))
	var best := ""
	var best_facing := FACING
	if is_instance_valid(_board):
		var to := _board.global_position + Vector3.UP * BOARD_MIDDLE - eye
		if to.length() < reach + BOARD_ROOM and forward.dot(to.normalized()) > best_facing:
			best = "board"
			best_facing = forward.dot(to.normalized())
	for ride: Array in [[_transport, "ride_out"], [_dropoff_car, "ride_home"]]:
		var lorry := ride[0] as TransportCar
		if not is_instance_valid(lorry):
			continue
		var faced := lorry.faced_by(eye, forward, reach)
		if faced > best_facing:
			best = ride[1]
			best_facing = faced
	return best


## Inside the camp's fence; without a camp, within `home_radius` of the spawn.
func is_home(player: Node3D) -> bool:
	if _camp != null:
		return _camp.inside(player.global_position)
	return player.global_position.distance_to(_spawn) < float(config.get("home_radius", 26.0))


## Server: F at the board opens it (for that player); at the parked car with a mission
## chosen it rides everyone at home out; at the drop-off car it rides those near it home.
func _on_player_interact(payload: Dictionary) -> void:
	if not multiplayer.is_server() or payload.get("handled", false):
		return
	var player := payload["player"] as Node3D
	var peer := int(player.get_meta(&"peer_id", 1))
	var mine := disarmable(player)
	if mine != null:
		payload["handled"] = true
		mine.server_disarm()
		return
	match facing(player):
		"board":
			payload["handled"] = true
			_show_board(peer)
		"ride_out":
			payload["handled"] = true
			server_ride_out()
		"ride_home":
			payload["handled"] = true
			server_ride_home(player)


func _show_board(peer: int) -> void:
	if peer == multiplayer.get_unique_id():
		EventBus.publish(&"missions.board_opened", {"peer": peer})
	elif multiplayer.get_peers().has(peer):
		_open_board.rpc_id(peer)


@rpc("authority", "call_remote", "reliable")
func _open_board() -> void:
	EventBus.publish(&"missions.board_opened", {"peer": multiplayer.get_unique_id()})


## Client: picks offer `index` from the board.
func request_choose(index: int) -> void:
	if multiplayer.is_server():
		server_choose(multiplayer.get_unique_id(), index)
	else:
		_request_choose.rpc_id(1, index)


@rpc("any_peer", "call_remote", "reliable")
func _request_choose(index: int) -> void:
	if multiplayer.is_server():
		server_choose(multiplayer.get_remote_sender_id(), index)


## Server: makes offer `index` the mission, for everyone. Refused while a run is on.
func server_choose(peer: int, index: int) -> bool:
	if state != HOME:
		EventBus.publish(&"missions.refused", {"peer": peer, "reason": "a run is on"})
		return false
	if index < 0 or index >= offers.size():
		EventBus.publish(&"missions.refused", {"peer": peer, "reason": "no such mission"})
		return false
	current = offers[index]
	EventBus.publish(&"missions.chosen", {"peer": peer, "mission": current.get("id", "")})
	_broadcast()
	return true


## Server: everyone at home rides out to the chosen mission's drop-off. False if there is no
## mission or a run is already on.
func server_ride_out() -> bool:
	if current.is_empty() or state != HOME:
		return false
	var at := dropoff_of(current)
	var place := place_of(current)
	var up: Vector3 = place["up"]
	var across: Vector3 = place["across"]
	var riders: Array[Node3D] = []
	for node: Node in get_tree().get_nodes_in_group(&"players"):
		var player := node as Node3D
		if player != null and not player.get_meta(&"dead", false) and is_home(player):
			riders.append(player)
	if riders.is_empty():
		return false
	state = IN_MISSION
	_open_zone()
	var spread := float(config.get("drop_spread", 2.0))
	for i in riders.size():
		var player := riders[i]
		_out[int(player.get_meta(&"peer_id", 1))] = true
		# Lined up a little on toward the site, not on top of each other.
		var spot := at + up * (SET_DOWN + spread * (i / 3)) + across * (spread * (i % 3 - 1))
		spot.y = ground_y(spot.x, spot.z) + 0.5
		EventBus.publish(&"player.move_requested", {"player": player, "position": spot})
	EventBus.publish(&"missions.started", {"mission": current.get("id", ""), "riders": _out.keys()})
	_broadcast(_out.keys())
	return true


## Server: everyone within reach of the drop-off car (who is out) rides home with
## `player`; if the job is done they are paid. The run ends once nobody is out any more.
func server_ride_home(player: Node3D) -> bool:
	if state != IN_MISSION or _dropoff_car == null:
		return false
	var reach := float(config.get("ride_home_reach", 14.0))
	var riders: Array = []
	for node: Node in get_tree().get_nodes_in_group(&"players"):
		var p := node as Node3D
		var peer := int(p.get_meta(&"peer_id", 1)) if p != null else 0
		if p == null or not _out.has(peer) or p.get_meta(&"dead", false):
			continue
		if p.global_position.distance_to(_dropoff_car.global_position) <= reach:
			riders.append(peer)
			_out.erase(peer)
			var spread := float(config.get("drop_spread", 2.0))
			EventBus.publish(&"player.move_requested", {"player": p, "position": _spawn + Vector3(spread * (riders.size() % 3) - spread, 0.5, 0.0)})
	if riders.is_empty():
		return false
	EventBus.publish(&"missions.rode_home", {"mission": current.get("id", ""), "riders": riders})
	if _type != null and not bool(current.get("paid", false)) and _type.server_done(riders):
		_pay(riders)
	_broadcast(riders)
	_end_if_nobody_out()
	return true


func _pay(riders: Array) -> void:
	current["paid"] = true
	var pay := int(current.get("payout", 0))
	for peer: int in riders:
		server_set_tokens(peer, server_tokens_of(peer) + pay)
		_give_reward_loot(peer)
	EventBus.publish(&"missions.paid", {"mission": current.get("id", ""), "riders": riders, "tokens": pay})


## Server: the inventory's reward loot for one rider, when the inventory is there.
func _give_reward_loot(peer: int) -> void:
	var inventory := get_tree().get_first_node_in_group(&"inventory_api")
	if inventory != null:
		inventory.call(&"server_give_reward", peer)


func _end_if_nobody_out() -> void:
	if state != IN_MISSION or not _out.is_empty():
		return
	EventBus.publish(&"missions.ended", {"mission": current.get("id", ""), "paid": bool(current.get("paid", false))})
	_close_zone()
	_runs += 1
	state = HOME
	current = {}
	offers = _roll(int(config["seed"]) + _runs)
	_broadcast()


## Server: a player who died out there wakes up at home (the player module respawns them at
## the spawn), so they are no longer out.
func _on_player_respawned(p: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	var player := p.get("player") as Node
	if player != null and _out.erase(int(player.get_meta(&"peer_id", 1))):
		_end_if_nobody_out()


func _on_peer_left(peer: int) -> void:
	if multiplayer.is_server() and _out.erase(peer):
		_end_if_nobody_out()


func _snapshot(riders: Array = []) -> Dictionary:
	return {"offers": offers, "current": current, "state": state, "riders": riders, "zone": zone, "buildings": buildings, "status": _type.status if _type != null else {}}


## Server: tells everyone the offers, the mission, the run state and the kind's status;
## `riders` (peer ids) get the ride's fade.
func _broadcast(riders: Array = []) -> void:
	Net.server_broadcast(&"missions.changed", _snapshot(riders))


## Server: the kind's status changed (a type calls this through `changed()`).
func type_changed() -> void:
	_broadcast()


## Whether the buildings put up from `ours` are the ones in `theirs` too, so they can stay.
## Voxel edits don't count: they reach everyone as they are made, and only the server writes
## them into its entries, so after one bullet hole every kill tore down and rebuilt the lot.
## A shorter log is another matter: the same place, put up afresh.
static func still_stand(ours: Array, theirs: Array) -> bool:
	if ours.size() != theirs.size():
		return false
	for i in ours.size():
		var a := (ours[i] as Dictionary).duplicate()
		var b := (theirs[i] as Dictionary).duplicate()
		for key: String in ["edits", "edits_base"]:
			var had: PackedByteArray = a.get(key, PackedByteArray())
			var has: PackedByteArray = b.get(key, PackedByteArray())
			# A log cut short starts again from a new snapshot.
			if has.size() < had.size() and a.get("edits_base") == b.get("edits_base"):
				return false
		for key: String in ["edits", "edits_base"]:
			a.erase(key)
			b.erase(key)
		if a != b:
			return false
	return true


## Everywhere: takes the server's word for the mission state.
func _on_changed(p: Dictionary) -> void:
	offers = p.get("offers", offers)
	current = p.get("current", {})
	state = str(p.get("state", state))
	zone = p.get("zone", zone)
	if p.has("buildings"):
		var standing := _building_nodes.size() == (p["buildings"] as Array).size() and still_stand(buildings, p["buildings"])
		buildings = p["buildings"]
		if not standing:
			_build_buildings()
	if _key(current) != _key(_placed_for):
		_place_dropoff_car()
	_sync_type()
	if _type != null and not multiplayer.is_server():
		_type.apply_status(p.get("status", {}))
	_update_markers()
	if Net.has_local_player() and (p.get("riders", []) as Array).has(Net.local_peer_id()):
		EventBus.publish(&"missions.ride", {"seconds": float(config.get("ride_fade_seconds", 0.8))})


## Which mission a dictionary is, ignoring run details such as `paid`.
static func _key(mission: Dictionary) -> String:
	return "%s@%s@%s" % [mission.get("id", ""), mission.get("distance", 0), (mission.get("site", {}) as Dictionary).get("index", -1)]


## Everywhere: makes (or drops) the kind of mission being run.
func _sync_type() -> void:
	var want := str(current.get("type", "")) if state == IN_MISSION else ""
	if _type != null and (want.is_empty() or str(_type.mission.get("type", "")) != want):
		_type.queue_free()
		_type = null
	if want.is_empty() or _type != null:
		return
	var kind: Dictionary = (config["types"] as Dictionary).get(want, {})
	var script := load(str(kind.get("script", ""))) as GDScript
	if script == null:
		Log.error(&"missions", "no script for mission type '%s'" % want)
		return
	_type = script.new()
	_type.name = "Type"
	_type.missions = self
	_type.mission = current
	add_child(_type)


## The HUD lines for a run under the mission's name (from its kind).
func hud_lines(player: Node3D) -> Array[String]:
	return _type.hud_lines(player) if _type != null else []


## Client: markers over the kind's targets and the drop-off car while a mission runs, seen
## through walls so they lead the way.
func _update_markers() -> void:
	if DisplayServer.get_name() == "headless" or not is_inside_tree():
		return
	var running := state == IN_MISSION
	var car_at := _dropoff_car.global_position + Vector3.UP * 3.4 if _dropoff_car != null else Vector3.ZERO
	_marker(&"CarMarker", car_at, "Car", running and _dropoff_car != null)
	var wanted: Array = _type.markers() if running and _type != null else []
	var i := 0
	while i < wanted.size() or get_node_or_null(NodePath("Marker%d" % i)) != null:
		var m: Dictionary = wanted[i] if i < wanted.size() else {}
		_marker(StringName("Marker%d" % i), m.get("at", Vector3.ZERO), str(m.get("text", "")), i < wanted.size())
		i += 1


func _marker(marker_name: StringName, at: Vector3, text: String, show: bool) -> void:
	var label := get_node_or_null(NodePath(marker_name)) as Label3D
	if label == null:
		if not show:
			return
		label = Label3D.new()
		label.name = marker_name
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.fixed_size = true
		label.pixel_size = MARKER_PIXEL_SIZE
		label.font_size = 26
		label.outline_size = 6
		label.outline_modulate = Color(0, 0, 0, 0.5)
		label.modulate = Color(MARKER_COLOUR, MARKER_ALPHA)
		label.add_to_group(&"mission_markers")
		# The compass strip shows these too (#455): the ride home as a car, the rest as the
		# objective.
		label.add_to_group(&"compass_markers")
		label.set_meta(&"compass_kind", "car" if marker_name == &"CarMarker" else "objective")
		if marker_name == &"CarMarker":
			label.set_meta(&"compass_label", "Ride")
		add_child(label)
	label.set_meta(&"caption", text.capitalize())
	label.global_position = at
	label.visible = show


## Client: each marker shows a small diamond and how far it is, fading out up close.
func _process(_delta: float) -> void:
	if DisplayServer.get_name() == "headless" or state != IN_MISSION:
		return
	var me := _local_player()
	if me == null:
		return
	for node: Node in get_tree().get_nodes_in_group(&"mission_markers"):
		var label := node as Label3D
		if not label.visible:
			continue
		var d := me.global_position.distance_to(label.global_position)
		label.text = "◆\n%s %d m" % [label.get_meta(&"caption", ""), int(d)]
		label.modulate.a = MARKER_ALPHA * clampf((d - MARKER_NEAR) / MARKER_FADE, 0.0, 1.0)


func _local_player() -> Node3D:
	if not Net.has_local_player():
		return null
	for node: Node in get_tree().get_nodes_in_group(&"players"):
		if int(node.get_meta(&"peer_id", 0)) == Net.local_peer_id():
			return node as Node3D
	return null


## Server: a friend who joins late sees the board and the mission as they are. Everyone
## starts with the starting tokens; persistence then puts back a returning player's own.
func _on_peer_joined(peer: int) -> void:
	if multiplayer.is_server():
		if multiplayer.get_peers().has(peer):
			_sync.rpc_id(peer, _snapshot())
		server_set_tokens(peer, int(config.get("starting_tokens", 0.0)))


@rpc("authority", "call_remote", "reliable")
func _sync(p: Dictionary) -> void:
	_on_changed(p)


## Client only: the local player's prompt, board screen and ride fade.
func _on_player_spawned(p: Dictionary) -> void:
	if DisplayServer.get_name() == "headless" or not p.get("local", false):
		return
	var prompt := MissionPrompt.new()
	prompt.name = "MissionPrompt"
	prompt.missions = self
	prompt.player = p["player"] as Node3D
	add_child(prompt)
	var screen := MissionBoardScreen.new()
	screen.name = "MissionBoardScreen"
	screen.missions = self
	add_child(screen)
	var fade := RideFade.new()
	fade.name = "RideFade"
	add_child(fade)


## Server: lays out the zone round the mission's place with its buildings, then lets the
## mission's kind put its content in.
func _open_zone() -> void:
	var place := place_of(current)
	zone = place["centre"]
	_zone_radius = MissionSites.zone_radius(place["footprint"], config)
	zone.y = ground_y(zone.x, zone.z)
	rng.seed = int(config["seed"]) * 31 + _runs
	# A mission can override the layout (by the cabin: one shed close to it).
	var layout: Dictionary = (config["buildings"] as Dictionary).duplicate()
	layout.merge(current.get("buildings", {}), true)
	buildings = MissionLayout.buildings(layout, int(config["seed"]) * 7919 + _runs, place, _blocked.bind(place))
	var at_site := _at_site(place)
	for entry: Dictionary in buildings:
		var at: Vector3 = entry["position"]
		if at_site:
			# Round a site, on the site's own level: their pads then meet its pad without
			# reshaping it, so the buildings can stand at its edge and read as one place.
			entry["level"] = (place["centre"] as Vector3).y
			at.y = float(entry["level"]) - 0.05
		else:
			# On the average ground under its footprint (the pad levels to it: dug in uphill,
			# built up downhill), a little sunk so the slab never floats.
			at.y = footprint_ground(at, float(entry["width"]), float(entry["depth"]), float(entry["yaw"])) - 0.05
		entry["position"] = at
	_build_buildings()
	_sync_type()
	if _type != null:
		_type.server_open()
	_place_hazards()


## Server: the mission's mines around its buildings and tripwires across their doors, plus
## a few warning signs at the edge of the minefield.
func _place_hazards() -> void:
	var count := int(current.get("mines", 0))
	var wires := int(current.get("tripwires", 0))
	var h: Dictionary = config.get("hazards", {})
	var ring: Array = h.get("mine_ring", [3.0, 14.0])
	var keep_clear := float(h.get("door_clear", 2.0))
	for i in count:
		var centre: Vector3 = zone
		var radius := 4.0
		if not buildings.is_empty():
			var b: Dictionary = buildings[rng.randi_range(0, buildings.size() - 1)]
			centre = b["position"]
			radius = float(b.get("radius", 4.0))
		var at := centre
		var open := false
		for _try in OPEN_SPOT_TRIES:
			var a := rng.randf() * TAU
			var r := radius + rng.randf_range(float(ring[0]), float(ring[1]))
			at = centre + Vector3(cos(a) * r, 0.0, sin(a) * r)
			if open_ground(at):
				open = true
				break
		if not open:
			continue
		# Not right on a doorstep: the wire is for that.
		var on_step := _building_nodes.any(func(n: MissionBuilding) -> bool: return at.distance_to(n.global_transform * Vector3(0, 0, -float(n.spec["depth"]) / 2.0 - 1.0)) < keep_clear)
		if on_step:
			continue
		at.y = ground_y(at.x, at.z)
		server_spawn_hazard("mine", at, Vector3.ZERO)
	for i in mini(wires, _building_nodes.size()):
		var n := _building_nodes[i]
		var d := float(n.spec["depth"])
		var a := n.global_transform * Vector3(-MissionBuilding.DOOR_WIDTH / 2.0, MissionBuilding.SLAB + 0.15, -d / 2.0 - 0.05)
		var b := n.global_transform * Vector3(MissionBuilding.DOOR_WIDTH / 2.0, MissionBuilding.SLAB + 0.15, -d / 2.0 - 0.05)
		server_spawn_hazard("wire", a, b)
	if count > 0:
		for i in int(h.get("signs", 2)):
			var at := zone
			for _try in OPEN_SPOT_TRIES:
				var a := rng.randf() * TAU
				at = zone + Vector3(cos(a), 0.0, sin(a)) * float(h.get("sign_distance", 30.0))
				if open_ground(at):
					break
			at.y = ground_y(at.x, at.z)
			server_spawn_hazard("sign", at, Vector3.ZERO)


## Server: one mine ("mine"), tripwire from `at` to `end` ("wire") or warning sign ("sign").
func server_spawn_hazard(kind: String, at: Vector3, end: Vector3) -> Node3D:
	_mines_spawned += 1
	return _mine_spawner.spawn({"index": _mines_spawned, "kind": kind, "position": at, "end": end})


func _make_mine(data: Variant) -> Node:
	var info: Dictionary = data
	if str(info["kind"]) == "sign":
		var sign := MineSign.new()
		sign.name = "Sign%d" % int(info["index"])
		sign.position = info["position"]
		sign.rotation.y = float(int(info["index"]) * 71 % 360) * PI / 180.0
		return sign
	var mine := Mine.new()
	mine.name = "Mine%d" % int(info["index"])
	mine.kind = str(info["kind"])
	mine.position = info["position"]
	mine.wire_end = info.get("end", Vector3.ZERO)
	mine.cfg = config.get("hazards", {})
	return mine


## Server: a blast near the zone's buildings breaks the wall and roof segments it wears
## out, for everyone.
func _on_explosion(p: Dictionary) -> void:
	if not multiplayer.is_server() or not p.has("position"):
		return
	var cfg: Dictionary = config["buildings"]
	var at: Vector3 = p["position"]
	var radius := float(p.get("radius", 2.0))
	for i in _building_nodes.size():
		var b := _building_nodes[i]
		if b.global_position.distance_to(at) > radius * float(cfg.get("blast_reach", 1.6)) + 8.0:
			continue
		# Brick walls lose their bricks one by one within the blast's reach first.
		var bricks := b.server_blast_bricks(at, radius * float(cfg.get("brick_blast_share", 0.7)))
		if not bricks.is_empty():
			_send(&"missions.bricks_knocked", {"index": i, "points": bricks})
		var broke := b.server_blast(at, radius, float(cfg.get("blast_damage", 140.0)), float(cfg.get("blast_reach", 1.6)))
		if not broke.is_empty():
			_server_broke(i, broke)
		var panes := b.server_blast_panes(at, radius, float(cfg.get("blast_reach", 1.6)))
		if not panes.is_empty():
			_send(&"missions.panes_broken", {"index": i, "panes": panes})


## Server: segments of building `i` broke. Whatever they held up comes down in the same
## event (`fallen`, broken because nothing supports them), and lands on whoever is under it.
func _server_broke(i: int, broke: Array[int]) -> void:
	var b := _building_nodes[i]
	var fell := b.server_unsupported(broke)
	# Weight: pieces now carrying more than they can give way too, and whatever they held
	# comes down with them; a few rounds of it at most.
	for _pass in OVERLOAD_ROUNDS:
		var gone: Array[int] = broke.duplicate()
		gone.append_array(fell)
		var over := b.server_overloaded(gone)
		if over.is_empty():
			break
		broke.append_array(over)
		fell = b.server_unsupported(broke)
	_send(&"missions.building_broken", {"index": i, "segments": broke, "fallen": fell})
	if fell.is_empty():
		return
	var damage := float((config["buildings"] as Dictionary).get("fall_damage", 60.0))
	# By id: the building may be gone (the run ended) before the pieces land.
	var id := b.get_instance_id()
	get_tree().create_timer(b.fall_seconds).timeout.connect(func() -> void:
		var landed := instance_from_id(id) as MissionBuilding
		if landed != null and landed.is_inside_tree():
			landed.server_crush(fell, damage))


## Server: broadcasts a building event, then the voxel edits it made, so clients see the
## voxels as they were when the event's own effects (debris, rubble) play. An event sent
## from inside another one's handlers waits for the outer one, so edits never overtake it.
func _send(topic: StringName, payload: Dictionary) -> void:
	_sending += 1
	Net.server_broadcast(topic, payload)
	_sending -= 1
	if _sending == 0:
		_flush_edits()


var _sending := 0
var _edits_queued := false


## Server: a building made edits outside `_send` (a bullet hole); they go out at the end of
## the frame.
func _queue_edits() -> void:
	if _edits_queued or _sending > 0:
		return
	_edits_queued = true
	_flush_edits.call_deferred()


## Server: sends every building's unsent voxel edits and keeps its edit history in its layout
## entry for late joiners.
func _flush_edits() -> void:
	_edits_queued = false
	for i in mini(_building_nodes.size(), buildings.size()):
		var b := _building_nodes[i]
		if not is_instance_valid(b):
			continue
		var edits := b.take_unsent_edits()
		if edits.is_empty():
			continue
		(buildings[i] as Dictionary).merge(b.edit_history(), true)
		Net.server_broadcast(&"missions.voxel_edits", {"index": i, "edits": edits})


## Client: voxel edits the server made to building `index`.
func _on_voxel_edits(p: Dictionary) -> void:
	var i := int(p.get("index", -1))
	if multiplayer.is_server() or i < 0 or i >= _building_nodes.size():
		return
	_building_nodes[i].apply_server_edits(p.get("edits", PackedByteArray()))


## How many rounds of overloaded pieces giving way one break may set off.
const OVERLOAD_ROUNDS := 4


## Everywhere: segments of a building broke; the layout entry remembers it for late joiners.
func _on_building_broken(p: Dictionary) -> void:
	var i := int(p.get("index", -1))
	if i < 0 or i >= _building_nodes.size() or i >= buildings.size():
		return
	var segs: Array = p.get("segments", [])
	var fallen: Array = p.get("fallen", [])
	var entry: Dictionary = buildings[i]
	var broken: Array = entry.get("broken", [])
	for s: Variant in segs + fallen:
		if not broken.has(int(s)):
			broken.append(int(s))
	entry["broken"] = broken
	# Which ones just dropped (no push), so a late joiner's rubble lies where everyone's does.
	var dropped: Array = entry.get("fallen", [])
	for s: Variant in fallen:
		if not dropped.has(int(s)):
			dropped.append(int(s))
	entry["fallen"] = dropped
	_building_nodes[i].break_segments(segs, fallen)


## Everywhere: panes of a building broke; the layout entry remembers them for late joiners.
func _on_panes_broken(p: Dictionary) -> void:
	var i := int(p.get("index", -1))
	if i < 0 or i >= _building_nodes.size() or i >= buildings.size():
		return
	var entry: Dictionary = buildings[i]
	var gone: Array = entry.get("panes_broken", [])
	for v: Variant in p.get("panes", []):
		if not gone.has(int(v)):
			gone.append(int(v))
	entry["panes_broken"] = gone
	var b := _building_nodes[i]
	b.break_panes(p.get("panes", []), true)


## Everywhere: bricks came out of a building (the voxels go with the server's edits). On the
## server, a wall piece that has lost too many then gives way.
func _on_bricks_knocked(p: Dictionary) -> void:
	var i := int(p.get("index", -1))
	if i < 0 or i >= _building_nodes.size() or i >= buildings.size():
		return
	var b := _building_nodes[i]
	b.knock_out(p.get("points", []), true)
	if multiplayer.is_server():
		var weak := b.server_weakened()
		if not weak.is_empty():
			_server_broke(i, weak)


## A bullet that hits a building: everyone sees the hole or chip; the server wears the
## piece down and may break it. A bullet that hits close to a mine sets it off.
func _on_weapon_fired(p: Dictionary) -> void:
	if not p.has("to"):
		return
	var building := MissionBuilding.of(p.get("collider"))
	if building != null:
		var direction: Vector3 = (p["to"] as Vector3) - (p.get("from", p["to"]) as Vector3)
		building.bullet_mark(p["to"], direction)
		if multiplayer.is_server():
			var damage := float(p.get("round_damage", p.get("damage", 0.0)))
			var bricks := building.server_brick_hit(p["to"], direction, damage)
			if not bricks.is_empty():
				_send(&"missions.bricks_knocked", {"index": _building_nodes.find(building), "points": bricks})
			var pane := building.server_pane_hit(p["to"], direction)
			if pane >= 0:
				_send(&"missions.panes_broken", {"index": _building_nodes.find(building), "panes": [pane]})
			var broke := building.server_shot(p["to"], damage, direction)
			if broke >= 0:
				_server_broke(_building_nodes.find(building), [broke])
	if not multiplayer.is_server():
		return
	var hit: Vector3 = p["to"]
	for node: Node in get_tree().get_nodes_in_group(&"mines"):
		var mine := node as Mine
		if mine != null and mine.is_armed() and mine.kind == "mine" and mine.global_position.distance_to(hit) < float((config.get("hazards", {}) as Dictionary).get("shot_radius", 0.4)):
			mine.server_detonate()


## The armed mine or wire `player` could disarm now (crouched, close), or null.
func disarmable(player: Node3D) -> Mine:
	if not (player as PlayerController).intent().crouch:
		return null
	var reach := float((config.get("hazards", {}) as Dictionary).get("disarm_range", 1.4))
	for node: Node in get_tree().get_nodes_in_group(&"mines"):
		var mine := node as Mine
		if mine != null and mine.is_armed() and mine.global_position.distance_to(player.global_position) < reach:
			return mine
	return null


## Server: the run is over: the kind cleans up, then the crates and buildings go.
func _close_zone() -> void:
	if _type != null:
		_type.server_close()
	var inventory := get_tree().get_first_node_in_group(&"inventory_api")
	for crate in _crates:
		if inventory != null and is_instance_valid(crate):
			inventory.call(&"server_remove_container", crate)
	_crates.clear()
	for node: Node in get_tree().get_nodes_in_group(&"mines") + get_tree().get_nodes_in_group(&"mine_signs"):
		node.queue_free()
	buildings = []
	_build_buildings()


func server_tokens_of(peer: int) -> int:
	return int(_tokens.get(peer, 0))


## Server: sets `peer`'s tokens (pay, the trader, a loaded save) and tells them.
func server_set_tokens(peer: int, tokens: int) -> void:
	_tokens[peer] = maxi(tokens, 0)
	if peer == multiplayer.get_unique_id():
		my_tokens = _tokens[peer]
	elif multiplayer.get_peers().has(peer):
		_receive_tokens.rpc_id(peer, int(_tokens[peer]))


@rpc("authority", "call_remote", "reliable")
func _receive_tokens(tokens: int) -> void:
	my_tokens = tokens


func _physics_process(delta: float) -> void:
	var prof := Prof.start()
	_physics_tick(delta)
	Prof.stop(&"missions/module:physics", prof)


func _physics_tick(delta: float) -> void:
	if state != IN_MISSION or _type == null:
		return
	_type.client_tick(delta)
	if multiplayer.is_server():
		_type.server_tick(delta)


# --- For mission types -------------------------------------------------------------------

## Everywhere, before any run: adds a mission kind from another module (the test range),
## as an entry like those under `types` in missions.json.
func add_type(id: String, kind: Dictionary) -> void:
	(config["types"] as Dictionary)[id] = kind


func building_nodes() -> Array[MissionBuilding]:
	return _building_nodes


## Server: a crate at `at` holding exactly `items`, gone when the run ends.
func spawn_crate(at: Vector3, items: Array) -> Node3D:
	var inventory := get_tree().get_first_node_in_group(&"inventory_api")
	if inventory == null:
		return null
	var crate: Node3D = inventory.call(&"server_spawn_mission_crate", at, items)
	if crate != null:
		_crates.append(crate)
	return crate


## Server: a crate of rolled loot in every building but those at `skip` (indices).
func fill_buildings_with_loot(skip: Array) -> void:
	var inventory := get_tree().get_first_node_in_group(&"inventory_api")
	if inventory == null:
		return
	for i in _building_nodes.size():
		if not skip.has(i):
			spawn_crate(_building_nodes[i].inside(0.8, 0.5), inventory.call(&"roll_crate_loot"))


## How far the zone reaches from its centre: the place's footprint and `zone.radius` metres
## round it.
func zone_radius() -> float:
	return _zone_radius


## Server: the riders (living, out on this run) inside the zone.
func riders_in_zone() -> Array[Node3D]:
	var radius := zone_radius()
	var out: Array[Node3D] = []
	for node: Node in get_tree().get_nodes_in_group(&"players"):
		var p := node as Node3D
		if p != null and _out.has(int(p.get_meta(&"peer_id", 1))) and not p.get_meta(&"dead", false) and Vector2(p.global_position.x - zone.x, p.global_position.z - zone.z).length() < radius:
			out.append(p)
	return out


## Server: a random spot on the ground in the zone, within `share` of its radius, off ground
## someone else has claimed (the city) unless the whole zone is.
func random_spot(share: float) -> Vector3:
	var radius := zone_radius() * share
	var at := zone
	for i in RANDOM_SPOT_TRIES:
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * radius
		at = zone + Vector3(cos(a) * r, 0.0, sin(a) * r)
		if not claimed(at, 1.0):
			break
	at.y = ground_y(at.x, at.z)
	return at


## The average untouched ground under a `width` by `depth` footprint at `at` turned by `yaw`
## (a 3 by 3 grid of samples), so a pad there cuts as much as it fills.
func footprint_ground(at: Vector3, width: float, depth: float, yaw: float) -> float:
	var ground := get_tree().get_first_node_in_group(&"ground")
	if ground == null or not ground.has_method(&"ground_height"):
		return ground_y(at.x, at.z)
	var basis := Basis(Vector3.UP, yaw)
	var total := 0.0
	for i in 3:
		for j in 3:
			var p := at + basis * Vector3((i - 1) * width * 0.4, 0.0, (j - 1) * depth * 0.4)
			total += float(ground.call(&"ground_height", p.x, p.z))
	return total / 9.0


## The ground's height with the pads levelled but no craters: what a fence stands on, alike
## on a client that joins after blasts.
func _levelled_y(x: float, z: float) -> float:
	var ground := get_tree().get_first_node_in_group(&"ground")
	if ground != null and ground.has_method(&"levelled_height"):
		return float(ground.call(&"levelled_height", x, z))
	return ground_y(x, z)


## The ground's height as it is now (0 without a world, as in tests).
func ground_y(x: float, z: float) -> float:
	var ground := get_tree().get_first_node_in_group(&"ground")
	# The ground as it is: levelled under buildings (pads), craters in it.
	if ground != null and ground.has_method(&"surface_height"):
		return float(ground.call(&"surface_height", x, z))
	if ground != null and ground.has_method(&"ground_height"):
		return float(ground.call(&"ground_height", x, z))
	return 0.0


## Whether ground at `at` within `radius` is levelled for someone else (a map site's pad and
## yard, the city): no mission building, mine or patrol stop goes there.
## `except_site` is a site pad that does not count (the one the mission builds round).
func claimed(at: Vector3, radius: float, except_site := Rect2()) -> bool:
	var ground := get_tree().get_first_node_in_group(&"ground")
	return ground != null and ground.has_method(&"is_claimed") and bool(ground.call(&"is_claimed", at, radius, &"", except_site))


## Whether `place` is a map site (it has a footprint), not a roadside spot.
static func _at_site(place: Dictionary) -> bool:
	var foot: Rect2 = place["footprint"]
	return foot.size.x > 0.0 and foot.size.y > 0.0


## Whether a mission building of `radius` at `at` round `place` would be too near claimed
## ground (its pad and the blend round it must not reshape anyone else's), too near a road
## or track (`buildings.road_clear` metres from its edge) or in water at its middle or
## corners. Round a site its pad is at the site's level, so the site's own pad does not
## count, but ground more than `buildings.level_step` metres off that level does: the pad
## would stand on a mound or in a pit.
func _blocked(at: Vector3, radius: float, place: Dictionary) -> bool:
	var cfg: Dictionary = config["buildings"]
	var at_site := _at_site(place)
	var own: Rect2 = place["footprint"] if at_site else Rect2()
	if claimed(at, radius + float(cfg.get("pad_margin", 1.5)) + float(cfg.get("pad_blend", 4.0)), own):
		return true
	var ground := get_tree().get_first_node_in_group(&"ground")
	if ground == null:
		return false
	if ground.has_method(&"near_road") and bool(ground.call(&"near_road", at, radius, float(cfg.get("road_clear", 3.0)))):
		return true
	var level := (place["centre"] as Vector3).y
	var step := float(cfg.get("level_step", INF))
	for corner: Vector3 in [Vector3.ZERO, Vector3(1, 0, 1), Vector3(1, 0, -1), Vector3(-1, 0, 1), Vector3(-1, 0, -1)]:
		var p := at + corner * radius * 0.71
		if _wet(p):
			return true
		if at_site and ground.has_method(&"ground_height") and absf(float(ground.call(&"ground_height", p.x, p.z)) - level) > step:
			return true
	return false


## Whether a fence run of `half` length either side of `at` round `place` would stand on a
## road or track (`compound.road_clear` metres from its edge), in water, or on another
## site's pad or a power line's ground. Asks only what every machine builds alike from the
## map (the only levelled pads besides those are the mission's own, which do not count), so
## clients put up the same fence the server does.
func _fence_blocked(at: Vector3, half: float, place: Dictionary) -> bool:
	var ground := get_tree().get_first_node_in_group(&"ground")
	if ground == null:
		return false
	var clear := float((config.get("compound", {}) as Dictionary).get("road_clear", 1.0))
	if ground.has_method(&"near_road") and bool(ground.call(&"near_road", at, half, clear)):
		return true
	return claimed(at, half, place["footprint"]) or _wet(at)


## Whether a mine, sign or patrol stop may go at `at`: off claimed ground, roads and tracks,
## water and ground steeper than `hazards.max_grade`.
func open_ground(at: Vector3) -> bool:
	if claimed(at, 0.5):
		return false
	var ground := get_tree().get_first_node_in_group(&"ground")
	if ground == null:
		return true
	if ground.has_method(&"near_road") and bool(ground.call(&"near_road", at, 0.5, 0.5)):
		return false
	if _wet(at):
		return false
	var grade := float((config.get("hazards", {}) as Dictionary).get("max_grade", 0.5))
	var dx := ground_y(at.x + 1.0, at.z) - ground_y(at.x - 1.0, at.z)
	var dz := ground_y(at.x, at.z + 1.0) - ground_y(at.x, at.z - 1.0)
	return Vector2(dx, dz).length() / 2.0 <= grade


func _wet(at: Vector3) -> bool:
	var ground := get_tree().get_first_node_in_group(&"ground")
	return ground != null and ground.has_method(&"water_level_at") and not is_nan(float(ground.call(&"water_level_at", at)))


## A point on the highway `metres` out (straight down -z without a world, as in tests).
func _road_at(metres: float) -> Vector3:
	var ground := get_tree().get_first_node_in_group(&"ground")
	if ground != null and ground.has_method(&"road_point"):
		return ground.call(&"road_point", metres)
	return Vector3(0.0, 0.0, -metres)


## Everywhere: (re)builds the zone's buildings from `buildings`, with the trees around
## them cleared.
func _build_buildings() -> void:
	for node in _building_nodes:
		if is_instance_valid(node):
			node.queue_free()
	_building_nodes.clear()
	if not is_inside_tree():
		return
	var runs := _fence_runs()
	var scenery := get_tree().get_first_node_in_group(&"scenery")
	if scenery != null:
		var circles := []
		for entry: Dictionary in buildings:
			# An entry may ask for more open ground round it (the test range's row).
			circles.append({"at": entry["position"], "radius": float(entry.get("radius", 4.0)) + float(entry.get("clear", CLEARING_MARGIN))})
		circles.append_array(_compound_clearings(runs))
		scenery.call(&"set_clearings", circles)
	# Level the ground under each building and a little round it, so none sits half in a slope.
	var ground := get_tree().get_first_node_in_group(&"ground")
	if ground != null and ground.has_method(&"set_pads"):
		var cfg: Dictionary = config["buildings"]
		var margin := float(cfg.get("pad_margin", 1.5))
		var pads := []
		for entry: Dictionary in buildings:
			# Entries sit 0.05 m sunk (see _open_zone); the pad is the ground they stand on. One
			# round a site is exactly at the site's level, so it leaves the site's pad as it is.
			var at: Vector3 = (entry["position"] as Vector3) + Vector3.UP * 0.05
			if entry.has("level"):
				at.y = float(entry["level"])
			pads.append({"at": at, "yaw": float(entry["yaw"]), "blend": float(cfg.get("pad_blend", 4.0)),
				"half": Vector2(float(entry["width"]) / 2.0 + float(entry.get("pad_margin", margin)), float(entry["depth"]) / 2.0 + float(entry.get("pad_margin", margin)))})
		ground.call(&"set_pads", pads)
	for i in buildings.size():
		var entry: Dictionary = buildings[i]
		var b := MissionBuilding.new()
		b.name = "Building%d" % i
		b.spec = entry
		b.segment_size = float((config["buildings"] as Dictionary).get("segment", 1.2))
		b.segment_hp = float((config["buildings"] as Dictionary).get("segment_hp", 100.0))
		b.max_span = int((config["buildings"] as Dictionary).get("max_span", 2))
		b.fall_seconds = float((config["buildings"] as Dictionary).get("fall_seconds", 0.6))
		b.max_edits = int((config["buildings"] as Dictionary).get("max_edits", 2000))
		b.edits_made.connect(_queue_edits)
		add_child(b)
		b.global_position = entry["position"]
		b.rotation.y = float(entry["yaw"])
		_building_nodes.append(b)
	_put_up_fence(runs)


## The compound settings for the current mission's site kind: `compound` with the kind's
## `kinds` entry laid over it (its `fence` merged into the shared one).
func _compound_config() -> Dictionary:
	var cfg: Dictionary = (config.get("compound", {}) as Dictionary).duplicate(true)
	var kind := str((current.get("site", {}) as Dictionary).get("kind", ""))
	var own: Dictionary = (cfg.get("kinds", {}) as Dictionary).get(kind, {})
	var fence: Dictionary = cfg.get("fence", {})
	fence.merge(own.get("fence", {}), true)
	cfg.merge(own, true)
	cfg["fence"] = fence
	return cfg


## Everywhere: the fence runs round the current mission's site and buildings, worked out
## from the offer and the buildings alike on every machine (nothing about it is sent);
## none without buildings, at a roadside spot or without a `compound` in the config.
func _fence_runs() -> Array[Dictionary]:
	if buildings.is_empty() or current.is_empty() or not config.has("compound"):
		return [] as Array[Dictionary]
	var place := place_of(current)
	# Clients know the map's sites too (from its seed), so the gate goes where the track
	# really crosses the fence on every machine.
	var index := int((current.get("site", {}) as Dictionary).get("index", -1))
	if index >= 0 and index < sites.size():
		var track: Dictionary = (sites[index] as Dictionary).get("track", {})
		place["track_points"] = track.get("points", PackedVector2Array())
	var centre: Vector3 = place["centre"]
	var seed_value := hash([roundi(centre.x * 10.0), roundi(centre.z * 10.0), buildings.size()])
	return MissionLayout.fence(_compound_config(), place, buildings, seed_value, _fence_blocked.bind(place))


## Trees cleared from the whole fenced ground and `compound.tree_clear` metres past it, so
## the compound is one open yard: circles on a grid of `compound.tree_cell` metre squares,
## each just covering its square (far fewer than one per run, and every scenery sample
## checks them all).
func _compound_clearings(runs: Array[Dictionary]) -> Array:
	var out := []
	var ring := Rect2()
	var first := true
	for run: Dictionary in runs:
		if run.get("gate", false):
			continue
		for p: Vector3 in [run["from"], run["to"]]:
			if first:
				ring = Rect2(Vector2(p.x, p.z), Vector2.ZERO)
				first = false
			ring = ring.expand(Vector2(p.x, p.z))
	if first:
		return out
	var cfg := _compound_config()
	ring = ring.grow(float(cfg.get("tree_clear", 1.5)))
	var cell := maxf(float(cfg.get("tree_cell", 12.0)), 1.0)
	var nx := ceili(ring.size.x / cell)
	var nz := ceili(ring.size.y / cell)
	var size := Vector2(ring.size.x / nx, ring.size.y / nz)
	for i in nx:
		for j in nz:
			var c := ring.position + size * Vector2(i + 0.5, j + 0.5)
			out.append({"at": Vector3(c.x, 0.0, c.y), "radius": size.length() / 2.0})
	return out


## Everywhere: stands the fence runs on the ground as voxel kit fences, planks outward. Left
## standing while the same mission's same layout is broadcast again.
func _put_up_fence(runs: Array[Dictionary]) -> void:
	var key := "%s@%d@%d" % [_key(current), buildings.size(), runs.size()] if not runs.is_empty() else ""
	if key == _fenced_for:
		return
	_fenced_for = key
	for node in _fence_nodes:
		if is_instance_valid(node):
			node.queue_free()
	_fence_nodes.clear()
	if runs.is_empty():
		return
	var cfg := _compound_config()
	var middle: Vector3 = place_of(current)["centre"]
	var sink := float(cfg.get("sink", 0.1))
	for i in runs.size():
		var run: Dictionary = runs[i]
		var a: Vector3 = run["from"]
		var b: Vector3 = run["to"]
		a.y = _levelled_y(a.x, a.z)
		b.y = _levelled_y(b.x, b.z)
		var mid := (a + b) / 2.0
		# Tilted to the ground from end to end (a fill bank round a shed on a hilltop would
		# bury a level run), and sunk to the ground at its middle where that lies lower.
		mid.y = minf(mid.y, _levelled_y(mid.x, mid.z)) - sink
		var x := (b - a).normalized()
		# x cross up is the basis' z; it must point into the compound, so the planks (-z)
		# face out.
		if x.cross(Vector3.UP).dot(Vector3(middle.x - mid.x, 0.0, middle.z - mid.z)) < 0.0:
			x = -x
		var up := (Vector3.UP - x * x.dot(Vector3.UP)).normalized()
		var params: Dictionary = (cfg["fence"] as Dictionary).duplicate()
		# To a tenth of a metre, so runs that tilt alike still share a mesh.
		params["length"] = snappedf(a.distance_to(b), 0.1)
		params["tall_ends"] = 1 if bool(run["tall_ends"]) else 0
		var piece := VoxPiece.new()
		piece.name = "Fence%d" % i
		piece.generator = "VoxFence"
		piece.params = params
		# Runs of one length draw one mesh between them.
		piece.shared = true
		piece.transform = Transform3D(Basis(x, up, x.cross(up)), mid)
		piece.set_meta(&"gate", run.get("gate", false))
		add_child(piece)
		_fence_nodes.append(piece)
