class_name SmokeView
extends Node
## Client-only: draws the plumes the server announces, each as a cloud of soft puffs that
## fills the sphere the server tests soldiers' sight against. The shader places every puff
## from the plume's age, so a plume costs one draw and no work per cube here.

const SHADER := "res://modules/smoke/shaders/smoke_puffs.gdshader"
const SEED := 637
## Puffs gather in lumps this far from the middle and this wide, in plume radii.
const LUMPS := 22
const LUMP_OUT := 0.62
const LUMP_WIDE := 0.32
## Room for the puffs' own size around the sphere.
const EDGE := 1.35
## The picture of four puffs: pixels a side for each, and how frayed they are.
const PUFF_PIXELS := 96
const FRAY := 0.75

var config: Dictionary = {}
## id -> {volume, cloud}
var _shown: Dictionary[int, Dictionary] = {}
var _puffs: MultiMesh
var _material: ShaderMaterial
## While the local player looks through a thermal sight, smoke barely shows.
var _seen := 1.0


func _ready() -> void:
	_puffs = puffs(int(config["puffs"]))
	_material = ShaderMaterial.new()
	_material.shader = load(SHADER)
	_material.set_shader_parameter(&"puffs", ImageTexture.create_from_image(puff_picture()))
	_material.set_shader_parameter(&"smoke_colour", _colour("colour"))
	_material.set_shader_parameter(&"soot_colour", _colour("soot"))
	_material.set_shader_parameter(&"soot_seconds", float(config["soot_seconds"]))
	EventBus.subscribe(&"smoke.spawned", _on_spawned)
	EventBus.subscribe(&"smoke.ended", _on_ended)
	EventBus.subscribe(&"weapons.thermal", _on_thermal)


func _exit_tree() -> void:
	EventBus.unsubscribe(&"smoke.spawned", _on_spawned)
	EventBus.unsubscribe(&"smoke.ended", _on_ended)
	EventBus.unsubscribe(&"weapons.thermal", _on_thermal)


func shown_count() -> int:
	return _shown.size()


## The share of a plume's puffs that is drawn: all, or a few through a thermal sight.
func share_seen(id: int) -> float:
	return (_shown[id]["cloud"] as GeometryInstance3D).get_instance_shader_parameter(&"seen")


func _on_spawned(p: Dictionary) -> void:
	var v := SmokeVolume.from_payload(p)
	var cloud := MultiMeshInstance3D.new()
	cloud.multimesh = _puffs
	cloud.material_override = _material
	cloud.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The trail reaches back to where it started, however far the plume gets.
	var reach := maxf(v.r0, v.r1) * EDGE
	cloud.custom_aabb = AABB(Vector3.ONE * -reach, Vector3.ONE * reach * 2.0).merge(AABB(-(v.centre_at(v.lifetime) - v.origin), Vector3.ZERO).grow(reach))
	cloud.set_instance_shader_parameter(&"sooty", float((config["sources"] as Dictionary).get(v.source, {}).get("sooty", 1.0)))
	cloud.set_instance_shader_parameter(&"turn", float(v.seed % 6283) / 1000.0)
	var root := get_tree().current_scene if get_tree().current_scene != null else get_tree().root
	root.add_child(cloud)
	_shown[v.id] = {"volume": v, "cloud": cloud}
	_place(_shown[v.id])


func _on_ended(p: Dictionary) -> void:
	var id := int(p.get("id", 0))
	if _shown.has(id):
		_drop(id)


func _on_thermal(p: Dictionary) -> void:
	_seen = float(config["thermal_share"]) if bool(p.get("on", false)) else 1.0
	for id: int in _shown:
		_place(_shown[id])


func _process(delta: float) -> void:
	if _shown.is_empty():
		return
	var t := Prof.start()
	for id: int in _shown.keys():
		var v: SmokeVolume = _shown[id]["volume"]
		v.age += delta
		if v.ended():
			_drop(id)
		else:
			_place(_shown[id])
	Prof.stop(&"smoke/view", t)


func _place(entry: Dictionary) -> void:
	var cloud := entry["cloud"] as MultiMeshInstance3D
	# A thermal sight turning off as the game shuts down can reach here with the plumes
	# already leaving the tree.
	if not cloud.is_inside_tree():
		return
	var v: SmokeVolume = entry["volume"]
	var centre := v.centre_at(v.age)
	cloud.global_position = centre
	cloud.set_instance_shader_parameter(&"age", v.age)
	cloud.set_instance_shader_parameter(&"radius", v.radius_at(v.age))
	cloud.set_instance_shader_parameter(&"drift", centre - v.origin)
	cloud.set_instance_shader_parameter(&"share", v.density_at(v.age) / maxf(v.density, 0.001))
	cloud.set_instance_shader_parameter(&"seen", _seen)


func _drop(id: int) -> void:
	var cloud: Variant = _shown[id]["cloud"]
	if is_instance_valid(cloud):
		(cloud as Node).queue_free()
	_shown.erase(id)


func _colour(key: String) -> Color:
	var c: Array = config[key]
	return Color(float(c[0]), float(c[1]), float(c[2]))


## `count` flat squares, each told its place in a unit sphere and one random number. They
## gather in lumps, so the outline billows instead of being a ball's. Every plume shares
## them and turns them its own way.
static func puffs(count: int) -> MultiMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var lumps: Array[Vector3] = []
	for i in LUMPS:
		lumps.append(_direction(rng) * LUMP_OUT * rng.randf_range(0.75, 1.0))
	var out := MultiMesh.new()
	out.transform_format = MultiMesh.TRANSFORM_3D
	out.use_custom_data = true
	out.mesh = QuadMesh.new()
	out.instance_count = count
	for i in count:
		var at := lumps[i % LUMPS] + _direction(rng) * LUMP_WIDE * pow(rng.randf(), 0.4)
		out.set_instance_transform(i, Transform3D.IDENTITY)
		out.set_instance_custom_data(i, Color(at.x, at.y, at.z, rng.randf()))
	return out


## Four round, frayed puffs in a square: how solid each is, 0 at every border.
static func puff_picture() -> Image:
	var noise := FastNoiseLite.new()
	noise.seed = SEED
	noise.frequency = 2.6 / PUFF_PIXELS
	noise.fractal_octaves = 4
	var out := Image.create_empty(PUFF_PIXELS * 2, PUFF_PIXELS * 2, false, Image.FORMAT_R8)
	for y in PUFF_PIXELS * 2:
		for x in PUFF_PIXELS * 2:
			var from_middle := Vector2(x % PUFF_PIXELS + 0.5, y % PUFF_PIXELS + 0.5) / PUFF_PIXELS * 2.0 - Vector2.ONE
			var left := 1.0 - from_middle.length()
			var solid := smoothstep(0.0, 0.7, left + noise.get_noise_2d(x, y) * FRAY * minf(left * 3.0, 1.0))
			out.set_pixel(x, y, Color(solid if left > 0.0 else 0.0, 0.0, 0.0))
	out.generate_mipmaps()
	return out


static func _direction(rng: RandomNumberGenerator) -> Vector3:
	return Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
