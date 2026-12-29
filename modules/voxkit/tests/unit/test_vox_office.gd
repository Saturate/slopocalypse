extends GdUnitTestSuite
## The office tower: people get from the street to every floor and out onto its roofs, its
## faces look nothing like each other, and what it says about itself is what it builds.

const STEP := 0.3
const TALL := 1.8
## A person is this many voxels either side of the one they stand on.
const REACH := 1

var _gen := VoxOffice.new()


func _solid(model: VoxelModel, box: AABB) -> int:
	var copy := model.copy_box(box.position, box.end)
	return (copy["model"] as VoxelModel).voxel_count() if copy.has("model") else 0


func test_stairs_climb_to_every_floor_and_the_roof_in_steps_people_can_take() -> void:
	for voxel: float in [0.15, 0.2, 0.25]:
		var plan := _gen.layout({"floors": 20.0, "voxel": voxel})
		var levels: Array[float] = plan["levels"]
		assert_int(levels.size()).is_equal(20)
		var stops: Array[float] = levels.duplicate()
		stops.append(plan["eaves"])
		var steps: Array[AABB] = plan["steps"]
		var at := levels[0]
		var reached: Array[float] = [at]
		for step in steps:
			var rise := step.end.y - at
			assert_float(rise).override_failure_message("a step of %.2f m at %.1f m" % [rise, at]).is_between(0.05, STEP)
			at = step.end.y
			reached.append(at)
		for stop in stops:
			assert_bool(reached.any(func(y: float) -> bool: return absf(y - stop) < 0.01)).override_failure_message("no step ends at %.2f m" % stop).is_true()


## Walks the built model from the pavement as a person would: up or down no more than a step
## at a time, with room for head and shoulders. Gives the heights stood at, by place.
func _walk(model: VoxelModel, from: Vector3) -> Dictionary[Vector3i, bool]:
	var v := model.voxel_size()
	var cells := model.cells()
	var tall := ceili(TALL / v)
	var up := floori(STEP / v + 0.001)
	var room := func(at: Vector3i) -> bool:
		for x in range(at.x - REACH, at.x + REACH + 1):
			for z in range(at.z - REACH, at.z + REACH + 1):
				for y in range(at.y + up + 1, at.y + tall):
					if model.is_filled(x, y, z):
						return false
		return true
	var seen: Dictionary[Vector3i, bool] = {}
	var start := model.cell_of(from)
	var queue: Array[Vector3i] = [start]
	seen[start] = true
	while not queue.is_empty():
		var at: Vector3i = queue.pop_back()
		for way: Vector3i in [Vector3i.LEFT, Vector3i.RIGHT, Vector3i.FORWARD, Vector3i.BACK]:
			var next := at + way
			if next.x < 1 or next.z < 1 or next.x >= cells.x - 1 or next.z >= cells.z - 1:
				continue
			for y in range(at.y + up, at.y - up - 1, -1):
				var to := Vector3i(next.x, y, next.z)
				if y < 0 or model.is_filled(to.x, y, to.z) or (y > 0 and not model.is_filled(to.x, y - 1, to.z)):
					continue
				if not seen.has(to) and room.call(to):
					seen[to] = true
					queue.append(to)
				break
	return seen


func test_people_walk_in_from_the_street_and_up_to_every_floor_and_roof() -> void:
	for values: Dictionary in [
		{"floors": 6.0, "face": 0.0, "seed": 2.0},
		{"floors": 7.0, "face": 1.0, "podium": 1.0, "seed": 4.0},
		{"floors": 8.0, "face": 2.0, "podium": 1.0, "top": 1.0, "seed": 6.0},
		{"floors": 6.0, "face": 0.0, "length": 18.0, "depth": 16.0, "seed": 8.0},
	]:
		var plan := _gen.layout(values)
		var model := _gen.build(values)
		var door: Vector3 = plan["doors"][0]
		var seen := _walk(model, Vector3(door.x, 0.05, door.z - 1.0))
		var places: Dictionary[int, int] = {}
		for at: Vector3i in seen:
			var before: int = places.get(at.y, 0)
			places[at.y] = before + 1
		var v := model.voxel_size()
		var stops: Array[float] = (plan["levels"] as Array[float]).duplicate()
		stops.append(plan["eaves"])
		for k in stops.size():
			var o: Rect2 = (plan["outlines"] as Array[Rect2])[mini(k, stops.size() - 2)]
			var stood: int = places.get(roundi(stops[k] / v), 0)
			var area := stood * v * v
			assert_float(area).override_failure_message("%s: %.0f of %.0f m2 reached on level %d" % [values, area, o.get_area(), k]).is_greater(o.get_area() * 0.5)
		# Every roof a step leaves has a door onto it.
		for k in range(1, stops.size() - 1):
			var under: Rect2 = plan["outlines"][k - 1]
			var over: Rect2 = plan["outlines"][k]
			if is_equal_approx(under.get_area(), over.get_area()):
				continue
			var outside := 0
			for at: Vector3i in seen:
				var place := (Vector2(at.x, at.z) + Vector2.ONE * 0.5 - Vector2(model.cells().x, model.cells().z) / 2.0) * v
				if at.y == roundi(stops[k] / v) and not over.grow(0.4).has_point(place):
					outside += 1
			assert_int(outside).override_failure_message("%s: no way out onto the roof at level %d" % [values, k]).is_greater(100)


func test_the_entrance_and_the_doors_onto_the_roof_are_open() -> void:
	var values := {"floors": 6.0}
	var plan := _gen.layout(values)
	var model := _gen.build(values)
	var door: Vector3 = plan["doors"][0]
	assert_int(_solid(model, AABB(Vector3(door.x - 0.9, float(plan["ground"]) + 0.05, door.z - 1.0), Vector3(1.8, 2.2, 3.0)))).is_equal(0)
	for way: Vector3 in plan["roof_doors"]:
		assert_int(_solid(model, AABB(way - Vector3(0.45, 1.0, 0.5), Vector3(0.9, 1.9, 1.0)))).is_equal(0)


func test_the_lift_shaft_is_open_from_the_car_to_the_top() -> void:
	for depth: float in [16.0, 18.0, 26.0]:
		var values := {"floors": 12.0, "depth": depth}
		var shaft: AABB = _gen.layout(values)["shaft"]
		var model := _gen.build(values)
		var above := AABB(shaft.position + Vector3(0.05, 3.0, 0.05), shaft.size - Vector3(0.1, 3.1, 0.1))
		assert_int(_solid(model, above)).override_failure_message("something in the shaft of a tower %.0f m deep" % depth).is_equal(0)


func test_every_window_it_lists_is_glass_that_eyes_and_rounds_pass() -> void:
	var glass := VoxMaterials.index_of("window_glass")
	for face in VoxOffice.FACES.size():
		var values := {"floors": 8.0, "face": float(face), "podium": 1.0, "seed": 9.0}
		var model := _gen.build(values)
		var windows := _gen.windows(values)
		assert_int(windows.size()).is_greater(100)
		var ends := 0
		for window in windows:
			var at: Vector3 = window["at"]
			var size: Vector2 = window["size"]
			var side: float = window["side"]
			if window.has("across"):
				ends += 1
				var way := float(window["across"])
				var end := AABB(Vector3(at.x - (0.24 if way > 0.0 else 0.0), at.y, at.z - size.x / 2.0), Vector3(0.24, size.y, size.x)).grow(-0.02)
				assert_int(model.count_material(end.position, end.end, glass)).override_failure_message("face %d: no glass at %s" % [face, at]).is_equal(roundi(size.x * size.y / 0.04))
				continue
			var pane := AABB(Vector3(at.x - size.x / 2.0, at.y, at.z - (0.24 if side > 0.0 else 0.0)), Vector3(size.x, size.y, 0.24)).grow(-0.02)
			var cells := roundi(size.x * size.y / 0.04)
			assert_int(model.count_material(pane.position, pane.end, glass)).override_failure_message("face %d: no glass at %s" % [face, at]).is_equal(cells)
			# Nothing in front of it, or a lit pane would hang inside a wall.
			var front := Vector3(at.x, at.y + size.y / 2.0, at.z + side * 0.1)
			assert_float(model.colour_at(front).a).override_failure_message("face %d: %s is walled up" % [face, at]).is_equal(0.0)
		assert_int(ends).is_greater(0)


func test_the_plan_says_where_the_building_is() -> void:
	for podium in 2:
		var values := {"floors": 14.0, "podium": float(podium), "top": 1.0, "length": 33.0, "depth": 21.0}
		var plan := _gen.layout(values)
		var outlines: Array[Rect2] = plan["outlines"]
		assert_float(outlines[0].size.x).is_equal_approx(33.0, 0.21)
		assert_float(outlines[0].size.y).is_equal_approx(21.0, 0.21)
		assert_float(float(plan["length"])).is_equal_approx(33.0, 0.21)
		assert_float(outlines[13].get_area()).is_less(outlines[0].get_area())
		var core: AABB = plan["core"]
		var over := Rect2(core.position.x, core.position.z, core.size.x, core.size.z)
		for o in outlines:
			assert_bool(o.encloses(over)).is_true()
		var model := _gen.build(values)
		assert_float(model.cells().y * model.voxel_size()).is_greater(float(plan["eaves"]) + VoxOffice.HEADHOUSE)


func test_the_faces_are_far_apart_in_colour_and_glass() -> void:
	var glass := VoxMaterials.index_of("window_glass")
	var shares: Array[float] = []
	var lights: Array[float] = []
	for face in VoxOffice.FACES.size():
		var values := {"floors": 8.0, "face": float(face), "seed": 1.0}
		var model := _gen.build(values)
		var plan := _gen.layout(values)
		var o: Rect2 = plan["outlines"][4]
		var level: float = plan["levels"][4]
		var panes := model.count_material(Vector3(o.position.x, level, o.position.y), Vector3(o.end.x, level + VoxOffice.STOREY, o.position.y + 0.6), glass)
		shares.append(panes * 0.04 / (o.size.x * VoxOffice.STOREY))
		var wall := model.colour_at(Vector3(o.position.x + 0.5, level + 0.1, o.position.y + (0.3 if face == VoxOffice.Face.GLASS else 0.1)))
		assert_float(wall.a).is_greater(0.0)
		lights.append(wall.get_luminance())
	assert_float(shares[VoxOffice.Face.GLASS]).is_greater(shares[VoxOffice.Face.BANDS] * 1.3)
	assert_float(shares[VoxOffice.Face.BANDS]).is_greater(shares[VoxOffice.Face.PANELS] * 1.3)
	assert_float(lights[VoxOffice.Face.BANDS]).is_greater(lights[VoxOffice.Face.GLASS] + 0.3)


func test_nothing_on_it_is_flat_white() -> void:
	for face in VoxOffice.FACES.size():
		for seed in 4:
			var colours := _gen.build({"floors": 6.0, "face": float(face), "seed": float(seed)}).mesh_arrays()[Mesh.ARRAY_COLOR] as PackedColorArray
			var brightest := 0.0
			for colour in colours:
				brightest = maxf(brightest, minf(colour.r, minf(colour.g, colour.b)))
			assert_float(brightest).is_less(0.9)


func test_a_seed_gives_one_tower_and_another_seed_another() -> void:
	var values := {"floors": 9.0, "podium": 1.0, "seed": 12.0}
	assert_int(_gen.build(values).grid_hash()).is_equal(_gen.build(values).grid_hash())
	assert_int(_gen.build(values).grid_hash()).is_not_equal(_gen.build(values.merged({"seed": 13.0}, true)).grid_hash())
