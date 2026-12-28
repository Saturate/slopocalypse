class_name LightLook
extends RefCounted
## A lighting look (#624): overrides from looks.json on the world's environment, its sun and
## the hour's own numbers. Client-only, like the lighting it changes.

const CONFIG := "res://modules/daytime/data/looks.json"
const SWITCH := "--look="
const REQUIRED := {"default": TYPE_STRING, "looks": TYPE_DICTIONARY}
const PARTS: Array[String] = ["environment", "sun", "sky", "day", "night"]
const SETTINGS: Array[String] = ["grade", "shadow_map", "shadow_filter", "msaa"]
const GRADE_WIDTH := 256

var name := ""
var values: Dictionary = {}


static func names() -> Array[String]:
	var out: Array[String] = []
	out.assign((_config().get("looks", {}) as Dictionary).keys())
	return out


## The look `--look=` asks for, or the data's default.
static func chosen(args: PackedStringArray) -> LightLook:
	var config := _config()
	var fallback := str(config.get("default", ""))
	for arg in args:
		if arg.begins_with(SWITCH):
			var wanted := arg.trim_prefix(SWITCH)
			if names().has(wanted):
				return named(wanted)
			Log.warn(&"daytime", "no lighting look called '%s'; using '%s'" % [wanted, fallback])
	return named(fallback)


static func named(id: String) -> LightLook:
	var out := LightLook.new()
	out.name = id
	out.values = _resolved(id, [])
	return out


## How the world looks at the clock's hour under this look: its own colours for the hours it
## names, then its factors on the numbers, `night`'s at night and `day`'s in full daylight,
## blended between.
func at(clock: DayClock) -> Dictionary:
	var out := clock.look(_keys(clock.config["keys"]))
	var daylight := clock.daylight()
	var by_day: Dictionary = values.get("day", {})
	var by_night: Dictionary = values.get("night", {})
	for field in DayClock.NUMBERS:
		out[field] = float(out[field]) * lerpf(float(by_night.get(field, 1.0)), float(by_day.get(field, 1.0)), daylight)
	return out


func _keys(from: Array) -> Array:
	var own: Dictionary = values.get("keys", {})
	return from if own.is_empty() else from.map(func(key: Dictionary) -> Dictionary: return key.merged(own.get(str(key["hour"]), {}), true))


## The colours the finished picture is mapped through, or null for none.
func grade() -> GradientTexture1D:
	var stops: Array = values.get("grade", [])
	if stops.is_empty():
		return null
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array(stops.map(func(s: Array) -> float: return float(s[0])))
	gradient.colors = PackedColorArray(stops.map(func(s: Array) -> Color: return Color(float(s[1]), float(s[2]), float(s[3]))))
	var texture := GradientTexture1D.new()
	texture.width = GRADE_WIDTH
	texture.gradient = gradient
	return texture


static func _config() -> Dictionary:
	var data: Variant = Data.load_json(CONFIG)
	return data if data is Dictionary and Data.require(CONFIG, data, REQUIRED) else {}


static func _resolved(id: String, seen: Array) -> Dictionary:
	var looks: Dictionary = _config().get("looks", {})
	if seen.has(id) or not looks.get(id) is Dictionary:
		Log.error(&"daytime", "%s: look '%s' is missing or extends itself" % [CONFIG, id])
		return {}
	var own: Dictionary = looks[id]
	var out := {}
	for base: String in own.get("extends", []):
		_merge(out, _resolved(base, seen + [id]))
	_merge(out, own)
	return out


static func _merge(into: Dictionary, from: Dictionary) -> void:
	for part in PARTS:
		if from.has(part):
			into[part] = (into.get(part, {}) as Dictionary).merged(from[part], true)
	var keys: Dictionary = (into.get("keys", {}) as Dictionary).duplicate()
	for hour: String in from.get("keys", {}):
		keys[hour] = (keys.get(hour, {}) as Dictionary).merged(from["keys"][hour], true)
	into["keys"] = keys
	for setting in SETTINGS:
		if from.has(setting):
			into[setting] = from[setting]
