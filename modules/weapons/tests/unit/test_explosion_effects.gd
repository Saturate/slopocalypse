extends GdUnitTestSuite
## Explosion bursts run whether or not anyone is looking (#196): GPU particles pause off
## screen, so a blast behind you would start from nothing when you turned round.


func _bursts(parent: Node) -> Array[Node]:
	var out: Array[Node] = []
	for child in parent.get_children():
		if child is CPUParticles3D or child is GPUParticles3D:
			out.append(child)
	return out


func test_an_explosion_bursts_with_particles_that_run_off_screen() -> void:
	var effects: ExplosionEffects = auto_free(ExplosionEffects.new())
	add_child(effects)
	var root := get_tree().current_scene if get_tree().current_scene != null else get_tree().root
	var before := _bursts(root)
	EventBus.publish(&"explosion", {"position": Vector3(0, 0, 500), "radius": 2.0})
	var added := _bursts(root).filter(func(n: Node) -> bool: return not before.has(n))
	assert_int(added.size()).is_greater(0)
	for burst: Node in added:
		assert_bool(burst is CPUParticles3D).is_true()
		assert_bool((burst as CPUParticles3D).emitting).is_true()
		burst.queue_free()


func _fire() -> Dictionary:
	return ExplosionEffects.read_config(ExplosionEffects.CONFIG)["fire"]


func test_a_blast_lights_its_surroundings_for_a_while_then_is_gone() -> void:
	var effects: ExplosionEffects = auto_free(ExplosionEffects.new())
	add_child(effects)
	var root := get_tree().current_scene if get_tree().current_scene != null else get_tree().root
	var before := root.get_children()
	EventBus.publish(&"explosion", {"position": Vector3(0, 0, 500), "radius": 4.0})
	var fires := root.get_children().filter(func(n: Node) -> bool: return n is BlastFire and not before.has(n))
	assert_int(fires.size()).is_equal(1)
	var fire := fires[0] as BlastFire
	fire.set_process(false)
	var light := fire.get_node("Light") as OmniLight3D
	var config := _fire()
	var start := light.light_energy
	assert_float(start).is_equal(float(config["light_energy"]))
	assert_float(light.omni_range).is_equal(4.0 * float(config["light_reach"]))
	assert_int(fire.mesh.get_surface_count()).is_equal(1)
	var material := fire.material_override as ShaderMaterial
	fire._process(0.3)
	assert_float(material.get_shader_parameter(&"age")).is_equal_approx(0.3, 0.001)
	assert_float(material.get_shader_parameter(&"radius")).is_equal(4.0)
	assert_float(light.light_energy).is_between(start * 0.05, start * 0.9)
	fire._process(float(config["light_seconds"]))
	assert_bool(light.visible).is_false()
	fire._process(float(config["ember_seconds"]))
	assert_bool(fire.is_queued_for_deletion()).is_true()
	for burst in _bursts(root):
		burst.queue_free()


func test_the_light_only_ever_fades() -> void:
	var before := INF
	for i in 80:
		var left := BlastFire.light_left(i * 0.01, 0.6)
		assert_float(left).is_less_equal(before)
		before = left
	assert_float(before).is_equal(0.0)


func test_data_that_would_break_a_blast_is_refused() -> void:
	var good: Dictionary = Data.load_json(ExplosionEffects.CONFIG)
	var path := "user://explosions_test.json"
	for spoil: Callable in [
		func(d: Dictionary) -> void: d["fire"]["light_seconds"] = 0.0,
		func(d: Dictionary) -> void: d["dust"]["pieces"] = 0.0,
		func(d: Dictionary) -> void: d["fire"]["light_reach"] = -1.0,
		func(d: Dictionary) -> void: d["fire"]["cubes"] = 100000.0,
		func(d: Dictionary) -> void: (d["fire"] as Dictionary).merge({"cubes": 0.5, "embers": 0.5}, true),
		func(d: Dictionary) -> void: d["debris"]["colour"] = [1.0],
		func(d: Dictionary) -> void: d["shake"].erase("reach"),
		func(d: Dictionary) -> void: d["wave"]["pieces"] = 0.0,
		func(d: Dictionary) -> void: (d["fire"] as Dictionary).merge({"cubes": 0.0, "embers": 0.0}, true),
	]:
		var bad := good.duplicate(true)
		spoil.call(bad)
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string(JSON.stringify(bad))
		file.close()
		Log.begin_capture()
		assert_dict(ExplosionEffects.read_config(path)).is_empty()
		Log.end_capture()
	DirAccess.remove_absolute(path)


func test_the_furthest_ember_stays_inside_the_box_a_blast_is_culled_by() -> void:
	for radius: float in [1.0, 3.0, 8.0]:
		for seconds: float in [1.8, 4.0]:
			var box := BlastFire.bounds(radius, seconds)
			var flung := radius * BlastFire.EMBER_SPEED * seconds
			assert_bool(box.has_point(Vector3(flung, 0.0, 0.0))).is_true()
			assert_bool(box.has_point(Vector3.UP * flung)).is_true()
			assert_bool(box.has_point(Vector3(0.0, -BlastFire.HALF_GRAVITY * seconds * seconds, -flung))).is_true()


func test_fire_shows_as_hot_through_a_thermal_sight() -> void:
	var effects: ExplosionEffects = auto_free(ExplosionEffects.new())
	add_child(effects)
	var fire: BlastFire = auto_free(BlastFire.new())
	fire.config = _fire()
	add_child(fire)
	var material := fire.material_override as ShaderMaterial
	assert_float(material.get_shader_parameter(&"thermal")).is_equal(0.0)
	EventBus.publish(&"weapons.thermal", {"on": true})
	fire._process(0.01)
	assert_float(material.get_shader_parameter(&"thermal")).is_equal(1.0)
	EventBus.publish(&"weapons.thermal", {"on": false})
	fire._process(0.01)
	assert_float(material.get_shader_parameter(&"thermal")).is_equal(0.0)


func test_the_view_shakes_less_further_off_and_not_at_all_out_of_reach() -> void:
	var cfg := {"degrees": 2.0, "reach": 10.0, "seconds": 0.5}
	assert_float(ExplosionEffects.shake_at(0.0, cfg)).is_equal_approx(deg_to_rad(2.0), 0.0001)
	assert_float(ExplosionEffects.shake_at(5.0, cfg)).is_between(0.0001, deg_to_rad(1.0))
	assert_float(ExplosionEffects.shake_at(10.0, cfg)).is_equal(0.0)


func test_only_so_many_scorch_marks_stay() -> void:
	var marks: BlastMarks = auto_free(BlastMarks.new())
	marks.config = {"size": 1.3, "darkness": 0.8, "seconds": 60.0, "fade_seconds": 5.0, "most": 3.0}
	add_child(marks)
	for i in 5:
		marks.add(Vector3(i, 0, 0), Vector3.UP, 3.0, false)
	assert_int(marks.count()).is_equal(3)


func test_soot_on_a_floor_stays_out_of_the_storeys_over_and_under_it() -> void:
	var marks: BlastMarks = auto_free(BlastMarks.new())
	marks.config = {"size": 1.7, "darkness": 0.9, "seconds": 60.0, "fade_seconds": 5.0, "most": 3.0}
	add_child(marks)
	var on_floor := marks.add(Vector3.ZERO, Vector3.UP, 3.0, false)
	assert_float(on_floor.position.y + on_floor.size.y * 0.5).is_equal_approx(BlastMarks.ABOVE, 0.001)
	assert_float(on_floor.position.y - on_floor.size.y * 0.5).is_equal_approx(-BlastMarks.INTO_FLOOR, 0.001)
	var in_crater := marks.add(Vector3.ZERO, Vector3.UP, 3.0, true)
	assert_float(in_crater.position.y - in_crater.size.y * 0.5).is_equal_approx(-3.0, 0.001)


class Painted:
	extends StaticBody3D
	var colour := Color.RED

	func debris_colour_at(_point: Vector3, _normal: Vector3) -> Color:
		return colour


func test_debris_takes_the_colour_of_what_was_hit() -> void:
	var wall: Painted = auto_free(Painted.new())
	var hit := {"collider": wall, "position": Vector3.ZERO, "normal": Vector3.UP}
	assert_that(ExplosionEffects.debris_colour(hit, Color.BLUE)).is_equal(Color.RED)
	var part := Node3D.new()
	wall.add_child(part)
	hit["collider"] = part
	assert_that(ExplosionEffects.debris_colour(hit, Color.BLUE)).is_equal(Color.RED)
	wall.colour = Color(0, 0, 0, 0)
	assert_that(ExplosionEffects.debris_colour(hit, Color.BLUE)).is_equal(Color.BLUE)
	assert_that(ExplosionEffects.debris_colour({}, Color.BLUE)).is_equal(Color.BLUE)
	assert_that(ExplosionEffects.debris_colour({"collider": auto_free(StaticBody3D.new())}, Color.BLUE)).is_equal(Color.BLUE)


func test_paving_laid_over_the_terrain_answers_before_the_earth_under_it() -> void:
	var earth: Painted = auto_free(Painted.new())
	earth.add_to_group(&"terrain")
	add_child(earth)
	var paving: Painted = auto_free(Painted.new())
	paving.colour = Color.GREEN
	paving.add_to_group(&"paved")
	add_child(paving)
	var hit := {"collider": earth, "position": Vector3.ZERO, "normal": Vector3.UP}
	assert_that(ExplosionEffects.debris_colour(hit, Color.BLUE)).is_equal(Color.GREEN)
	paving.colour = Color(0, 0, 0, 0)
	assert_that(ExplosionEffects.debris_colour(hit, Color.BLUE)).is_equal(Color.RED)
