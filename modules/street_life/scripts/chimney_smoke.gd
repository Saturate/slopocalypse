class_name ChimneySmoke
extends MultiMeshInstance3D
## Client: smoke from some of the chimneys, drifting with the wind. One draw; the shader moves
## the puffs.

## street_life.json's `smoke`.
var config: Dictionary = {}

var _material := ShaderMaterial.new()


func _ready() -> void:
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_material.shader = load("res://modules/street_life/shaders/chimney_smoke.gdshader")
	_material.set_shader_parameter(&"seconds", float(config["seconds"]))
	_material.set_shader_parameter(&"seen", float(config["distance"]))
	material_override = _material
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = quad


## Smoke from the same `share` of `chimneys` every time: one that is gone takes no other's place.
func set_chimneys(chimneys: Array) -> void:
	var lit := chimneys.filter(func(at: Vector3) -> bool: return is_lit(at, float(config["share"])))
	var puffs := int(config["puffs"])
	multimesh.instance_count = 0
	multimesh.instance_count = lit.size() * puffs
	var box := AABB()
	for i in lit.size():
		var at: Vector3 = lit[i]
		box = AABB(at, Vector3.ZERO) if i == 0 else box.expand(at)
		for k in puffs:
			var own := fposmod(sin(float(i * 97 + k * 31)) * 4371.0, 1.0)
			multimesh.set_instance_transform(i * puffs + k, Transform3D(Basis.IDENTITY, at))
			multimesh.set_instance_custom_data(i * puffs + k, Color((k + own * 0.6) / puffs, own, 0.0))
	# Blown as far as a storm takes it.
	custom_aabb = box.grow(float(config["seconds"]) * 7.0)
	visible = not lit.is_empty()


func set_wind(wind: Vector2) -> void:
	_material.set_shader_parameter(&"wind", wind)


static func is_lit(at: Vector3, share: float) -> bool:
	return float(posmod(hash(Vector3i(at.round())), 1000)) / 1000.0 < share
