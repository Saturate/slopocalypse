class_name WetGround
extends RefCounted
## The material of ground that gets wet: voxel roads and pavements (docs/decisions/0026).
## Drawn like any voxel model while the world is dry.

const SHADER := "res://core/shaders/wet_ground.gdshader"
const STEP_SHADER := "res://core/shaders/wet_ground_step.gdshader"
## Metres over which ground drawn in two steps goes from the one to the other.
const CHANGE := 14.0

static var _material: ShaderMaterial
static var _steps: Dictionary[String, ShaderMaterial] = {}


static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = load(SHADER)
	return _material


static func lay(mesh: ArrayMesh) -> ArrayMesh:
	return _laid(mesh, material())


## `mesh` as the detailed or the simpler (`far`) one of a pair, the detailed one gone by `until`
## metres from the camera. Their nodes take their ranges from `cross_over`.
static func lay_step(mesh: ArrayMesh, far: bool, until: float) -> ArrayMesh:
	var key := "%s %.1f" % [far, until]
	if not _steps.has(key):
		var made := ShaderMaterial.new()
		made.shader = load(STEP_SHADER)
		made.set_shader_parameter(&"step_far", far)
		made.set_shader_parameter(&"step_until", until)
		made.set_shader_parameter(&"step_change", CHANGE)
		_steps[key] = made
	return _laid(mesh, _steps[key])


## Has the nodes of a pair there wherever any of their ground may show: Godot measures to the
## middle of their box, up to `reach` metres from its corners.
static func cross_over(near: GeometryInstance3D, far: GeometryInstance3D, until: float, reach: float) -> void:
	near.visibility_range_end = until + reach
	far.visibility_range_begin = maxf(until - CHANGE - reach, 0.0)


static func _laid(mesh: ArrayMesh, with: ShaderMaterial) -> ArrayMesh:
	if mesh.get_surface_count() > 0:
		mesh.surface_set_material(0, with)
	return mesh
