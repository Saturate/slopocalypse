extends GdUnitTestSuite
## People in the city wear their own clothes on the shared skeleton: every part moves with a
## bone, a person's look follows from their number alone, and empty hands hang and swing.

const ENEMIES := "res://modules/enemies/data/enemies.json"
const PLAYER := "res://modules/player/scenes/player.tscn"

var _wardrobe: Dictionary


func before() -> void:
	_wardrobe = (Data.load_json(ENEMIES)["civilians"] as Dictionary)["wardrobe"]


func test_every_look_fits_the_body() -> void:
	var person: Node = auto_free((load(PLAYER) as PackedScene).instantiate())
	var skeleton := person.get_node("Body/Skeleton") as Skeleton3D
	for look in int(_wardrobe["looks"]):
		var made := CivilianClothes.meshes(skeleton, look, _wardrobe)
		for mesh: ArrayMesh in made:
			var format := mesh.surface_get_format(0)
			assert_bool(format & Mesh.ARRAY_FORMAT_BONES != 0 and format & Mesh.ARRAY_FORMAT_WEIGHTS != 0).is_true()
			for bone: int in mesh.surface_get_arrays(0)[Mesh.ARRAY_BONES]:
				if bone < 0 or bone >= skeleton.get_bone_count():
					fail("look %d has a part on no bone" % look)
					return
		var body: AABB = (made[0] as ArrayMesh).get_aabb()
		assert_float(body.position.y).override_failure_message("look %d stands at %.3f" % [look, body.position.y]).is_equal_approx(0.0, 0.02)
		assert_float(body.end.y).override_failure_message("look %d is %.2f tall" % [look, body.end.y]).is_between(1.7, 2.0)


func test_the_same_number_is_the_same_person_everywhere() -> void:
	assert_dict(CivilianClothes.describe(5, _wardrobe)).is_equal(CivilianClothes.describe(5, _wardrobe))


func test_neighbours_do_not_dress_alike() -> void:
	for look in int(_wardrobe["looks"]) - 1:
		assert_int(CivilianClothes.describe(look, _wardrobe)["top"]).is_not_equal(CivilianClothes.describe(look + 1, _wardrobe)["top"])


func test_a_person_is_marked_so_window_glow_never_hides_them() -> void:
	assert_int(CivilianClothes.material().stencil_reference).is_equal(StencilMarks.PERSON)


func test_empty_hands_hang_beside_the_hips_and_swing_against_the_legs() -> void:
	var still := PlayerBodyAnimator.hanging_hands(0.0, 0.0, 0.0)
	assert_float((still[&"R"] as Vector3).y).is_less(-0.5)
	assert_float((still[&"L"] as Vector3).x).is_less(-0.2)
	var left_leg_ahead := PlayerBodyAnimator.hanging_hands(0.5, 0.0, 0.0)
	assert_float((left_leg_ahead[&"R"] as Vector3).z).is_less(-0.1)
	assert_float((left_leg_ahead[&"L"] as Vector3).z).is_greater(0.1)


func test_cowering_puts_the_hands_to_the_head() -> void:
	var cower := PlayerBodyAnimator.hanging_hands(0.0, 0.0, 1.0)
	assert_float((cower[&"R"] as Vector3).y).is_greater(0.1)
	assert_float((cower[&"R"] as Vector3).x).is_equal_approx(-(cower[&"L"] as Vector3).x, 0.001)


func test_the_wardrobe_makes_every_look_and_tells_what_it_is_made_of() -> void:
	var told: Array[Dictionary] = []
	var hear := func(p: Dictionary) -> void: told.append(p)
	EventBus.subscribe(&"player.look_made", hear)
	var looks: BodyWardrobe = auto_free(BodyWardrobe.new())
	looks.wardrobe = _wardrobe
	looks.tints = [[0.3, 0.3, 0.3], [0.3, 0.3, 0.3], [0.5, 0.4, 0.3]]
	add_child(looks)
	var until := Time.get_ticks_msec() + 20000
	while is_instance_valid(looks) and not looks.is_queued_for_deletion() and Time.get_ticks_msec() < until:
		await get_tree().process_frame
	EventBus.unsubscribe(&"player.look_made", hear)
	assert_int(told.size()).is_equal(2 + int(_wardrobe["looks"]))
	for p in told:
		for part in BodyWardrobe.WORN:
			assert_array(p["arrays"][part]).is_not_empty()
