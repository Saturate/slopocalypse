class_name DayLighting
extends Node
## Client-only: points the world's light at the sun by day and the moon by night, and
## recolours the sky, ambient light and fog for the hour. Applied every `update_seconds`
## rather than every frame: the sky re-renders its lighting whenever it changes.

const STAR_SIZE := Vector2i(2048, 1024)
const STAR_COUNT := 4500
## Stars brighter than this are drawn two pixels wide so they survive the screen scaling.
const BIG_STAR := 0.55
const STAR_SEED := 7

var sun: DirectionalLight3D
var environment: Environment
## False under --no-shadows (RenderSwitches): the sun casts none.
var shadows := true
## How closed the sky is, 0 to 1; seen at the next `apply`.
var cloud := 0.0
## How much of a storm there is, 0 to 1; seen at the next `apply`.
var storm := 0.0

var _sky: ProceduralSkyMaterial
var _look: LightLook
## The hour as last applied, and the flash over it.
var _hour_look: Dictionary = {}
var _flash_level := 0.0
var _flash_way := Vector3.DOWN
## What the look's properties were before it changed them, by instance id, so another look starts
## from the world's own values.
var _before: Dictionary = {}


## Takes over the world's sun and environment (null when the world is not loaded).
func attach(light: DirectionalLight3D, env: Environment) -> void:
	_restore()
	sun = light
	environment = env
	if sun != null and not shadows:
		sun.shadow_enabled = false
	_sky = null
	if environment != null and environment.sky != null:
		_sky = environment.sky.sky_material as ProceduralSkyMaterial
	if _sky != null:
		_sky.sky_cover = _stars()
	use(_look if _look != null else LightLook.chosen(OS.get_cmdline_user_args()))


## Puts `look` on the world; the hour's part of it follows at the next `apply`.
func use(look: LightLook) -> void:
	_look = look
	_restore()
	var changes: Dictionary = (look.values.get("environment", {}) as Dictionary).duplicate()
	var grade := look.grade()
	if grade != null:
		changes["adjustment_color_correction"] = grade
	_override(environment, changes)
	_override(sun, look.values.get("sun", {}))
	_override(_sky, look.values.get("sky", {}))
	RenderingServer.directional_shadow_atlas_set_size(int(look.values.get("shadow_map", ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/size"))), true)
	RenderingServer.directional_soft_shadow_filter_set_quality(int(look.values.get("shadow_filter", ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/soft_shadow_filter_quality"))))
	if is_inside_tree():
		get_viewport().msaa_3d = int(look.values.get("msaa", ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d"))) as Viewport.MSAA


func _restore() -> void:
	for id: int in _before:
		var object := instance_from_id(id)
		var was: Dictionary = _before[id]
		if object != null:
			for property: String in was:
				object.set(property, was[property])
	_before.clear()


func _override(object: Object, properties: Dictionary) -> void:
	if object == null:
		return
	var was := {}
	for property: String in properties:
		if not property in object:
			Log.warn(&"daytime", "lighting look '%s': %s has no '%s'" % [_look.name, object.get_class(), property])
			continue
		var value: Variant = properties[property]
		was[property] = object.get(property)
		if value is Array:
			value = Color(float(value[0]), float(value[1]), float(value[2]))
		object.set(property, value)
	_before[object.get_instance_id()] = was


func apply(clock: DayClock) -> void:
	var look := clock.clouded(_look.at(clock) if _look != null else clock.look(), cloud, storm)
	_hour_look = look
	if sun != null:
		sun.basis = clock.light_basis()
		sun.light_color = look["light_color"]
		sun.light_energy = look["light_energy"]
		sun.shadow_opacity = _shadow_opacity(clock)
	if environment == null:
		return
	# A dark night sky gives almost no ambient light by itself, so part of it comes from a
	# plain colour: moonlit blue at night, the sky by day.
	environment.ambient_light_energy = look["ambient"]
	environment.ambient_light_color = look["ambient_color"]
	environment.ambient_light_sky_contribution = look["sky_light"]
	environment.tonemap_exposure = look["exposure"]
	var fog: Color = look["fog_color"]
	environment.fog_light_color = fog
	environment.fog_density = look["fog_density"]
	environment.volumetric_fog_albedo = fog.lerp(Color.WHITE, 0.3)
	if _sky != null:
		_sky.sky_top_color = look["sky_top"]
		_sky.sky_horizon_color = look["sky_horizon"]
		_sky.ground_horizon_color = look["sky_horizon"]
		_sky.ground_bottom_color = look["ground"]
		_sky.sky_cover_modulate = Color(1.0, 1.0, 1.0, float(look["stars"]))
	# The hour moves on under a flash without putting it out for a frame.
	if _flash_level > 0.0:
		_put_flash(clock)


## Lightning, for as long as `level` is over 0: the sun or moon stands in for it, so its
## shadows are right and it costs no light of its own. `direction` is the way the light goes.
func flash(clock: DayClock, direction: Vector3, level: float) -> void:
	_flash_level = level
	_flash_way = direction
	if level <= 0.0 or _hour_look.is_empty():
		apply(clock)
	else:
		_put_flash(clock)


func _put_flash(clock: DayClock) -> void:
	var bright: Dictionary = clock.config.get("flash", {})
	var rgb: Array = bright.get("color", [1.0, 1.0, 1.0])
	var colour := Color(float(rgb[0]), float(rgb[1]), float(rgb[2]))
	if sun != null:
		var energy := float(bright.get("energy", 0.0)) * _flash_level
		var wins := energy > float(_hour_look["light_energy"])
		sun.basis = Basis.looking_at(_flash_way, Vector3.RIGHT if absf(_flash_way.y) > 0.99 else Vector3.UP) if wins else clock.light_basis()
		sun.light_color = colour if wins else _hour_look["light_color"]
		sun.light_energy = energy if wins else float(_hour_look["light_energy"])
		sun.shadow_opacity = 1.0 if wins else _shadow_opacity(clock)
	if environment != null:
		environment.ambient_light_energy = float(_hour_look["ambient"]) + float(bright.get("ambient", 0.0)) * _flash_level
		environment.ambient_light_color = (_hour_look["ambient_color"] as Color).lerp(colour, _flash_level)


func _shadow_opacity(clock: DayClock) -> float:
	return lerpf(1.0, float((clock.config.get("overcast", {}) as Dictionary).get("shadows", 1.0)), cloud)


## A starfield for the sky cover: faint dots, a few bright ones, the same every run.
static func _stars() -> ImageTexture:
	var image := Image.create(STAR_SIZE.x, STAR_SIZE.y, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = STAR_SEED
	for i in STAR_COUNT:
		var brightness := pow(rng.randf(), 3.0) * 0.9 + 0.1
		var tint := Color(1.0, 1.0, 1.0).lerp(Color(0.75, 0.85, 1.0), rng.randf())
		var x := rng.randi_range(0, STAR_SIZE.x - 2)
		var y := rng.randi_range(0, STAR_SIZE.y - 2)
		var size := 2 if brightness > BIG_STAR else 1
		image.fill_rect(Rect2i(x, y, size, size), tint * brightness)
	return ImageTexture.create_from_image(image)
