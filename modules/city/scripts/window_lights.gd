class_name WindowLights
extends MeshInstance3D
## Client: the lit windows of one apartment block after dark, as a single mesh of panes in
## front of the glass (no real lights). Which windows light up, in what tone and when is
## rolled from the building's seed, so every player sees the same ones; the shader switches
## them by the hour, which all buildings share.

const SHADER := preload("res://modules/city/shaders/lit_window.gdshader")
const REQUIRED := {
	"share": TYPE_FLOAT, "stairs": TYPE_BOOL, "on": TYPE_ARRAY, "off": TYPE_ARRAY, "tones": TYPE_ARRAY, "energy": TYPE_FLOAT,
	"near_alpha": TYPE_FLOAT, "far_alpha": TYPE_FLOAT, "near_distance": TYPE_FLOAT, "far_distance": TYPE_FLOAT,
}
const NOON := 12.0
## How far panes sit in from the wall's outer face. Any deeper and the wall's own thickness
## hides them from anyone looking along the street.
const INSET := 0.02

static var _material: ShaderMaterial


static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
		# Drawn before the window glass in front of it.
		_material.render_priority = -1
	return _material


static func configure(config: Dictionary) -> void:
	for key: String in ["energy", "near_alpha", "far_alpha", "near_distance", "far_distance"]:
		material().set_shader_parameter(key, float(config[key]))


static func set_hour(hour: float) -> void:
	material().set_shader_parameter(&"since_noon", since_noon(hour))


static func since_noon(hour: float) -> float:
	return fposmod(hour - NOON, 24.0)


## Lights the apartment block `building` (its VoxApartment `params`); nothing on a server or
## without `config` (city.json `lit_windows`).
static func add_to(building: Node3D, params: Dictionary, config: Dictionary) -> void:
	if config.is_empty() or DisplayServer.get_name() == "headless":
		return
	var lights := WindowLights.new()
	lights.name = "WindowLights"
	lights.show_windows(roll(params, config))
	building.add_child(lights)


## The windows of the block `params` describes that light up: `VoxApartment.windows` entries
## with `tone`, `on` and `off` (hours since noon) added.
static func roll(params: Dictionary, config: Dictionary) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(params.get("seed", 0)), "lit windows"])
	var tones: Array = config["tones"]
	var on: Array = config["on"]
	var off: Array = config["off"]
	var out: Array[Dictionary] = []
	for window: Dictionary in VoxApartment.new().windows(params):
		# Every window takes its rolls, lit or not, so changing the share keeps the rest.
		var chance := rng.randf()
		var tone: Array = tones[rng.randi() % tones.size()]
		var from := since_noon(lerpf(float(on[0]), float(on[1]), rng.randf()))
		var hours := fposmod(float(off[1]) - float(off[0]), 24.0)
		var to := since_noon(float(off[0])) + hours * rng.randf()
		if bool(window["stairs"]):
			if not bool(config["stairs"]):
				continue
			tone = tones[0]
			from = since_noon(float(on[0]))
			to = since_noon(float(off[0])) + hours
		elif chance >= float(config["share"]):
			continue
		out.append(window.merged({"tone": Color(float(tone[0]), float(tone[1]), float(tone[2])), "on": from, "off": to}))
	return out


func show_windows(lit: Array[Dictionary]) -> void:
	if lit.is_empty():
		return
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for window: Dictionary in lit:
		var at: Vector3 = window["at"]
		var size: Vector2 = window["size"]
		var side: float = window["side"]
		var z := at.z - side * INSET
		# Alpha says whether the window has bars for the glow to leave free.
		tool.set_color(Color(window["tone"], 0.0 if bool(window["stairs"]) else 1.0))
		tool.set_uv2(Vector2(float(window["on"]), float(window["off"])))
		var right := side * size.x / 2.0
		var corners: Array[Vector3] = [
			Vector3(at.x - right, at.y + size.y, z), Vector3(at.x + right, at.y + size.y, z),
			Vector3(at.x + right, at.y, z), Vector3(at.x - right, at.y, z),
		]
		var uvs: Array[Vector2] = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
		for i: int in [0, 1, 2, 0, 2, 3]:
			tool.set_uv(uvs[i])
			tool.add_vertex(corners[i])
	mesh = tool.commit()
	material_override = material()
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
