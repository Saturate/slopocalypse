class_name MuzzleFlash
extends MeshInstance3D
## Client-only: the burst of bright cubes at a gun's muzzle and the light it throws, for a
## frame or two. ShotEffects keeps a few and uses them again, so many guns firing at once make
## no nodes.

const CONFIG := "res://modules/weapons/data/muzzle_flash.json"
const SHAPES := 6
const SEED := 647
## The burst of a gun of size 1, in metres.
const LENGTH := 0.34
## Lights the top of the gun and the hands rather than only what is in front of them.
const LIGHT_ABOVE := 0.14
const LIGHT_BEHIND := 0.1
const LIGHT_FALLOFF := 1.6
const STEPS := 8
const PETALS := 5
const HOT := Color(1.0, 0.82, 0.42)
const COOL := Color(0.95, 0.27, 0.04)

static var _shapes: Array[ArrayMesh] = []
static var _material: StandardMaterial3D

var _light := OmniLight3D.new()
var _left := 0.0
## The first frame after a shot draws the flash however long the frame before it took.
var _drawn := false


static func config() -> Dictionary:
	return Data.load_json(CONFIG)


## How big `weapon`'s flash is: its calibre's, less what the device on its muzzle hides.
static func size_of(weapon: HitscanWeapon) -> float:
	var cfg := config()
	if weapon == null:
		return 1.0
	var size := float((cfg["calibres"] as Dictionary).get(weapon.calibre, 1.0))
	var build: Dictionary = weapon.get_meta(&"build", {})
	for part: Variant in build.values():
		size *= float((cfg["devices"] as Dictionary).get(str(part), 1.0))
	return size


## How strong the light is with `daylight` from 0 (night) to 1 (noon).
static func light_energy_at(daylight: float) -> float:
	var light: Dictionary = config()["light"]
	return lerpf(float(light["energy_night"]), float(light["energy_noon"]), clampf(daylight, 0.0, 1.0))


func _ready() -> void:
	top_level = true
	visible = false
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	if _shapes.is_empty():
		_make_shapes()
	material_override = _material
	var c: Array = config()["light"]["colour"]
	_light.light_color = Color(float(c[0]), float(c[1]), float(c[2]))
	_light.light_specular = 0.0
	_light.omni_attenuation = LIGHT_FALLOFF
	add_child(_light)
	_light.top_level = true


## Shows a new burst at `muzzle`, whose -Z is where the gun points.
func burst(muzzle: Transform3D, size: float, daylight: float) -> void:
	mesh = _shapes[randi() % _shapes.size()]
	var turned := muzzle.basis.orthonormalized() * Basis(Vector3.BACK, randf() * TAU)
	global_transform = Transform3D(turned.scaled_local(Vector3.ONE * size * randf_range(0.85, 1.15)), muzzle.origin)
	_light.global_position = muzzle.origin + Vector3.UP * LIGHT_ABOVE + muzzle.basis.orthonormalized().z * LIGHT_BEHIND
	_light.omni_range = float(config()["light"]["metres"]) * sqrt(size)
	_light.light_energy = light_energy_at(daylight) * size
	_left = float(config()["seconds"])
	_drawn = false
	visible = true


## One frame on; true while it still shows.
func advance(delta: float) -> bool:
	if not visible:
		return false
	if _drawn:
		_left -= delta
		visible = _left > 0.0
	_drawn = true
	return visible


static func _make_shapes() -> void:
	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.vertex_color_use_as_albedo = true
	var bright := float(config()["brightness"])
	_material.albedo_color = Color(bright, bright, bright)
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	for i in SHAPES:
		_shapes.append(_shape(rng))


## A tongue of cubes forward, hottest at the muzzle, with shorter petals out to the sides.
static func _shape(rng: RandomNumberGenerator) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in STEPS:
		var along := float(i) / (STEPS - 1)
		var cube := lerpf(0.075, 0.03, along) * rng.randf_range(0.85, 1.15)
		var off := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), 0.0) * 0.02 * (1.0 - along * 0.5)
		_cube(tool, off + Vector3.FORWARD * (0.02 + along * LENGTH), cube, HOT.lerp(COOL, along * along))
	for petal in PETALS:
		var angle := (petal + rng.randf_range(-0.3, 0.3)) * TAU / PETALS
		var out := Vector3(cos(angle), sin(angle), -rng.randf_range(0.35, 0.9)).normalized()
		var steps := rng.randi_range(2, 4)
		for i in steps:
			var along := float(i + 1) / steps
			_cube(tool, Vector3.FORWARD * 0.03 + out * (0.035 + 0.04 * i), lerpf(0.05, 0.024, along), HOT.lerp(COOL, along))
	return tool.commit()


static func _cube(tool: SurfaceTool, at: Vector3, size: float, colour: Color) -> void:
	for axis in 3:
		for side: float in [-1.0, 1.0]:
			var out := Vector3.ZERO
			out[axis] = side
			var u := Vector3.ZERO
			u[(axis + 1) % 3] = 1.0
			var v := out.cross(u)
			for corner: Vector2 in [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, 1), Vector2(-1, -1), Vector2(1, 1), Vector2(1, -1)]:
				tool.set_color(colour)
				tool.add_vertex(at + (out + u * corner.x + v * corner.y) * size * 0.5)
