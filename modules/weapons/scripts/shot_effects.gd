class_name ShotEffects
extends Node
## Client-only: what every shot looks like, for every shooter. The rifle in the shooter's
## hands is the only rifle, so the flash, the tracer and the gun's kick all come from its
## muzzle. Where the bullet lands was decided by the server along the shooter's aim.

## How long a tracer streak stays up.
const TRACER_SECONDS := 0.1
const IMPACT_SECONDS := 0.25
## A streak that left the muzzle is on the round's own path after this many metres.
const CONVERGE_METRES := 25.0
const LINE_WIDTH := 0.012
const TRAIL_AT_NIGHT := 0.3
## A tracer that lands before it is drawn flying is this many times as thick as a plain line.
const TRACER_NEAR := 1.6
## A burning tracer shows however far off it is: never thinner than this for each metre away,
## about three pixels on a 1080-line screen.
const TRACER_SEEN := 0.005
## No impact puff closer than this to the camera (metres): a round hitting the player whose
## eyes these are would fill the screen with it.
const IMPACT_NEAR := 1.0
const CONFIG := "res://modules/weapons/data/weapons.json"

## Held rifle's instance id -> [rifle, where it rests in the hands], so kicks always return to
## the same place. Keyed by id, not by the node: a rifle freed with a dead soldier's body is no
## longer a Node3D, and a node-typed dictionary then refuses to erase it, every frame.
var _rest: Dictionary[int, Array] = {}
## Rounds in the air by id, as they are drawn.
var _flying: Dictionary[int, Dictionary] = {}
## Muzzle flashes, shown or waiting; the next shot takes the one after the last.
var _flashes: Array[MuzzleFlash] = []
var _next_flash := 0
var _tracer: StandardMaterial3D
var _trail: StandardMaterial3D
var _kick_back := 0.0
var _kick_return := 0.0


func _ready() -> void:
	var data: Variant = Data.load_json(CONFIG)
	if data is Dictionary and (data as Dictionary).has("rifle"):
		_kick_back = float(data["rifle"].get("kick_back", 0.0))
		_kick_return = float(data["rifle"].get("kick_return", 0.0))
	EventBus.subscribe(&"weapon.fired", _on_fired)
	EventBus.subscribe(&"weapon.landed", _on_landed)


func _exit_tree() -> void:
	EventBus.unsubscribe(&"weapon.fired", _on_fired)
	EventBus.unsubscribe(&"weapon.landed", _on_landed)


func _process(delta: float) -> void:
	var prof := Prof.start()
	_process_tick(delta)
	Prof.stop(&"weapons/shot_effects:frame", prof)


func _process_tick(delta: float) -> void:
	_fly(delta)
	for flash in _flashes:
		flash.advance(delta)
	var settle := 1.0 - exp(-_kick_return * delta)
	for id: int in _rest.keys():
		var held: Variant = _rest[id][0]
		if not is_instance_valid(held):
			_rest.erase(id)
			continue
		(held as Node3D).position = (held as Node3D).position.lerp(_rest[id][1], settle)


## Remembers where a rifle rests before its first kick.
func remember(held: Node3D) -> void:
	if not _rest.has(held.get_instance_id()):
		_rest[held.get_instance_id()] = [held, held.position]


## How many rifles are settling back after a kick.
func kicked_count() -> int:
	return _rest.size()


func _on_fired(p: Dictionary) -> void:
	var from: Vector3 = p["from"]
	var held := held_rifle(p.get("holder") as Node)
	var muzzle: Node3D = null
	var weapon := p.get("weapon") as HitscanWeapon
	if held != null:
		muzzle = held.find_child("Muzzle", true, false) as Node3D
		if muzzle != null:
			from = muzzle.global_position
		remember(held)
		# The rifle's nose points along -Z, so the kick pushes it back toward the shoulder.
		held.position.z += _kick_back
		# A bolt-action's bolt is worked after every shot but the last; its hand goes to it.
		if weapon != null and weapon.cycle_seconds > 0.0 and bool(p.get("cycles", false)):
			BoltCycle.start(held, weapon.cycle_seconds, weapon)
	_flash(weapon, muzzle, from, p.get("velocity", Vector3.FORWARD))
	if p.has("velocity"):
		_flying[int(p["round"])] = {"at": p["from"], "velocity": p["velocity"], "drag": float(p["drag"]), "muzzle": from, "tracer": bool(p.get("tracer", false)), "flown": 0.0, "seconds": 0.0, "streak": null}


func _on_landed(p: Dictionary) -> void:
	if bool(p.get("struck", true)):
		_spawn_impact(p["to"])
	var id := int(p.get("round", -1))
	if not _flying.has(id):
		return
	var flight: Dictionary = _flying[id]
	var to: Vector3 = p["to"]
	# So close that it landed before it was ever drawn: one streak to where it struck.
	if float(flight["flown"]) == 0.0:
		_flash_line(flight["muzzle"], to, bool(flight["tracer"]))
	if bool(p.get("last", true)):
		_end(id)
	else:
		# Out of the far side it is on its own path, not on its way from the muzzle.
		flight["muzzle"] = (flight["at"] as Vector3) - (flight["velocity"] as Vector3).normalized() * float(flight["flown"])


func _end(id: int) -> void:
	var streak: Variant = _flying[id]["streak"]
	if is_instance_valid(streak):
		(streak as Node).queue_free()
	_flying.erase(id)


## Moves the drawn rounds along the way the server flies them. A tracer is a streak all the
## way; any other round shows only as a faint line near the gun.
func _fly(delta: float) -> void:
	var cfg := RoundFlights.config()
	for id: int in _flying.keys():
		var flight: Dictionary = _flying[id]
		var before: Vector3 = flight["at"]
		var next := Ballistics.advance(before, flight["velocity"], flight["drag"], cfg["gravity"], delta)
		if float(flight["flown"]) == 0.0 and not bool(flight["tracer"]):
			var reach := minf(float(cfg["trail_metres"]), (flight["velocity"] as Vector3).length() * TRACER_SECONDS)
			_flash_line(flight["muzzle"], (flight["muzzle"] as Vector3) + (flight["velocity"] as Vector3).normalized() * reach, false)
		flight["at"] = next[0]
		flight["velocity"] = next[1]
		flight["flown"] = float(flight["flown"]) + before.distance_to(next[0])
		flight["seconds"] = float(flight["seconds"]) + delta
		if float(flight["flown"]) > float(cfg["max_metres"]) or float(flight["seconds"]) > float(cfg["max_seconds"]):
			_end(id)
		elif bool(flight["tracer"]):
			_draw_streak(flight, float(cfg["tracer_metres"]))


## The streak leaves the muzzle and closes on the round's own path, which starts at the eye.
func _draw_streak(flight: Dictionary, metres: float) -> void:
	var streak: MeshInstance3D = flight["streak"]
	var flown := float(flight["flown"])
	var shown := minf(metres, flown)
	if streak == null:
		# Back to the muzzle the first time, however far it got in a slow frame.
		shown = flown
		streak = _dart(metres)
		flight["streak"] = streak
	var tip := _drawn_at(flight, flown)
	var tail := _drawn_at(flight, flown - shown)
	var middle := tail.lerp(tip, 0.5)
	var camera := get_viewport().get_camera_3d()
	var thick := maxf(TRACER_NEAR, camera.global_position.distance_to(tip) * TRACER_SEEN / LINE_WIDTH) if camera != null else TRACER_NEAR
	streak.global_transform = Transform3D(_along(tip - tail).scaled_local(Vector3(thick, thick, tail.distance_to(tip) / metres)), middle)


## Where the round is drawn after `metres` of its way: at the muzzle first, on its path later.
static func _drawn_at(flight: Dictionary, metres: float) -> Vector3:
	var way := (flight["velocity"] as Vector3).normalized()
	var at: Vector3 = (flight["at"] as Vector3) - way * (float(flight["flown"]) - metres)
	var start: Vector3 = (flight["at"] as Vector3) - way * float(flight["flown"])
	return at + ((flight["muzzle"] as Vector3) - start) * (1.0 - clampf(metres / CONVERGE_METRES, 0.0, 1.0))


## The rifle in a player's hands, or null (no body, or nothing held).
static func held_rifle(holder: Node) -> Node3D:
	if holder == null or not is_instance_valid(holder):
		return null
	var socket := PlayerBody.weapon_socket(holder)
	return socket.get_node_or_null("HeldRifle") as Node3D if socket != null else null


## A line that is there for a moment: bright for a tracer, barely seen for any other round.
func _flash_line(from: Vector3, to: Vector3, tracer: bool) -> void:
	var length := from.distance_to(to)
	if length < 0.01:
		return
	var line := _line(length, _tracer_material() if tracer else _trail_material())
	var thick := TRACER_NEAR if tracer else 1.0
	line.global_transform = Transform3D(_along(to - from).scaled_local(Vector3(thick, thick, 1.0)), from.lerp(to, 0.5))
	get_tree().create_timer(TRACER_SECONDS).timeout.connect(line.queue_free)


## A thin box; GPU line primitives are one pixel wide and vanish.
func _line(length: float, material: Material) -> MeshInstance3D:
	var box := BoxMesh.new()
	box.size = Vector3(LINE_WIDTH, LINE_WIDTH, length)
	box.material = material
	var line := MeshInstance3D.new()
	line.mesh = box
	line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_world_root().add_child(line)
	return line


static func _along(way: Vector3) -> Basis:
	return Basis.looking_at(way, Vector3.UP if absf(way.normalized().y) < 0.999 else Vector3.RIGHT)


## A tracer in flight: thick at its nose and drawn out to nothing behind it, so it reads as
## something moving and not as a beam.
func _dart(length: float) -> MeshInstance3D:
	var cone := CylinderMesh.new()
	cone.top_radius = LINE_WIDTH * 0.7
	cone.bottom_radius = 0.0
	cone.height = length
	cone.radial_segments = 4
	cone.rings = 0
	var arrays := cone.get_mesh_arrays()
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i in points.size():
		points[i] = Vector3(points[i].x, -points[i].z, -points[i].y)
	arrays[Mesh.ARRAY_VERTEX] = points
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _tracer_material())
	var dart := MeshInstance3D.new()
	dart.mesh = mesh
	dart.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_world_root().add_child(dart)
	return dart


func _tracer_material() -> StandardMaterial3D:
	if _tracer == null:
		_tracer = StandardMaterial3D.new()
		_tracer.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_tracer.albedo_color = Color(1.7, 0.75, 0.22)
	return _tracer


func _trail_material() -> StandardMaterial3D:
	if _trail == null:
		_trail = StandardMaterial3D.new()
		_trail.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_trail.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	# It glows by itself, so by night the same line would read as a beam.
	_trail.albedo_color = Color(1.0, 0.98, 0.92, float(RoundFlights.config()["trail_alpha"]) * lerpf(TRAIL_AT_NIGHT, 1.0, _daylight()))
	return _trail


## A flash at the drawn gun's `muzzle`, where the kick has put it, or at `from` along `aim`
## for a shooter whose gun is not drawn here.
func _flash(weapon: HitscanWeapon, muzzle: Node3D, from: Vector3, aim: Vector3) -> void:
	var at := Transform3D(Basis.looking_at(aim, Vector3.RIGHT if absf(aim.normalized().y) > 0.99 else Vector3.UP), from) if muzzle == null else muzzle.global_transform
	if _flashes.size() < int(MuzzleFlash.config()["at_once"]):
		var made := MuzzleFlash.new()
		add_child(made)
		_flashes.append(made)
		_next_flash = _flashes.size() - 1
	_flashes[_next_flash].burst(at, MuzzleFlash.size_of(weapon), _daylight())
	_next_flash = (_next_flash + 1) % _flashes.size()


func _daylight() -> float:
	var daytime := get_tree().get_first_node_in_group(&"daytime_api")
	return (daytime.call(&"clock") as Object).call(&"daylight") if daytime != null else 1.0


func _spawn_impact(at: Vector3) -> MeshInstance3D:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera != null and camera.global_position.distance_to(at) < IMPACT_NEAR:
		return null
	var puff := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.06
	sphere.height = 0.12
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.8, 0.75, 0.65)
	sphere.material = mat
	puff.mesh = sphere
	puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_world_root().add_child(puff)
	puff.global_position = at
	var tween := puff.create_tween()
	tween.tween_property(puff, "scale", Vector3.ONE * 2.5, IMPACT_SECONDS)
	tween.tween_callback(puff.queue_free)
	return puff


func _world_root() -> Node:
	return get_tree().current_scene if get_tree().current_scene != null else get_tree().root
