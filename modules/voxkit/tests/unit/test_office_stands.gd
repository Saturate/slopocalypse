extends GdUnitTestSuite
## Office towers hold themselves up with a fifth to spare under the rule that makes damaged
## ones fall (docs/decisions/0036), and come down when their columns go.

const FULL := 100
const WARN := 80
## Cut out of a column, metres above the street: enough to leave nothing standing in it.
const CUT := Vector2(0.3, 2.8)

var _gen := VoxOffice.new()


func _what_falls(model: VoxelModel, strength: int, about: String) -> Dictionary:
	assert_bool(model.support_start(strength, WARN)).is_true()
	while not model.support_ready():
		OS.delay_msec(1)
	var found := model.support_take()
	assert_bool(found["unfinished"]).override_failure_message("%s: ran out of passes" % about).is_false()
	return found


func _stands(values: Dictionary) -> void:
	var falls: Array = _what_falls(_gen.build(values), WARN, str(values))["falls"]
	var told := PackedStringArray()
	for piece: Dictionary in falls.slice(0, 3):
		told.append("%d kg at %s" % [piece["kilos"], piece["centre"]])
	assert_int(falls.size()).override_failure_message("%s\n  drops %s" % [values, "; ".join(told)]).is_equal(0)


func _cut(model: VoxelModel, box: AABB) -> void:
	var cells := model.cells_in_box(Vector3(box.position.x, CUT.x, box.position.z), Vector3(box.end.x, CUT.y, box.end.z))
	assert_bool(model.apply_edits(VoxelModel.edit_cut_box(cells[0], cells[1]))).is_true()


func test_towers_stand_at_every_height_with_every_face_on_a_podium_or_not() -> void:
	for floors in range(6, 21):
		for face in VoxOffice.FACES.size():
			for podium in 2:
				_stands({"floors": float(floors), "face": float(face), "podium": float(podium), "top": float((floors + face) % 2), "seed": float(floors * 7 + face)})


func test_the_highest_towers_stand_on_every_plot() -> void:
	for size: Vector2 in [Vector2(18, 16), Vector2(18, 26), Vector2(23.5, 19), Vector2(31, 22), Vector2(40, 16), Vector2(40, 26)]:
		for face in VoxOffice.FACES.size():
			_stands({"floors": 20.0, "face": float(face), "podium": float(face % 2), "top": 1.0, "length": size.x, "depth": size.y, "seed": size.x})


func test_towers_stand_in_finer_and_coarser_voxels() -> void:
	for voxel: float in [0.15, 0.25]:
		for face in VoxOffice.FACES.size():
			_stands({"floors": 10.0, "face": float(face), "podium": 1.0, "voxel": voxel, "seed": 5.0})


func test_a_long_side_without_its_columns_comes_down_and_the_rest_stays() -> void:
	for floors: float in [6.0, 13.0, 20.0]:
		for face in VoxOffice.FACES.size():
			for street: bool in [true, false]:
				var values := {"floors": floors, "face": float(face), "seed": 3.0}
				var about := "%s, street side %s" % [values, street]
				var model := _gen.build(values)
				var whole := model.voxel_count()
				var columns: Array[AABB] = _gen.layout(values)["columns"]
				var row: float = columns.map(func(c: AABB) -> float: return c.position.z).min() if street else columns.map(func(c: AABB) -> float: return c.position.z).max()
				for column in columns:
					if is_equal_approx(column.position.z, row):
						_cut(model, column)
				var standing := model.voxel_count()
				for piece: Dictionary in _what_falls(model, FULL, about)["falls"]:
					assert_bool(model.apply_edits(piece["edits"])).is_true()
				var fell := float(standing - model.voxel_count()) / whole
				assert_float(fell).override_failure_message("%s: %.0f %% fell" % [about, fell * 100.0]).is_between(0.2, 0.6)


func test_nothing_stands_once_every_column_and_the_core_are_gone() -> void:
	for floors: float in [6.0, 13.0, 20.0]:
		for face in VoxOffice.FACES.size():
			var values := {"floors": floors, "face": float(face), "podium": float(face % 2), "seed": 3.0}
			var plan := _gen.layout(values)
			var model := _gen.build(values)
			for column: AABB in plan["columns"]:
				_cut(model, column)
			_cut(model, plan["core"])
			for piece: Dictionary in _what_falls(model, FULL, str(values))["falls"]:
				assert_bool(model.apply_edits(piece["edits"])).is_true()
			var half := float(plan["length"]) / 2.0 + 0.3
			var deep := float(plan["depth"]) / 2.0 + 2.0
			var above := model.copy_box(Vector3(-half, float((plan["levels"] as Array)[1]) - 0.1, -deep), Vector3(half, float(plan["eaves"]) + 12.0, deep))
			var left := (above["model"] as VoxelModel).voxel_count() if above.has("model") else 0
			# The lobby's own glass reaches past its ceiling and may be left standing.
			assert_int(left).override_failure_message("%s: %d voxels still up there" % [values, left]).is_less(100)
