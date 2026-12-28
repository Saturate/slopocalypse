extends GdUnitTestSuite
## Lighting looks (#624): picked by name, built on each other, and undone cleanly.


func _parts() -> Array:
	var sun: DirectionalLight3D = auto_free(DirectionalLight3D.new())
	var env := Environment.new()
	env.sky = Sky.new()
	env.sky.sky_material = ProceduralSkyMaterial.new()
	return [sun, env]


func test_every_look_in_the_data_only_names_properties_that_exist() -> void:
	var parts := _parts()
	var env: Environment = parts[1]
	var targets := {"environment": env, "sun": parts[0], "sky": env.sky.sky_material}
	assert_array(LightLook.names()).is_not_empty()
	for id in LightLook.names():
		var look := LightLook.named(id)
		for part: String in targets:
			for property: String in look.values.get(part, {}):
				assert_bool(property in (targets[part] as Object)).override_failure_message("%s: %s has no %s" % [id, part, property]).is_true()


func test_every_hour_a_look_names_is_one_of_the_days_keys() -> void:
	var hours: Array = DayClock.from_data().config["keys"].map(func(key: Dictionary) -> String: return str(key["hour"]))
	for id in LightLook.names():
		for hour: String in LightLook.named(id).values.get("keys", {}):
			assert_array(hours).override_failure_message("%s names hour %s" % [id, hour]).contains([hour])


func test_the_switch_picks_a_look_and_an_unknown_one_falls_back() -> void:
	assert_str(LightLook.chosen(PackedStringArray(["--look=night"])).name).is_equal("night")
	var fallback := LightLook.chosen(PackedStringArray()).name
	Log.begin_capture()
	var unknown := LightLook.chosen(PackedStringArray(["--look=nope"]))
	var entries := Log.end_capture()
	assert_str(unknown.name).is_equal(fallback)
	assert_str(LogCapture.text(entries)).contains("nope")


func test_a_look_keeps_what_it_extends() -> void:
	var clean := LightLook.named("clean")
	assert_float(float((clean.values["environment"] as Dictionary)["tonemap_mode"])).is_equal(float(Environment.TONE_MAPPER_AGX))
	assert_bool((clean.values["keys"] as Dictionary).has("13.0")).is_true()


func test_the_night_look_dims_the_night_and_leaves_noon_alone() -> void:
	var clock := DayClock.from_data()
	var look := LightLook.named("night")
	clock.set_hour(13.0)
	assert_float(float(look.at(clock)["light_energy"])).is_equal_approx(float(clock.look()["light_energy"]), 0.0001)
	clock.set_hour(23.0)
	assert_float(float(look.at(clock)["light_energy"])).is_less(float(clock.look()["light_energy"]))


func test_changing_looks_puts_the_worlds_own_values_back() -> void:
	var parts := _parts()
	var sun: DirectionalLight3D = parts[0]
	var env: Environment = parts[1]
	env.ssao_intensity = 2.0
	var lighting: DayLighting = auto_free(DayLighting.new())
	lighting.attach(sun, env)
	lighting.use(LightLook.named("clean"))
	assert_float(env.ssao_intensity).is_not_equal(2.0)
	assert_object(env.adjustment_color_correction).is_not_null()
	lighting.use(LightLook.named("current"))
	assert_float(env.ssao_intensity).is_equal(2.0)
	assert_object(env.adjustment_color_correction).is_null()


func test_every_part_a_look_changed_is_put_back() -> void:
	var parts := _parts()
	var sun: DirectionalLight3D = parts[0]
	var sky := (parts[1] as Environment).sky.sky_material as ProceduralSkyMaterial
	sky.sun_angle_max = 20.0
	sun.light_volumetric_fog_energy = 1.6
	var lighting: DayLighting = auto_free(DayLighting.new())
	lighting.attach(sun, parts[1])
	lighting.use(LightLook.named("clean"))
	assert_float(sky.sun_angle_max).is_not_equal(20.0)
	lighting.use(LightLook.named("current"))
	assert_float(sky.sun_angle_max).is_equal(20.0)
	assert_float(sun.light_volumetric_fog_energy).is_equal_approx(1.6, 0.0001)


func test_attaching_the_same_world_again_keeps_its_own_values() -> void:
	var parts := _parts()
	var env: Environment = parts[1]
	env.ssao_intensity = 2.0
	var lighting: DayLighting = auto_free(DayLighting.new())
	lighting.attach(parts[0], env)
	lighting.use(LightLook.named("clean"))
	lighting.attach(parts[0], env)
	lighting.use(LightLook.named("current"))
	assert_float(env.ssao_intensity).is_equal(2.0)


func test_a_looks_own_values_win_over_the_ones_it_extends() -> void:
	var own := float((LightLook.named("clean").values["night"] as Dictionary)["ambient"])
	var base := float((LightLook.named("night").values["night"] as Dictionary)["ambient"])
	assert_float(own).is_not_equal(base)
	assert_float(own).is_equal(0.75)
