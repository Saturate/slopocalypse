extends GdUnitTestSuite
## Every sound exists and is audible; events turn into sounds in the right place.

const MODULE := "res://modules/audio/audio_module.gd"


func test_every_sound_is_synthesised() -> void:
	for sound in ["rifle", "pistol", "bolt_rifle", "bolt_cycle", "suppressed", "impact", "hit", "explosion", "footstep", "reload", "pickup", "hurt", "crack", "wind", "crickets", "rain", "bird0", "bird1", "bird2", "bird3"]:
		var wav := SoundBank.generated(sound)
		assert_object(wav).override_failure_message(sound).is_not_null()
		assert_float(wav.get_length()).override_failure_message(sound).is_greater(0.02)
		# Not silence: some sample is loud.
		var loud := 0
		for i in range(0, wav.data.size(), 2 * 64):
			loud = maxi(loud, absi(wav.data.decode_s16(i)))
		assert_int(loud).override_failure_message(sound).is_greater(2000)
	for family in SoundBank.SURFACE_FAMILIES:
		for sound in ["hit_" + family, "break_" + family]:
			var wav := SoundBank.generated(sound)
			assert_object(wav).override_failure_message(sound).is_not_null()
			var loud := 0
			for i in range(0, wav.data.size(), 2 * 16):
				loud = maxi(loud, absi(wav.data.decode_s16(i)))
			assert_int(loud).override_failure_message(sound).is_greater(2000)
	assert_object(SoundBank.generated("collapse")).is_not_null()
	assert_int(SoundBank.generated("wind").loop_mode).is_equal(AudioStreamWAV.LOOP_FORWARD)
	assert_int(SoundBank.generated("crickets").loop_mode).is_equal(AudioStreamWAV.LOOP_FORWARD)


func test_wind_is_long() -> void:
	var wind := SoundBank.generated("wind")
	# Long enough that the loop is not heard repeating.
	assert_float(wind.get_length()).is_greater(15.0)


func test_bird_songs_differ() -> void:
	var lengths := {}
	for v in SoundBank.BIRD_VARIANTS:
		lengths[snappedf(SoundBank.generated("bird%d" % v).get_length(), 0.01)] = true
	assert_int(lengths.size()).is_equal(SoundBank.BIRD_VARIANTS)


func test_birds_sing_by_day_and_crickets_take_over_at_night() -> void:
	var module: Node = (load(MODULE) as GDScript).new()
	module.set(&"enabled", true)
	add_child(auto_free(module))
	var camera: Camera3D = auto_free(Camera3D.new())
	add_child(camera)
	camera.make_current()
	var crickets := module.get_node("Crickets") as AudioStreamPlayer
	EventBus.publish(&"daytime.hour", {"daylight": 1.0})
	module.set(&"_next_bird", 0.0)
	module.call(&"_ambience", 0.016)
	assert_float(crickets.volume_db).is_less_equal(module.get(&"SILENT_DB") + 0.01)
	var day_voices := _voices(module)
	assert_int(day_voices).is_greater(0)
	EventBus.publish(&"daytime.hour", {"daylight": 0.0})
	for n in 20:
		module.set(&"_next_bird", 0.0)
		module.call(&"_ambience", 0.016)
	assert_int(_voices(module)).is_equal(day_voices)
	assert_float(crickets.volume_db).is_greater(-40.0)


func _voices(module: Node) -> int:
	return module.get_children().filter(func(n: Node) -> bool: return n is AudioStreamPlayer3D).size()


func test_a_suppressor_quiets_and_a_semi_auto_is_a_pistol() -> void:
	var gun: Node = auto_free(Node.new())
	assert_str((load(MODULE) as GDScript).call(&"shot_sound", gun)).is_equal("rifle")
	gun.set_meta(&"build", {"muzzle": "muz_supp"})
	assert_str((load(MODULE) as GDScript).call(&"shot_sound", gun)).is_equal("suppressed")


func test_a_bolt_action_cracks_and_then_its_bolt_is_worked() -> void:
	var gun: Node = auto_free(BoltGun.new())
	assert_str((load(MODULE) as GDScript).call(&"shot_sound", gun)).is_equal("bolt_rifle")
	var module: Node = (load(MODULE) as GDScript).new()
	module.set(&"enabled", true)
	add_child(auto_free(module))
	EventBus.publish(&"weapon.fired", {"from": Vector3(1, 1, 1), "to": Vector3(1, 1, -50), "damage": 0.0, "weapon": gun, "cycles": true})
	var crack := _players_of(module).filter(func(n: Node) -> bool: return n.get_meta(&"sound") == "bolt_rifle")
	assert_int(crack.size()).is_equal(1)
	# The bolt is heard once the handle starts to lift, after the shot.
	await get_tree().create_timer(gun.cycle_seconds * 0.5).timeout
	var bolt := _players_of(module).filter(func(n: Node) -> bool: return n.get_meta(&"sound") == "bolt_cycle")
	assert_int(bolt.size()).is_equal(1)


func test_no_bolt_after_the_last_round() -> void:
	var gun: Node = auto_free(BoltGun.new())
	var module: Node = (load(MODULE) as GDScript).new()
	module.set(&"enabled", true)
	add_child(auto_free(module))
	EventBus.publish(&"weapon.fired", {"from": Vector3(1, 1, 1), "to": Vector3(1, 1, -50), "damage": 0.0, "weapon": gun, "cycles": false})
	await get_tree().create_timer(gun.cycle_seconds * 0.5).timeout
	var bolt := _players_of(module).filter(func(n: Node) -> bool: return n.get_meta(&"sound") == "bolt_cycle")
	assert_int(bolt.size()).is_equal(0)


## A gun whose bolt is worked by hand, as the audio module sees one (by its properties).
class BoltGun:
	extends Node
	var cycle_seconds := 0.6
	var semi_auto := true


func test_a_shot_plays_where_it_was_fired() -> void:
	var module: Node = (load(MODULE) as GDScript).new()
	module.set(&"enabled", true)
	add_child(auto_free(module))
	EventBus.publish(&"weapon.fired", {"from": Vector3(5, 1, 2), "to": Vector3(5, 1, -50), "damage": 0.0})
	var players := module.get_children().filter(func(n: Node) -> bool: return n is AudioStreamPlayer3D)
	assert_int(players.size()).is_greater(0)
	assert_vector((players[0] as Node3D).global_position).is_equal(Vector3(5, 1, 2))


func _surface_module() -> Node:
	var module: Node = (load(MODULE) as GDScript).new()
	module.set(&"enabled", true)
	add_child(auto_free(module))
	return module


func _players_of(module: Node) -> Array:
	return module.get_children().filter(func(n: Node) -> bool: return n is AudioStreamPlayer3D)


## Which sounds the module's voices play, by id: the same whether a sound is recorded or made.
func _sounds_of(module: Node) -> Array:
	return _players_of(module).map(func(v: Node) -> String: return str(v.get_meta(&"sound", "")))


func test_every_breakable_material_has_a_sound_family() -> void:
	var module := _surface_module()
	# Read by path: the audio module needs no other module, and without the voxel kit there
	# is nothing to check.
	const MATERIALS := "res://modules/voxkit/data/materials.json"
	if not FileAccess.file_exists(MATERIALS):
		return
	for m: Dictionary in (JSON.parse_string(FileAccess.get_file_as_string(MATERIALS)) as Dictionary)["materials"]:
		var family := str(module.call(&"surface_family", str(m["name"])))
		if str(m["name"]) == "default":
			continue
		assert_bool(family in SoundBank.SURFACE_FAMILIES).override_failure_message("no sound family for %s" % m["name"]).is_true()


func test_a_surface_hit_plays_its_materials_sound_where_it_hit() -> void:
	var module := _surface_module()
	EventBus.publish(&"missions.surface_hit", {"position": Vector3(3, 1, -9), "material": "sheet_metal", "count": 1})
	var voices := _players_of(module)
	assert_int(voices.size()).is_equal(1)
	assert_str(str(voices[0].get_meta(&"sound"))).is_equal("hit_metal")
	assert_vector((voices[0] as Node3D).global_position).is_equal(Vector3(3, 1, -9))


func test_breaking_glass_and_a_landing_each_make_their_sound() -> void:
	var module := _surface_module()
	EventBus.publish(&"missions.surface_broke", {"position": Vector3.ZERO, "material": "tempered_glass", "count": 4})
	EventBus.publish(&"missions.surface_landed", {"position": Vector3.ZERO, "material": "", "count": 2})
	var sounds := _sounds_of(module)
	assert_bool(sounds.has("break_glass_small")).is_true()
	assert_bool(sounds.has("collapse")).is_true()


func test_a_shot_into_something_with_its_own_surface_sounds_makes_no_plain_impact() -> void:
	var module := _surface_module()
	var wall: Node = auto_free(Node.new())
	wall.set_meta(&"surface_sounds", true)
	EventBus.publish(&"weapon.landed", {"from": Vector3(0, 1, 0), "to": Vector3(0, 1, -10), "damage": 0.0, "collider": wall})
	assert_bool(_sounds_of(module).has("impact")).is_false()


func test_a_round_passing_close_cracks_where_it_passed() -> void:
	var module := _surface_module()
	EventBus.publish(&"suppression.near_miss", {"position": Vector3(1, 1.3, 0), "level": 0.4})
	var voices := _players_of(module).filter(func(n: Node) -> bool: return n.get_meta(&"sound") == "crack")
	assert_int(voices.size()).is_equal(1)
	assert_vector((voices[0] as Node3D).global_position).is_equal(Vector3(1, 1.3, 0))


func test_rain_plays_only_while_it_rains_and_a_roof_muffles_it() -> void:
	var module: Node = (load(MODULE) as GDScript).new()
	module.set(&"enabled", true)
	add_child(auto_free(module))
	var rain := module.get_node("Rain") as AudioStreamPlayer
	module.call(&"_ambience", 0.1)
	assert_bool(rain.playing).is_false()
	EventBus.publish(&"weather.changed", {"rain": 1.0, "open": 1.0})
	module.call(&"_ambience", 5.0)
	var outside := rain.volume_db
	var muffler: AudioEffectLowPassFilter = module.get(&"_muffler")
	var bright := muffler.cutoff_hz
	assert_bool(rain.playing).is_true()
	EventBus.publish(&"weather.changed", {"rain": 1.0, "open": 0.0})
	module.call(&"_ambience", 5.0)
	assert_float(rain.volume_db).is_less(outside - 5.0)
	assert_float(muffler.cutoff_hz).is_less(bright / 4.0)
	EventBus.publish(&"weather.changed", {"rain": 0.0, "open": 1.0})
	module.call(&"_ambience", 0.1)
	assert_bool(rain.playing).is_false()


func test_thunder_comes_later_and_duller_from_farther_off() -> void:
	var module: Node = (load(MODULE) as GDScript).new()
	module.set(&"enabled", true)
	add_child(auto_free(module))
	var playing := func() -> Array: return module.get_children().filter(func(n: Node) -> bool: return str(n.get_meta(&"sound", "")).begins_with("thunder")).map(func(n: Node) -> String: return n.get_meta(&"sound"))
	EventBus.publish(&"weather.lightning", {"position": Vector3(343.0, 0.0, 0.0), "distance": 343.0})
	EventBus.publish(&"weather.lightning", {"position": Vector3(2058.0, 0.0, 0.0), "distance": 2058.0})
	module.call(&"_ambience", 0.9)
	assert_array(playing.call()).is_empty()
	module.call(&"_ambience", 0.2)
	assert_array(playing.call()).is_equal(["thunder_near"])
	module.call(&"_ambience", 4.8)
	assert_array(playing.call()).is_equal(["thunder_near"])
	module.call(&"_ambience", 0.2)
	assert_array(playing.call()).contains(["thunder_far"])


func test_thunder_stays_on_its_side_as_you_move() -> void:
	var module: Node = (load(MODULE) as GDScript).new()
	module.set(&"enabled", true)
	add_child(auto_free(module))
	var camera: Camera3D = auto_free(Camera3D.new())
	add_child(camera)
	camera.current = true
	EventBus.publish(&"weather.lightning", {"position": Vector3(400.0, 0.0, 0.0), "distance": 1.0})
	module.call(&"_ambience", 0.1)
	camera.global_position = Vector3(50.0, 0.0, 0.0)
	module.call(&"_ambience", 0.1)
	var voice: Node3D = module.get_children().filter(func(n: Node) -> bool: return str(n.get_meta(&"sound", "")).begins_with("thunder"))[0]
	assert_float(voice.global_position.x).is_greater(50.0)
