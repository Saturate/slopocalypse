extends GdUnitTestSuite
## Every faction gets a base of its own, and everyone posted there stands inside its walls,
## off what is built there.

const CONFIG := "res://modules/bases/data/bases.json"
const FACTIONS := ["militia", "regulars", "scavengers"]
const HALF := 23.8
## A soldier's half width: how far from a wall or a sandbag a post has to be.
const BODY := 0.3


func _site(kind: String, x: float, toward := Vector3.FORWARD) -> Dictionary:
	return {"kind": kind, "centre": Vector3(x, 12.0, 40.0), "toward": toward}


func _config() -> Dictionary:
	return Data.load_json(CONFIG)


func test_the_shipped_data_has_every_field() -> void:
	assert_bool(BasePlan.valid(CONFIG, _config())).is_true()


func test_a_field_missing_deeper_down_is_reported() -> void:
	Log.begin_capture()
	for broken: Callable in [
		func(cfg: Dictionary) -> void: (cfg["replace"] as Dictionary).erase("seconds"),
		func(cfg: Dictionary) -> void: (cfg["posts"][0] as Dictionary).erase("yaw"),
		func(cfg: Dictionary) -> void: cfg["posts"][0]["at"] = [1.0, 2.0],
		func(cfg: Dictionary) -> void: cfg["routes"] = [[]],
		func(cfg: Dictionary) -> void: (cfg["squads"]["carry"] as Dictionary).erase("loot"),
		func(cfg: Dictionary) -> void: cfg["flag"]["cloth"] = [1.0]]:
		var cfg := _config().duplicate(true)
		broken.call(cfg)
		assert_bool(BasePlan.valid(CONFIG, cfg)).is_false()
	Log.end_capture()


func test_both_shipped_maps_have_a_base_for_each_faction() -> void:
	assert_bool(WorldMaps.select_default()).is_true()
	var seed_value := WorldMaps.seed_value()
	for recipe: String in ["grassland", "mixed"]:
		WorldMaps.clear()
		WorldMaps.select(recipe, seed_value)
		var bases := BasePlan.of(WorldMaps.shape().site_list(), FACTIONS)
		assert_int(bases.size()).override_failure_message("%s has %d bases" % [recipe, bases.size()]).is_equal(3)
	WorldMaps.clear()


func test_each_of_three_bases_has_a_faction_of_its_own() -> void:
	var bases := BasePlan.of([_site("base", 0.0), _site("farm", 100.0), _site("base", 600.0), _site("base", 1200.0)], FACTIONS)
	assert_array(bases.map(func(b: Dictionary) -> int: return b["site"])).is_equal([0, 2, 3])
	assert_array(bases.map(func(b: Dictionary) -> String: return b["faction"])).contains_exactly_in_any_order(FACTIONS)


func test_every_machine_deals_them_out_alike() -> void:
	var sites := [_site("base", 10.0), _site("base", 600.0)]
	assert_array(BasePlan.of(sites, FACTIONS)).is_equal(BasePlan.of(sites, FACTIONS))


func test_no_factions_or_no_base_sites_is_no_bases() -> void:
	assert_array(BasePlan.of([_site("base", 0.0)], [])).is_empty()
	assert_array(BasePlan.of([_site("farm", 0.0)], FACTIONS)).is_empty()


func test_the_garrison_turns_with_its_site() -> void:
	var cfg := {"posts": [{"at": [0.0, 0.0, -10.0], "yaw": 0.0}], "routes": [[[1.0, 0.0, 0.0], [2.0, 0.0, 0.0]]]}
	for toward: Vector3 in [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT]:
		var base := BasePlan.of([_site("base", 100.0, toward)], FACTIONS)[0]
		var men := BasePlan.garrison(base["frame"], cfg)
		assert_vector(men[0]["at"]).is_equal_approx(Vector3(100.0, 12.0, 40.0) + toward * 10.0, Vector3.ONE * 0.001)
		assert_vector(Basis(Vector3.UP, float(men[0]["yaw"])) * Vector3.FORWARD).is_equal_approx(toward, Vector3.ONE * 0.001)
		assert_int((men[1]["route"] as Array).size()).is_equal(2)


func test_nobody_is_posted_outside_the_walls_or_inside_a_sandbag() -> void:
	var men := BasePlan.garrison(Transform3D.IDENTITY, _config())
	assert_int(men.size()).is_greater(6)
	var solid := _solid()
	for man in men:
		for at: Vector3 in [man["at"]] + (man["route"] as Array):
			assert_float(maxf(absf(at.x), absf(at.z))).is_less(HALF)
			assert_bool(_free(at, solid)).override_failure_message("someone stands in something at %s" % at).is_true()


func test_the_ways_they_walk_are_clear() -> void:
	var solid := _solid()
	for route: Array in _config()["routes"]:
		for i in route.size():
			var a := BasePlan.point(route[i])
			var b := BasePlan.point(route[(i + 1) % route.size()])
			for step in 41:
				var at := a.lerp(b, step / 40.0)
				assert_bool(_free(at, solid)).override_failure_message("the way from %s to %s runs into something at %s" % [a, b, at]).is_true()


func test_squads_get_out_through_the_gate() -> void:
	var solid := _solid()
	var muster: Array = _config()["squads"]["muster"]
	for side: float in [-1.0, 1.0]:
		var way: Array = muster + [[side * float(_config()["squads"]["beside_road"]), 0.0, -30.0]]
		for i in range(1, way.size()):
			for step in 41:
				var at := BasePlan.point(way[i - 1]).lerp(BasePlan.point(way[i]), step / 40.0)
				assert_bool(_free(at, solid)).override_failure_message("something stands at %s" % at).is_true()


## What stands in the yard, as ground rectangles in the layout's own frame. Sheds count whole:
## those posted inside one are left out by their floor's height.
func _solid() -> Array[Dictionary]:
	var layout: Dictionary = (Data.load_json(SiteLayout.CONFIG) as Dictionary)["kinds"]["base"]
	assert_bool(bool(layout.get("mirror", false))).override_failure_message("posts are not mirrored with the pieces").is_false()
	var out: Array[Dictionary] = []
	for piece: Dictionary in layout["pieces"]:
		var generator := str(piece["generator"])
		var frame := SiteLayout.piece_transform(piece, false)
		var boxes: Array = []
		if generator == "VoxBarricade":
			boxes = VoxBarricade.collision(piece["params"])
		elif generator == "VoxLookoutTower":
			boxes = VoxLookoutTower.collision(piece["params"])
		elif generator in ["VoxHarbourProp", "VoxStreetProp", "VoxSupplyCrate", "VoxWall"]:
			var model := VoxCatalog.by_name(generator).build(piece["params"])
			var size := Vector3(model.cells()) * model.voxel_size()
			boxes = [AABB(Vector3(-size.x / 2.0, 0.0, -size.z / 2.0), size)]
		elif generator == "VoxShed":
			var size := Vector2(float(piece["params"]["width"]), float(piece["params"]["depth"]))
			boxes = [AABB(Vector3(-size.x / 2.0, 0.0, -size.y / 2.0), Vector3(size.x, 3.0, size.y))]
		for box: AABB in boxes:
			out.append({"box": frame * box, "shed": generator == "VoxShed"})
	return out


func _free(at: Vector3, solid: Array[Dictionary]) -> bool:
	var body := AABB(at + Vector3(-BODY, 0.15, -BODY), Vector3(BODY * 2.0, 1.6, BODY * 2.0))
	return not solid.any(func(s: Dictionary) -> bool:
		return (s["box"] as AABB).intersects(body) and not (s["shed"] and at.y > 0.05))
