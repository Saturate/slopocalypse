class_name ExplosionEffects
extends Node
## Client-only: fire and its light, dust cloud and flying debris for every `explosion` event. Purely
## visual; craters and damage are decided on the server.

const CONFIG := "res://modules/weapons/data/explosions.json"
const FIRE_FIELDS := {"cubes": TYPE_FLOAT, "embers": TYPE_FLOAT, "fire_seconds": TYPE_FLOAT, "ember_seconds": TYPE_FLOAT, "brightness": TYPE_FLOAT, "light_seconds": TYPE_FLOAT, "light_energy": TYPE_FLOAT, "light_reach": TYPE_FLOAT}
const PIECE_FIELDS := {"pieces": TYPE_FLOAT, "seconds": TYPE_FLOAT, "colour": TYPE_ARRAY}

const MOST_PIECES := 5000.0
## The blast drawn at the start of a session: too small to see, this far ahead of the camera.
const WARM_RADIUS := 0.001
const WARM_AHEAD := 1.0

var config: Dictionary = {}


## The checked data at `path`, or empty.
static func read_config(path: String) -> Dictionary:
	var data: Variant = Data.load_json(path)
	if not data is Dictionary or not Data.require(path, data, {"fire": TYPE_DICTIONARY, "dust": TYPE_DICTIONARY, "debris": TYPE_DICTIONARY}):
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
	for part: String in ["dust", "debris"]:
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
	EventBus.subscribe(&"explosion", _on_explosion)
	EventBus.subscribe(&"weapons.thermal", _on_thermal)


func _exit_tree() -> void:
	EventBus.unsubscribe(&"explosion", _on_explosion)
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


func _on_explosion(p: Dictionary) -> void:
	var at: Vector3 = p["position"]
	var radius: float = p["radius"]
	var root := _root()
	_add_fire(at, radius)
	var dust: Dictionary = config["dust"]
	var debris: Dictionary = config["debris"]
	root.add_child(_burst(at, radius, _dust_mesh(), int(dust["pieces"]), Vector2(1.2, 4.0), dust["seconds"], 0.3, _colour(dust)))
	root.add_child(_burst(at, radius, _debris_mesh(), int(debris["pieces"]), Vector2(6.0, 14.0), debris["seconds"], 9.8, _colour(debris)))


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
	# Fade out over the particle's life so clouds thin away rather than vanish.
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 1))
	fade.set_color(1, Color(1, 1, 1, 0))
	particles.color_ramp = fade
	particles.angular_velocity_min = -360.0
	particles.angular_velocity_max = 360.0
	particles.emitting = true
	particles.position = at
	particles.finished.connect(particles.queue_free)
	return particles


## Soft billboard puffs: a radial gradient fading to transparent, lit so the cloud picks up
## the sun, and fading out over its lifetime instead of popping.
func _dust_mesh() -> Mesh:
	var quad := QuadMesh.new()
	quad.size = Vector2(2.2, 2.2)
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1, 1, 1, 0.9))
	gradient.set_color(1, Color(1, 1, 1, 0.0))
	var soft := GradientTexture2D.new()
	soft.gradient = gradient
	soft.fill = GradientTexture2D.FILL_RADIAL
	soft.fill_from = Vector2(0.5, 0.5)
	soft.fill_to = Vector2(1.0, 0.5)
	soft.width = 64
	soft.height = 64
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_texture = soft
	mat.vertex_color_use_as_albedo = true
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.roughness = 1.0
	quad.material = mat
	return quad


## Chunky lit clods. The particle colour arrives as a vertex colour in sRGB; without the
## flag they rendered as flat near-black squares.
func _debris_mesh() -> Mesh:
	var box := BoxMesh.new()
	box.size = Vector3(0.22, 0.16, 0.2)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 1.0
	box.material = mat
	return box
