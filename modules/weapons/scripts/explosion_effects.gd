class_name ExplosionEffects
extends Node
## Client-only: fire and its light, dust, flying debris, a shaken view and, for one on the ground,
## a ring of dust along it and soot left behind, for every `explosion` event. Purely visual; craters and damage are decided on the server.

const CONFIG := "res://modules/weapons/data/explosions.json"
const FIRE_FIELDS := {"cubes": TYPE_FLOAT, "embers": TYPE_FLOAT, "fire_seconds": TYPE_FLOAT, "ember_seconds": TYPE_FLOAT, "brightness": TYPE_FLOAT, "light_seconds": TYPE_FLOAT, "light_energy": TYPE_FLOAT, "light_reach": TYPE_FLOAT}
const PIECE_FIELDS := {"pieces": TYPE_FLOAT, "seconds": TYPE_FLOAT, "colour": TYPE_ARRAY}
const SHAKE_FIELDS := {"degrees": TYPE_FLOAT, "reach": TYPE_FLOAT, "seconds": TYPE_FLOAT}
const SCORCH_FIELDS := {"size": TYPE_FLOAT, "darkness": TYPE_FLOAT, "seconds": TYPE_FLOAT, "fade_seconds": TYPE_FLOAT, "most": TYPE_FLOAT}
const SHAKE_SETTING := "shake_blasts"
const SHAKE := &"blast"

const DUST_CUBE := 0.5
const CLOD := Vector3(0.22, 0.16, 0.2)
const MOST_PIECES := 5000.0
## Metres: however wide what comes down is, it shakes the view as a blast this big at most.
const MOST_SHAKING := 5.0
## How far over a blast the look for ground under it starts, and the ring of dust runs over it.
const GROUND_ABOVE := 0.5
const WAVE_LIFT := 0.25
## Bodies looked past for the ground under a blast.
const MOST_SKIPPED := 4
const WAVE_CUBE := Vector3(0.34, 0.26, 0.34)
## The blast drawn at the start of a session: too small to see, this far ahead of the camera.
const WARM_RADIUS := 0.001
const WARM_AHEAD := 1.0

var config: Dictionary = {}
var marks: BlastMarks


## The checked data at `path`, or empty.
static func read_config(path: String) -> Dictionary:
	var data: Variant = Data.load_json(path)
	if not data is Dictionary or not Data.require(path, data, {"fire": TYPE_DICTIONARY, "dust": TYPE_DICTIONARY, "debris": TYPE_DICTIONARY, "wave": TYPE_DICTIONARY, "shake": TYPE_DICTIONARY, "scorch": TYPE_DICTIONARY}):
		return {}
	var out: Dictionary = data
	if not Data.require("%s fire" % path, out["fire"], FIRE_FIELDS):
		return {}
	for field: String in ["fire_seconds", "ember_seconds", "light_seconds"]:
		if out["fire"][field] <= 0.0:
			Log.error(&"weapons", "%s: fire.%s must be more than 0" % [path, field])
			return {}
	for field: String in FIRE_FIELDS:
		if out["fire"][field] < 0.0:
			Log.error(&"weapons", "%s: fire.%s must not be below 0" % [path, field])
			return {}
	var pieces := int(out["fire"]["cubes"]) + int(out["fire"]["embers"])
	if pieces < 1 or pieces > MOST_PIECES:
		Log.error(&"weapons", "%s: fire needs 1 to %d cubes and embers together" % [path, MOST_PIECES])
		return {}
	if not Data.require("%s wave" % path, out["wave"], {"speed": TYPE_FLOAT}) or not Data.require("%s shake" % path, out["shake"], SHAKE_FIELDS) or not Data.require("%s scorch" % path, out["scorch"], SCORCH_FIELDS):
		return {}
	for part: String in ["dust", "debris", "wave"]:
		if not Data.require("%s %s" % [path, part], out[part], PIECE_FIELDS):
			return {}
		var colour: Array = out[part]["colour"]
		if out[part]["pieces"] < 1.0 or out[part]["pieces"] > MOST_PIECES or out[part]["seconds"] <= 0.0 or colour.size() != 4 or not colour.all(func(v: Variant) -> bool: return v is float):
			Log.error(&"weapons", "%s: %s needs 1 to 5000 pieces, seconds above 0 and four colour numbers" % [path, part])
			return {}
	return out


func _ready() -> void:
	config = read_config(CONFIG)
	set_process(not config.is_empty())
	if config.is_empty():
		return
	BlastFire.prepare(config["fire"])
	marks = BlastMarks.new()
	marks.name = "Marks"
	marks.top_level = true
	marks.config = config["scorch"]
	add_child(marks)
	EventBus.subscribe(&"explosion", _on_explosion)
	EventBus.subscribe(&"city.part_landed", _on_part_landed)
	EventBus.subscribe(&"weapons.thermal", _on_thermal)


func _exit_tree() -> void:
	EventBus.unsubscribe(&"explosion", _on_explosion)
	EventBus.unsubscribe(&"city.part_landed", _on_part_landed)
	EventBus.unsubscribe(&"weapons.thermal", _on_thermal)
	BlastFire.thermal = false


## Draws one blast too small to see as soon as there is a camera: the first draw of the fire
## sets up its pipelines, which would otherwise be a stutter in the first fight.
func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	set_process(false)
	_add_fire(camera.global_position - camera.global_basis.z * WARM_AHEAD, WARM_RADIUS)


func _on_thermal(p: Dictionary) -> void:
	BlastFire.thermal = bool(p.get("on", false))


func _root() -> Node:
	return get_tree().current_scene if get_tree().current_scene != null else get_tree().root


func _add_fire(at: Vector3, radius: float) -> void:
	var fire := BlastFire.new()
	fire.config = config["fire"]
	fire.radius = radius
	fire.position = at
	_root().add_child(fire)


## A part of a building coming down shakes the ground as a blast of its width would.
func _on_part_landed(p: Dictionary) -> void:
	var size: Vector3 = p.get("size", Vector3.ONE)
	_shake(p["position"], minf(maxf(size.x, size.z) / 2.0, MOST_SHAKING))


func _on_explosion(p: Dictionary) -> void:
	var at: Vector3 = p["position"]
	var radius: float = p["radius"]
	var root := _root()
	_add_fire(at, radius)
	var dust: Dictionary = config["dust"]
	var debris: Dictionary = config["debris"]
	var cloud := _burst(at, radius, _haze(Vector3.ONE * DUST_CUBE), int(dust["pieces"]), Vector2(1.2, 4.0), dust["seconds"], 0.3, _colour(dust))
	# Dust with a crisp shadow looks like rubble.
	cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(cloud)
	_shake(at, radius)
	var ground := _ground_under(at, radius)
	var thrown := debris_colour(ground, _colour(debris))
	root.add_child(_burst(at, radius, _cubes(CLOD), int(debris["pieces"]), Vector2(6.0, 14.0), debris["seconds"], 9.8, thrown))
	if not ground.is_empty():
		var body := ground["collider"] as Node
		marks.add(ground["position"], ground["normal"], radius, body != null and body.is_in_group(&"terrain"))
		root.add_child(_wave(ground["position"], radius))


## The colour of what a blast throws off the surface `hit` (a ray hit, or empty): whatever was
## hit says so with `debris_colour_at`, itself or the node its body sits under; else `fallback`.
## Paving laid over the terrain has no body of its own: it is in the group `paved` and answers
## first, see-through where it isn't.
static func debris_colour(hit: Dictionary, fallback: Color) -> Color:
	var body := hit.get("collider") as Node
	if body == null:
		return fallback
	var asked: Array[Node] = [body, body.get_parent()]
	if body.is_in_group(&"terrain"):
		asked = body.get_tree().get_nodes_in_group(&"paved") + asked
	for node in asked:
		if node != null and node.has_method(&"debris_colour_at"):
			var colour: Color = node.call(&"debris_colour_at", hit["position"], hit["normal"])
			if colour.a > 0.0:
				return Color(colour, 1.0)
	return fallback


## The ray hit on the ground a blast at `at` sits on or just over, or empty in the air. The
## drone that blew up, or whoever it hit, is not ground.
func _ground_under(at: Vector3, radius: float) -> Dictionary:
	var world := get_viewport().find_world_3d()
	if world == null:
		return {}
	var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP * GROUND_ABOVE, at + Vector3.DOWN * radius, PhysicsLayers.SOLID)
	var skipped: Array[RID] = []
	for i in MOST_SKIPPED:
		query.exclude = skipped
		var hit := world.direct_space_state.intersect_ray(query)
		if hit.is_empty():
			return {}
		if not (hit["collider"] is CharacterBody3D or hit["collider"] is RigidBody3D):
			return hit
		skipped.append(hit["rid"])
	return {}


## A player on foot feels a blast near them; the car's camera is the car's own.
func _shake(at: Vector3, radius: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or not camera.owner is PlayerController or not bool(Settings.value(SHAKE_SETTING)):
		return
	var strength := shake_at(camera.global_position.distance_to(at) / maxf(radius, 0.001), config["shake"])
	CameraShake.on(camera).start(SHAKE, strength, float(config["shake"]["seconds"]))


## Radians the view shakes `away` blast radii from the middle.
static func shake_at(away: float, cfg: Dictionary) -> float:
	var near := clampf(1.0 - away / maxf(float(cfg["reach"]), 0.001), 0.0, 1.0)
	return deg_to_rad(float(cfg["degrees"])) * near * near


## Dust pushed out along the ground, fast at first and stopping soon.
func _wave(at: Vector3, radius: float) -> CPUParticles3D:
	var cfg: Dictionary = config["wave"]
	var speed := float(cfg["speed"]) * radius
	var ring := _burst(at + Vector3.UP * WAVE_LIFT, radius, _haze(WAVE_CUBE), int(cfg["pieces"]), Vector2(speed * 0.85, speed), cfg["seconds"], 0.0, _colour(cfg))
	ring.explosiveness = 1.0
	ring.direction = Vector3.RIGHT
	ring.spread = 180.0
	ring.flatness = 1.0
	ring.damping_min = speed * 1.4
	ring.damping_max = speed * 1.6
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return ring


static func _colour(part: Dictionary) -> Color:
	var c: Array = part["colour"]
	return Color(c[0], c[1], c[2], c[3])


## One-shot particle burst. Dust drifts slowly upward; debris is thrown out and falls.
## CPU particles, not GPU: GPU particles only run while on screen, so a blast behind you
## would start from nothing when you turned round instead of being half way through.
func _burst(at: Vector3, radius: float, mesh: Mesh, amount: int, speed: Vector2, lifetime: float, gravity: float, colour: Color) -> CPUParticles3D:
	var particles := CPUParticles3D.new()
	particles.one_shot = true
	particles.explosiveness = 0.95
	particles.amount = amount
	particles.lifetime = lifetime
	particles.mesh = mesh
	particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	particles.emission_sphere_radius = radius * 0.4
	particles.direction = Vector3.UP
	particles.spread = 70.0
	particles.initial_velocity_min = speed.x
	particles.initial_velocity_max = speed.y
	particles.gravity = Vector3.DOWN * gravity
	particles.damping_min = 1.0
	particles.damping_max = 2.5
	particles.scale_amount_min = 0.6
	particles.scale_amount_max = 1.6
	particles.color = colour
	# They shrink away over their life rather than vanish.
	var shrink := Curve.new()
	shrink.add_point(Vector2(0.0, 1.0))
	shrink.add_point(Vector2(0.35, 0.9))
	shrink.add_point(Vector2(1.0, 0.0))
	particles.scale_amount_curve = shrink
	particles.emitting = true
	particles.position = at
	particles.finished.connect(particles.queue_free)
	return particles


## Cubes that let light through, as solid as their colour's alpha: dust, not stones.
func _haze(size: Vector3) -> Mesh:
	var box := _cubes(size)
	var mat: StandardMaterial3D = box.material
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.disable_receive_shadows = true
	mat.backlight_enabled = true
	mat.backlight = Color(0.5, 0.45, 0.38)
	return box


## Chunky lit clods. The particle colour arrives as a vertex colour in sRGB; without the
## flag they rendered as flat near-black squares.
func _cubes(size: Vector3) -> BoxMesh:
	var box := BoxMesh.new()
	box.size = size
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 1.0
	box.material = mat
	return box
