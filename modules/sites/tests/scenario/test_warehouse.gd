extends GdUnitTestSuite
## The BLÅGUL warehouses (#643): alike on two builds of the map, beside a road, nothing in
## them stands in anything else, there is a way in to every crate, and the crates roll and
## refill from a table of their own.

const INVENTORY := "res://modules/inventory/inventory_module.gd"
const FOOD := "res://modules/food/food_module.gd"
const MODULE := "res://modules/sites/sites_module.gd"
const BLAAGUL := ["koettbollar", "lingonsylt", "snabbmiddag", "korv", "dajmtarta", "vatten", "insexnyckel", "spare_screw"]
## The walker the way in is measured with: half a shoulder's width and a head's height.
const SHOULDER := 0.4
const STEP := 0.25
const STEP_UP := 0.55


class Ground:
	extends Node
	var sites: Array[Dictionary] = []

	func map_site_list() -> Array[Dictionary]:
		return sites


func after() -> void:
	WorldMaps.clear()


func _config() -> Dictionary:
	return Data.load_json(SiteLayout.CONFIG)


func _site(centre := Vector3.ZERO) -> Dictionary:
	return {"kind": "warehouse", "centre": centre, "toward": Vector3.FORWARD, "footprint": Rect2(centre.x - 32, centre.z - 32, 64, 64)}


## One site laid out as drawn and one flipped left to right: which it is comes from where
## the site stands.
func _both_ways() -> Array[Dictionary]:
	var first := _site()
	var side := _first_crate_on_the_left(first)
	for i in range(1, 50):
		var other := _site(Vector3(i * 100.0, 0.0, 0.0))
		if _first_crate_on_the_left(other) != side:
			return [first, other]
	fail("no site is flipped")
	return [first]


func _first_crate_on_the_left(site: Dictionary) -> bool:
	return ((SiteLayout.crates([site], _config())[0]["at"] as Vector3) - (site["centre"] as Vector3)).x < 0.0


## Every piece's collision as boxes in the site's frame, each with its piece's number.
func _boxes(plan: Array[Dictionary]) -> Array:
	var out := []
	for i in plan.size():
		var gen := VoxCatalog.by_name(str(plan[i]["generator"]))
		for box: AABB in gen.call(&"collision", plan[i]["params"]):
			out.append([i, (plan[i]["transform"] as Transform3D) * box])
	return out


func test_every_shipped_map_has_warehouses_by_a_road_alike_on_two_builds() -> void:
	for map: String in ["grassland", "mixed"]:
		var recipe: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://modules/world/data/maps/%s.json" % map))
		for seed_value in [1, 5]:
			var found: Array[Array] = []
			for build in 2:
				var world := MapRender.build(recipe, seed_value)
				var here := []
				for site: Dictionary in (world["sites"] as MapSites).sites():
					if site["kind"] == "warehouse":
						var c: Vector2 = site["centre"]
						here.append([c, site["level"]])
						assert_float((world["remoteness"] as MapRemoteness).road_distance(c.x, c.y)).is_less_equal(120.0)
				found.append(here)
			assert_int(found[0].size()).override_failure_message("%s %d has no warehouse" % [map, seed_value]).is_greater(0)
			assert_array(found[1]).is_equal(found[0])


func test_nothing_in_a_warehouse_stands_in_anything_else() -> void:
	for site in _both_ways():
		_nothing_overlaps(SiteLayout.plan([site], _config()))


func _nothing_overlaps(plan: Array[Dictionary]) -> void:
	var boxes := _boxes(plan)
	for a in boxes.size():
		for b in range(a + 1, boxes.size()):
			if boxes[a][0] == boxes[b][0]:
				continue
			var shared: AABB = (boxes[a][1] as AABB).intersection(boxes[b][1])
			var deep := minf(shared.size.x, minf(shared.size.y, shared.size.z)) if (boxes[a][1] as AABB).intersects(boxes[b][1]) else 0.0
			assert_float(deep).override_failure_message("%s and %s overlap at %s" % [plan[boxes[a][0]]["generator"], plan[boxes[b][0]]["generator"], shared]).is_less(0.02)


## Walks a grid of steps from the car park: up a step at a time, never through a box.
func test_every_crate_stands_on_a_floor_and_can_be_walked_to() -> void:
	for site in _both_ways():
		_crates_can_be_reached(site)


func _crates_can_be_reached(site: Dictionary) -> void:
	var centre: Vector3 = site["centre"]
	var boxes := _boxes(SiteLayout.plan([site], _config())).map(func(b: Array) -> AABB: return AABB((b[1] as AABB).position - centre, (b[1] as AABB).size))
	var crates := SiteLayout.crates([site], _config())
	assert_int(crates.size()).is_greater(4)
	var reached: Dictionary[Vector2i, float] = {Vector2i(0, roundi(-30.0 / STEP)): 0.0}
	var open: Array[Vector2i] = [Vector2i(0, roundi(-30.0 / STEP))]
	while not open.is_empty():
		var from: Vector2i = open.pop_back()
		for by: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var to := from + by
			if reached.has(to) or absi(to.x) > roundi(31.0 / STEP) or absi(to.y) > roundi(31.0 / STEP):
				continue
			var floor_y := _stand(Vector2(to) * STEP, reached[from], boxes)
			if not is_nan(floor_y):
				reached[to] = floor_y
				open.append(to)
	for crate in crates:
		var at: Vector3 = (crate["at"] as Vector3) - centre
		var under := boxes.any(func(b: AABB) -> bool: return absf(b.end.y - at.y) < 0.01 and minf(b.size.x, b.size.z) > 0.9 and Rect2(b.position.x, b.position.z, b.size.x, b.size.z).grow(-0.4).has_point(Vector2(at.x, at.z)))
		assert_bool(under).override_failure_message("nothing under the crate at %s" % at).is_true()
		var own := AABB(at + Vector3(-0.55, 0.05, -0.55), Vector3(1.1, 0.6, 1.1))
		assert_bool(boxes.any(func(b: AABB) -> bool: return b.intersects(own))).override_failure_message("the crate at %s stands in something" % at).is_false()
		var near := reached.keys().any(func(c: Vector2i) -> bool: return (Vector2(c) * STEP).distance_to(Vector2(at.x, at.z)) < 1.5 and absf(reached[c] - at.y) < 0.6)
		assert_bool(near).override_failure_message("no way to the crate at %s" % at).is_true()


## Where feet end up stepping to `at` from height `from`, or NAN when it is blocked.
func _stand(at: Vector2, from: float, boxes: Array) -> float:
	var top := 0.0
	var foot := Rect2(at - Vector2.ONE * SHOULDER, Vector2.ONE * SHOULDER * 2.0)
	for box: AABB in boxes:
		if foot.intersects(Rect2(box.position.x, box.position.z, box.size.x, box.size.z)) and box.position.y < from + 1.8:
			if box.end.y > from + STEP_UP:
				return NAN
			top = maxf(top, box.end.y)
	return top


func test_a_warehouses_crates_roll_and_refill_from_their_own_table() -> void:
	var ground: Ground = auto_free(Ground.new())
	ground.sites = [_site()]
	ground.add_to_group(&"ground")
	add_child(ground)
	var inventory: Node = auto_free((load(INVENTORY) as GDScript).new())
	add_child(inventory)
	add_child(auto_free((load(FOOD) as GDScript).new()))
	inventory.call(&"server_spawn_crate", Vector3(100, 0, 100))
	var sites: Node = auto_free((load(MODULE) as GDScript).new())
	add_child(sites)
	sites.call(&"_on_world_ready", {})
	var blue := get_tree().get_nodes_in_group(&"crates").filter(func(c: Node) -> bool: return c.get_meta(&"loot_table", "") == "warehouse")
	assert_int(blue.size()).is_equal(SiteLayout.crates([_site()], _config()).size())
	for crate: LootCrate in blue:
		var held: Array = inventory.call(&"crate_contents", crate)
		assert_int(held.size()).is_greater(2)
		for item: String in held:
			assert_array(BLAAGUL).contains([item])
	var state: Dictionary = inventory.call(&"server_world_state")
	var last: Dictionary = (state["crates"] as Array)[-1]
	inventory.call(&"server_restore_world", {"loot": [], "crates": [{"index": last["index"], "items": [], "data": [], "refill_seconds": 0.01}]})
	assert_array(inventory.call(&"crate_contents", blue[-1])).is_empty()
	inventory.call(&"_physics_process", 0.1)
	var again: Array = inventory.call(&"crate_contents", blue[-1])
	assert_int(again.size()).is_greater(2)
	for item: String in again:
		assert_array(BLAAGUL).contains([item])


func test_a_crate_asked_for_a_table_nobody_brought_holds_what_any_does() -> void:
	var inventory: Node = auto_free((load(INVENTORY) as GDScript).new())
	add_child(inventory)
	var crate: LootCrate = inventory.call(&"server_spawn_crate", Vector3.ZERO, &"warehouse")
	assert_str(crate.get_meta(&"loot_table")).is_equal("crates")
	assert_array(inventory.call(&"crate_contents", crate)).is_not_empty()


func test_the_car_park_and_floor_are_kept_clear_of_grass_but_not_painted_as_dirt() -> void:
	var bare := SiteLayout.yards([_site()], _config()).filter(func(y: Dictionary) -> bool: return y["bare"])
	assert_int(bare.size()).is_equal(1)
	var store := VoxWarehouse.footprint({"width": 40.0, "depth": 30.0, "docks": 3, "car_park": 16.0})
	assert_bool((bare[0]["rect"] as Rect2).encloses(Rect2(store.position.x, store.position.z + 8.0, store.size.x, store.size.z))).is_true()
	var scenery: SceneryScatter = auto_free(SceneryScatter.new())
	var ground: Painted = auto_free(Painted.new())
	ground.add_to_group(&"ground")
	add_child(ground)
	add_child(scenery)
	scenery.set_yards_for(&"sites", SiteLayout.yards([_site()], _config()))
	assert_int(ground.lanes.size()).is_equal(1)
	var yards: Array[Rect2] = scenery.get(&"_yard_rects")
	assert_bool(yards.any(func(r: Rect2) -> bool: return r.grow(0.5).has_point(Vector2(10.0, -20.0)))).is_true()


class Painted:
	extends Node
	var lanes: Array = []

	func set_lanes_for(_owner: StringName, yards: Array) -> void:
		lanes = yards
