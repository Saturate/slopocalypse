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
	_blast(_wall(0.9).origin)
	_blast(_wall(4.0).origin)
	var building := _site.buildings[0]
	var standing := _new_site()
	_put_up_first(standing)
	standing.cut(0, building.edits(), standing.buildings[0].bounds())
	var waiting := _new_site()
	waiting.cut(0, building.edits(), AABB())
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
