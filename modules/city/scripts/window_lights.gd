class_name WindowLights
extends MeshInstance3D
## Client: the lit windows of one apartment block after dark, as a single mesh of panes in
## front of the glass (no real lights). Which windows light up, in what tone and when is
## rolled from the building's seed, so every player sees the same ones; the shader switches
## them by the hour, which all buildings share.

const SHADER := preload("res://modules/city/shaders/lit_window.gdshader")
const REQUIRED := {
	"share": TYPE_FLOAT, "stairs": TYPE_BOOL, "on": TYPE_ARRAY, "off": TYPE_ARRAY, "tones": TYPE_ARRAY, "energy": TYPE_FLOAT,
	"solid": TYPE_FLOAT,
}
const NOON := 12.0
## How far panes sit in from the wall's outer face. Any deeper and the wall's own thickness
## hides them from anyone looking along the street.
const INSET := 0.02

## How far either side of the wall's outer face a window's glass may sit.
const GLASS_DEPTH := 0.4

static var _material: ShaderMaterial

## The windows that light up.
var _lit: Array[Dictionary] = []


static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
		# Drawn before the window glass in front of it.
		_material.render_priority = -1
	return _material


## Whether city.json's `lit_windows` can be used; logs the first field that can't.
static func valid(where: String, config: Dictionary) -> bool:
	if not Data.require(where, config, REQUIRED):
		return false
	for key: String in ["on", "off"]:
		if not _numbers(config[key], 2):
			Log.error(&"city", "%s: `%s` must be two hours" % [where, key])
			return false
	var tones: Array = config["tones"]
	if tones.is_empty() or not tones.all(func(tone: Variant) -> bool: return _numbers(tone, 3)):
		Log.error(&"city", "%s: `tones` must hold at least one [r, g, b]" % where)
		return false
	return true


static func _numbers(value: Variant, count: int) -> bool:
	return value is Array and (value as Array).size() == count and (value as Array).all(func(n: Variant) -> bool: return n is float or n is int)


static func configure(config: Dictionary) -> void:
	# The material outlives a session: dark until this one's clock says otherwise.
	set_hour(NOON)
	for key: String in ["energy", "solid"]:
		material().set_shader_parameter(key, float(config[key]))


static func set_hour(hour: float) -> void:
	material().set_shader_parameter(&"since_noon", since_noon(hour))


static func since_noon(hour: float) -> float:
	return fposmod(hour - NOON, 24.0)


## Lights `building`, whose `windows` its generator gave and whose dice are `seed`; nothing on a server or
## without `config` (city.json `lit_windows`).
static func add_to(building: Node3D, windows: Array[Dictionary], seed: int, config: Dictionary) -> void:
	if config.is_empty() or DisplayServer.get_name() == "headless":
		return
	var lights := WindowLights.new()
	lights.name = "WindowLights"
	lights.show_windows(roll(windows, seed, config))
	building.add_child(lights)
	# Not before the walls round them, or the panes glow in mid-air.
	var walls := building.get_node_or_null(^"Mesh") as VoxelChunkedMesh
	if walls != null and walls.is_drawing():
		lights.hide()
		walls.drawn.connect(lights.show)


## Those of `windows` that light up: the same entries
## with `tone`, `on` and `off` (hours since noon) added.
static func roll(windows: Array[Dictionary], seed: int, config: Dictionary) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed, "lit windows"])
	var tones: Array = config["tones"]
	var on: Array = config["on"]
	var off: Array = config["off"]
	var out: Array[Dictionary] = []
	for window: Dictionary in windows:
		# The panes of light only face the street and the courtyard.
		if window.has("across"):
			continue
		# Every window takes its rolls, lit or not, so changing the share keeps the rest.
		var chance := rng.randf()
		var tone: Array = tones[rng.randi() % tones.size()]
		var from := _between(on, rng.randf())
		var to := _between(off, rng.randf())
		if bool(window["stairs"]):
			if not bool(config["stairs"]):
				continue
			tone = tones[0]
			from = _between(on, 0.0)
			to = _between(off, 1.0)
		elif chance >= float(config["share"]):
			continue
		out.append(window.merged({"tone": Color(float(tone[0]), float(tone[1]), float(tone[2])), "on": from, "off": to}))
	return out


## `t` of the way through `hours` ([from, to], which may run past midnight), since noon.
static func _between(hours: Array, t: float) -> float:
	return since_noon(float(hours[0])) + fposmod(float(hours[1]) - float(hours[0]), 24.0) * t


## Where the glass of `window` (an entry of the generator's `windows`) is, in the building's space.
static func box_of(window: Dictionary) -> AABB:
	var at: Vector3 = window["at"]
	var size: Vector2 = window["size"]
	if window.has("across"):
		return AABB(Vector3(at.x - GLASS_DEPTH, at.y, at.z - size.x / 2.0), Vector3(GLASS_DEPTH * 2.0, size.y, size.x))
	return AABB(Vector3(at.x - size.x / 2.0, at.y, at.z - GLASS_DEPTH), Vector3(size.x, size.y, GLASS_DEPTH * 2.0))


## Puts out every window `still_there(window) -> bool` turns down: its glass is gone, and a
## pane of light would hang in the hole.
func keep(still_there: Callable) -> void:
	var left := _lit.filter(still_there)
	if left.size() < _lit.size():
		mesh = null
		show_windows(left)


func show_windows(lit: Array[Dictionary]) -> void:
	_lit = lit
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
		tool.set_color(Color(window["tone"], 0.0 if bool(window["stairs"]) or window.get("plain", false) else 1.0))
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
