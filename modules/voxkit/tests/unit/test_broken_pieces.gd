extends GdUnitTestSuite
## What blasts tear out breaks as its material does, lands and stays (#161).

var _pieces: BrokenPieces


func before_test() -> void:
	_pieces = auto_free(BrokenPieces.new())
	add_child(_pieces)


func _floor() -> StaticBody3D:
	var floor: StaticBody3D = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = Vector3(60.0, 1.0, 60.0)
	floor.add_child(shape)
	add_child(floor)
	floor.global_position = Vector3(0.0, -0.5, 0.0)
	return floor


func test_every_voxel_material_says_what_it_breaks_into() -> void:
	var materials: Dictionary = BrokenPieces.config()["materials"]
	for entry in VoxMaterials.all():
		assert_bool(materials.has(entry["name"])).override_failure_message("breakage.json has nothing for %s" % entry["name"]).is_true()


func test_wood_splinters_and_brick_comes_out_as_bricks() -> void:
	var kinds: Dictionary = BrokenPieces.config()["kinds"]
	for roll: float in [0.0, 0.3, 0.6, 1.0]:
		assert_str(str(kinds[BrokenPieces.kind_for("wood", roll)]["shape"])).is_equal("splinter")
	assert_str(BrokenPieces.kind_for("brick", 0.0)).is_equal("brick")
	assert_str(BrokenPieces.kind_for("no such thing", 0.5)).is_equal("lump")


func test_pieces_land_on_the_floor_and_stay_there_at_rest() -> void:
	_floor()
	await get_tree().physics_frame
	for i in 40:
		_pieces.throw("concrete", Vector3(0.0, 2.0, 0.0), Vector3.UP, Color.GRAY)
	assert_int(_pieces.moving()).is_equal(40)
	for i in 400:
		_pieces.call(&"_process", 1.0 / 60.0)
	assert_int(_pieces.moving()).is_equal(0)
	assert_int(_pieces.count()).is_equal(40)
	for p: BrokenPieces.Piece in _pieces.get(&"_pieces"):
		assert_float(p.at.y).is_between(-0.02, 0.3)


func test_what_lies_flies_again_when_a_blast_goes_off_beside_it() -> void:
	var floor := _floor()
	await get_tree().physics_frame
	for i in 10:
		_pieces.throw("brick", Vector3(0.0, 0.5, 0.0), Vector3.UP, Color.GRAY)
	for i in 400:
		_pieces.call(&"_process", 1.0 / 60.0)
	assert_int(_pieces.moving()).is_equal(0)
	floor.global_position.y = -30.0
	await get_tree().physics_frame
	await get_tree().physics_frame
	_pieces.disturb(Vector3.ZERO, 30.0)
	assert_int(_pieces.moving()).is_equal(10)
	for i in 120:
		_pieces.call(&"_process", 1.0 / 60.0)
	for p: BrokenPieces.Piece in _pieces.get(&"_pieces"):
		assert_float(p.at.y).is_less(-1.0)


func test_the_oldest_go_when_there_are_too_many_or_they_lay_long_enough() -> void:
	var most := int(BrokenPieces.config()["most_pieces"])
	for i in most + 25:
		_pieces.throw("roof_tile", Vector3.ZERO, Vector3.UP, Color.RED)
	assert_int(_pieces.count()).is_equal(most)


func test_pieces_go_once_they_have_lain_long_enough() -> void:
	_floor()
	await get_tree().physics_frame
	for i in 20:
		_pieces.throw("roof_tile", Vector3(0.0, 1.0, 0.0), Vector3.UP, Color.RED)
	for i in 400:
		_pieces.call(&"_process", 1.0 / 60.0)
	var stays := float(BrokenPieces.config()["stays_seconds"])
	_pieces.call(&"_process", stays * 0.7)
	assert_int(_pieces.count()).is_equal(20)
	_pieces.call(&"_process", stays * 0.6)
	assert_int(_pieces.count()).is_equal(0)


func test_nothing_comes_to_rest_on_somebody() -> void:
	var person: CharacterBody3D = auto_free(CharacterBody3D.new())
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = Vector3(60.0, 1.0, 60.0)
	person.add_child(shape)
	add_child(person)
	await get_tree().physics_frame
	for i in 10:
		_pieces.throw("brick", Vector3(0.0, 1.5, 0.0), Vector3.UP, Color.GRAY)
	for i in 400:
		_pieces.call(&"_process", 1.0 / 60.0)
	assert_int(_pieces.moving()).is_equal(10)
	for p: BrokenPieces.Piece in _pieces.get(&"_pieces"):
		assert_float(p.at.y).is_between(0.4, 1.5)


func test_those_left_keep_their_place_when_one_in_the_middle_goes() -> void:
	for i in 5:
		_pieces.throw("brick", Vector3(i, 0.0, 0.0), Vector3.UP, Color.GRAY)
	_pieces.call(&"_remove", (_pieces.get(&"_pieces") as Array)[1])
	var drawn: Array = _pieces.get(&"_drawn")
	var shown := 0
	for shape in drawn.size():
		for slot in (drawn[shape] as Array).size():
			assert_int((drawn[shape][slot] as BrokenPieces.Piece).slot).is_equal(slot)
			shown += 1
	assert_int(shown).is_equal(4)


func test_every_shape_is_drawn_from_outside() -> void:
	for shape in BrokenPieces.SHAPES:
		var arrays := (BrokenPieces._mesh_of(shape) as ArrayMesh).surface_get_arrays(0)
		var at: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var volume := 0.0
		for i in range(0, at.size(), 3):
			volume += at[i].dot(at[i + 2].cross(at[i + 1])) / 6.0
		assert_float(volume).override_failure_message("%s is inside out" % shape).is_greater(0.05)
