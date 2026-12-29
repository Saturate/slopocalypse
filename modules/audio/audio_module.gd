extends Node
## Client only: plays the game's sounds from events it hears on the bus, positioned in the
## world. Shots (rifle, pistol, bolt-action, suppressed) at the shooter, the bolt being worked
## after a bolt-action's shot, impacts where bullets land, a
## tick when your own shot hits, explosions, everyone's footsteps, and for your own player
## reload clicks, a pickup blip, a thump when hurt, the crack of a round passing close
## (`suppression.near_miss`, {position}), plus quiet wind, birds by day and crickets at night.
## Things that break say what they are made of (`missions.surface_hit`, `surface_broke`,
## `surface_landed`, `{position, material}`): a knock on wood, a ping off metal, glass
## shattering, masonry crumbling, a rumble when a building part lands. Pigeons clatter up. Never changes game
## state. Sounds come from SoundBank (a recording when there is one, else made in code);
## volumes and the per-play pitch and volume jitter are in data/audio.json.

const CONFIG := "res://modules/audio/data/audio.json"
## Quiet enough to count as off for a looping player that keeps running.
const SILENT_DB := -60.0
## A pitch of 0 stops a player; bad jitter data never gets that low.
const MIN_PITCH := 0.05
## The rain has a bus of its own, so a roof overhead can muffle it alone.
const RAIN_BUS := &"Rain"

## Off on a headless server; tests switch it on.
var enabled := DisplayServer.get_name() != "headless"
var config: Dictionary = {}

var _voices: Array[Node] = []
var _strides: Dictionary = {}
var _local: Node3D
var _last_health := -1.0
var _was_reloading := false
var _last_items := -1
## 1 by day, 0 at night, in between at dawn and dusk; from the day and night cycle, full
## day when there is none.
var _daylight := 1.0
var _crickets: AudioStreamPlayer
var _next_bird := 0.0
var _rain: AudioStreamPlayer
var _wind: AudioStreamPlayer
var _muffler: AudioEffectLowPassFilter
## How hard it rains and how open the sky is overhead, both 0 to 1 (`weather.changed`).
var _raining := 0.0
var _open := 1.0
## How much of a storm there is, 0 to 1, the thunder on its way: {wait, way, distance},
## and what is rolling now: {voice, way}.
var _storm := 0.0
var _thunder: Array[Dictionary] = []
var _rolling: Array[Dictionary] = []
var _heard_open := 1.0


func _ready() -> void:
	if not enabled:
		return
	var data: Variant = Data.load_json(CONFIG)
	config = data if data is Dictionary else {}
	_check_jitter()
	SoundBank.find_recordings()
	EventBus.subscribe(&"weapon.fired", _on_fired)
	EventBus.subscribe(&"weapon.landed", _on_landed)
	EventBus.subscribe(&"explosion", _on_explosion)
	EventBus.subscribe(&"drone.diving", _on_drone_diving)
	EventBus.subscribe(&"drone.spawned", _on_drone_spawned)
	EventBus.subscribe(&"drone.mood", _on_drone_mood)
	EventBus.subscribe(&"player.spawned", _on_player_spawned)
	EventBus.subscribe(&"inventory.changed", _on_inventory_changed)
	EventBus.subscribe(&"daytime.hour", _on_hour)
	EventBus.subscribe(&"weather.changed", _on_weather)
	EventBus.subscribe(&"weather.lightning", _on_lightning)
	EventBus.subscribe(&"missions.surface_hit", _on_surface_hit)
	EventBus.subscribe(&"weapons.rocket_launched", _on_rocket_launched)
	EventBus.subscribe(&"missions.surface_broke", _on_surface_broke)
	EventBus.subscribe(&"missions.surface_landed", _on_surface_landed)
	EventBus.subscribe(&"city.part_landed", _on_surface_landed)
	EventBus.subscribe(&"city.building_strains", _on_building_strains)
	EventBus.subscribe(&"suppression.near_miss", _on_near_miss)
	EventBus.subscribe(&"street_life.flew", _on_flock_flew)
	var wind := AudioStreamPlayer.new()
	wind.name = "Wind"
	wind.stream = SoundBank.get_sound("wind")
	wind.volume_db = _volume("wind")
	wind.autoplay = true
	add_child(wind)
	_wind = wind
	# Made now, as making seconds of thunder mid-game would stutter.
	SoundBank.get_sound("thunder_near")
	SoundBank.get_sound("thunder_far")
	_crickets = AudioStreamPlayer.new()
	_crickets.name = "Crickets"
	_crickets.stream = SoundBank.get_sound("crickets")
	_crickets.volume_db = SILENT_DB
	_crickets.autoplay = true
	add_child(_crickets)
	_add_rain()
	_next_bird = _bird_wait()


func _exit_tree() -> void:
	if not enabled:
		return
	EventBus.unsubscribe(&"weapon.fired", _on_fired)
	EventBus.unsubscribe(&"weapon.landed", _on_landed)
	EventBus.unsubscribe(&"explosion", _on_explosion)
	EventBus.unsubscribe(&"drone.diving", _on_drone_diving)
	EventBus.unsubscribe(&"drone.spawned", _on_drone_spawned)
	EventBus.unsubscribe(&"drone.mood", _on_drone_mood)
	EventBus.unsubscribe(&"player.spawned", _on_player_spawned)
	EventBus.unsubscribe(&"inventory.changed", _on_inventory_changed)
	EventBus.unsubscribe(&"daytime.hour", _on_hour)
	EventBus.unsubscribe(&"weather.changed", _on_weather)
	EventBus.unsubscribe(&"weather.lightning", _on_lightning)
	EventBus.unsubscribe(&"missions.surface_hit", _on_surface_hit)
	EventBus.unsubscribe(&"weapons.rocket_launched", _on_rocket_launched)
	EventBus.unsubscribe(&"missions.surface_broke", _on_surface_broke)
	EventBus.unsubscribe(&"missions.surface_landed", _on_surface_landed)
	EventBus.unsubscribe(&"city.part_landed", _on_surface_landed)
	EventBus.unsubscribe(&"city.building_strains", _on_building_strains)
	EventBus.unsubscribe(&"suppression.near_miss", _on_near_miss)
	EventBus.unsubscribe(&"street_life.flew", _on_flock_flew)


## A flock of pigeons clatters up from where it sat.
func _on_flock_flew(p: Dictionary) -> void:
	play_at("flutter", (p["from"] as Dictionary)["from"], float(config.get("flutter_range", 95.0)))


## Which shot sound a weapon makes: a suppressor on its build quiets it, a gun whose bolt
## is worked by hand (`cycle_seconds` above 0) is the heavy bolt-action crack, another
## semi-auto gun is a pistol. Reads the weapon by duck typing so this module needs no other.
static func shot_sound(weapon: Object) -> String:
	if weapon == null:
		return "rifle"
	var build: Variant = weapon.get_meta(&"build", {}) if weapon.has_meta(&"build") else {}
	if build is Dictionary:
		for slot: Variant in build:
			if "supp" in str((build as Dictionary)[slot]):
				return "suppressed"
	if cycle_of(weapon) > 0.0:
		return "bolt_rifle"
	if weapon.get(&"semi_auto") == true:
		return "pistol"
	return "rifle"


## Seconds the weapon's bolt takes to work by hand after a shot, 0 if it loads itself.
static func cycle_of(weapon: Object) -> float:
	if weapon == null:
		return 0.0
	var cycle: Variant = weapon.get(&"cycle_seconds")
	return float(cycle) if cycle is float else 0.0


func _on_fired(p: Dictionary) -> void:
	var from: Vector3 = p.get("from", Vector3.ZERO)
	play_at(shot_sound(p.get("weapon")), from, float(config.get("shot_range", 300.0)))
	var cycle := cycle_of(p.get("weapon"))
	# The last round leaves nothing to chamber: the reload does it.
	if cycle > 0.0 and bool(p.get("cycles", false)):
		_play_bolt(from, cycle)


func _on_landed(p: Dictionary) -> void:
	var from: Vector3 = p.get("from", Vector3.ZERO)
	var to: Vector3 = p.get("to", from)
	# A round on armour rings where it hit, for the shooter and anyone near; through it, the
	# shooter hears the hit as well.
	var armour := int(p.get("armour", 0))
	if armour != 0:
		play_at("hit_metal", to, float(config.get("surface_hit_range", 60.0)))
	if float(p.get("damage", 0.0)) > 0.0 and p.get("holder") == _local:
		if armour != 1:
			play_flat("hit")
	elif p.get("target") == null and bool(p.get("struck", p.get("collider") != null)) and not _has_surface_sounds(p.get("collider")):
		play_at("impact", to, 60.0)


## The bolt being worked, from where the shot was fired: it starts as the handle lifts and
## its clacks are laid out for `bolt_cycle.reference_seconds`, played faster or slower to
## fit this gun's cycle.
func _play_bolt(at: Vector3, cycle: float) -> void:
	var cfg: Dictionary = config.get("bolt_cycle", {})
	var reference := float(cfg.get("reference_seconds", cycle))
	get_tree().create_timer(cycle * float(cfg.get("start_share", 0.0))).timeout.connect(func() -> void:
		play_at("bolt_cycle", at, float(cfg.get("range", 60.0)), reference / cycle))


## Something that sends its own surface sounds (a building): the plain impact stays quiet.
static func _has_surface_sounds(collider: Variant) -> bool:
	return collider is Object and is_instance_valid(collider) and (collider as Object).has_meta(&"surface_sounds")


## The sound family of a voxel material (`surface_families` in the data), or "" for none.
func surface_family(material: String) -> String:
	return str((config.get("surface_families", {}) as Dictionary).get(material, ""))


func _on_surface_hit(p: Dictionary) -> void:
	var family := surface_family(str(p.get("material", "")))
	play_at("hit_" + family if not family.is_empty() else "impact", p.get("position", Vector3.ZERO), float(config.get("surface_hit_range", 60.0)))


## A batch of pieces of one material breaking: louder for more of them.
func _on_surface_broke(p: Dictionary) -> void:
	var family := surface_family(str(p.get("material", "")))
	if family.is_empty():
		return
	var voice := play_at("break_" + family, p.get("position", Vector3.ZERO), float(config.get("surface_break_range", 160.0)))
	if voice != null:
		voice.volume_db += minf(6.0, 2.0 * log(maxf(1.0, float(p.get("count", 1)))) / log(2.0))


func _on_surface_landed(p: Dictionary) -> void:
	play_at("collapse", p.get("position", Vector3.ZERO), float(config.get("surface_break_range", 160.0)) * 1.5)


## A house about to lose a part of itself.
func _on_building_strains(p: Dictionary) -> void:
	play_at("creak", p.get("position", Vector3.ZERO), float(config.get("surface_break_range", 160.0)))


## A rocket leaving its tube: a deep thump and a long whoosh.
func _on_rocket_launched(p: Dictionary) -> void:
	play_at("launch", p.get("from", Vector3.ZERO), float(config.get("shot_range", 300.0)))


## Your own near miss: the round's snap from where it passed, so you hear which side.
func _on_near_miss(p: Dictionary) -> void:
	play_at("crack", p.get("position", Vector3.ZERO), float(config.get("crack_range", 20.0)))


func _on_explosion(p: Dictionary) -> void:
	play_at("explosion", p.get("position", Vector3.ZERO), 400.0)


## The dive whine rides along with the drone, so it grows louder as it comes.
func _on_drone_diving(p: Dictionary) -> void:
	var drone := p.get("drone") as Node3D
	if drone == null:
		return
	var sound := play_at("dive", drone.global_position, 200.0)
	if sound != null:
		sound.reparent(drone)


## Every drone hums wherever it flies, so you hear one before you see it.
func _on_drone_spawned(p: Dictionary) -> void:
	var drone := p.get("drone") as Node3D
	if drone == null or drone.get_node_or_null("Hum") != null:
		return
	var hum := AudioStreamPlayer3D.new()
	hum.name = "Hum"
	hum.stream = SoundBank.get_sound("rotor")
	hum.volume_db = _volume("rotor")
	hum.max_distance = float(config.get("rotor_range", 140.0))
	hum.unit_size = 6.0
	hum.autoplay = true
	drone.add_child(hum)


## Angry drones whine higher and louder.
func _on_drone_mood(p: Dictionary) -> void:
	var drone := p.get("drone") as Node3D
	var hum := drone.get_node_or_null("Hum") as AudioStreamPlayer3D if drone != null else null
	if hum == null:
		return
	var angry := bool(p.get("angry", false))
	hum.pitch_scale = float(config.get("rotor_angry_pitch", 1.3)) if angry else 1.0
	hum.volume_db = _volume("rotor") + (float(config.get("rotor_angry_db", 5.0)) if angry else 0.0)


func _on_player_spawned(p: Dictionary) -> void:
	if p.get("local", false):
		_local = p.get("player")


func _on_inventory_changed(_p: Dictionary) -> void:
	var inv := get_tree().get_first_node_in_group(&"inventory_api")
	if inv == null or _local == null:
		return
	var grid: Object = inv.call(&"grid_of", int(_local.get_meta(&"peer_id", 1)))
	if grid == null:
		return
	var count: int = (grid.call(&"all_items") as Array).size()
	# More items than before: something was picked up or searched out of a crate.
	if _last_items >= 0 and count > _last_items:
		play_flat("pickup")
	_last_items = count


func _process(delta: float) -> void:
	var prof := Prof.start()
	_process_tick(delta)
	Prof.stop(&"audio/module:frame", prof)


func _process_tick(delta: float) -> void:
	if not enabled:
		return
	_footsteps(delta)
	_own_player()
	_ambience(delta)


func _on_hour(p: Dictionary) -> void:
	_daylight = clampf(float(p.get("daylight", 1.0)), 0.0, 1.0)


func _add_rain() -> void:
	var bus := AudioServer.get_bus_index(RAIN_BUS)
	if bus < 0:
		AudioServer.add_bus()
		bus = AudioServer.bus_count - 1
		AudioServer.set_bus_name(bus, RAIN_BUS)
		AudioServer.add_bus_effect(bus, AudioEffectLowPassFilter.new())
	_muffler = AudioServer.get_bus_effect(bus, 0) as AudioEffectLowPassFilter
	_rain = AudioStreamPlayer.new()
	_rain.name = "Rain"
	_rain.stream = SoundBank.get_sound("rain")
	_rain.volume_db = SILENT_DB
	_rain.bus = RAIN_BUS
	add_child(_rain)


func _on_weather(p: Dictionary) -> void:
	_raining = clampf(float(p.get("rain", 0.0)), 0.0, 1.0)
	_open = clampf(float(p.get("open", 1.0)), 0.0, 1.0)
	_storm = clampf(float(p.get("storm", 0.0)), 0.0, 1.0)


## Thunder comes after the flash, later the farther off it was.
func _on_lightning(p: Dictionary) -> void:
	var listener := _listener()
	var distance := float(p.get("distance", 0.0))
	var speed := float((config.get("thunder", {}) as Dictionary).get("speed", 343.0))
	var way := Vector3.FORWARD
	if listener != null:
		var at: Vector3 = p.get("position", Vector3.ZERO)
		way = Vector3(at.x - listener.global_position.x, 0.0, at.z - listener.global_position.z).normalized()
	_thunder.append({"wait": distance / maxf(speed, 1.0), "way": way, "distance": distance})


## A crack and a roll when it was near, only the roll when far; from its side of the sky, and
## through the rain's bus, so a roof dulls it too.
func _hear_thunder(delta: float) -> void:
	var ear := _listener()
	var here := ear.global_position if ear != null else Vector3.ZERO
	# It stays on its side of the sky however far you drive while it rolls.
	_rolling.assign(_rolling.filter(func(r: Dictionary) -> bool: return is_instance_valid(r["voice"])))
	for roll: Dictionary in _rolling:
		(roll["voice"] as AudioStreamPlayer3D).global_position = here + (roll["way"] as Vector3) * 5.0
	for i in range(_thunder.size() - 1, -1, -1):
		var clap: Dictionary = _thunder[i]
		clap["wait"] = float(clap["wait"]) - delta
		if float(clap["wait"]) > 0.0:
			continue
		_thunder.remove_at(i)
		var cfg := config.get("thunder", {}) as Dictionary
		var distance := float(clap["distance"])
		var voice := play_at("thunder_near" if distance < float(cfg.get("near", 700.0)) else "thunder_far", here + (clap["way"] as Vector3) * 5.0, 0.0)
		if voice != null:
			voice.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
			voice.bus = RAIN_BUS
			_rolling.append({"voice": voice, "way": clap["way"]})
			voice.volume_db += float(cfg.get("far_db", -14.0)) * clampf(distance / maxf(float(cfg.get("farthest", 2600.0)), 1.0), 0.0, 1.0)
			voice.volume_db += lerpf(float((config.get("rain", {}) as Dictionary).get("indoor_db", -9.0)) * 0.5, 0.0, _heard_open)


## Louder the harder it rains; under a roof quieter and dull.
func _hear_rain(delta: float) -> void:
	var cfg := config.get("rain", {}) as Dictionary
	_heard_open = move_toward(_heard_open, _open, delta / maxf(float(cfg.get("roof_seconds", 0.6)), 0.01))
	if _raining <= 0.0:
		_rain.stop()
		return
	if not _rain.playing:
		_rain.play()
	_rain.volume_db = maxf(SILENT_DB, _volume("rain") + linear_to_db(maxf(_raining, 0.001)) * 0.7 + lerpf(float(cfg.get("indoor_db", -9.0)), 0.0, _heard_open))
	_muffler.cutoff_hz = lerpf(float(cfg.get("indoor_hz", 700.0)), float(cfg.get("outdoor_hz", 16000.0)), _heard_open * _heard_open)


## Birds by day, crickets at night, under the wind. A bird sings now and then somewhere
## around you, a different song and pitch each time; fewer as the light goes.
func _ambience(delta: float) -> void:
	var cricket_db := _volume("crickets") + linear_to_db(maxf(1.0 - _daylight, 0.001))
	# Nothing sings in the rain.
	_crickets.volume_db = maxf(cricket_db + linear_to_db(maxf(1.0 - _raining * 2.0, 0.001)), SILENT_DB)
	_hear_rain(delta)
	_hear_thunder(delta)
	_wind.volume_db = _volume("wind") + float(config.get("storm_wind_db", 0.0)) * _storm
	_next_bird -= delta
	if _next_bird > 0.0:
		return
	_next_bird = _bird_wait()
	var listener := _listener()
	if listener == null or randf() > _daylight or _raining > 0.1:
		return
	var birds := config.get("birds", {}) as Dictionary
	var angle := randf() * TAU
	var distance := randf_range(float(birds.get("distance_min", 12.0)), float(birds.get("distance_max", 45.0)))
	var at := listener.global_position + Vector3(cos(angle) * distance, randf_range(3.0, 10.0), sin(angle) * distance)
	var song := "bird%d" % randi_range(0, SoundBank.BIRD_VARIANTS - 1)
	play_at(song, at, distance * 3.0)


func _bird_wait() -> float:
	var birds := config.get("birds", {}) as Dictionary
	return randf_range(float(birds.get("min_seconds", 2.0)), float(birds.get("max_seconds", 7.0)))


## Where you hear from: the current camera.
func _listener() -> Node3D:
	return get_viewport().get_camera_3d()


## Everyone walking makes steps, a footfall every `step_length` metres on the ground.
func _footsteps(delta: float) -> void:
	var step := float(config.get("step_length", 2.0))
	for group: StringName in [&"players", &"enemies"]:
		for node: Node in get_tree().get_nodes_in_group(group):
			var body := node as CharacterBody3D
			if body == null or body.get_meta(&"dead", false) or not body.is_visible_in_tree():
				continue
			var flat := Vector2(body.velocity.x, body.velocity.z).length()
			if flat < 1.0 or absf(body.velocity.y) > 2.0:
				continue
			var walked := float(_strides.get(body, 0.0)) + flat * delta
			if walked >= step:
				walked -= step
				play_at("footstep", body.global_position, float(config.get("footstep_range", 28.0)))
			_strides[body] = walked


## Your own player: a thump when hurt, clicks when a reload starts.
func _own_player() -> void:
	if _local == null or not is_instance_valid(_local):
		return
	var health := _local.get_node_or_null("Health")
	if health != null:
		var now := float(health.get(&"health"))
		if _last_health >= 0.0 and now < _last_health - 0.5:
			play_flat("hurt")
		_last_health = now
	var reloading := false
	for w: Node in get_tree().get_nodes_in_group(&"held_weapons"):
		if w.get(&"holder") == _local and w.get(&"active") != false and w.has_method(&"is_reloading"):
			reloading = bool(w.call(&"is_reloading"))
	if reloading and not _was_reloading:
		play_flat("reload")
	_was_reloading = reloading


## A sound at a place in the world, fading with distance. `pitch` is on top of the jitter.
func play_at(sound: String, at: Vector3, max_distance: float, pitch: float = 1.0) -> AudioStreamPlayer3D:
	var stream := SoundBank.get_sound(sound)
	if stream == null or not _room():
		return null
	var player := AudioStreamPlayer3D.new()
	var shake := jitter(sound)
	player.stream = stream
	player.set_meta(&"sound", sound)
	player.volume_db = _volume(sound) + shake.y
	player.max_distance = max_distance
	player.unit_size = 6.0
	player.pitch_scale = pitch * shake.x
	player.finished.connect(player.queue_free)
	add_child(player)
	player.global_position = at
	player.play()
	_voices.append(player)
	return player


## A sound with no place: feedback for this player only.
func play_flat(sound: String) -> AudioStreamPlayer:
	var stream := SoundBank.get_sound(sound)
	if stream == null or not _room():
		return null
	var player := AudioStreamPlayer.new()
	var shake := jitter(sound)
	player.stream = stream
	player.set_meta(&"sound", sound)
	player.volume_db = _volume(sound) + shake.y
	player.pitch_scale = shake.x
	player.finished.connect(player.queue_free)
	add_child(player)
	player.play()
	_voices.append(player)
	return player


## Too many sounds at once (a firefight) and the oldest give way.
func _room() -> bool:
	# Freed voices are no longer Nodes, so the lambda takes a Variant, and filter() returns
	# an untyped Array that has to go back in through assign().
	_voices.assign(_voices.filter(func(v: Variant) -> bool: return is_instance_valid(v) and not (v as Node).is_queued_for_deletion()))
	while _voices.size() >= int(config.get("max_voices", 48)):
		var oldest: Node = _voices.pop_front()
		oldest.queue_free()
	return true


func _volume(sound: String) -> float:
	return float(setting_for(config.get("volume_db", {}), sound, 0.0))


## One play's variation so a sound (above all a single recorded take) doesn't repeat
## exactly: x is the pitch factor, y the volume change in dB, each rolled within `jitter`
## in the data for this sound, falling back field by field to `jitter.default`.
func jitter(sound: String) -> Vector2:
	var table: Dictionary = config.get("jitter", {})
	var raw_default: Variant = table.get("default", {})
	var fallback: Dictionary = raw_default if raw_default is Dictionary else {}
	var own: Variant = setting_for(table, sound, fallback)
	var spec: Dictionary = own if own is Dictionary else fallback
	var pitch := _range(spec.get("pitch", fallback.get("pitch")), 1.0)
	var db := _range(spec.get("volume_db", fallback.get("volume_db")), 0.0)
	return Vector2(maxf(randf_range(pitch.x, pitch.y), MIN_PITCH), randf_range(db.x, db.y))


## `sound`'s entry in a per-sound table: its own key, else its family without the variant
## number ("bird2" reads "bird"), else the longest key ending in "*" that it starts with
## ("hit_*" covers every "hit_<family>"), else `fallback`.
static func setting_for(table: Dictionary, sound: String, fallback: Variant) -> Variant:
	if table.has(sound):
		return table[sound]
	var family := sound.rstrip("0123456789")
	if family != sound and table.has(family):
		return table[family]
	var best := ""
	for key: Variant in table:
		var k := str(key)
		if k.ends_with("*") and sound.begins_with(k.trim_suffix("*")) and k.length() > best.length():
			best = k
	return table[best] if not best.is_empty() else fallback


## A `[min, max]` pair from the data, or no variation around `neutral` when it isn't one
## (`_check_jitter` has said so).
static func _range(value: Variant, neutral: float) -> Vector2:
	return Vector2(float(value[0]), float(value[1])) if _is_range(value) else Vector2(neutral, neutral)


static func _is_range(value: Variant) -> bool:
	return value is Array and (value as Array).size() == 2 and (value as Array).all(func(v: Variant) -> bool: return v is float or v is int) and float(value[0]) <= float(value[1])


## Bad jitter fails loudly once at start, naming the entry, instead of on every play.
func _check_jitter() -> void:
	var table: Variant = config.get("jitter", {})
	if not table is Dictionary:
		Log.error(&"audio", "%s: 'jitter' must be an object" % CONFIG)
		config["jitter"] = {}
		return
	for key: Variant in table:
		var spec: Variant = table[key]
		if not spec is Dictionary:
			Log.error(&"audio", "%s: jitter '%s' must be an object with 'pitch' and 'volume_db'" % [CONFIG, key])
			# Played unvaried from here on, rather than failing on every play.
			(table as Dictionary)[key] = {}
			continue
		for field: String in ["pitch", "volume_db"]:
			if (spec as Dictionary).has(field) and not _is_range(spec[field]):
				Log.error(&"audio", "%s: jitter '%s' field '%s' must be [min, max], got %s" % [CONFIG, key, field, spec[field]])
		if (spec as Dictionary).has("pitch") and _is_range(spec["pitch"]) and float(spec["pitch"][0]) <= 0.0:
			Log.error(&"audio", "%s: jitter '%s' pitch must stay above 0" % [CONFIG, key])
