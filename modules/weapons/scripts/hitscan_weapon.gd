class_name HitscanWeapon
extends Node3D
## A carried gun's logic (its rounds fly in RoundFlights), at the holder's camera so shots follow the aim. It has
## no mesh: the one visible rifle is in the body's hands. Reads the holder's PlayerIntent;
## the server decides every hit.
## Fire rules (rate, magazine, reload, the bolt after each shot, spread) run in Rust
## (`WeaponRules`).

## What armour made of a hit, as `weapon.hit_body` answers and `weapon.landed` tells.
const ARMOUR_STOPPED := 1
const ARMOUR_THROUGH := 2
const CONFIG := "res://modules/weapons/data/weapons.json"
const ROUNDS := "res://modules/weapons/data/rounds.json"
const REQUIRED := {
	"damage": TYPE_FLOAT,
	"rounds_per_minute": TYPE_FLOAT,
	"magazine": TYPE_FLOAT,
	"reload_seconds": TYPE_FLOAT,
	"spread_degrees": TYPE_FLOAT,
	"range": TYPE_FLOAT,
	"recoil_pitch_degrees": TYPE_FLOAT,
	"recoil_yaw_degrees": TYPE_FLOAT,
	"kick_back": TYPE_FLOAT,
	"kick_return": TYPE_FLOAT,
	"recoil_recovery": TYPE_FLOAT,
	"recoil_recovery_share": TYPE_FLOAT,
	"ads_spread_multiplier": TYPE_FLOAT,
	"braced_spread_multiplier": TYPE_FLOAT,
	"braced_max_speed": TYPE_FLOAT,
	"moving_spread_multiplier": TYPE_FLOAT,
	"moving_spread_speed": TYPE_FLOAT,
	"ads_zoom": TYPE_FLOAT,
}

@export var weapon_id: String = "rifle"

## Set before adding to the tree to override `weapons.json` with a gun's assembled stats
## (fire rate, damage, magazine, recoil ...); the feel values still come from the file.
var stats: Dictionary = {}
## The player carrying this weapon. Set by the weapons module when it equips.
var holder: PlayerController
## Only the drawn weapon fires; the other keeps its magazine and waits.
var active := true
## One shot per trigger pull (pistols) instead of firing while held.
var semi_auto := false
## Seconds to work the bolt after each shot before the next can fire; 0 for a gun that
## loads itself. Set from the receiver's `action` ("manual") and `cycle_seconds`.
var cycle_seconds := 0.0
## Loads one round per `reload_seconds` instead of a magazine at once (a revolver); firing
## or switching away stops it with what is loaded. Set from the receiver's `reload`.
var round_by_round := false
var rules := WeaponRules.new()
## Server: where a counted gun's rounds come from (#563; a player's guns). Unset, a reload
## fills the gun from nothing as before (soldiers, the launcher).
## `reload_from(weapon) -> int`: rounds the reload brings, after taking them on (the fuller
## magazine swapped in; for a round-by-round gun, the loose rounds there are to load), -1
## when there is nothing to reload from, or -2 when the source reloads by rebuilding the gun
## (a different magazine part fitted), so this one does nothing more.
var reload_from: Callable
## `on_fired(weapon)`: a round left the gun.
var on_fired: Callable
## `on_loaded(weapon, rounds)`: a round-by-round reload loaded this many more.
var on_loaded: Callable
## The calibre the gun fires ("" for none, the launcher), from its receiver; the bare rifle
## scene is a 5.56 gun, so it carries that default for tests that skip the weapons module.
@export var calibre := ""
## Round item ids an uncounted gun cycles through as it fires (a soldier's load, last first);
## empty when the gun's rounds are counted on its item or it fires nothing (the launcher).
var round_mix: Array = []

## In the secondary slot: zeroed closer.
var sidearm := false
## What its scope is set to, metres; 0 for the gun's own zero.
var zeroed_at := 0.0

var _cycles := false
var _recoil_rng := RandomNumberGenerator.new()
var _mix_i := -1
## On a client, the server's word on this gun's magazine; the rules only run on the server.
var _synced_ammo := -1
var _synced_reloading := false
var _sent := Vector2i(-1, -1)
var _draw_left := 0.0
var _trigger_was_down := false
## Recoil applied to the view that has not yet been pulled back.
var _recoil_debt := Vector2.ZERO


func _ready() -> void:
	# Net's session report reads the local player's rounds through this group.
	add_to_group(&"held_weapons")
	var data: Variant = Data.load_json(CONFIG)
	if not data is Dictionary or not (data as Dictionary).has(weapon_id):
		Log.error(&"weapons", "%s: no weapon '%s'" % [CONFIG, weapon_id])
		set_physics_process(false)
		return
	stats = (data[weapon_id] as Dictionary).merged(stats, true)
	if not Data.require(CONFIG, stats, REQUIRED):
		set_physics_process(false)
		return
	# Seeded per weapon so server and owning client roll the same spread.
	rules.setup(stats["rounds_per_minute"], int(stats["magazine"]), stats["reload_seconds"], deg_to_rad(stats["spread_degrees"]), cycle_seconds, round_by_round, get_instance_id())


## Rounds left. Clients show what the server last told them; only the server fires.
func ammo() -> int:
	if not multiplayer.is_server() and _synced_ammo >= 0:
		return _synced_ammo
	return rules.ammo()


## True while the bolt is being worked after a shot (server and solo; clients don't run the
## rules).
func is_cycling() -> bool:
	return rules.is_cycling()


func is_reloading() -> bool:
	if not multiplayer.is_server() and _synced_ammo >= 0:
		return _synced_reloading
	return rules.is_reloading()


## Drawing takes a moment before the gun can fire.
func start_draw() -> void:
	_draw_left = float(stats.get("draw_seconds", 0.0))
	_trigger_was_down = true


func _physics_process(delta: float) -> void:
	var prof := Prof.start()
	_physics_tick(delta)
	Prof.stop(&"weapons/hitscan_weapon:physics", prof)


func _physics_tick(delta: float) -> void:
	var before := rules.ammo()
	# Hurt arms take longer over a reload; nothing else about the gun slows down.
	rules.tick(delta / holder.limits.handling if holder != null and rules.is_reloading() else delta)
	if round_by_round and on_loaded.is_valid() and rules.ammo() > before:
		on_loaded.call(self, rules.ammo() - before)
	if holder == null:
		return
	_sync_magazine()
	if not active:
		return
	_draw_left = maxf(_draw_left - delta, 0.0)
	var intent := holder.intent()
	if intent.consume_reload():
		request_reload()
		# A magazine of another size changes the build, which puts a new gun in this one's place.
		if not is_inside_tree():
			return
	var pull := intent.fire and not (semi_auto and _trigger_was_down)
	# A trigger held from a ladder (where it does nothing) is not a new pull on stepping off it.
	_trigger_was_down = intent.fire or holder.climbing
	if pull and _draw_left <= 0.0:
		request_fire(global_transform.origin, -global_transform.basis.z)
	elif not intent.fire:
		_recover_recoil(delta)


## Server: tells the owning client about its magazine whenever it changes, so their ammo
## counter and RELOADING are right. Without this a client only knows its own copy, which
## never fires.
func _sync_magazine() -> void:
	if not multiplayer.is_server() or multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return
	var owner_peer := int(holder.get_meta(&"peer_id", 1))
	if owner_peer == multiplayer.get_unique_id() or not multiplayer.get_peers().has(owner_peer):
		return
	var now := Vector2i(rules.ammo(), 1 if rules.is_reloading() else 0)
	if now == _sent:
		return
	_sent = now
	_receive_magazine.rpc_id(owner_peer, now.x, now.y == 1)


@rpc("authority", "call_remote", "reliable")
func _receive_magazine(rounds: int, reloading: bool) -> void:
	_synced_ammo = rounds
	_synced_reloading = reloading


## Between bursts the view drifts back toward where it was aimed, so tapping stays on
## target while long sprays still climb.
func _recover_recoil(delta: float) -> void:
	if _recoil_debt.is_zero_approx():
		return
	var step := _recoil_debt * (1.0 - exp(-float(stats["recoil_recovery"]) * delta))
	_recoil_debt -= step
	holder.intent().look_delta -= step


## Client entry point. Without a network peer the local instance is the server, so this
## goes straight to server_fire; #9 to #11 route it through an RPC and the journal.
func request_fire(origin: Vector3, direction: Vector3) -> void:
	if multiplayer.is_server():
		server_fire(origin, direction)


func request_reload() -> void:
	if not multiplayer.is_server():
		return
	if not reload_from.is_valid():
		rules.start_reload()
		return
	# Asked before the source swaps anything: a reload under way takes no second magazine.
	# A full gun keeps its magazine rather than trading it for a smaller or emptier one.
	if rules.is_reloading() or rules.ammo() >= int(stats["magazine"]):
		return
	var rounds := int(reload_from.call(self))
	if rounds == -2:
		return
	if rounds < 0:
		EventBus.publish(&"weapons.no_magazine", {"holder": holder, "calibre": calibre})
		return
	rules.start_reload_to(rounds)


## Server only: applies the fire rules and sends the round on its way (RoundFlights).
func server_fire(origin: Vector3, direction: Vector3) -> void:
	# Swimming keeps the weapon out of the water (and out of use); climbing a ladder takes both hands.
	if holder != null and (holder.get_meta(&"dead", false) or holder.get_meta(&"swimming", false) or holder.climbing):
		return
	if not rules.try_fire():
		return
	var round_id := ""
	if on_fired.is_valid():
		round_id = str(on_fired.call(self))
	elif not round_mix.is_empty():
		# The mix is a magazine: the last one fires first, and it cycles (the gun is
		# uncounted, so it never runs dry).
		_mix_i -= 1
		if _mix_i < 0:
			_mix_i = round_mix.size() - 1
		round_id = str(round_mix[_mix_i])
	var round := round_data(round_id)
	if round.is_empty() and not calibre.is_empty():
		# A gun that fires without a counted magazine (a soldier's, until it carries its own
		# load) shoots its calibre's plain round.
		round = round_data(plain_round_of(calibre))
	# The roll is seeded in the rules; how the holder stands only scales it, so it stays a
	# pure function of the seed and the synced intent.
	var spread := rules.last_spread() * spread_scale(holder != null and holder.intent().aim, is_braced(), is_moving())
	# Clients don't run the rules, so the effects learn from here whether a bolt follows.
	var cycles := rules.is_cycling()
	var speed := float(round.get("speed_mps", RoundFlights.config()["default_speed_mps"]))
	var basis := Basis.looking_at(direction)
	var up := RoundFlights.elevation(speed, float(round.get("drag", 0.0)), zero_metres())
	var dir := (basis * Vector3(tan(spread.x), tan(spread.y + up), -1.0)).normalized()
	# What the round deals before the pass-through decay: its own damage times the gun's
	# barrel-length factor, or the gun's own number when it fires no round.
	var damage := float(stats["damage"]) * (float(round["damage"]) if not round.is_empty() else 1.0)
	_cycles = cycles
	RoundFlights.of(self).server_launch(self, origin, dir * speed, {"round": round, "damage": damage, "penetration": float(round.get("penetration", 0.0)), "tracer": bool(round.get("tracer", false))})


## Server: a round of `flight` (RoundFlights) hits someone at `point`, travelling `way`. Returns
## `{damage, carried, headshot, armour}`: what it dealt, and what it carried there.
static func server_hurt(health: HealthComponent, shooter: PlayerController, flight: Dictionary, point: Vector3, way: Vector3, head: bool) -> Dictionary:
	var target := health.get_parent()
	var round: Dictionary = flight["round"]
	var scale := float(flight["scale"])
	var carried := float(flight["damage"])
	var headshot := head or is_headshot(target, point)
	var part := BodyZones.part_of(target as Node3D, point - way, point, headshot) if target is Node3D else &""
	var armour := 0
	if not round.is_empty() and not health.is_dead():
		# Armour answers with what reaches the body and what became of the round. Its penetration
		# is what walls on the way have left of it.
		var worn := round.merged({"penetration": flight["penetration"]}, true)
		var ask := {"target": target, "point": point, "headshot": headshot, "part": part, "round": worn, "damage": carried * scale, "armour": 0}
		EventBus.publish(&"weapon.hit_body", ask)
		carried = float(ask["damage"]) / maxf(scale, 0.0001)
		armour = int(ask["armour"])
	var stopped := armour == ARMOUR_STOPPED
	if not stopped and randf() < float(round.get("fragment_chance", 0.0)):
		# A fragmenting round on flesh: the data's multiplier on top.
		carried *= fragment_multiplier()
	var damage := health.server_apply_damage(_damage_for(target, headshot and not stopped, health, carried) * scale, shooter, part, &"round")
	if damage > 0.0 and health.is_dead() and headshot and not stopped:
		# Server-local: a kill through the head, for kill stats.
		EventBus.publish(&"weapon.headshot_kill", {"holder": shooter, "target": target})
	return {"damage": damage, "carried": carried * scale, "headshot": headshot, "armour": armour}


## Where this gun hits level with its sights, metres: what its scope is set to, or the zero
## guns without one come with. A soldier sets its own to how far its target is.
func zero_metres() -> float:
	if zeroed_at > 0.0:
		return zeroed_at
	return float(RoundFlights.config()["zero_sidearm_metres" if sidearm else "zero_metres"])


## How much of the gun's spread a shot gets: all of it from the hip, `ads_spread_multiplier`
## of it aimed (a bolt-action's receiver sets its own, far smaller, so it is only accurate
## through the scope), times `braced_spread_multiplier` when braced (a machine gun on its
## bipod; 1 for guns that gain nothing from it), times `moving_spread_multiplier` on the
## move (a heavy pistol; 1 for most guns), times the holder's `aim_spread_multiplier` (wider
## while rounds are passing close to them).
func spread_scale(aimed: bool, braced: bool = false, moving: bool = false) -> float:
	var scale := float(stats["ads_spread_multiplier"]) if aimed else 1.0
	if braced:
		scale *= float(stats["braced_spread_multiplier"])
	if moving:
		scale *= float(stats["moving_spread_multiplier"])
	if holder != null:
		scale *= holder.aim_spread_multiplier * holder.limits.spread * holder.limits.unsteady
	return scale


## Crouched and still on the ground: the gun rests on something, so it shoots tighter. Not
## while creeping along faster than `braced_max_speed`, sliding, or in the air.
func is_braced() -> bool:
	if holder == null or not holder.intent().crouch or holder.is_sliding() or not holder.grounded():
		return false
	return holder.horizontal_speed() <= float(stats["braced_max_speed"])


## On the move: faster than `moving_spread_speed` along the ground, or off it.
func is_moving() -> bool:
	if holder == null:
		return false
	return not holder.grounded() or holder.horizontal_speed() > float(stats["moving_spread_speed"])


## The round's numbers (rounds.json), or {} for an id that has none.
static func round_data(round_id: String) -> Dictionary:
	var data: Variant = Data.load_json(ROUNDS)
	if data is Dictionary:
		return ((data as Dictionary).get("rounds", {}) as Dictionary).get(round_id, {})
	return {}


## The plain round of `calibre` (items.json `contents.plain`), or "".
static func plain_round_of(calibre: String) -> String:
	var data: Variant = Data.load_json("res://modules/inventory/data/items.json")
	if data is Dictionary:
		return str((((data as Dictionary).get("contents", {}) as Dictionary).get("plain", {}) as Dictionary).get(calibre, ""))
	return ""


## The premium rounds of `calibre` (items.json `contents.premium`), the non-plain ones.
static func premium_rounds_of(calibre: String) -> Array:
	var data: Variant = Data.load_json("res://modules/inventory/data/items.json")
	if data is Dictionary:
		return (((data as Dictionary).get("contents", {}) as Dictionary).get("premium", {}) as Dictionary).get(calibre, [])
	return []


## What a fragmenting flesh hit multiplies the round's damage by (rounds.json).
static func fragment_multiplier() -> float:
	var data: Variant = Data.load_json(ROUNDS)
	return float((data as Dictionary).get("fragment_multiplier", 1.5)) if data is Dictionary else 1.5


## Server: round `id` left this gun, for everyone who has its holder.
func replay_fired(id: int, from: Vector3, velocity: Vector3, drag: float, tracer: bool) -> void:
	_replay_fired(id, from, velocity, drag, _cycles, tracer)
	var peers := replay_peers(holder)
	for peer in peers:
		_replay_fired.rpc_id(peer, id, from, velocity, drag, _cycles, tracer)
	NetStats.add(&"rpc/shot", NetStats.size_of([id, from, velocity, drag, _cycles, tracer]) * peers.size())


## Everywhere: publishes `weapon.fired` (sound, flash, the round's flight drawn) and kicks the
## aim on the instance that owns this player. `cycles`: the bolt is worked after this shot (a
## manual action with rounds left). What the round hits comes later, as `weapon.landed`.
@rpc("authority", "call_remote", "reliable")
func _replay_fired(id: int, from: Vector3, velocity: Vector3, drag: float, cycles: bool, tracer: bool) -> void:
	RoundFlights.of(self).remember(id, self, tracer)
	_play_shot_effects()
	EventBus.publish(&"weapon.fired", {"round": id, "weapon": self, "holder": holder, "from": from, "velocity": velocity, "drag": drag, "cycles": cycles, "tracer": tracer})


## A shot's damage: `base` (the round's damage times the gun's factor, the fragmenting roll
## already in), unless it hit the head. Headshots kill the teams listed in weapons.json
## `headshot.kills` outright (soldiers, unless a helmet stops the round) and multiply the damage for
## everyone else.
static func _damage_for(target: Node, headshot: bool, health: HealthComponent, base: float) -> float:
	if not headshot:
		return base
	var data: Variant = Data.load_json(CONFIG)
	var rules_cfg: Dictionary = (data as Dictionary).get("headshot", {}) if data is Dictionary else {}
	if team_of(target) in (rules_cfg.get("kills", []) as Array):
		# All they could ever have: what is left overall says nothing about what the head has.
		return maxf(health.max_health, base)
	# A body in parts has a head that takes little by itself.
	return base if health.model != null else base * float(rules_cfg.get("multiplier", 1.0))


## True when `point` is on the body's head as it is drawn (HeadHitbox), not on an arm or a
## gun beside it at the same height.
static func is_headshot(target: Node, point: Vector3) -> bool:
	return target is Node3D and target.is_in_group(HeadHitbox.GROUP) and HeadHitbox.contains(target as Node3D, point)


## The gun `body` has drawn, or null.
static func drawn_by(body: Node) -> HitscanWeapon:
	var camera := body.get_node_or_null(^"Head/Camera")
	if camera != null:
		for child in camera.get_children():
			var gun := child as HitscanWeapon
			if gun != null and gun.active and not gun.is_queued_for_deletion():
				return gun
	return null


## Same side (players with players, enemies with enemies) and friendly fire off.
static func spares(shooter: Node, target: Node) -> bool:
	if shooter == null or target == shooter:
		return false
	var mine := team_of(shooter)
	if mine.is_empty() or mine != team_of(target):
		return false
	var data: Variant = Data.load_json(CONFIG)
	return not (data is Dictionary and bool((data as Dictionary).get("friendly_fire", false)))


## The clients that have `holder` (and so its weapons): all of them unless its synchronizer
## is shown only to some (NetRelevance: soldiers far from a client aren't spawned there).
static func replay_peers(holder: Node) -> Array[int]:
	var out: Array[int] = []
	if holder == null or not holder.is_inside_tree():
		return out
	var sync := holder.get_node_or_null(^"NetSync") as MultiplayerSynchronizer
	# The session's own peers only get replication once they have joined (NetGate).
	var gated := holder.multiplayer == Net.multiplayer
	for peer in holder.multiplayer.get_peers():
		if gated and not Net.replicates_to(peer):
			continue
		if sync == null or sync.public_visibility or sync.get_visibility_for(peer):
			out.append(peer)
	return out


## A body's side: its `team` meta, or "players" for players; empty for anything else.
static func team_of(node: Node) -> String:
	if node.has_meta(&"team"):
		return str(node.get_meta(&"team"))
	return "players" if node.is_in_group(&"players") else ""


## True on the one instance whose player is holding this weapon (solo, or that client).
func _held_locally() -> bool:
	if holder == null or not Net.has_local_player():
		return false
	return int(holder.get_meta(&"peer_id", Net.local_peer_id())) == Net.local_peer_id()


## Recoil for the shooter's own view. The gun's visible kick is ShotEffects.
func _play_shot_effects() -> void:
	if _held_locally():
		var pitch := deg_to_rad(stats["recoil_pitch_degrees"])
		var yaw := deg_to_rad(stats["recoil_yaw_degrees"]) * _recoil_rng.randf_range(-1.0, 1.0)
		# Negative y looks up: the controller pitches down for positive look_delta.y.
		var kick := Vector2(yaw, -pitch)
		holder.intent().look_delta += kick
		_recoil_debt += kick * float(stats["recoil_recovery_share"])
