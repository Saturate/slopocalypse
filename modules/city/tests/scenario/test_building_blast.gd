extends GdUnitTestSuite
## Blasts tear holes in city buildings (#161): the same ones for the server, every client and
## whoever joins later, and you can walk through them.

const CITY := "res://modules/city/city_module.gd"

var _city: Node
var _site: CitySite


func before_test() -> void:
	_city = auto_free((load(CITY) as GDScript).new())
	add_child(_city)
	_site = _new_site()
	_city.set(&"site", _site)
	_put_up_first(_site)


func _new_site() -> CitySite:
	var site: CitySite = auto_free(CitySite.new())
	site.config = (Data.load_json("res://modules/city/data/city.json") as Dictionary)
	add_child(site)
	site.set_process(false)
	return site


func _put_up_first(site: CitySite) -> void:
	site.call(&"_put_up", (site.plan["buildings"] as Array)[0])


## A point on the street wall of the first building at `height`, and the way in.
func _wall(height: float) -> Transform3D:
	var building := _site.buildings[0]
	var local := Vector3(building.bounds().size.x * 0.2, height, -float(building.plan()["depth"]) / 2.0)
	return building.global_transform * Transform3D(Basis.IDENTITY, local)


func _solid_at(at: Transform3D) -> bool:
	await get_tree().physics_frame
	await get_tree().physics_frame
	var out := at.basis.z.normalized()
	var query := PhysicsRayQueryParameters3D.create(at.origin - out * 1.0, at.origin + out * 0.6, PhysicsLayers.SOLID)
	return not _site.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _blast(at: Vector3) -> void:
	Net.server_broadcast(&"explosion", {"position": at, "radius": 3.0})


func test_a_blast_opens_a_hole_you_can_pass() -> void:
	var at := _wall(0.9)
	assert_bool(await _solid_at(at)).is_true()
	_blast(at.origin)
	assert_bool(await _solid_at(at)).is_false()


func test_the_rest_of_the_wall_stays_solid() -> void:
	var far := _wall(0.9)
	far.origin += far.basis.x * -8.0
	var before := await _solid_at(far)
	_blast(_wall(0.9).origin)
	assert_bool(await _solid_at(far)).is_equal(before)


func test_a_blast_in_the_street_further_off_leaves_it_alone() -> void:
	var hash := _site.buildings[0].model.grid_hash()
	_blast(_wall(0.9).origin - _wall(0.9).basis.z * 9.0)
	assert_int(_site.buildings[0].model.grid_hash()).is_equal(hash)


func test_who_joins_later_gets_the_same_holes_whether_the_house_stands_yet_or_not() -> void:
	var building := _site.buildings[0]
	var whole := building.model.grid_hash()
	_blast(_wall(0.9).origin)
	_blast(_wall(4.0).origin)
	assert_int(building.model.grid_hash()).is_not_equal(whole)
	var standing := _new_site()
	_put_up_first(standing)
	standing.cut("b0", building.edits())
	var waiting := _new_site()
	waiting.cut("b0", building.edits())
	_put_up_first(waiting)
	for other in [standing, waiting]:
		assert_int((other as CitySite).buildings[0].model.grid_hash()).is_equal(building.model.grid_hash())


func test_windows_near_the_blast_lose_their_glass() -> void:
	var building := _site.buildings[0]
	var glass := VoxMaterials.index_of("window_glass")
	var window := building.windows()[0]
	var box := WindowLights.box_of(window)
	assert_int(building.model.count_material(box.position, box.end, glass)).is_greater(0)
	var way := Vector3(0.0, 0.0, float(window["side"]))
	_blast(building.global_transform * (box.get_center() + way * 4.0))
	assert_int(building.model.count_material(box.position, box.end, glass)).is_equal(0)


func test_holes_that_arrive_while_the_city_is_still_loading_are_kept() -> void:
	var joining: Node = auto_free((load(CITY) as GDScript).new())
	add_child(joining)
	_blast(_wall(0.9).origin)
	joining.call(&"place", Transform3D.IDENTITY)
	var site: CitySite = joining.get(&"site")
	site.set_process(false)
	_put_up_first(site)
	assert_int(_site.buildings[0].edits().size()).is_greater(0)
	assert_int(site.buildings[0].model.grid_hash()).is_equal(_site.buildings[0].model.grid_hash())


func test_apartments_in_hand_made_blocks_break_too() -> void:
	for block in _site.blocks_placed:
		block.build_all()
	var made := _site.houses.keys().filter(func(id: String) -> bool: return id.begins_with("h"))
	assert_int(made.size()).is_greater(0)
	var house := _site.houses[made[0]]
	_blast(house.global_transform * Vector3(0.0, 1.5, -float(house.plan()["depth"]) / 2.0))
	assert_int(house.edits().size()).is_greater(0)


func test_what_lies_asleep_on_a_floor_falls_when_the_floor_goes() -> void:
	var building := _site.buildings[0]
	var level := float((building.plan()["levels"] as Array)[0])
	var box: RigidBody3D = auto_free(RigidBody3D.new())
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = Vector3.ONE * 0.4
	box.add_child(shape)
	add_child(box)
	box.global_position = building.global_transform * Vector3(building.bounds().size.x * 0.2, level + 0.5, -2.0)
	for i in 90:
		await get_tree().physics_frame
	var rest := box.global_position.y
	box.sleeping = true
	await get_tree().physics_frame
	_blast(box.global_position)
	for i in 60:
		await get_tree().physics_frame
	assert_float(box.global_position.y).is_less(rest - 0.3)


func test_a_blast_leaves_nothing_hanging_and_blackens_what_stands() -> void:
	var building := _site.buildings[0]
	var at := building.global_transform.affine_inverse() * _wall(0.9).origin
	var beside := at + Vector3(0.0, 0.0, 0.1)
	var before := _brightness(building, beside, 3.2)
	_blast(_wall(0.9).origin)
	assert_float(_brightness(building, beside, 3.2)).is_less(before)
	var hash_after := building.model.grid_hash()
	var most := Vector3.ONE * 3.0
	building.model.apply_edits(VoxelModel.edit_cut_adrift(building.model.cell_of(at - most), building.model.cell_of(at + most)))
	assert_int(building.model.grid_hash()).is_equal(hash_after)


## The mean brightness of the wall's voxels on a ring `out` metres round `at`.
func _brightness(building: CityBuilding, at: Vector3, out: float) -> float:
	var sum := 0.0
	var found := 0
	for i in 64:
		var way := Vector2.from_angle(TAU * i / 64.0) * out
		var colour := building.model.colour_at(at + Vector3(way.x, way.y, 0.0))
		if colour.a > 0.0:
			sum += colour.get_luminance()
			found += 1
	return sum / maxf(found, 1.0)


func test_after_many_blasts_whatever_is_drawn_solid_is_solid_and_nothing_else() -> void:
	var building := _site.buildings[0]
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for i in 12:
		var local := Vector3(rng.randf_range(-0.45, 0.45) * building.bounds().size.x, rng.randf_range(0.5, 9.0), -float(building.plan()["depth"]) / 2.0)
		_blast(building.global_transform * local)
	var skip := PackedInt32Array([VoxMaterials.index_of("window_glass"), VoxMaterials.index_of("furniture")])
	var volume := func(boxes: Array) -> float:
		return boxes.reduce(func(sum: float, box: AABB) -> float: return sum + box.get_volume(), 0.0)
	assert_float(volume.call(building.get(&"_boxes"))).is_equal_approx(volume.call(building.model.collision_boxes(skip)), 0.001)


func _with_pieces(building: CityBuilding) -> BrokenPieces:
	var pieces: BrokenPieces = auto_free(BrokenPieces.new())
	add_child(pieces)
	var camera: Camera3D = auto_free(Camera3D.new())
	add_child(camera)
	camera.global_position = building.global_position
	camera.make_current()
	building.pieces = pieces
	return pieces


func test_a_blast_throws_out_what_the_wall_was_made_of() -> void:
	var pieces := _with_pieces(_site.buildings[0])
	_blast(_wall(1.6).origin)
	assert_int(pieces.count()).is_greater(20)


func test_damage_from_before_you_came_throws_nothing_out() -> void:
	var blast: Dictionary = (Data.load_json("res://modules/city/data/city.json") as Dictionary)["blast"]
	var cut := _site.blast_cuts(_wall(1.6).origin, 3.0, blast, RandomNumberGenerator.new())[0]
	var late := _new_site()
	var early: PackedByteArray = cut["edits"]
	late.cut("b0", early)
	_put_up_first(late)
	var pieces := _with_pieces(late.buildings[0])
	late.cut("b0", early)
	assert_int(pieces.count()).is_equal(0)
