extends GdUnitTestSuite
## City houses hold themselves up under the rule that makes damaged ones fall
## (docs/decisions/0036), whatever they are made of, and come down when their walls go.

const STRENGTH := 100
const WARN := 80


## Cuts `falls` out of `model`: how many kilos that was.
func _take_out(model: VoxelModel, falls: Array) -> float:
	var kilos := 0.0
	for piece: Dictionary in falls:
		kilos += float(piece["kilos"])
		assert_bool(model.apply_edits(piece["edits"])).is_true()
	return kilos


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
	_stands({"stairwells": 3.0, "floors": 8.0, "flat_width": 7.5, "interior": 1.0})


func test_houses_stand_with_windows_in_their_ends() -> void:
	for walls in VoxApartment.WALLS.size():
		# TODO(#696): panel houses drop their cornice at six floors, end windows or not.
		var floors := 5.0 if VoxApartment.WALLS[walls] == "Concrete panels" else 6.0
		_stands({"walls": float(walls), "end_windows": 1.0, "floors": floors, "basement": 1.0, "interior": 1.0, "seed": float(walls)})


func test_a_house_stands_over_every_width_of_gateway() -> void:
	for width: float in [2.5, 4.0]:
		for flat: float in [4.5, 7.5]:
			_stands({"walls": 1.0, "stairwells": 2.0, "gateway": 1.0, "gateway_width": width, "flat_width": flat, "basement": 1.0, "floors": 8.0, "interior": 1.0})


## The widest and the deepest the generator makes, and the narrowest and shallowest: rafters
## hold a roof by the wall under its eaves, so it stands on both and goes with one.
func test_a_roof_stands_on_its_walls_and_comes_down_with_the_front() -> void:
	for size: Vector2 in [Vector2(4.5, 8.0), Vector2(6.75, 10.0), Vector2(7.5, 13.0)]:
		var values := {"walls": 1.0, "floors": 3.0, "interior": 1.0, "seed": 3.0, "flat_width": size.x, "depth": size.y}
		_stands(values)
		var model := VoxApartment.new().build(values)
		var x := float(VoxApartment.new().layout(values)["length"]) / 2.0
		var eaves := float(VoxApartment.new().layout(values)["eaves"])
		var front := -size.y / 2.0
		var before := _roof_over(model, x, front, eaves)
		var behind := _roof_over(model, x, -front, eaves)
		var cells := model.cells_in_box(Vector3(-x, 0.0, front - 0.5), Vector3(x, 2.4, front + 0.6))
		assert_bool(model.apply_edits(VoxelModel.edit_cut_box(cells[0], cells[1]))).is_true()
		for piece: Dictionary in _what_falls(model)["falls"]:
			assert_bool(model.apply_edits(piece["edits"])).is_true()
		assert_float(float(_roof_over(model, x, front, eaves)) / before).override_failure_message("%s" % size).is_less(0.75)
		assert_float(float(_roof_over(model, x, -front, eaves)) / behind).override_failure_message("%s" % size).is_greater(0.9)


## Places over the eaves with something in them, on the side of the house `side` is on.
func _roof_over(model: VoxelModel, x: float, side: float, eaves: float) -> int:
	var out := 0
	for i in 60:
		for k in 30:
			for h in 40:
				if model.colour_at(Vector3(lerpf(-x, x, (i + 0.5) / 60.0), eaves + h * 0.15, side * (k + 0.5) / 30.0)).a > 0.0:
					out += 1
	return out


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
	var fell := _take_out(model, falls)
	# More than the hole itself comes down, and the house behind it stays.
	assert_int(before - model.voxel_count()).is_greater(cut * 2)
	assert_int(model.voxel_count()).is_greater(before / 2)
	# The torn edge drops a few crumbs, and then it is over.
	assert_float(_take_out(model, _what_falls(model)["falls"])).is_less(fell * 0.01)
	assert_int((_what_falls(model)["falls"] as Array).size()).is_equal(0)
