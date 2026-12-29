extends GdUnitTestSuite
## Where the city's guards stand: behind street windows on upper floors, on flat roofs, at
## block corners on the pavement, and patrolling round blocks; the same for the same seed.

const COUNTS := {"window_posts": 8, "roof_posts": 3, "corner_posts": 4, "patrols": 2}


func _plan() -> Dictionary:
	var cfg: Dictionary = Data.load_json("res://modules/city/data/city.json")
	return CityLayout.make(cfg, int(cfg["seed"]))


func _spots(seed := 3) -> Dictionary:
	return CityGuards.spots(_plan(), COUNTS, seed)


func test_same_seed_same_guards() -> void:
	assert_str(var_to_str(_spots(3))).is_equal(var_to_str(_spots(3)))
	assert_str(var_to_str(_spots(3))).is_not_equal(var_to_str(_spots(4)))


func test_window_posts_are_inside_a_building_behind_its_street_wall_looking_out() -> void:
	var s := _spots()
	var windows: Array = s["windows"]
	assert_int(windows.size()).is_equal(8)
	for w: Dictionary in windows:
		var at: Vector3 = w["at"]
		var b: Dictionary = w["building"]
		var foot: Rect2 = b["footprint"]
		assert_bool(foot.has_point(Vector2(at.x, at.z))).is_true()
		# Above the ground floor.
		assert_float(at.y).is_greater(VoxApartment.STOREY)
		# Looking the way the building faces (its street).
		var look := Vector3.FORWARD.rotated(Vector3.UP, float(w["yaw"]))
		var facing: Vector2 = b["facing"]
		assert_float(Vector2(look.x, look.z).dot(facing)).is_greater(0.99)


func test_corner_posts_and_patrols_are_on_pavements() -> void:
	var s := _spots()
	var plan := _plan()
	var on_pavement := func(p: Vector3) -> bool:
		for block: Rect2 in plan["blocks"]:
			if block.has_point(Vector2(p.x, p.z)):
				for b: Dictionary in plan["buildings"]:
					if (b["footprint"] as Rect2).has_point(Vector2(p.x, p.z)):
						return false
				return true
		return false
	assert_int((s["corners"] as Array).size()).is_equal(4)
	for c: Dictionary in s["corners"]:
		assert_bool(on_pavement.call(c["at"])).is_true()
	assert_int((s["routes"] as Array).size()).is_equal(2)
	for route: Array in s["routes"]:
		assert_int(route.size()).is_greater_equal(4)
		for p: Vector3 in route:
			assert_bool(on_pavement.call(p)).is_true()


func test_roof_posts_only_on_flat_roofs_with_the_street_in_range() -> void:
	var s := CityGuards.spots(_plan(), {"roof_posts": 50}, 3)
	assert_int((s["roofs"] as Array).size()).is_greater(0)
	for r: Dictionary in s["roofs"]:
		var b: Dictionary = r["building"]
		if b.get("generator", "") == "VoxOffice":
			assert_float(float((b["params"] as Dictionary)["floors"])).is_less_equal(CityGuards.HIGHEST_ROOF)
		else:
			assert_float(float((b["params"] as Dictionary)["roof"])).is_equal(2.0)


func test_towers_have_guards_on_floors_and_roofs_that_are_there() -> void:
	var all := CityGuards.spots(_plan(), {"window_posts": 500, "roof_posts": 50, "corner_posts": 0, "patrols": 0}, 3)
	var gen := VoxOffice.new()
	var posts := 0
	for kind: String in ["windows", "roofs"]:
		for spot: Dictionary in all[kind]:
			var b: Dictionary = spot["building"]
			if b.get("generator", "") != "VoxOffice":
				continue
			posts += 1
			var layout := gen.layout(b["params"])
			var centre := (b["footprint"] as Rect2).get_center()
			var at: Vector3 = spot["at"]
			var local := Basis(Vector3.UP, -float(b["yaw"])) * (at - Vector3(centre.x, CitySite.KERB, centre.y))
			var levels: Array = layout["levels"]
			var storey := levels.size() - 1
			if kind == "windows":
				storey = levels.find_custom(func(l: float) -> bool: return absf(l - local.y) < 0.01)
				assert_int(storey).is_between(2, CityGuards.HIGHEST_POST)
			else:
				assert_float(local.y).is_equal_approx(float(layout["eaves"]), 0.01)
			var outline: Rect2 = (layout["outlines"] as Array)[storey]
			assert_bool(outline.has_point(Vector2(local.x, local.z))).is_true()
	assert_int(posts).is_greater(8)


func test_a_patrol_passes_two_shelters_on_one_edge_in_the_order_it_meets_them() -> void:
	var block := Rect2(0.0, 0.0, 40.0, 40.0)
	var shelter := func(x: float) -> Dictionary:
		return {"generator": "VoxStreetProp", "params": {"kind": float(VoxStreetProp.BUS_SHELTER)}, "foot": Rect2(x, 0.05, 3.8, 1.4)}
	var route := CityGuards.round_block(block, block.grow(-CityGuards.ROUTE_INSET), [shelter.call(26.0), shelter.call(9.0)])
	assert_int(route.size()).is_equal(12)
	for i in range(1, 9):
		assert_float((route[i] as Vector3).x).is_greater((route[i - 1] as Vector3).x)
