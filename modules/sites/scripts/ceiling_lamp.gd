class_name CeilingLamp
extends Node3D
## A strip light under a site building's ceiling, always on: a glowing bar and a cone of light
## straight down. Client only. Its light joins the shared light budget (LightBudget's group),
## so a hall full of them costs no more than the lights nearest the camera.

const BUDGET_GROUP := &"light_points"
const HOUSING := Color(0.75, 0.76, 0.76)
const REQUIRED := {"at": TYPE_ARRAY, "size": TYPE_ARRAY, "colour": TYPE_ARRAY, "glow": TYPE_FLOAT, "energy": TYPE_FLOAT, "range": TYPE_FLOAT, "angle": TYPE_FLOAT, "edge": TYPE_FLOAT}

## The `lamps` block of a kind in sites.json.
var config: Dictionary = {}


func _ready() -> void:
	var size := Vector3(float(config["size"][0]), float(config["size"][1]), float(config["size"][2]))
	var colour := Color(float(config["colour"][0]), float(config["colour"][1]), float(config["colour"][2]))
	var housing := StandardMaterial3D.new()
	housing.albedo_color = HOUSING
	_bar(size, Vector3.ZERO, housing)
	var lit := StandardMaterial3D.new()
	lit.albedo_color = Color.BLACK
	lit.emission_enabled = true
	lit.emission = colour
	lit.emission_energy_multiplier = float(config["glow"])
	_bar(Vector3(size.x * 0.96, size.y * 0.5, size.z * 0.7), Vector3.DOWN * size.y * 0.5, lit)
	var light := SpotLight3D.new()
	light.name = "Light"
	light.light_color = colour
	light.light_energy = float(config["energy"])
	light.spot_range = float(config["range"])
	light.spot_angle = float(config["angle"])
	light.spot_angle_attenuation = float(config["edge"])
	light.rotation.x = -PI / 2.0
	light.position.y = -size.y
	light.add_to_group(BUDGET_GROUP)
	add_child(light)


func _bar(size: Vector3, at: Vector3, material: Material) -> void:
	var box := BoxMesh.new()
	box.size = size
	box.material = material
	var bar := MeshInstance3D.new()
	bar.mesh = box
	bar.position = at
	bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(bar)
