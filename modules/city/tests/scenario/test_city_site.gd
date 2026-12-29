extends GdUnitTestSuite
## A city on the ground: every planned building goes up (a few a frame), standing on the
## pavement; pavements are a kerb high and solid; trees are kept off the whole footprint; the
## gateways through the street fronts are open (a round and a person go through into the
## courtyard); street trees stand solid; the lamps' spots are published for the lights.

const MODULE := "res://modules/city/city_module.gd"
const PLAYER := "res://modules/player/scenes/player.tscn"

var _cfg: Dictionary
var _published: Array[Dictionary] = []


func before_test() -> void:
	_cfg = Data.load_json("res://modules/city/data/city.json")
	# Small and quick: one building a frame, a 2 x 2 grid (no square).
	_cfg["blocks"] = 2.0
	_cfg["size"] = 100.0
	_cfg["builds_per_frame"] = 1.0


func _site() -> CitySite:
	var site: CitySite = auto_free(CitySite.new())
	site.config = _cfg
	add_child(site)
	return site


func test_buildings_go_up_a_few_a_frame_until_all_stand() -> void:
	var site := _site()
	var planned := (site.plan["buildings"] as Array).size()
	assert_int(planned).is_greater(0)
	assert_int(site.buildings.size()).is_equal(0)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_int(site.buildings.size()).is_between(1, 2)
	site.build_all()
	assert_int(site.buildings.size()).is_equal(planned)
	assert_int(site.pending()).is_equal(0)
	for b in site.buildings:
		assert_float(b.position.y).is_equal_approx(CitySite.KERB, 0.001)


func test_pavements_are_a_kerb_high_and_solid() -> void:
	var site := _site()
	await get_tree().physics_frame
	var block: Rect2 = site.plan["blocks"][0]
	var p := Vector3(block.position.x + 1.0, 0.0, block.get_center().y)
	var query := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 3.0, p + Vector3.DOWN, PhysicsLayers.SOLID)
	var hit := site.get_world_3d().direct_space_state.intersect_ray(query)
	assert_bool(hit.is_empty()).is_false()
	assert_float((hit["position"] as Vector3).y).is_equal_approx(CitySite.KERB, 0.01)


func test_clearings_cover_the_whole_footprint() -> void:
	var module: GDScript = load(MODULE)
	var where := Transform3D(Basis(Vector3.UP, 0.4), Vector3(30, 2, -80))
	var circles: Array = module.call(&"clearings", where, 100.0)
	for local: Vector3 in [Vector3(-50, 0, -50), Vector3(50, 0, 50), Vector3(0, 0, 0), Vector3(49, 0, -13)]:
		var p := where * local
		var covered := false
		for c: Dictionary in circles:
			var at: Vector3 = c["at"]
			covered = covered or Vector2(p.x - at.x, p.z - at.z).length() <= float(c["radius"])
		assert_bool(covered).is_true()


func _ray(site: CitySite, from: Vector3, to: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(site.to_global(from), site.to_global(to), PhysicsLayers.SOLID)
	return site.get_world_3d().direct_space_state.intersect_ray(query)


## A gateway in a front facing -z, with the courtyard behind it: the street side is low z.
func _gateway(site: CitySite) -> Rect2:
	for b: Dictionary in site.plan["buildings"]:
		if b.has("gateway") and b["facing"] == Vector2(0, -1):
			return b["gateway"]
	return Rect2()


func test_a_round_goes_through_a_gateway_into_the_courtyard_and_not_beside_it() -> void:
	var site := _site()
	site.build_all()
	await get_tree().physics_frame
	await get_tree().physics_frame
	var gate := _gateway(site)
	assert_bool(gate.size == Vector2.ZERO).is_false()
	var y := CitySite.KERB + 1.6
	var x := gate.get_center().x
	assert_bool(_ray(site, Vector3(x, y, gate.position.y - 2.0), Vector3(x, y, gate.end.y + 3.0)).is_empty()).is_true()
	# Higher up, and a few metres along the front, it's building.
	assert_bool(_ray(site, Vector3(x, y + 3.0, gate.position.y - 2.0), Vector3(x, y + 3.0, gate.end.y + 3.0)).is_empty()).is_false()
	assert_bool(_ray(site, Vector3(x + 4.0, y, gate.position.y - 2.0), Vector3(x + 4.0, y, gate.end.y + 3.0)).is_empty()).is_false()


func test_a_person_walks_through_a_gateway_into_the_courtyard() -> void:
	var site := _site()
	site.build_all()
	await get_tree().physics_frame
	var gate := _gateway(site)
	var player: PlayerController = (load(PLAYER) as PackedScene).instantiate()
	add_child(player)
	# On the pavement in front, facing +z, through the gateway.
	player.rotation.y = PI
	player.global_position = site.to_global(Vector3(gate.get_center().x, CitySite.KERB + 0.05, gate.position.y - 1.5))
	for i in 10:
		await get_tree().physics_frame
	player.intent().move = Vector2(0, 1)
	for i in 240:
		await get_tree().physics_frame
	var at := site.to_local(player.global_position)
	var in_yard := false
	for yard: Rect2 in site.plan["yards"]:
		in_yard = in_yard or yard.has_point(Vector2(at.x, at.z))
	assert_bool(in_yard).override_failure_message("ended at %s, gateway %s" % [at, gate]).is_true()
	player.free()


func test_street_trees_stand_solid_in_the_pavement() -> void:
	var site := _site()
	await get_tree().physics_frame
	var trees: Array = site.plan["trees"]
	assert_int(trees.size()).is_greater(0)
	var at: Vector2 = trees[0]
	var hit := _ray(site, Vector3(at.x - 2.0, 1.2, at.y), Vector3(at.x + 2.0, 1.2, at.y))
	assert_bool(hit.is_empty()).is_false()


func _on_lamp_spots(p: Dictionary) -> void:
	_published.append(p)


func test_the_city_says_where_birds_and_smoke_have_room() -> void:
	_published.clear()
	EventBus.subscribe(&"city.life_spots", _on_lamp_spots)
	var module: Node = auto_free((load(MODULE) as GDScript).new())
	module.set(&"config", _cfg)
	add_child(module)
	module.call(&"place", Transform3D(Basis(Vector3.UP, 0.5), Vector3(20, 3, -40)))
	var site: CitySite = module.get(&"site")
	site.build_all()
	# Told on a drawn frame, and after a stall up to eight physics steps run before the next one.
	while _published.is_empty():
		await get_tree().process_frame
	for i in 3:
		await get_tree().physics_frame
	assert_int(_published.size()).is_equal(1)
	var spots := _published[0]
	assert_int((spots["open"] as Array).size()).is_greater(3)
	assert_int((spots["ridges"] as Array).size()).is_greater(1)
	assert_int((spots["chimneys"] as Array).size()).is_greater_equal((spots["ridges"] as Array).size())
	var space := site.get_world_3d().direct_space_state
	for spot: Dictionary in spots["open"]:
		var up := PhysicsRayQueryParameters3D.create((spot["at"] as Vector3) + Vector3.UP * 0.3, (spot["at"] as Vector3) + Vector3.UP * 100.0, PhysicsLayers.SOLID)
		assert_dict(space.intersect_ray(up)).is_empty()
	# A roof carries them: just under its ridge something is solid, just over it nothing is.
	for ridge: Dictionary in spots["ridges"]:
		var middle: Vector3 = ((ridge["from"] as Vector3) * 0.4 + (ridge["to"] as Vector3) * 0.6)
		var down := PhysicsRayQueryParameters3D.create(middle + Vector3.UP * 0.6, middle + Vector3.DOWN * 0.4, PhysicsLayers.SOLID)
		var hit := space.intersect_ray(down)
		assert_dict(hit).is_not_empty()
		assert_float((hit["position"] as Vector3).y).is_equal_approx(middle.y, 0.25)
	var id: String = site.houses.keys().filter(func(house: String) -> bool: return site.houses[house].generator == "VoxApartment" and int(site.houses[house].params.get("roof", 0)) != 2)[0]
	var house := site.houses[id]
	Net.server_broadcast(&"explosion", {"position": house.global_transform * Vector3(house.bounds().size.x * 0.2, 5.0, -float(house.plan()["depth"]) / 2.0), "radius": 2.0})
	assert_bool(house.edits().is_empty()).is_false()
	for i in 200:
		await get_tree().process_frame
		if _published.size() > 1:
			break
	EventBus.unsubscribe(&"city.life_spots", _on_lamp_spots)
	assert_int((_published[-1]["ridges"] as Array).size()).is_less((spots["ridges"] as Array).size())


func test_the_city_says_where_its_lamps_go() -> void:
	_published.clear()
	EventBus.subscribe(&"city.lamp_spots", _on_lamp_spots)
	var module: Node = auto_free((load(MODULE) as GDScript).new())
	module.set(&"config", _cfg)
	add_child(module)
	var where := Transform3D(Basis(Vector3.UP, 0.5), Vector3(20, 3, -40))
	module.call(&"place", where)
	module.call(&"publish_lamps")
	EventBus.unsubscribe(&"city.lamp_spots", _on_lamp_spots)
	assert_int(_published.size()).is_equal(1)
	var site: CitySite = module.get(&"site")
	var spots: Array = _published[0]["spots"]
	assert_int(spots.size()).is_equal((site.plan["lamps"] as Array).size())
	assert_int(spots.size()).is_greater(4)
	for i in spots.size():
		var spot: Transform3D = spots[i]
		var lamp: Dictionary = site.plan["lamps"][i]
		var local := site.global_transform.affine_inverse() * spot
		# On the pavement's top, its arm (+x) out over the street.
		assert_float(local.origin.y).is_equal_approx(CitySite.KERB, 0.001)
		var arm := local.basis * Vector3.RIGHT
		var out: Vector2 = lamp["out"]
		assert_float(Vector2(arm.x, arm.z).dot(out)).is_greater(0.99)


func test_a_blast_throws_paving_on_a_block_and_asphalt_in_the_street() -> void:
	var site := _site()
	var block: Rect2 = site.plan["blocks"][0]
	var on_block := site.global_transform * Vector3(block.get_center().x, 0.0, block.get_center().y)
	var in_street := site.global_transform * Vector3(block.position.x - 0.5, 0.0, block.get_center().y)
	assert_that(site.debris_colour_at(on_block, Vector3.UP)).is_equal(CitySite.PAVING)
	assert_that(site.debris_colour_at(in_street, Vector3.UP)).is_equal(site.call(&"_asphalt"))
	assert_float(site.debris_colour_at(site.global_transform * Vector3(5000, 0, 0), Vector3.UP).a).is_equal(0.0)
	assert_bool(site.is_in_group(&"paved")).is_true()


func _undrawn(site: CitySite) -> Array[String]:
	var out: Array[String] = []
	for node: Node in site.get_children():
		var part := node as MeshInstance3D
		if part != null and (part.mesh == null or part.mesh.get_surface_count() == 0):
			out.append(str(part.name))
	return out


func _drawn_site() -> CitySite:
	var site: CitySite = auto_free(CitySite.new())
	site.config = _cfg
	site.set(&"_visual", true)
	add_child(site)
	return site


func test_the_ground_is_all_drawn_once_nothing_is_pending() -> void:
	var site := _drawn_site()
	var until := Time.get_ticks_msec() + 20_000
	while site.pending() > 0 and Time.get_ticks_msec() < until:
		await get_tree().process_frame
	assert_int(site.pending()).is_equal(0)
	assert_array(_undrawn(site)).is_empty()
	assert_int(site.find_children("Tree*", "PartedModel", false, false).size()).is_equal((site.plan["trees"] as Array).size())


func test_laying_the_ground_at_once_leaves_none_of_it_undrawn() -> void:
	var site := _drawn_site()
	site.lay_ground()
	assert_array(_undrawn(site)).is_empty()
	for tree: PartedModel in site.find_children("Tree*", "PartedModel", false, false):
		assert_object(tree.part(&"Near")).override_failure_message("%s isn't drawn yet" % tree.name).is_not_null()


func test_a_city_that_goes_while_being_laid_leaves_no_job_behind() -> void:
	var site := _drawn_site()
	await get_tree().process_frame
	remove_child(site)
	assert_int(VoxelGround.mesh_jobs()).is_equal(0)


func test_a_street_far_off_takes_over_where_the_near_one_stops() -> void:
	var site := _site()
	site._road(Rect2(0, 0, 8, 40), false, true, 90)
	var street := site.get_node("Street90")
	var near := street.find_children("Near*", "MeshInstance3D", true, false)
	var far := street.find_children("Far*", "MeshInstance3D", true, false)
	assert_int(near.size()).is_equal(4)
	assert_int(far.size()).is_equal(4)
	for i in near.size():
		# Both are there while the one gives way to the other.
		var reach := (near[i] as MeshInstance3D).get_aabb().size.length() / 2.0
		assert_float((near[i] as MeshInstance3D).visibility_range_end - (far[i] as MeshInstance3D).visibility_range_begin).is_greater_equal(WetGround.CHANGE + reach * 2.0 - 0.5)
		assert_vector((near[i] as Node3D).position).is_equal((far[i] as Node3D).position)
		assert_float((far[i] as MeshInstance3D).mesh.get_aabb().size.z).is_equal_approx(10.0, 0.2)
