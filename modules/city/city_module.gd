extends Node
## The city (#333, #220, part of #331): a European city of perimeter blocks (CitySite) where
## the generated map puts it (#472), on ground its earthworks level, cleared of trees, that you
## can walk into and fight through. Placed the same on the server and every client from the
## map, so nothing about it is sent. Its street lamps are the lights module's: once the city stands, it publishes
## where they go on `city.lamp_spots` ({spots: Array[Transform3D]}), so either works with
## the other switched off. `city.life_spots` (CitySite.life_spots) says in the same way where
## birds, smoke and litter have room, again whenever a house gets its first hole.

const CONFIG := "res://modules/city/data/city.json"
const REQUIRED := {
	"seed": TYPE_FLOAT, "size": TYPE_FLOAT, "blocks": TYPE_FLOAT,
	"street_width": TYPE_FLOAT, "avenue_width": TYPE_FLOAT, "street_jitter": TYPE_FLOAT, "pavement": TYPE_FLOAT,
	"passage_width": TYPE_FLOAT, "gateway_height": TYPE_FLOAT, "building_depth": TYPE_FLOAT, "floors_edge": TYPE_FLOAT,
	"floors_middle": TYPE_FLOAT, "style": TYPE_STRING, "asphalt": TYPE_ARRAY, "kerb_width": TYPE_FLOAT, "tile_size": TYPE_FLOAT,
	"crossing_width": TYPE_FLOAT, "crossing_setback": TYPE_FLOAT, "zebra_stripe": TYPE_FLOAT, "lamp_spacing": TYPE_FLOAT,
	"lamp_inset": TYPE_FLOAT, "tree_spacing": TYPE_FLOAT, "tree_inset": TYPE_FLOAT, "tree_street_width": TYPE_FLOAT,
	"tree_kind": TYPE_STRING, "door_clear": TYPE_FLOAT,
	"things": TYPE_DICTIONARY, "cycle_track": TYPE_FLOAT,
	"blast": TYPE_DICTIONARY, "collapse": TYPE_DICTIONARY, "spot_nudge": TYPE_FLOAT, "builds_per_frame": TYPE_FLOAT, "street_detail_distance": TYPE_FLOAT,
}
## Clearing circles over the footprint are this far apart.
const CLEARING_STEP := 20.0
## `--start=city`: the server puts every player down in the city's streets instead of at
## the spawn (and back there after dying); `--bot=city` walks its avenues (CityBot). Both
## for `tools/bench.ts solo-city` and for playtesting the city without the drive out.
const START_ARG := "--start=city"
const BOT_ARG := "--bot=" + CityBot.BEHAVIOUR

var config: Dictionary = {}
var site: CitySite
## Server: the city's guards.
var garrison: CityGarrison
## Server: a rival squad that has taken a house.
var hold: CityHold
## Everywhere: whose flags hang on which house (CityHold.held).
var _held: Dictionary = {}
var _flags: HouseFlags
## Everywhere: what a squad put up on a house (CityHold.fort), and that standing on it.
var _fortified: Dictionary = {}
var _fort: HouseFort
## Server: the people living in it.
var civilians: CityCivilians
## Server: what comes down after a blast.
var collapse: CityCollapse
## Players (server) and bots (local) that arrived before the city stood, for when it does.
var _waiting_players: Array[Node3D] = []
var _waiting_bots: Array[CityBot] = []
## Client: holes that arrived before the city stood, in order.
var _missed: Array[Dictionary] = []
## Client: the same for rubble, by house.
var _missed_rubble: Dictionary[String, Dictionary] = {}
## Server: how ragged each hole comes out.
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	var data: Variant = Data.load_json(CONFIG)
	if not (data is Dictionary and Data.require(CONFIG, data, REQUIRED) and Data.require(CONFIG + " blast", data["blast"], BuildingBlast.REQUIRED) and Data.require(CONFIG + " collapse", data["collapse"], CityCollapse.REQUIRED) and Data.require(CONFIG + " hold", data["hold"], CityHold.REQUIRED) and Data.require(CONFIG + " things", data["things"], StreetThings.REQUIRED)):
		return
	config = data
	var lit: Dictionary = config.get("lit_windows", {})
	if not lit.is_empty() and not WindowLights.valid(CONFIG + " lit_windows", lit):
		config.erase("lit_windows")
	elif not lit.is_empty() and DisplayServer.get_name() != "headless":
		WindowLights.configure(lit)
		EventBus.subscribe(&"daytime.hour", _on_hour)
	EventBus.subscribe(&"world.ready", _on_world_ready)
	EventBus.subscribe(&"player.spawned", _on_player_spawned)
	EventBus.subscribe(&"player.respawned", _on_player_respawned)
	EventBus.subscribe(&"explosion", _on_explosion)
	EventBus.subscribe(&"city.building_cut", _on_building_cut)
	EventBus.subscribe(&"city.building_strains", _on_building_strains)
	EventBus.subscribe(&"city.building_fell", _on_building_fell)
	EventBus.subscribe(&"city.rubble", _on_rubble)
	EventBus.subscribe(&"city.held", _on_held)
	EventBus.subscribe(&"city.fortified", _on_fortified)
	Net.peer_joined.connect(_on_peer_joined)
	add_to_group(&"city_api")


func _exit_tree() -> void:
	EventBus.unsubscribe(&"daytime.hour", _on_hour)
	EventBus.unsubscribe(&"world.ready", _on_world_ready)
	EventBus.unsubscribe(&"player.spawned", _on_player_spawned)
	EventBus.unsubscribe(&"player.respawned", _on_player_respawned)
	EventBus.unsubscribe(&"explosion", _on_explosion)
	EventBus.unsubscribe(&"city.building_cut", _on_building_cut)
	EventBus.unsubscribe(&"city.building_strains", _on_building_strains)
	EventBus.unsubscribe(&"city.building_fell", _on_building_fell)
	EventBus.unsubscribe(&"city.rubble", _on_rubble)
	EventBus.unsubscribe(&"city.held", _on_held)
	EventBus.unsubscribe(&"city.fortified", _on_fortified)
	if Net.peer_joined.is_connected(_on_peer_joined):
		Net.peer_joined.disconnect(_on_peer_joined)


## Server: a blast tears holes in the buildings it reaches.
func _on_explosion(p: Dictionary) -> void:
	if is_instance_valid(_fort) and p.has("position"):
		_fort.blast(p["position"], float(p.get("radius", 2.0)))
	if site == null or not multiplayer.is_server() or not p.has("position"):
		return
	for cut: Dictionary in site.blast_cuts(p["position"], float(p.get("radius", 2.0)), config["blast"], _rng):
		Net.server_broadcast(&"city.building_cut", cut)
		if collapse != null:
			collapse.shaken(cut["house"])


## Everywhere: the server cut a building. A client still loading keeps it for when its city
## stands.
func _on_building_cut(p: Dictionary) -> void:
	if site == null:
		_missed.append(p)
	else:
		site.cut(p["house"], p["edits"], p["around"])


## Everywhere: a house groans before some of it falls.
func _on_building_strains(p: Dictionary) -> void:
	if site != null and site.houses.has(p["house"]):
		site.houses[p["house"]].strain(p["box"])


## Everywhere: parts of a house come down.
func _on_building_fell(p: Dictionary) -> void:
	if site != null:
		site.fall(p["house"], p["parts"])
		return
	for part: Dictionary in p["parts"]:
		_missed.append({"house": p["house"], "edits": part["edits"], "around": AABB()})


## Everywhere: what fell off a house lies round it.
func _on_rubble(p: Dictionary) -> void:
	if site == null:
		_missed_rubble[p["house"]] = p["rubble"]
	else:
		site.pile_up(p["house"], p["rubble"], bool(p.get("long_ago", false)))


## Everywhere: a faction has taken a house, or (empty) lost it.
func _on_held(p: Dictionary) -> void:
	_held = p
	if is_instance_valid(_flags):
		_flags.queue_free()
	_flags = null
	if not p.is_empty() and site != null and site.houses.has(p["house"]):
		_hang_flags(str(p["house"]))


func _on_fortified(p: Dictionary) -> void:
	_fortified = p
	if is_instance_valid(_fort):
		_fort.queue_free()
	_fort = null
	if site != null and site.houses.has(p["house"]):
		_fortify(str(p["house"]))


func _fortify(house: String) -> void:
	if _fort == null and str(_fortified.get("house", "")) == house:
		_fort = HouseFort.on(site.houses[house], _fortified["pieces"])


## Server: along the pavements from the edge of the city nearest `from` to the door of a house,
## which one `pick` (0 to 1) decides. Empty before the city stands.
func way_to_a_door(from: Vector3, pick: float) -> Array[Vector3]:
	if civilians == null or (site.plan["buildings"] as Array).is_empty():
		return []
	var buildings: Array = site.plan["buildings"]
	return civilians.pavements().route(from, civilians.door_of(buildings[mini(int(pick * buildings.size()), buildings.size() - 1)]))


## Server: a squad of `faction`, `strong` men, has walked to `at`; true when it moves into a
## house there (CityHold.server_move_in).
func server_move_in(faction: String, strong: int, at: Vector3) -> bool:
	return hold != null and hold.server_move_in(faction, strong, at)


## Server, for playtests: the house a squad holds: {house, faction, at, yaw, men: paths of those
## alive}; empty when none is held.
func held_house() -> Dictionary:
	if hold == null or hold.held.is_empty():
		return {}
	var house := site.houses[str(hold.held["house"])]
	var men: Array[String] = []
	for man in hold.men:
		if is_instance_valid(man) and not man.get_meta(&"dead", false):
			men.append(str(man.get_path()))
	return {"house": hold.held["house"], "faction": hold.held["faction"], "at": house.global_position, "yaw": house.global_rotation.y, "depth": house.plan()["depth"], "men": men, "flags": Array(hold.held["flags"] as PackedVector3Array)}


func _hang_flags(house: String) -> void:
	if DisplayServer.get_name() != "headless" and _flags == null and str(_held.get("house", "")) == house:
		_flags = HouseFlags.on(site.houses[house], _held)


## Server: who joins later gets every hole and heap made so far, and whose flags hang where.
func _on_peer_joined(peer: int) -> void:
	if site == null or not multiplayer.is_server() or not multiplayer.get_peers().has(peer):
		return
	for id in site.houses:
		var edits := site.houses[id].edits()
		if not edits.is_empty():
			_catch_up.rpc_id(peer, id, edits)
		var rubble := site.houses[id].rubble
		if not rubble.is_empty():
			_catch_up_rubble.rpc_id(peer, id, rubble)
	if not _held.is_empty():
		_catch_up_held.rpc_id(peer, _held)
	if is_instance_valid(_fort):
		_catch_up_fort.rpc_id(peer, {"house": _fortified["house"], "pieces": _fort.left_of(_fortified["pieces"])})


@rpc("authority", "call_remote", "reliable")
func _catch_up(house: String, edits: PackedByteArray) -> void:
	_on_building_cut({"house": house, "edits": edits, "around": AABB()})


@rpc("authority", "call_remote", "reliable")
func _catch_up_rubble(house: String, rubble: Dictionary) -> void:
	_on_rubble({"house": house, "rubble": rubble, "long_ago": true})


@rpc("authority", "call_remote", "reliable")
func _catch_up_fort(fort: Dictionary) -> void:
	_on_fortified(fort)


@rpc("authority", "call_remote", "reliable")
func _catch_up_held(held: Dictionary) -> void:
	_on_held(held)


func _on_hour(p: Dictionary) -> void:
	WindowLights.set_hour(float(p["hour"]))


func _on_player_spawned(p: Dictionary) -> void:
	var player := p.get("player") as PlayerController
	# Soldiers and civilians spawn as players do, and stay where they are put.
	if player == null or bool(p.get("npc", false)):
		return
	var args := Net.session_args()
	if bool(p.get("local", false)) and args.has(BOT_ARG):
		var bot := CityBot.new()
		bot.name = "CityBot"
		bot.player = player
		bot.site = site
		player.add_child(bot)
		if site == null:
			_waiting_bots.append(bot)
	if multiplayer.is_server() and args.has(BOT_ARG):
		# The walk is the benchmark's load: shot dead it would lie in the street and respawn
		# at the start, and the city's soldiers would pile up round it instead (as the
		# deaths bench keeps its player alive too).
		var health := HealthComponent.find_on(player)
		if health != null:
			health.invulnerable = true
	if multiplayer.is_server() and args.has(START_ARG):
		_server_put_in_city(player)


func _on_player_respawned(p: Dictionary) -> void:
	var player := p.get("player") as PlayerController
	if player != null and multiplayer.is_server() and Net.session_args().has(START_ARG):
		_server_put_in_city(player)


## Server: down in the street where the city walk starts, once the city stands. After the
## spawn settles, so other modules equip and place the player first.
func _server_put_in_city(player: Node3D) -> void:
	if site == null:
		_waiting_players.append(player)
		return
	(func() -> void:
		if is_instance_valid(player) and site != null:
			EventBus.publish(&"player.move_requested", {"player": player, "position": CityBot.start_spot(site)})
	).call_deferred()


func _on_world_ready(_p: Dictionary) -> void:
	if site != null:
		return
	# The map has the city's place already: its footprint, level and road side (#472). Its
	# road and earthworks bring the road in and level the ground. The flat test world has none.
	var ground := get_tree().get_first_node_in_group(&"ground")
	var on_map: Dictionary = ground.call(&"map_city") if ground != null and ground.has_method(&"map_city") else {}
	if on_map.is_empty():
		return
	place(Transform3D(Basis.looking_at(on_map["toward"]), on_map["centre"]))
	var scenery := get_tree().get_first_node_in_group(&"scenery")
	if scenery != null and scenery.has_method(&"set_clearings_for"):
		scenery.call(&"set_clearings_for", &"city", clearings(site.global_transform, float(config["size"])))
	publish_lamps()


## Everywhere: where the city's street lamps go, for whoever puts lamps up.
func publish_lamps() -> void:
	if site != null:
		EventBus.publish(&"city.lamp_spots", {"spots": site.lamp_spots()})


## Circles covering the square footprint, so nothing grows in the city.
static func clearings(where: Transform3D, size: float) -> Array:
	var out: Array = []
	var steps := ceili(size / CLEARING_STEP)
	for i in steps + 1:
		for j in steps + 1:
			var local := Vector3(-size / 2.0 + i * size / steps, 0.0, -size / 2.0 + j * size / steps)
			out.append({"at": where * local, "radius": CLEARING_STEP * 0.75})
	return out


## Server: from now on what blasts leave hanging falls.
func start_collapsing() -> void:
	collapse = CityCollapse.new()
	collapse.name = "Collapse"
	collapse.config = config["collapse"]
	collapse.site = site
	add_child(collapse)


## Everywhere: the city at `where`.
func place(where: Transform3D) -> void:
	site = CitySite.new()
	site.name = "City"
	site.config = config
	site.transform = where
	var ground := get_tree().get_first_node_in_group(&"ground")
	site.edge = CityEdge.plan(float(config["size"]), func(spot: Vector2) -> bool:
		var at := where * Vector3(spot.x, 0.0, spot.y)
		return ground != null and ground.has_method(&"near_road") and bool(ground.call(&"near_road", at, CityEdge.WIDE / 2.0, CityEdge.MOUTH_ROOM)))
	site.house_stood.connect(_hang_flags)
	site.life_spots_changed.connect(func() -> void: EventBus.publish(&"city.life_spots", site.life_spots()))
	site.house_stood.connect(_fortify)
	add_child(site)
	for cut in _missed:
		site.cut(cut["house"], cut["edits"], cut["around"], true)
	_missed.clear()
	for house in _missed_rubble:
		site.pile_up(house, _missed_rubble[house], true)
	_missed_rubble.clear()
	if multiplayer.is_server():
		garrison = CityGarrison.new()
		garrison.name = "Garrison"
		garrison.config = config.get("guards", {})
		garrison.site = site
		add_child(garrison)
		hold = CityHold.new()
		hold.name = "Hold"
		hold.config = config["hold"]
		hold.site = site
		add_child(hold)
		civilians = CityCivilians.new()
		civilians.name = "Civilians"
		civilians.config = config.get("civilians", {})
		civilians.site = site
		add_child(civilians)
		start_collapsing()
	for bot in _waiting_bots:
		if is_instance_valid(bot):
			bot.site = site
	_waiting_bots.clear()
	for player in _waiting_players:
		if is_instance_valid(player):
			_server_put_in_city(player)
	_waiting_players.clear()
