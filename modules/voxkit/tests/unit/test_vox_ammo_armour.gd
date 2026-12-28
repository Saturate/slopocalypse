extends GdUnitTestSuite
## Ammo, magazines, armour and helmets from the voxel kit (#571): every kind builds, round-type
## bands stay told apart with colour-blind eyes, a magazine shows how full it is, and armour and
## helmets are hollow where the body goes, so the same model can be worn.

## OKLab distance every two round-type marks of the same pattern keep for each kind of eye
## (the armbands' bar, test_armband.gd): a mark is a few pixels on an icon.
const BANDS_APART := 0.15
const VISIONS: Array[StringName] = [&"normal", &"protan", &"deutan", &"tritan"]


func _built(m: VoxelModel) -> bool:
	return VoxGenerator.to_mesh(m).get_surface_count() > 0


## Connected pieces of the model: every filled cell marked as one material, then counted
## (components skip material 0, which plain fills leave).
func _pieces(m: VoxelModel) -> int:
	m.mark_box(Vector3.ONE * -1.0, Vector3.ONE * 1.0, 1)
	return m.components(1).size()


func _empty_at(m: VoxelModel, at: Vector3) -> bool:
	return m.colour_at(at).a == 0.0


func test_every_calibre_and_round_type_builds() -> void:
	for calibre in VoxAmmo.CALIBRES.size():
		for type in VoxAmmo.TYPES.size():
			assert_bool(_built(VoxAmmo.new().build({"calibre": calibre, "type": type}))).override_failure_message("%s %s" % [VoxAmmo.CALIBRES[calibre], VoxAmmo.TYPES[type]]).is_true()


func test_round_type_marks_stay_apart_for_colour_blind_eyes() -> void:
	# Marks with different patterns (a solid band, two stripes) are told apart by shape; within
	# a pattern the colour has to do it.
	for vision in VISIONS:
		for i in VoxAmmo.TYPES.size():
			for j in range(i + 1, VoxAmmo.TYPES.size()):
				if VoxAmmo.BANDS[i].a == 0.0 or VoxAmmo.STRIPED[i] != VoxAmmo.STRIPED[j]:
					continue
				var apart := ColourVision.difference(VoxAmmo.BANDS[i], VoxAmmo.BANDS[j], vision)
				assert_float(apart).override_failure_message("%s and %s only %.3f apart for %s eyes" % [VoxAmmo.TYPES[i], VoxAmmo.TYPES[j], apart, vision]).is_greater(BANDS_APART)


func test_every_magazine_builds_full_half_and_empty() -> void:
	for kind in VoxMagazine.KINDS.size():
		for fill: float in [0.0, 0.5, 1.0]:
			assert_bool(_built(VoxMagazine.new().build({"kind": kind, "fill": fill}))).override_failure_message("%s at %.1f" % [VoxMagazine.KINDS[kind], fill]).is_true()


func test_a_magazine_shows_how_full_it_is() -> void:
	# Halfway up the witness slot on the side of the 30-round magazine: brass when loaded,
	# the dark slot when empty.
	var body: Dictionary = VoxMagazine.BODIES[0]
	var s: Vector3 = body["size"]
	var slot := Vector3(s.x / 2 + 0.001, s.y * 0.3, 0.0)
	var full := VoxMagazine.new().build({"kind": 0, "fill": 1.0})
	var empty := VoxMagazine.new().build({"kind": 0, "fill": 0.0})
	assert_bool(full.colour_at(slot).is_equal_approx(empty.colour_at(slot))).is_false()


func test_every_magazine_part_has_a_kind_and_every_kind_a_part() -> void:
	var data: Variant = Data.load_json("res://modules/weapons/data/parts.json")
	var parts: Dictionary = (data as Dictionary)["parts"]
	var feeds: Array[String] = []
	for id: String in parts:
		var slot := str((parts[id] as Dictionary).get("slot", ""))
		# Each gun family has its own magazine slot (fn_magazine, de_magazine, ...).
		if slot.ends_with("magazine") or slot == "belt_box":
			feeds.append(id)
			assert_int(VoxMagazine.kind_of(id)).override_failure_message("no magazine model for %s" % id).is_greater_equal(0)
	for id in VoxMagazine.PARTS:
		assert_bool(feeds.has(id)).override_failure_message("%s is not a magazine part" % id).is_true()
	assert_int(VoxMagazine.PARTS.size()).is_equal(VoxMagazine.KINDS.size())


func test_round_type_tables_line_up() -> void:
	assert_int(VoxAmmo.BANDS.size()).is_equal(VoxAmmo.TYPES.size())
	assert_int(VoxAmmo.STRIPED.size()).is_equal(VoxAmmo.TYPES.size())


func test_armour_is_hollow_where_the_torso_goes() -> void:
	for kind in VoxArmour.KINDS.size():
		var m := VoxArmour.new().build({"kind": kind})
		assert_bool(_built(m)).is_true()
		var lift := VoxArmour.FLAP if kind >= 4 else 0.0
		var middle := VoxArmour.TORSO.y * 0.5 + lift
		assert_bool(_empty_at(m, Vector3(0.0, middle, 0.0))).override_failure_message("%s is solid inside" % VoxArmour.KINDS[kind]).is_true()
		assert_bool(_empty_at(m, Vector3(0.0, middle, -VoxArmour.TORSO.z / 2 - 0.006))).override_failure_message("%s has no front panel" % VoxArmour.KINDS[kind]).is_false()
		# One piece: nothing hangs loose beside the vest on the ground or on an icon.
		var pieces := _pieces(m)
		assert_int(pieces).override_failure_message("%s is in %d pieces" % [VoxArmour.KINDS[kind], pieces]).is_equal(1)
		# The stand-in drawn far off and in shadows (WornArmour) is built from bigger voxels.
		assert_int(_pieces(VoxArmour.new().build({"kind": kind, "voxel": 0.03}))).override_failure_message("%s falls apart far off" % VoxArmour.KINDS[kind]).is_equal(1)


func test_helmets_are_hollow_where_the_head_goes() -> void:
	for kind in VoxHelmet.KINDS.size():
		var m := VoxHelmet.new().build({"kind": kind})
		assert_bool(_built(m)).is_true()
		assert_bool(_empty_at(m, Vector3(0.0, VoxHelmet.HEAD_MIDDLE + 0.04, 0.0))).override_failure_message("%s is solid inside" % VoxHelmet.KINDS[kind]).is_true()
		assert_bool(_empty_at(m, Vector3(0.0, VoxHelmet.HEAD_MIDDLE + VoxHelmet.HEAD.y + 0.006, 0.0))).override_failure_message("%s has no crown" % VoxHelmet.KINDS[kind]).is_false()
