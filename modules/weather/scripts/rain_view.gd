class_name RainView
extends Node3D
## Client-only: the falling rain and its splashes round the camera. One mesh each, whose
## shaders place every drop (modules/weather/shaders), so rain costs the processor nothing.

const DROPS := "res://modules/weather/shaders/rain_drops.gdshader"
const SPLASHES := "res://modules/weather/shaders/rain_splashes.gdshader"
const SEED := 631
## The shaders put drops round the camera wherever this node is, so it is never culled.
## See-through things are drawn far to near by where they are, and this node stays at the
## world's origin: metres nearer than anything, so water and glass don't paint over the rain.
const DRAWN_LAST := 1.0e6
const EVERYWHERE := AABB(Vector3.ONE * -1.0e5, Vector3.ONE * 2.0e5)

var config: Dictionary = {}
var _materials: Array[ShaderMaterial] = []
## How far a drop of middling speed has fallen since the rain began, so wind can change
## without moving the drops already in the air.
var _fallen := Vector3.ZERO


func _ready() -> void:
	var box: Array = config["box"]
	var size := Vector3(float(box[0]), float(box[1]), float(box[2]))
	_add("Drops", DROPS, int(config["drops"]), {
		&"box": size,
		&"drop_length": float(config["length"]),
		&"drop_width": float(config["width"]),
	})
	_add("Splashes", SPLASHES, int(config["splashes"]), {&"box": size})


## Moves the rain on; `storm` (0 to 1) is how far the wind has come up to `storm_wind`.
func advance(delta: float, storm: float) -> void:
	if not visible:
		_fallen = Vector3.ZERO
		return
	var calm: Array = config["wind"]
	var hard: Array = config["storm_wind"]
	var fall := Vector3(lerpf(float(calm[0]), float(hard[0]), storm), -float(config["speed"]), lerpf(float(calm[1]), float(hard[1]), storm))
	_fallen += fall * delta
	for material in _materials:
		material.set_shader_parameter(&"fall", fall)
		material.set_shader_parameter(&"fallen", _fallen)


func _add(part: String, shader: String, count: int, values: Dictionary) -> void:
	if count <= 0:
		return
	var material := ShaderMaterial.new()
	material.shader = load(shader)
	for key: StringName in values:
		material.set_shader_parameter(key, values[key])
	_materials.append(material)
	var instance := MeshInstance3D.new()
	instance.name = part
	instance.mesh = quads(count)
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	instance.custom_aabb = EVERYWHERE
	instance.sorting_offset = DRAWN_LAST
	add_child(instance)


## `count` quads with nothing but their corner (UV) and four random numbers each (CUSTOM0).
static func quads(count: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var points := PackedVector3Array()
	var corners := PackedVector2Array()
	var numbers := PackedFloat32Array()
	var order := PackedInt32Array()
	points.resize(count * 4)
	for i in count:
		var own := [rng.randf(), rng.randf(), rng.randf(), rng.randf()]
		for corner: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
			corners.append(corner)
			numbers.append_array(own)
		for k: int in [0, 1, 2, 0, 2, 3]:
			order.append(i * 4 + k)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = corners
	arrays[Mesh.ARRAY_CUSTOM0] = numbers
	arrays[Mesh.ARRAY_INDEX] = order
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	return mesh
