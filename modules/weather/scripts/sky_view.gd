class_name SkyView
extends Node3D
## Client-only: the cloud layer, the bolts under it, and the flash each strike gives. The
## flash is told to this machine as `weather.flash` {direction (the way its light goes),
## level (0 to 1)} every frame it lasts, and whatever owns the light puts it on the world.

const CLOUDS := "res://modules/weather/shaders/clouds.gdshader"
const BEHIND_ALL := -1.0e6
const EVERYWHERE := AABB(Vector3.ONE * -1.0e5, Vector3.ONE * 2.0e5)
## A bolt past this share of the camera's sight is drawn at it, smaller, so it still shows.
const SIGHT_SHARE := 0.7
const BOLT_COLOUR := Color(5.0, 6.0, 9.0)

var config: Dictionary = {}
var lightning: Lightning
var strikes := 0
var last := Vector3.ZERO

var _clouds: MeshInstance3D
var _material: ShaderMaterial
var _bolt: MeshInstance3D
var _bolt_material: StandardMaterial3D
var _drift := Vector2.ZERO
var _age := INF
var _power := 0.0
var _rise := 0.0
var _fade := 0.0
var _way := Vector3.DOWN


func _ready() -> void:
	_material = ShaderMaterial.new()
	_material.shader = load(CLOUDS)
	_material.set_shader_parameter(&"height", float(config["height"]))
	_material.set_shader_parameter(&"cell", float(config["cell"]))
	var dome := SphereMesh.new()
	dome.radial_segments = 24
	dome.rings = 6
	dome.is_hemisphere = true
	_clouds = MeshInstance3D.new()
	_clouds.name = "Clouds"
	_clouds.mesh = dome
	_clouds.material_override = _material
	_clouds.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_clouds.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_clouds.custom_aabb = EVERYWHERE
	_clouds.sorting_offset = BEHIND_ALL
	_clouds.visible = false
	add_child(_clouds)
	_bolt_material = StandardMaterial3D.new()
	_bolt_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_bolt_material.disable_fog = true
	_bolt_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_bolt_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_bolt = MeshInstance3D.new()
	_bolt.name = "Bolt"
	_bolt.material_override = _bolt_material
	_bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bolt.visible = false
	add_child(_bolt)


## The sky for this frame. `sky` is the colour the sky has behind the clouds.
func show_sky(delta: float, cloud: float, storm: float, sky: Color) -> void:
	_clouds.visible = cloud > 0.0
	var wind: Array = config["wind"]
	_drift += Vector2(float(wind[0]), float(wind[1])) * delta * (1.0 + storm * float(config["storm_wind"]))
	if _clouds.visible:
		_material.set_shader_parameter(&"cloud", cloud)
		_material.set_shader_parameter(&"storm", storm)
		_material.set_shader_parameter(&"drift", _drift)
		_material.set_shader_parameter(&"sky", sky)
	if _age < INF:
		_age += delta
		_show_flash()


## Lightning struck: `strike` as Lightning gives it. `soft` for players who want less flash.
func strike(what: Dictionary, soft: bool) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	strikes += 1
	last = what["position"]
	var eye := camera.global_position
	var flat := Vector3(last.x - eye.x, 0.0, last.z - eye.z)
	var distance := maxf(flat.length(), 1.0)
	var look: Dictionary = lightning.config["soft" if soft else "flash"]
	_age = 0.0
	_rise = float(look["rise"])
	_fade = float(look["fade"])
	_power = float(look["level"]) * lightning.strength(distance)
	# From the cloud over the strike, but never so flat that a street stays all in shadow.
	_way = (Vector3.DOWN * maxf(float(config["height"]), distance * 0.7) - flat).normalized()
	_material.set_shader_parameter(&"struck", Vector2(last.x, last.z))
	_bolt.visible = bool(what["bolt"])
	if _bolt.visible:
		var shown := minf(distance, camera.far * SIGHT_SHARE)
		_bolt.mesh = bolt_mesh(Lightning.pieces(int(what["seed"]), float(config["height"])), maxf(float(lightning.config["thickness"]), distance * 0.003))
		_bolt.global_position = Vector3(eye.x, eye.y * (1.0 - shown / distance), eye.z) + flat * (shown / distance)
		_bolt.scale = Vector3.ONE * (shown / distance)
	_show_flash()


func _show_flash() -> void:
	var level := Lightning.level(_age, _rise, _fade)
	if _age >= _rise + _fade:
		_age = INF
		_bolt.visible = false
	_material.set_shader_parameter(&"flash", level * _power)
	_bolt_material.albedo_color = Color(BOLT_COLOUR, clampf(level * 1.5, 0.0, 1.0))
	EventBus.publish(&"weather.flash", {"direction": _way, "level": level * _power})


## Square bars along `pieces`.
static func bolt_mesh(pieces: Array[Array], thickness: float) -> ArrayMesh:
	var points := PackedVector3Array()
	var order := PackedInt32Array()
	for piece: Array in pieces:
		var from: Vector3 = piece[0]
		var to: Vector3 = piece[1]
		var half := thickness * float(piece[2]) / 2.0
		var base := points.size()
		for end: Vector3 in [from, to]:
			for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				points.append(end + Vector3(corner.x, 0.0, corner.y) * half)
		for side in 4:
			var next := (side + 1) % 4
			for k: int in [side, next, 4 + next, side, 4 + next, 4 + side]:
				order.append(base + k)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_INDEX] = order
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
