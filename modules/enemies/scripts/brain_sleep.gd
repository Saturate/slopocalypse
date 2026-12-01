class_name BrainSleep
extends Node
## Server: soldiers and civilians far from every player sleep. A sleeping one's body and brain
## don't step at all (no walking, looking or shooting); it stands where it was. It wakes
## once a player comes within `distance`, and falls asleep again only past `distance +
## margin`, so it doesn't flicker at the edge. With nobody connected, everyone sleeps.
##
## `distance` stays past what clients are sent (data/net.json's relevance distance and
## margin), so nobody a player can see is ever asleep. One with something on its mind (a
## soldier with a target or under fire, an alarmed civilian) stays awake wherever it is, and
## a sleeper that hears a shot, a blast or a squad mate's call wakes at once (`wake`), so a
## fight started far from players (soldiers of two factions) plays out.
##
## Awake soldiers think at a rate set here (`EnemyBrain.set_think_every`, data `think`):
## `near_seconds` apart within `near_metres` of a player, `view_seconds` apart where a player
## faces them, `far_seconds` apart otherwise. Between thinks a body carries on with what it
## last decided, like a person's reaction time (#546).
##
## A player in a car counts where the car is (their own body stays parked where they got in).
## A player turning up somewhere new (joining, respawning, getting out of a car) is checked
## at once rather than at the next sweep, so nobody is sent a sleeper.
##
## Nobody ends up under the ground (#534). The server builds ground collision around soldiers
## a few tiles a frame, so one landing far from players can stand where there is nothing to
## stand on yet: it is held asleep there, whoever is near, until the ground has collision
## (`hold_for_ground`, at set-up and every sweep). One found more than `buried_metres` under
## the surface anyway is put back on top.

const CONFIG := "res://modules/enemies/data/enemies.json"
## Put back this far over the surface, so it lands on it rather than in it.
const LIFT := 0.3
## Ground collision this far around one counts as somewhere to stand.
const GROUND_RADIUS := 1.0

var distance := 360.0
var margin := 40.0
var every := 0.5
var jump := 10.0
var buried := 1.0
var near := 40.0
var near_seconds := 0.1
var view_cos := cos(deg_to_rad(60.0))
var view_seconds := 0.25
var far_seconds := 0.5
var _since := 0.0
## Where the players were at the last sweep.
var _swept_at: Array[Vector3] = []


func _ready() -> void:
	# The enemies module finds it here to hold a new arrival before it can fall.
	add_to_group(&"brain_sleep")
	var data: Variant = Data.load_json(CONFIG)
	if not data is Dictionary:
		return
	var cfg: Dictionary = (data as Dictionary).get("sleep", {})
	if Data.require(CONFIG, cfg, {"distance": TYPE_FLOAT, "margin": TYPE_FLOAT, "check_seconds": TYPE_FLOAT, "jump_metres": TYPE_FLOAT, "buried_metres": TYPE_FLOAT}):
		distance = float(cfg["distance"])
		margin = float(cfg["margin"])
		every = float(cfg["check_seconds"])
		jump = float(cfg["jump_metres"])
		buried = float(cfg["buried_metres"])
	var think: Dictionary = (data as Dictionary).get("think", {})
	if Data.require(CONFIG, think, {"near_metres": TYPE_FLOAT, "near_seconds": TYPE_FLOAT, "view_degrees": TYPE_FLOAT, "view_seconds": TYPE_FLOAT, "far_seconds": TYPE_FLOAT}):
		near = float(think["near_metres"])
		near_seconds = float(think["near_seconds"])
		view_cos = cos(deg_to_rad(float(think["view_degrees"]) / 2.0))
		view_seconds = float(think["view_seconds"])
		far_seconds = float(think["far_seconds"])


## Whether one `nearest` metres from the closest player (INF with nobody there) sleeps:
## past `reach + margin`, or, if it already does, past `reach`.
static func sleeps(was: bool, nearest: float, reach: float, margin_m: float) -> bool:
	return nearest > reach + (0.0 if was else margin_m)


## Put to sleep here, as opposed to stopped by something else (a capture, death).
static func is_asleep(body: Node) -> bool:
	return body.get_meta(&"asleep", false)


## Whether the players stand somewhere the last sweep didn't see: more or fewer of them, or
## one more than `jump_m` from where they were.
static func moved(before: Array[Vector3], now: Array[Vector3], jump_m: float) -> bool:
	if before.size() != now.size():
		return true
	for i in now.size():
		if before[i].distance_to(now[i]) > jump_m:
			return true
	return false


## Seconds between an awake soldier's thinks, standing at `at`: `near_s` within `near_m` of
## a spot in `spots`, `view_s` when a player there faces it (`facing`: their flat forward,
## within the half-angle whose cosine is `view_cos`), `far_s` otherwise.
static func think_every(at: Vector3, spots: Array[Vector3], facing: Array[Vector3], near_m: float, near_s: float, view_cos_half: float, view_s: float, far_s: float) -> float:
	var out := far_s
	for i in spots.size():
		var to := Vector3(at.x - spots[i].x, 0.0, at.z - spots[i].z)
		if to.length() <= near_m:
			return near_s
		if facing[i].dot(to.normalized()) >= view_cos_half:
			out = view_s
	return out


## Each player's flat forward, in the order of `player_spots`.
func player_facing() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for p: Node in get_tree().get_nodes_in_group(&"players"):
		var player := p as Node3D
		if player != null:
			var forward := -player.global_basis.z
			out.append(Vector3(forward.x, 0.0, forward.z).normalized())
	return out


## Stops `body` and its brain where they stand. Its intent is let go first, so its gun does
## not keep firing a burst it was in the middle of.
static func put_to_sleep(body: PlayerController) -> void:
	var brain := body.get_node_or_null("Brain")
	if brain == null or is_asleep(body):
		return
	body.set_meta(&"asleep", true)
	var intent := body.intent()
	intent.move = Vector2.ZERO
	intent.fire = false
	intent.sprint = false
	brain.set_physics_process(false)
	body.set_physics_process(false)
	body.set_process(false)


## Starts `body` and its brain again (not a dead one: its body stays stopped).
static func wake(body: PlayerController) -> void:
	var brain := body.get_node_or_null("Brain")
	if brain == null or not is_asleep(body) or body.get_meta(&"dead", false):
		return
	body.set_meta(&"asleep", false)
	brain.set_physics_process(true)
	body.set_physics_process(true)
	body.set_process(true)


func _physics_process(delta: float) -> void:
	var prof := Prof.start()
	_since += delta
	var spots := player_spots()
	if _since >= every or moved(_swept_at, spots, jump):
		_since = 0.0
		_sweep(spots)
	Prof.stop(&"enemies/brain_sleep", prof)


## Where each player is, or the car they sit in.
func player_spots() -> Array[Vector3]:
	var cars := PlayerSpot.cars_api(get_tree())
	var out: Array[Vector3] = []
	for p: Node in get_tree().get_nodes_in_group(&"players"):
		var player := p as Node3D
		if player != null:
			out.append(PlayerSpot.of(player, cars))
	return out


## Puts far ones to sleep and wakes near (or busy) ones.
func update() -> void:
	_sweep(player_spots())


func _sweep(spots: Array[Vector3]) -> void:
	_swept_at = spots
	var facing := player_facing()
	for group: StringName in [&"enemies", &"civilians"]:
		for node: Node in get_tree().get_nodes_in_group(group):
			var body := node as PlayerController
			if body == null or body.get_meta(&"dead", false):
				continue
			var brain := body.get_node_or_null("Brain")
			if brain == null or hold_for_ground(body):
				continue
			var nearest := INF
			for at in spots:
				nearest = minf(nearest, at.distance_to(body.global_position))
			var busy := brain.has_method(&"busy") and bool(brain.call(&"busy"))
			if not busy and sleeps(is_asleep(body), nearest, distance, margin):
				put_to_sleep(body)
				continue
			wake(body)
			if brain is EnemyBrain:
				(brain as EnemyBrain).set_think_every(think_every(body.global_position, spots, facing, near, near_seconds, view_cos, view_seconds, far_seconds))


## Server: puts `body` back on top if it is more than `buried` under the ground's surface, then
## holds it asleep if the ground there has no collision yet. True while held. Ground that
## can't say (no `surface_height` or `is_ready_at`: test grounds) holds nobody.
func hold_for_ground(body: PlayerController) -> bool:
	var ground := get_tree().get_first_node_in_group(&"ground")
	if ground == null or not ground.has_method(&"surface_height") or not ground.has_method(&"is_ready_at"):
		return false
	var at := body.global_position
	var surface := float(ground.call(&"surface_height", at.x, at.z))
	if at.y < surface - buried:
		Log.warn(&"enemies", "%s was %.0f m under the ground at %s; put back on top" % [body.name, surface - at.y, at])
		body.global_position = Vector3(at.x, surface + LIFT, at.z)
		body.velocity = Vector3.ZERO
	if bool(ground.call(&"is_ready_at", body.global_position, GROUND_RADIUS)):
		return false
	put_to_sleep(body)
	return true
