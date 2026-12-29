extends GdUnitTestSuite
## City houses hold themselves up under the rule that makes damaged ones fall
## (docs/decisions/0036), whatever they are made of, and come down when their walls go.

const STRENGTH := 100
const WARN := 80


func _what_falls(model: VoxelModel) -> Dictionary:
	assert_bool(model.support_start(STRENGTH, WARN)).is_true()
	while not model.support_ready():
		OS.delay_msec(1)
	var found := model.support_take()
	assert_bool(found["unfinished"]).is_false()
	return found


func _told(pieces: Array) -> String:
	var out := PackedStringArray()
	for p: Dictionary in pieces.slice(0, 3):
		out.append("%d kg at %s size %s" % [p["kilos"], p["centre"], (p["box"] as AABB).size])
	return "%d pieces: %s" % [pieces.size(), "; ".join(out)]


func _stands(values: Dictionary) -> void:
	var found := _what_falls(VoxApartment.new().build(values))
	assert_int((found["falls"] as Array).size()).override_failure_message("%s\n  drops %s" % [values, _told(found["falls"])]).is_equal(0)


func test_houses_stand_in_every_wall_and_roof() -> void:
	for walls in VoxApartment.WALLS.size():
		for roof in VoxApartment.ROOFS.size():
			_stands({"walls": float(walls), "roof": float(roof), "seed": 3.0, "interior": 1.0})


## Rooms, not "Furnished": furniture built into the model is only for the asset library, and
## wall cupboards there do drop. The city's furniture is separate objects.
func test_houses_stand_with_everything_that_hangs_on_them() -> void:
	for balconies in VoxApartment.BALCONIES.size():
		_stands({"walls": float(balconies), "balconies": float(balconies), "stairwells": 2.0, "elevators": 2.0, "basement": 1.0, "floors": 5.0, "interior": 1.0})
	_stands({"stairwells": 2.0, "gateway": 1.0, "basement": 1.0, "floors": 6.0, "interior": 1.0})
	_stands({"stairwells": 3.0, "floors": 8.0, "flat_width": 9.0, "interior": 1.0})


func test_a_front_with_its_foot_blown_away_comes_down() -> void:
	var gen := VoxApartment.new()
	var values := {"walls": 1.0, "floors": 4.0, "interior": 1.0, "seed": 3.0}
	var plan := gen.layout(values)
	var model := gen.build(values)
	assert_int((_what_falls(model)["falls"] as Array).size()).is_equal(0)
	var x := float(plan["length"]) / 2.0 + 0.5
	var front := -float(plan["depth"]) / 2.0
	var cells := model.cells_in_box(Vector3(-x, 0.0, front - 0.5), Vector3(x, 2.4, front + 0.6))
	var before := model.voxel_count()
	assert_bool(model.apply_edits(VoxelModel.edit_cut_box(cells[0], cells[1]))).is_true()
	var cut := before - model.voxel_count()
	var falls: Array = _what_falls(model)["falls"]
	assert_int(falls.size()).is_greater(0)
	for piece: Dictionary in falls:
		assert_bool(model.apply_edits(piece["edits"])).is_true()
	# More than the hole itself comes down, and the house behind it stays.
	assert_int(before - model.voxel_count()).is_greater(cut * 2)
	assert_int(model.voxel_count()).is_greater(before / 2)
	assert_int((_what_falls(model)["falls"] as Array).size()).is_equal(0)
