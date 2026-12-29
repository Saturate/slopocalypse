extends Node
## Small life in the city (#694): pigeons, chimney smoke and litter in the wind. The city says
## where there is room (`city.life_spots`), the weather how the wind blows (`weather.changed`).
##
## Only the pigeons mean anything in play: a flock going up gives somebody away. So the server
## decides which flock goes and where it lands (Flocks) and tells everyone
## (`street_life.flew`); smoke and litter are each client's own, and the server has none.

const CONFIG := "res://modules/street_life/data/street_life.json"
const REQUIRED := {"flocks": TYPE_DICTIONARY, "smoke": TYPE_DICTIONARY, "litter": TYPE_DICTIONARY, "wind": TYPE_ARRAY}
const SMOKE_REQUIRED := {"share": TYPE_FLOAT, "distance": TYPE_FLOAT, "puffs": TYPE_FLOAT, "seconds": TYPE_FLOAT}
const LITTER_REQUIRED := {"count": TYPE_FLOAT, "distance": TYPE_FLOAT, "drag": TYPE_FLOAT, "lift": TYPE_FLOAT}

## A car slower than this (m/s) scares nobody.
const CAR_MOVES := 1.0
## Heights tried for a flight over what stands between two perches, and the metres between them.
const HEIGHTS_TRIED := 10
const HEIGHT_STEP := 5.0

var config: Dictionary = {}
## Server.
var flocks: Flocks
## Clients.
var pigeons: PigeonView
var smoke: ChimneySmoke
var litter: LitterView

var _check_in := 0.0


func _ready() -> void:
	var data: Variant = Data.load_json(CONFIG)
	if not (data is Dictionary and Data.require(CONFIG, data, REQUIRED) and Data.require(CONFIG + " flocks", data["flocks"], Flocks.REQUIRED) and Data.require(CONFIG + " smoke", data["smoke"], SMOKE_REQUIRED) and Data.require(CONFIG + " litter", data["litter"], LITTER_REQUIRED)):
		return
	config = data
	if DisplayServer.get_name() != "headless":
		_put_up_views()
	EventBus.subscribe(&"city.life_spots", _on_life_spots)
	EventBus.subscribe(&"street_life.flew", _on_flew)
	EventBus.subscribe(&"street_life.sat", _on_sat)
	EventBus.subscribe(&"weapon.fired", _on_shot)
	EventBus.subscribe(&"weapon.landed", _on_landed)
	EventBus.subscribe(&"explosion", _on_explosion)
	EventBus.subscribe(&"weather.changed", _on_weather)
	Net.peer_joined.connect(_on_peer_joined)


func _exit_tree() -> void:
	EventBus.unsubscribe(&"city.life_spots", _on_life_spots)
	EventBus.unsubscribe(&"street_life.flew", _on_flew)
	EventBus.unsubscribe(&"street_life.sat", _on_sat)
	EventBus.unsubscribe(&"weapon.fired", _on_shot)
	EventBus.unsubscribe(&"weapon.landed", _on_landed)
	EventBus.unsubscribe(&"explosion", _on_explosion)
	EventBus.unsubscribe(&"weather.changed", _on_weather)
	if Net.peer_joined.is_connected(_on_peer_joined):
		Net.peer_joined.disconnect(_on_peer_joined)


func _put_up_views() -> void:
	pigeons = PigeonView.new()
	pigeons.name = "Pigeons"
	pigeons.config = config["flocks"]
	add_child(pigeons)
	smoke = ChimneySmoke.new()
	smoke.name = "Smoke"
	smoke.config = config["smoke"]
	add_child(smoke)
	litter = LitterView.new()
	litter.name = "Litter"
	litter.config = config["litter"]
	add_child(litter)
	var calm: Array = config["wind"]
	_blow(Vector2(float(calm[0]), float(calm[1])))


func _physics_process(delta: float) -> void:
	if flocks == null:
		return
	flocks.advance(delta)
	_check_in -= delta
	if _check_in > 0.0:
		return
	_check_in = float((config["flocks"] as Dictionary)["check_seconds"])
	var prof := Prof.start()
	for i in flocks.disturbed(_people()):
		server_send_up(i)
	Prof.stop(&"street_life/flocks", prof)


## Players, soldiers and moving cars. Pigeons are used to townspeople, until those run.
func _people() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for group: StringName in [&"players", &"enemies", &"civilians"]:
		for person: Node in get_tree().get_nodes_in_group(group):
			var body := person as CharacterBody3D
			# Someone in a car stays where they got in, switched off.
			if body == null or body.get_meta(&"dead", false) or not body.can_process():
				continue
			var speed := Vector2(body.velocity.x, body.velocity.z).length()
			if group != &"civilians" or speed >= float((config["flocks"] as Dictionary)["run_speed"]):
				out.append({"at": body.global_position, "speed": speed})
	for car: Node in get_tree().get_nodes_in_group(&"vehicles"):
		var body := car as RigidBody3D
		if body != null and body.linear_velocity.length() > CAR_MOVES:
			out.append({"at": body.global_position, "speed": INF})
	return out


## How high a flight must go over its perches: the first height where nothing solid is in the
## way of the flock's width.
func _clears(from: Vector3, to: Vector3) -> float:
	var least := float((config["flocks"] as Dictionary)["height"])
	var world := get_viewport().world_3d
	var top := maxf(from.y, to.y)
	var way := Vector3(to.x - from.x, 0.0, to.z - from.z).normalized()
	var beside := Vector3(way.z, 0.0, -way.x) * PigeonView.CIRCLE
	for step in HEIGHTS_TRIED:
		var over := least + step * HEIGHT_STEP
		var clear := true
		for off: Vector3 in [Vector3.ZERO, beside, -beside]:
			var ray := PhysicsRayQueryParameters3D.create(Vector3(from.x, top + over - 2.0, from.z) + off, Vector3(to.x, top + over - 2.0, to.z) + off, PhysicsLayers.SOLID)
			ray.hit_from_inside = true
			if not world.direct_space_state.intersect_ray(ray).is_empty():
				clear = false
				break
		if clear:
			return over
	return least + HEIGHTS_TRIED * HEIGHT_STEP


## For playtests: every flock this machine knows, [{flock, to (where it sits or lands), birds,
## in_air}], the server's or the ones drawn here.
func flocks_known() -> Array[Dictionary]:
	if pigeons != null:
		return pigeons.known()
	var out: Array[Dictionary] = []
	if flocks != null:
		for i in flocks.flocks.size():
			var flock := flocks.flocks[i]
			out.append({"flock": i, "to": flock["perch"]["from"], "birds": flock["birds"], "in_air": float(flock["up"]) > 0.0})
	return out


## Server: flock `i` goes up now, for everyone.
func server_send_up(i: int) -> void:
	var flight := flocks.fly(i)
	if not flight.is_empty():
		Net.server_broadcast(&"street_life.flew", flight)


func _server_startle(at: Vector3) -> void:
	if flocks == null:
		return
	for i in flocks.startled(at):
		server_send_up(i)


func _on_life_spots(p: Dictionary) -> void:
	if smoke != null:
		smoke.set_chimneys(p["chimneys"])
		litter.streets = p["streets"]
	if not multiplayer.is_server():
		return
	var open: Array[Dictionary] = []
	for spot: Dictionary in p["open"]:
		open.append({"from": spot["at"], "to": spot["at"], "reach": spot["reach"]})
	var roofs: Array[Dictionary] = []
	for ridge: Dictionary in p["ridges"]:
		roofs.append({"from": ridge["from"], "to": ridge["to"], "reach": 0.0})
	var settling := flocks == null
	if settling:
		flocks = Flocks.new(config["flocks"], randi())
		flocks.clears = _clears
	flocks.set_perches(open, roofs)
	if settling:
		Net.server_broadcast(&"street_life.sat", {"flocks": flocks.sitting()})
	else:
		for i in flocks.homeless():
			server_send_up(i)


func _on_peer_joined(peer: int) -> void:
	if flocks != null and multiplayer.is_server() and multiplayer.get_peers().has(peer):
		_catch_up.rpc_id(peer, flocks.sitting())


@rpc("authority", "call_remote", "reliable")
func _catch_up(sitting: Array) -> void:
	_on_sat({"flocks": sitting})


func _on_sat(p: Dictionary) -> void:
	if pigeons != null:
		for flock: Dictionary in p["flocks"]:
			pigeons.settle(flock)


func _on_flew(p: Dictionary) -> void:
	if pigeons != null:
		pigeons.fly(p)


func _on_shot(p: Dictionary) -> void:
	if p.has("from"):
		_server_startle(p["from"])


func _on_landed(p: Dictionary) -> void:
	if p.has("to"):
		_server_startle(p["to"])


func _on_explosion(p: Dictionary) -> void:
	if p.has("position"):
		_server_startle(p["position"])


func _on_weather(p: Dictionary) -> void:
	if smoke != null and p.has("wind"):
		_blow(p["wind"])


func _blow(wind: Vector2) -> void:
	smoke.set_wind(wind)
	litter.wind = wind
