extends Node
## The weather: so far how wet the ground is. The server owns it and tells clients when they
## join and when it changes; clients put it on the ground's shaders, watch for roofs that keep
## ground dry, and turn on reflections while there is something wet to see them in.

const CONFIG := "res://modules/weather/data/weather.json"
const REFLECTIONS := "wet_reflections"
## `-- --wetness=0.8` starts a server or solo run that wet.
const SWITCH := "--wetness="
const FIELDS := {"start_wetness": TYPE_FLOAT, "cover": TYPE_DICTIONARY, "reflections": TYPE_DICTIONARY}
const COVER_FIELDS := {"size": TYPE_FLOAT, "cell": TYPE_FLOAT, "rays_per_tick": TYPE_FLOAT, "above": TYPE_FLOAT, "below": TYPE_FLOAT, "uploads_per_second": TYPE_FLOAT}
const REFLECTION_FIELDS := {"max_steps": TYPE_FLOAT, "fade_in": TYPE_FLOAT, "fade_out": TYPE_FLOAT, "depth_tolerance": TYPE_FLOAT}

var wetness := 0.0

var _config: Dictionary = {}
var _roofs: RoofWatch
var _environment: Environment


func _ready() -> void:
	_config = read_config(CONFIG)
	if _config.is_empty():
		return
	Net.peer_joined.connect(_on_peer_joined)
	EventBus.subscribe(&"world.ready", _on_world_ready)
	EventBus.subscribe(&"settings.changed", _on_settings_changed)
	if DisplayServer.get_name() != "headless":
		_roofs = RoofWatch.new()
		_roofs.name = "Roofs"
		_roofs.config = _config["cover"]
		add_child(_roofs)
	# A client hears it from its server.
	_set_wetness(starting_wetness(float(_config["start_wetness"]), OS.get_cmdline_user_args()) if _is_server() else 0.0)


func _exit_tree() -> void:
	EventBus.unsubscribe(&"world.ready", _on_world_ready)
	EventBus.unsubscribe(&"settings.changed", _on_settings_changed)
	if Net.peer_joined.is_connected(_on_peer_joined):
		Net.peer_joined.disconnect(_on_peer_joined)
	RenderingServer.global_shader_parameter_set(&"wetness", 0.0)
	if _environment != null:
		_environment.ssr_enabled = false


static func starting_wetness(fallback: float, args: PackedStringArray) -> float:
	for arg in args:
		if arg.begins_with(SWITCH):
			var value := arg.trim_prefix(SWITCH)
			if value.is_valid_float():
				return value.to_float()
			Log.warn(&"weather", "%s%s is not a number" % [SWITCH, value])
	return fallback


## The checked data at `path`, or empty.
static func read_config(path: String) -> Dictionary:
	var data: Variant = Data.load_json(path)
	if not data is Dictionary or not Data.require(path, data, FIELDS):
		return {}
	var config: Dictionary = data
	if not Data.require(path + " cover", config["cover"], COVER_FIELDS) or not Data.require(path + " reflections", config["reflections"], REFLECTION_FIELDS):
		return {}
	for field: String in COVER_FIELDS:
		if float((config["cover"] as Dictionary)[field]) <= 0.0:
			Log.error(&"weather", "%s: cover.%s must be more than 0" % [path, field])
			return {}
	return config


## Server: how wet the ground is everywhere, 0 (dry) to 1 (soaked).
func server_set_wetness(value: float) -> void:
	if not _is_server():
		return
	_set_wetness(value)
	Log.info(&"weather", "wetness set to %.2f" % wetness)
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return
	for peer in Net.joined_peers():
		_receive_wetness.rpc_id(peer, wetness)


func _is_server() -> bool:
	return multiplayer.has_multiplayer_peer() and multiplayer.is_server()


func _on_peer_joined(peer: int) -> void:
	if _is_server():
		_receive_wetness.rpc_id(peer, wetness)


@rpc("authority", "call_remote", "reliable")
func _receive_wetness(value: float) -> void:
	_set_wetness(value)


func _on_world_ready(_p: Dictionary) -> void:
	var env := get_tree().get_first_node_in_group(&"world_environment") as WorldEnvironment
	_environment = env.environment if env != null else null
	_apply_reflections()


func _on_settings_changed(p: Dictionary) -> void:
	if str(p.get("key", "")) == REFLECTIONS:
		_apply_reflections()


func _set_wetness(value: float) -> void:
	wetness = clampf(value, 0.0, 1.0)
	RenderingServer.global_shader_parameter_set(&"wetness", wetness)
	if _roofs != null:
		_roofs.set_physics_process(wetness > 0.0)
	_apply_reflections()


func _apply_reflections() -> void:
	if _environment == null:
		return
	var look: Dictionary = _config["reflections"]
	_environment.ssr_enabled = wetness > 0.0 and bool(Settings.value(REFLECTIONS))
	_environment.ssr_max_steps = int(look["max_steps"])
	_environment.ssr_fade_in = float(look["fade_in"])
	_environment.ssr_fade_out = float(look["fade_out"])
	_environment.ssr_depth_tolerance = float(look["depth_tolerance"])
