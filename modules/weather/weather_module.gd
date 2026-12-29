extends Node
## The weather: cloud, rain and wet ground. The server picks what comes next and tells clients
## when they join, when it turns and every few seconds; clients run the same WeatherClock in
## between. Clients draw it: rain round the camera, wet ground with reflections, and roofs
## that keep both out. Light and sound follow `weather.changed`, sent on each machine alone:
## {kind, cloud, rain, wetness, storm, open (how much sky is over the camera)}, all but `kind`
## 0 to 1, and `wind` (Vector2, m/s along x and z). In a storm the server also picks lightning:
## `weather.lightning` {position, distance (metres from the camera)} is each strike here, and
## SkyView tells of its flash.

const CONFIG := "res://modules/weather/data/weather.json"
const REFLECTIONS := "wet_reflections"
const SOFT := "soft_lightning"
## `-- --weather=heavy_rain` and `-- --wetness=0.8` start a server or solo run in that weather.
const KIND_SWITCH := "--weather="
const WETNESS_SWITCH := "--wetness="
const FIELDS := {"start_kind": TYPE_STRING, "start_wetness": TYPE_FLOAT, "sync_seconds": TYPE_FLOAT, "kinds": TYPE_DICTIONARY, "pace": TYPE_DICTIONARY, "rain": TYPE_DICTIONARY, "sky": TYPE_DICTIONARY, "lightning": TYPE_DICTIONARY, "cover": TYPE_DICTIONARY, "reflections": TYPE_DICTIONARY}
const KIND_FIELDS := {"cloud": TYPE_FLOAT, "rain": TYPE_FLOAT, "storm": TYPE_FLOAT, "minutes": TYPE_ARRAY, "next": TYPE_DICTIONARY}
const PACE_FIELDS := {"cloud_seconds": TYPE_FLOAT, "rain_seconds": TYPE_FLOAT, "soak_seconds": TYPE_FLOAT, "dry_seconds": TYPE_FLOAT, "storm_seconds": TYPE_FLOAT, "rain_cloud": TYPE_FLOAT, "soak_per_rain": TYPE_FLOAT}
const RAIN_FIELDS := {"drops": TYPE_FLOAT, "box": TYPE_ARRAY, "speed": TYPE_FLOAT, "wind": TYPE_ARRAY, "storm_wind": TYPE_ARRAY, "length": TYPE_FLOAT, "width": TYPE_FLOAT, "splashes": TYPE_FLOAT}
const SKY_FIELDS := {"height": TYPE_FLOAT, "cell": TYPE_FLOAT, "wind": TYPE_ARRAY, "storm_wind": TYPE_FLOAT, "grey": TYPE_FLOAT, "least": TYPE_ARRAY}
const LIGHTNING_FIELDS := {"seconds": TYPE_ARRAY, "distance": TYPE_ARRAY, "bolts": TYPE_FLOAT, "thickness": TYPE_FLOAT, "far_share": TYPE_FLOAT, "flash": TYPE_DICTIONARY, "soft": TYPE_DICTIONARY}
const FLASH_FIELDS := {"level": TYPE_FLOAT, "rise": TYPE_FLOAT, "fade": TYPE_FLOAT}
const COVER_FIELDS := {"size": TYPE_FLOAT, "cell": TYPE_FLOAT, "rays_per_tick": TYPE_FLOAT, "above": TYPE_FLOAT, "below": TYPE_FLOAT, "uploads_per_second": TYPE_FLOAT}
const REFLECTION_FIELDS := {"max_steps": TYPE_FLOAT, "fade_in": TYPE_FLOAT, "fade_out": TYPE_FLOAT, "depth_tolerance": TYPE_FLOAT}
## How often other modules on this machine hear about it.
const TELL_SECONDS := 0.2
## No world is this big (metres): a strike farther out is nonsense from a server.
const FARTHEST_STRIKE := 1.0e5

var _config: Dictionary = {}
var _clock: WeatherClock
var _rng := RandomNumberGenerator.new()
var _roofs: RoofWatch
var _rain: RainView
var _sky: SkyView
var _lightning: Lightning
var _environment: Environment
var _since_sync := 0.0
var _since_told := 0.0


func clock() -> WeatherClock:
	return _clock


## This machine's weather, for playtests.
func report() -> Dictionary:
	return {"kind": _clock.kind, "cloud": _clock.cloud, "rain": _clock.rain, "wetness": _clock.wetness, "storm": _clock.storm,
		"strikes": _sky.strikes if _sky != null else 0, "struck": [_sky.last.x, _sky.last.z] if _sky != null else []}


func _ready() -> void:
	_config = read_config(CONFIG)
	if _config.is_empty():
		set_process(false)
		return
	_clock = WeatherClock.new(_config)
	_clock.turn(str(_config["start_kind"]), true)
	_lightning = Lightning.new(_config["lightning"])
	Net.peer_joined.connect(_on_peer_joined)
	EventBus.subscribe(&"world.ready", _on_world_ready)
	EventBus.subscribe(&"settings.changed", _on_settings_changed)
	EventBus.subscribe(&"admin.set_weather", _on_admin_set_weather)
	if DisplayServer.get_name() != "headless":
		_roofs = RoofWatch.new()
		_roofs.name = "Roofs"
		_roofs.config = _config["cover"]
		add_child(_roofs)
		_rain = RainView.new()
		_rain.name = "Rain"
		_rain.config = _config["rain"]
		add_child(_rain)
		_sky = SkyView.new()
		_sky.name = "Sky"
		_sky.config = _config["sky"]
		_sky.lightning = _lightning
		add_child(_sky)
	# A client hears it from its server.
	if _is_server():
		var args := OS.get_cmdline_user_args()
		_clock.turn(asked_for(KIND_SWITCH, args), true)
		var wet := asked_for(WETNESS_SWITCH, args)
		_clock.wetness = clampf(wet.to_float() if wet.is_valid_float() else float(_config["start_wetness"]), 0.0, 1.0)
		_clock.stay(_rng)
	_show()


func _exit_tree() -> void:
	EventBus.unsubscribe(&"world.ready", _on_world_ready)
	EventBus.unsubscribe(&"settings.changed", _on_settings_changed)
	EventBus.unsubscribe(&"admin.set_weather", _on_admin_set_weather)
	if Net.peer_joined.is_connected(_on_peer_joined):
		Net.peer_joined.disconnect(_on_peer_joined)
	RenderingServer.global_shader_parameter_set(&"wetness", 0.0)
	RenderingServer.global_shader_parameter_set(&"rain_amount", 0.0)
	RenderingServer.global_shader_parameter_set(&"storm_wind", 0.0)
	RenderingServer.global_shader_parameter_set(&"sky_flash", Vector4.ZERO)
	if _environment != null:
		_environment.ssr_enabled = false


static func asked_for(switch: String, args: PackedStringArray) -> String:
	for arg in args:
		if arg.begins_with(switch):
			return arg.trim_prefix(switch)
	return ""


## The checked data at `path`, or empty.
static func read_config(path: String) -> Dictionary:
	var data: Variant = Data.load_json(path)
	if not data is Dictionary or not Data.require(path, data, FIELDS):
		return {}
	var config: Dictionary = data
	var parts := {"pace": PACE_FIELDS, "rain": RAIN_FIELDS, "sky": SKY_FIELDS, "lightning": LIGHTNING_FIELDS, "cover": COVER_FIELDS, "reflections": REFLECTION_FIELDS}
	for part: String in parts:
		if not Data.require("%s %s" % [path, part], config[part], parts[part]):
			return {}
	var problem := _problem(config)
	if not problem.is_empty():
		Log.error(&"weather", "%s: %s" % [path, problem])
		return {}
	return config


static func _problem(config: Dictionary) -> String:
	for field: String in COVER_FIELDS:
		if float((config["cover"] as Dictionary)[field]) <= 0.0:
			return "cover.%s must be more than 0" % field
	for field: String in ["cloud_seconds", "rain_seconds", "soak_seconds", "dry_seconds", "storm_seconds"]:
		if float((config["pace"] as Dictionary)[field]) <= 0.0:
			return "pace.%s must be more than 0" % field
	var rain: Dictionary = config["rain"]
	if not _numbers(rain["box"], 3) or (rain["box"] as Array).min() <= 0.0 or not _numbers(rain["wind"], 2) or not _numbers(rain["storm_wind"], 2):
		return "rain.box needs three numbers over 0, rain.wind and rain.storm_wind two numbers"
	var sky: Dictionary = config["sky"]
	if sky["height"] <= 0.0 or sky["cell"] <= 0.0 or not _numbers(sky["wind"], 2) or not _numbers(sky["least"], 3):
		return "sky.height and sky.cell must be more than 0, sky.wind two numbers and sky.least three"
	var lightning: Dictionary = config["lightning"]
	for field: String in ["seconds", "distance"]:
		if not _numbers(lightning[field], 2) or lightning[field][0] <= 0.0 or lightning[field][1] <= lightning[field][0]:
			return "lightning.%s must be [least, most], over 0" % field
	for look: String in ["flash", "soft"]:
		if not Data.require("weather.json lightning.%s" % look, lightning[look], FLASH_FIELDS) or lightning[look]["rise"] <= 0.0 or lightning[look]["fade"] <= 0.0:
			return "lightning.%s needs a level, and rise and fade over 0" % look
	var kinds: Dictionary = config["kinds"]
	if not kinds.has(config["start_kind"]):
		return "start_kind '%s' is not one of kinds" % config["start_kind"]
	for kind: String in kinds:
		if not kinds[kind] is Dictionary or not Data.require("weather.json kinds.%s" % kind, kinds[kind], KIND_FIELDS):
			return "kinds.%s is not complete" % kind
		for field: String in ["cloud", "rain", "storm"]:
			if kinds[kind][field] < 0.0 or kinds[kind][field] > 1.0:
				return "kinds.%s.%s must be 0 to 1" % [kind, field]
		if kinds[kind]["rain"] > 0.0 and kinds[kind]["cloud"] < (config["pace"] as Dictionary)["rain_cloud"]:
			return "kinds.%s rains, so its cloud must reach pace.rain_cloud" % kind
		var minutes: Variant = kinds[kind]["minutes"]
		if not _numbers(minutes, 2) or minutes[0] <= 0.0 or minutes[1] < minutes[0]:
			return "kinds.%s.minutes must be [least, most], over 0" % kind
		var after: Dictionary = kinds[kind]["next"]
		if after.is_empty():
			return "kinds.%s.next is empty" % kind
		for to: String in after:
			if not kinds.has(to) or not after[to] is float or after[to] <= 0.0:
				return "kinds.%s.next.%s must name a kind, with a weight over 0" % [kind, to]
	return ""


static func _numbers(value: Variant, count: int) -> bool:
	return value is Array and (value as Array).size() == count and (value as Array).all(func(v: Variant) -> bool: return v is float)


func _process(delta: float) -> void:
	var prof := Prof.start()
	_process_tick(delta)
	Prof.stop(&"weather/module:frame", prof)


func _process_tick(delta: float) -> void:
	_clock.advance(delta)
	if _is_server():
		_since_sync += delta
		if _clock.choose(_rng):
			Log.info(&"weather", "turns to %s for %d s" % [_clock.kind, _clock.left])
			_send()
		elif _since_sync >= float(_config["sync_seconds"]):
			_send()
		var strike := _lightning.advance(delta, _clock.storm, _player_spots(), _rng)
		if not strike.is_empty():
			_send_strike(strike)
	if _rain != null:
		_rain.advance(delta, _clock.storm)
		_sky.show_sky(delta, _clock.cloud, _clock.storm, _sky_colour())
	_show()
	_since_told += delta
	if _since_told >= TELL_SECONDS:
		_since_told = 0.0
		_tell()


## Server: turns the weather to `kind` everywhere, at once unless told to let it blend in.
func server_set_weather(kind: String, at_once := true) -> void:
	if not _is_server():
		return
	if not _clock.kinds.has(kind):
		Log.warn(&"weather", "no weather called '%s'; known: %s" % [kind, ", ".join(_clock.kinds.keys())])
		return
	_clock.turn(kind, at_once)
	_clock.stay(_rng)
	Log.info(&"weather", "set to %s" % kind)
	_send()
	_show()


## Server: how wet the ground is everywhere, 0 (dry) to 1 (soaked); it goes on from there.
func server_set_wetness(value: float) -> void:
	if not _is_server():
		return
	_clock.wetness = clampf(value, 0.0, 1.0)
	Log.info(&"weather", "wetness set to %.2f" % _clock.wetness)
	_send()
	_show()


## Server: lightning now, `distance` metres from the first player, to the ground or in the
## cloud. False when it cannot be, or would come too soon after the last.
func server_strike(distance: float, bolt := true) -> bool:
	var spots := _player_spots()
	if not _is_server() or spots.is_empty() or not _lightning.may_strike():
		return false
	_lightning.struck()
	_send_strike(Lightning.at_distance(spots[0], distance, bolt, _rng))
	return true


func _player_spots() -> Array[Vector3]:
	var spots: Array[Vector3] = []
	for player: Node in get_tree().get_nodes_in_group(&"players"):
		if player is Node3D:
			spots.append((player as Node3D).global_position)
	return spots


func _send_strike(strike: Dictionary) -> void:
	if not multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		for peer in Net.joined_peers():
			_receive_strike.rpc_id(peer, strike["position"], strike["bolt"], strike["seed"])
	_strike(strike)


@rpc("authority", "call_remote", "reliable")
func _receive_strike(at: Vector3, bolt: bool, seed_value: int) -> void:
	if at.is_finite() and at.length() < FARTHEST_STRIKE:
		_strike({"position": at, "bolt": bolt, "seed": seed_value})


## Lightning on this machine; nothing on a server without a screen.
func _strike(strike: Dictionary) -> void:
	var camera := get_viewport().get_camera_3d() if _sky != null else null
	if camera == null or not _sky.strike(strike, bool(Settings.value(SOFT))):
		return
	var at: Vector3 = strike["position"]
	EventBus.publish(&"weather.lightning", {"position": at, "distance": Vector2(at.x - camera.global_position.x, at.z - camera.global_position.z).length()})


## What the clouds are shades of: the horizon's colour, greyer, and never so dark that they
## vanish at night.
func _sky_colour() -> Color:
	var sky := _environment.sky.sky_material as ProceduralSkyMaterial if _environment != null and _environment.sky != null else null
	var colour := sky.sky_horizon_color if sky != null else Color(0.5, 0.52, 0.55)
	var look: Dictionary = _config["sky"]
	var grey := colour.get_luminance()
	colour = colour.lerp(Color(grey, grey, grey), float(look["grey"]))
	var least: Array = look["least"]
	return Color(maxf(colour.r, float(least[0])), maxf(colour.g, float(least[1])), maxf(colour.b, float(least[2])))


func _is_server() -> bool:
	return multiplayer.has_multiplayer_peer() and multiplayer.is_server()


func _send() -> void:
	_since_sync = 0.0
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return
	for peer in Net.joined_peers():
		_receive.rpc_id(peer, _clock.state())


func _on_peer_joined(peer: int) -> void:
	if _is_server():
		_receive.rpc_id(peer, _clock.state())


@rpc("authority", "call_remote", "reliable")
func _receive(state: Array) -> void:
	_clock.take(state)
	_show()


func _on_admin_set_weather(p: Dictionary) -> void:
	server_set_weather(str(p.get("kind", "")))


func _on_world_ready(_p: Dictionary) -> void:
	var env := get_tree().get_first_node_in_group(&"world_environment") as WorldEnvironment
	_environment = env.environment if env != null else null
	_apply_reflections()


func _on_settings_changed(p: Dictionary) -> void:
	if str(p.get("key", "")) == REFLECTIONS:
		_apply_reflections()


## Puts the weather on this machine's picture.
func _show() -> void:
	if _environment != null and _environment.ssr_enabled != _wants_reflections():
		_apply_reflections()
	if _roofs == null:
		return
	RenderingServer.global_shader_parameter_set(&"wetness", _clock.wetness)
	RenderingServer.global_shader_parameter_set(&"rain_amount", _clock.rain)
	RenderingServer.global_shader_parameter_set(&"storm_wind", _clock.storm)
	_rain.visible = _clock.rain > 0.0
	# Before the first drop, so roofs are known by the time it falls.
	_roofs.set_physics_process(_clock.wetness > 0.0 or _clock.rain > 0.0 or _clock.cloud >= float((_config["pace"] as Dictionary)["rain_cloud"]) * 0.8)


func _tell() -> void:
	var camera := get_viewport().get_camera_3d() if _roofs != null else null
	EventBus.publish(&"weather.changed", {
		"kind": _clock.kind, "cloud": _clock.cloud, "rain": _clock.rain, "wetness": _clock.wetness, "storm": _clock.storm,
		"wind": _wind(),
		"open": _roofs.openness(camera.global_position) if camera != null and _clock.rain > 0.0 else 1.0,
	})


## Which way and how fast the wind blows near the ground, m/s along x and z.
func _wind() -> Vector2:
	var rain: Dictionary = _config["rain"]
	var calm: Array = rain["wind"]
	var hard: Array = rain["storm_wind"]
	return Vector2(float(calm[0]), float(calm[1])).lerp(Vector2(float(hard[0]), float(hard[1])), _clock.storm)


func _wants_reflections() -> bool:
	return _clock.wetness > 0.0 and bool(Settings.value(REFLECTIONS))


func _apply_reflections() -> void:
	if _environment == null:
		return
	var look: Dictionary = _config["reflections"]
	_environment.ssr_enabled = _wants_reflections()
	_environment.ssr_max_steps = int(look["max_steps"])
	_environment.ssr_fade_in = float(look["fade_in"])
	_environment.ssr_fade_out = float(look["fade_out"])
	_environment.ssr_depth_tolerance = float(look["depth_tolerance"])
