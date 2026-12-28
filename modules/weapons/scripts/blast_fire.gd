class_name BlastFire
extends MeshInstance3D
## Client-only: the fire, embers and light of one blast. The shader places every cube from
## `age`, so any moment of it can be shown on its own.

const SHADER := "res://modules/weapons/shaders/fireball.gdshader"
const SEED := 629
## The fastest ember, in blast radii a second (the shader throws them), and how hard they fall.
const EMBER_SPEED := 3.4
const HALF_GRAVITY := 4.9
## The fire itself stays within this many radii.
const FIRE_REACH := 2.0

## Whether the local player looks through a thermal sight, where fire shows as hot.
static var thermal := false

static var _mesh: ArrayMesh
static var _shader: Shader

var config: Dictionary = {}
var radius := 3.0
var age := 0.0

var _material: ShaderMaterial
var _light: OmniLight3D


## Makes what every blast shares.
static func prepare(settings: Dictionary) -> void:
	_mesh = cubes(int(settings["cubes"]), int(settings["embers"]))
	_shader = load(SHADER)


func _ready() -> void:
	if _mesh == null:
		prepare(config)
	mesh = _mesh
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	custom_aabb = bounds(radius, float(config["ember_seconds"]))
	_material = ShaderMaterial.new()
	_material.shader = _shader
	_material.set_shader_parameter(&"radius", radius)
	_material.set_shader_parameter(&"seconds", float(config["fire_seconds"]))
	_material.set_shader_parameter(&"ember_seconds", float(config["ember_seconds"]))
	_material.set_shader_parameter(&"brightness", float(config["brightness"]))
	material_override = _material
	_light = OmniLight3D.new()
	_light.name = "Light"
	_light.omni_range = radius * float(config["light_reach"])
	_light.position = Vector3.UP * radius * 0.4
	add_child(_light)
	_show()


func _process(delta: float) -> void:
	var prof := Prof.start()
	age += delta
	_show()
	if age >= maxf(float(config["ember_seconds"]), float(config["light_seconds"])):
		queue_free()
	Prof.stop(&"weapons/blast_fire", prof)


func _show() -> void:
	_material.set_shader_parameter(&"age", age)
	_material.set_shader_parameter(&"thermal", 1.0 if thermal else 0.0)
	var left := light_left(age, float(config["light_seconds"]))
	_light.visible = left > 0.0
	_light.light_energy = float(config["light_energy"]) * left
	_light.light_color = Color(1.0, 0.85, 0.62).lerp(Color(1.0, 0.45, 0.15), 1.0 - left)


## The box everything a blast throws stays in for as long as it glows.
static func bounds(blast_radius: float, ember_seconds: float) -> AABB:
	var out := blast_radius * (FIRE_REACH + EMBER_SPEED * ember_seconds)
	var down := out + HALF_GRAVITY * ember_seconds * ember_seconds
	return AABB(Vector3(-out, -down, -out), Vector3(out * 2.0, out + down, out * 2.0))


## The share of a blast's light left after `seconds_in`: hardest at once, then fading to nothing.
static func light_left(seconds_in: float, seconds: float) -> float:
	return pow(clampf(1.0 - seconds_in / seconds, 0.0, 1.0), 2.0)


## `fire` and `embers` cubes about the origin, a unit wide, each with four random numbers.
static func cubes(fire: int, embers: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	var part := box.get_mesh_arrays()
	var corners: PackedVector3Array = part[Mesh.ARRAY_VERTEX]
	var faces: PackedInt32Array = part[Mesh.ARRAY_INDEX]
	var points := PackedVector3Array()
	var kinds := PackedVector2Array()
	var numbers := PackedFloat32Array()
	var order := PackedInt32Array()
	for i in fire + embers:
		var first := points.size()
		points.append_array(corners)
		var own := [rng.randf(), rng.randf(), rng.randf(), rng.randf()]
		for k in corners.size():
			kinds.append(Vector2(0.0 if i < fire else 1.0, 0.0))
			numbers.append_array(own)
		for k in faces:
			order.append(first + k)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV2] = kinds
	arrays[Mesh.ARRAY_CUSTOM0] = numbers
	arrays[Mesh.ARRAY_INDEX] = order
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	return out
