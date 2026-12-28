extends Node
## The weather: cloud, rain and wet ground. The server picks what comes next and tells clients
## when they join, when it turns and every few seconds; clients run the same WeatherClock in
## between. Clients draw it: rain round the camera, wet ground with reflections, and roofs
## that keep both out. Light and sound follow `weather.changed`, sent on each machine alone:
## {kind, cloud, rain, wetness, open (how much sky is over the camera)}, all but `kind` 0 to 1.

const CONFIG := "res://modules/weather/data/weather.json"
const REFLECTIONS := "wet_reflections"
## `-- --weather=heavy_rain` and `-- --wetness=0.8` start a server or solo run in that weather.
const KIND_SWITCH := "--weather="
const WETNESS_SWITCH := "--wetness="
const FIELDS := {"start_kind": TYPE_STRING, "start_wetness": TYPE_FLOAT, "sync_seconds": TYPE_FLOAT, "kinds": TYPE_DICTIONARY, "pace": TYPE_DICTIONARY, "rain": TYPE_DICTIONARY, "cover": TYPE_DICTIONARY, "reflections": TYPE_DICTIONARY}
const KIND_FIELDS := {"cloud": TYPE_FLOAT, "rain": TYPE_FLOAT, "minutes": TYPE_ARRAY, "next": TYPE_DICTIONARY}
const PACE_FIELDS := {"cloud_seconds": TYPE_FLOAT, "rain_seconds": TYPE_FLOAT, "soak_seconds": TYPE_FLOAT, "dry_seconds": TYPE_FLOAT, "rain_cloud": TYPE_FLOAT, "soak_per_rain": TYPE_FLOAT}
const RAIN_FIELDS := {"drops": TYPE_FLOAT, "box": TYPE_ARRAY, "speed": TYPE_FLOAT, "wind": TYPE_ARRAY, "length": TYPE_FLOAT, "width": TYPE_FLOAT, "splashes": TYPE_FLOAT}
const COVER_FIELDS := {"size": TYPE_FLOAT, "cell": TYPE_FLOAT, "rays_per_tick": TYPE_FLOAT, "above": TYPE_FLOAT, "below": TYPE_FLOAT, "uploads_per_second": TYPE_FLOAT}
const REFLECTION_FIELDS := {"max_steps": TYPE_FLOAT, "fade_in": TYPE_FLOAT, "fade_out": TYPE_FLOAT, "depth_tolerance": TYPE_FLOAT}
## How often other modules on this machine hear about it.
const TELL_SECONDS := 0.2

var _config: Dictionary = {}
var _clock: WeatherClock
var _rng := RandomNumberGenerator.new()
var _roofs: RoofWatch
var _rain: RainView
var _environment: Environment
var _since_sync := 0.0
var _since_told := 0.0


func clock() -> WeatherClock:
	return _clock


## This machine's weather, for playtests.
func report() -> Dictionary:
	return {"kind": _clock.kind, "cloud": _clock.cloud, "rain": _clock.rain, "wetness": _clock.wetness}


func _ready() -> void:
	_config = read_config(CONFIG)
	if _config.is_empty():
		set_process(false)
		return
	_clock = WeatherClock.new(_config)
	_clock.turn(str(_config["start_kind"]), true)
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
	var parts := {"pace": PACE_FIELDS, "rain": RAIN_FIELDS, "cover": COVER_FIELDS, "reflections": REFLECTION_FIELDS}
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
	for field: String in ["cloud_seconds", "rain_seconds", "soak_seconds", "dry_seconds"]:
		if float((config["pace"] as Dictionary)[field]) <= 0.0:
			return "pace.%s must be more than 0" % field
	var rain: Dictionary = config["rain"]
	if not _numbers(rain["box"], 3) or (rain["box"] as Array).min() <= 0.0 or not _numbers(rain["wind"], 2):
		return "rain.box needs three numbers over 0 and rain.wind two numbers"
	var kinds: Dictionary = config["kinds"]
	if not kinds.has(config["start_kind"]):
		return "start_kind '%s' is not one of kinds" % config["start_kind"]
	for kind: String in kinds:
		if not kinds[kind] is Dictionary or not Data.require("weather.json kinds.%s" % kind, kinds[kind], KIND_FIELDS):
			return "kinds.%s is not complete" % kind
		for field: String in ["cloud", "rain"]:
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
	_rain.visible = _clock.rain > 0.0
	# Before the first drop, so roofs are known by the time it falls.
	_roofs.set_physics_process(_clock.wetness > 0.0 or _clock.rain > 0.0 or _clock.cloud >= float((_config["pace"] as Dictionary)["rain_cloud"]) * 0.8)


func _tell() -> void:
	var camera := get_viewport().get_camera_3d() if _roofs != null else null
	EventBus.publish(&"weather.changed", {
		"kind": _clock.kind, "cloud": _clock.cloud, "rain": _clock.rain, "wetness": _clock.wetness,
		"open": _roofs.openness(camera.global_position) if camera != null and _clock.rain > 0.0 else 1.0,
	})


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
