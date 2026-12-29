extends GdUnitTestSuite
## The apartment block: its parameters change the building they say they do, the stairs
## climb every storey with room to walk, and every stairwell has a way in from the street.

var _gen := VoxApartment.new()


## Filled voxels whose centres are inside the box.
func _solid(model: VoxelModel, box: AABB) -> int:
	var copy: Dictionary = model.copy_box(box.position, box.end)
	return (copy["model"] as VoxelModel).voxel_count()


func test_a_gateway_cuts_an_arched_way_through_the_ground_floor_between_stairwells() -> void:
	var values := {"stairwells": 2.0, "floors": 3.0, "basement": 1.0, "gateway": 1.0, "gateway_width": 3.0, "gateway_height": 3.2, "elevators": 0.0, "interior": 2.0}
	var plan := _gen.layout(values)
	var gate: AABB = plan["gateway"]
	var d := float(plan["depth"])
	assert_float(gate.size.x).is_equal_approx(3.0, 0.01)
	assert_float(gate.end.y).is_equal_approx(3.2, 0.01)
	assert_float(gate.position.y).is_equal(0.0)
	assert_float(gate.size.z).is_equal_approx(d, 0.01)
	# Clear of both stairwells, so every flat keeps its way in.
	for bay: Vector2 in plan["bays"]:
		assert_bool(gate.position.x >= bay.y + 0.5 or gate.end.x <= bay.x - 0.5).is_true()
	assert_float(gate.get_center().x).is_equal_approx(VoxApartment.gateway_x(_gen.with_defaults(values)), 0.001)
	var model := _gen.build(values)
	var cx := gate.get_center().x
	# Open from the street right through to the courtyard, head high across its middle.
	assert_int(_solid(model, AABB(Vector3(cx - 1.2, 0.05, -d / 2.0 - 1.0), Vector3(2.4, 2.4, d + 2.0)))).is_equal(0)
	# Walled off from the flats either side, and the first floor runs on over it.
	for x: float in [gate.position.x - 0.2, gate.end.x + 0.05]:
		assert_int(_solid(model, AABB(Vector3(x, 1.2, -1.0), Vector3(0.15, 1.5, 2.0)))).is_greater(0)
	var first := float((plan["levels"] as Array)[1])
	assert_int(_solid(model, AABB(Vector3(cx - 0.5, gate.end.y + 0.05, -1.0), Vector3(1.0, first - gate.end.y - 0.1, 2.0)))).is_greater(0)


func test_a_gateway_needs_two_stairwells_and_stays_under_the_first_floor() -> void:
	assert_bool((_gen.layout({"stairwells": 2.0})["gateway"] as AABB).size == Vector3.ZERO).is_true()
	assert_bool((_gen.layout({"stairwells": 1.0, "gateway": 1.0})["gateway"] as AABB).size == Vector3.ZERO).is_true()
	var low := _gen.layout({"stairwells": 3.0, "basement": 0.0, "gateway": 1.0, "gateway_height": 3.4})
	var gate: AABB = low["gateway"]
	assert_float(gate.end.y).is_less_equal(float((low["levels"] as Array)[1]) - VoxApartment.SLAB + 0.001)
	# Picks a gap between stairwells even when asked for one past the end.
	var far := _gen.layout({"stairwells": 3.0, "gateway": 1.0, "gateway_at": 3.0})
	var bays: Array = far["bays"]
	assert_float((far["gateway"] as AABB).get_center().x).is_equal_approx(((bays[1] as Vector2).y + (bays[2] as Vector2).x) / 2.0, 0.001)


func test_walls_come_in_brick_and_in_white_pale_grey_and_ochre_render() -> void:
	for name: String in ["Yellow brick", "Red brick", "White render", "Pale grey render", "Ochre render"]:
		assert_bool(VoxApartment.WALLS.has(name)).override_failure_message(name).is_true()
	assert_int(VoxApartment.WALL_COLOURS.size()).is_equal(VoxApartment.WALLS.size())
	var ochre := VoxApartment.WALLS.find("Ochre render")
	var plan := _gen.layout({"walls": float(ochre)})
	var model := _gen.build({"walls": float(ochre), "seed": 3.0})
	# The block's end wall, between the window rows.
	var at := Vector3(-float(plan["length"]) / 2.0 + 0.08, float((plan["levels"] as Array)[0]) + 2.5, 0.0)
	var colour := model.colour_at(at)
	var want: Color = VoxApartment.WALL_COLOURS[ochre]
	assert_float(Vector3(colour.r - want.r, colour.g - want.g, colour.b - want.b).length()).is_less(0.08)


func test_more_floors_make_a_taller_block() -> void:
	var low := _gen.build({"floors": 2.0})
	var high := _gen.build({"floors": 6.0})
	assert_int(high.cells().y).is_greater(low.cells().y + int(4 * VoxApartment.STOREY / 0.15) - 2)


func test_each_stairwell_is_a_section_with_a_flat_either_side() -> void:
	for n in [1, 2, 4]:
		var plan := _gen.layout({"stairwells": float(n)})
		assert_int((plan["bays"] as Array).size()).is_equal(n)
		assert_int((plan["doors"] as Array).size()).is_equal(n)
		assert_int((plan["flats"] as Array).size()).is_equal(n * 2)


func test_elevators_go_to_stairwells_and_never_outnumber_them() -> void:
	assert_int((_gen.layout({"elevators": 0.0})["elevators"] as Array).size()).is_equal(0)
	assert_int((_gen.layout({"stairwells": 3.0, "elevators": 2.0})["elevators"] as Array).size()).is_equal(2)
	assert_int((_gen.layout({"stairwells": 1.0, "elevators": 4.0})["elevators"] as Array).size()).is_equal(1)
	var plan := _gen.layout({"stairwells": 3.0, "elevators": 1.0})
	var tower: AABB = (plan["elevators"] as Array)[0]
	var middle: Vector2 = (plan["bays"] as Array)[1]
	assert_float(tower.get_center().x).is_equal_approx((middle.x + middle.y) / 2.0, 0.01)
	var model := _gen.build({"stairwells": 3.0, "elevators": 1.0})
	assert_int(_solid(model, tower.grow(-0.3))).is_greater(0)


func test_stairs_climb_from_each_floor_to_the_next() -> void:
	var plan := _gen.layout({"floors": 4.0, "stairwells": 1.0})
	var levels: Array = plan["levels"]
	var steps: Array = plan["steps"]
	var per_storey := VoxApartment.STEPS_PER_FLIGHT * 2
	assert_int(steps.size()).is_equal(per_storey * (levels.size() - 1))
	for i in levels.size() - 1:
		var flight := steps.slice(i * per_storey, (i + 1) * per_storey)
		var last := float(levels[i])
		for step: AABB in flight:
			var rise := step.end.y - last
			assert_float(rise).override_failure_message("storey %d has a step of %.2f m" % [i, rise]).is_between(0.1, 0.2)
			last = step.end.y
		assert_float(last).is_equal_approx(float(levels[i + 1]), 0.001)


func test_every_step_is_built_with_head_room_above_it() -> void:
	var p := {"floors": 3.0, "stairwells": 1.0, "elevators": 0.0, "roof": 2.0}
	var model := _gen.build(p)
	var v: float = _gen.layout(p)["voxel"]
	for step: AABB in _gen.layout(p)["steps"]:
		assert_int(_solid(model, step)).override_failure_message("step at %s is missing" % step.position).is_greater(0)
		# Room for a person above the tread (cell centres from a voxel above it), away from
		# the walls either side.
		var above := AABB(Vector3(step.position.x + v, step.end.y + v, step.position.z), Vector3(step.size.x - v * 2.0, _headroom(), step.size.z))
		assert_int(_solid(model, above)).override_failure_message("something blocks the stairs above %s" % step.position).is_equal(0)


func test_the_front_door_leads_into_the_stairwell() -> void:
	var p := {"stairwells": 2.0, "basement": 1.0}
	var model := _gen.build(p)
	var plan := _gen.layout(p)
	var wall: float = plan["wall"]
	for door: Vector3 in plan["doors"]:
		# Just inside the door: the stairwell floor is there and the hall above it is open.
		var hall := AABB(Vector3(door.x - 0.4, float(plan["ground"]) + 0.2, door.z + wall + 0.2), Vector3(0.8, 1.8, 0.6))
		assert_int(_solid(model, hall)).is_equal(0)
		var floor := AABB(Vector3(door.x - 0.4, float(plan["ground"]) - 0.2, door.z + wall + 0.2), Vector3(0.8, 0.15, 0.6))
		assert_int(_solid(model, floor)).is_greater(0)
	# On every landing a doorway through each side wall into a flat.
	var zf := -float(plan["depth"]) / 2.0 + wall
	for level: float in plan["levels"]:
		for bay: Vector2 in plan["bays"]:
			for side: float in [bay.x, bay.y]:
				var way := AABB(Vector3(side - wall, level + 0.1, zf + 0.35), Vector3(wall * 2.0, 1.8, 0.6))
				assert_int(_solid(model, way)).override_failure_message("no way into the flat at x %.1f, level %.1f" % [side, level]).is_equal(0)


func test_balconies_hang_off_the_courtyard_side_only_when_asked() -> void:
	var base := {"elevators": 0.0, "stairwells": 1.0}
	var plan := _gen.layout(base)
	var d: float = plan["depth"]
	# In front of the first flat, clear of the stairwell's steps and canopy, and beyond the
	# window sills and the eaves.
	var flat: Vector2 = (plan["flats"] as Array)[0]
	var outside := AABB(Vector3(flat.x, 0.5, d / 2.0 + 0.6), Vector3(flat.y - flat.x, 20.0, 0.7))
	var street := AABB(Vector3(flat.x, 0.5, -d / 2.0 - 1.3), Vector3(flat.y - flat.x, 20.0, 0.7))
	var none := base.merged({"balconies": 0.0})
	var back := base.merged({"balconies": 1.0, "balcony_sides": 0.0})
	var both := base.merged({"balconies": 1.0, "balcony_sides": 1.0})
	assert_int(_solid(_gen.build(none), outside)).is_equal(0)
	assert_int(_solid(_gen.build(back), outside)).is_greater(0)
	assert_int(_solid(_gen.build(back), street)).is_equal(0)
	assert_int(_solid(_gen.build(both), street)).is_greater(0)


func test_a_huge_block_coarsens_its_voxels_instead_of_being_clipped() -> void:
	var p := {"floors": 8.0, "stairwells": 4.0, "flat_width": 7.5, "depth": 13.0, "voxel": 0.1}
	var plan := _gen.layout(p)
	assert_float(float(plan["voxel"])).is_greater(0.1)
	var model := _gen.build(p)
	var cells := model.cells()
	var v := model.voxel_size()
	assert_float(cells.x * v).is_greater(float(plan["length"]))
	assert_float(cells.y * v).is_greater(float(plan["eaves"]))


func _kinds(flat_plan: Dictionary) -> Array:
	return (flat_plan["rooms"] as Array).map(func(r: Dictionary) -> String: return r["kind"])


func test_every_flat_has_a_kitchen_a_bathroom_a_hall_and_a_living_room() -> void:
	for windows in [1.0, 2.0, 3.0]:
		var plan := _gen.layout({"stairwells": 4.0, "windows": windows})
		for fp: Dictionary in plan["flat_plans"]:
			for kind in ["kitchen", "living", "bath", "hall"]:
				assert_bool(kind in _kinds(fp)).override_failure_message("a %d-window flat has no %s" % [windows, kind]).is_true()


func test_one_window_flats_are_studios_and_bigger_flats_come_in_different_sizes() -> void:
	for fp: Dictionary in _gen.layout({"windows": 1.0})["flat_plans"]:
		assert_int(int(fp["bedrooms"])).is_equal(0)
	for seed in 6:
		for fp: Dictionary in _gen.layout({"stairwells": 4.0, "windows": 2.0, "seed": float(seed)})["flat_plans"]:
			assert_int(int(fp["bedrooms"])).is_greater(0)
			assert_int(_kinds(fp).count("bedroom")).is_equal(int(fp["bedrooms"]))
	# Flats in the same block come in different sizes, some with several bedrooms.
	for p: Dictionary in [{"windows": 2.0}, {"windows": 3.0, "flat_width": 7.5}]:
		var sizes := {}
		for seed in 6:
			for fp: Dictionary in _gen.layout(p.merged({"stairwells": 4.0, "seed": float(seed)}))["flat_plans"]:
				sizes[int(fp["bedrooms"])] = true
		assert_int(sizes.size()).override_failure_message("every flat the same size with %s" % p).is_greater_equal(2)
		assert_int(sizes.keys().max()).is_greater_equal(2)


func test_no_room_is_too_narrow_to_move_in() -> void:
	for width in [4.5, 6.0, 7.5]:
		for windows in [1.0, 2.0, 3.0]:
			for seed in 4:
				var plan := _gen.layout({"stairwells": 2.0, "flat_width": width, "windows": windows, "seed": float(seed)})
				for fp: Dictionary in plan["flat_plans"]:
					for room: Dictionary in fp["rooms"]:
						var r: Rect2 = room["rect"]
						if room["kind"] == "hall":
							continue
						var narrow := minf(r.size.x, r.size.y)
						var least := ApartmentRooms.MIN_ROOM - 0.01
						if room["kind"] == "bath":
							least = ApartmentRooms.HALL - 0.01
						elif room["kind"] == "living":
							least = minf(ApartmentRooms.MIN_LIVING, width - 0.6) - 0.01
						assert_float(narrow).override_failure_message("a %s %.2f m across (%.1f m flat, %d windows)" % [room["kind"], narrow, width, windows]).is_greater(least)


func test_rooms_stay_inside_their_flat_and_never_overlap() -> void:
	var plan := _gen.layout({"stairwells": 2.0, "windows": 3.0, "seed": 4.0})
	var flats: Array = plan["flats"]
	for f in flats.size():
		var inner := VoxApartment.inner_rect(plan, flats[f])
		var rooms: Array = plan["flat_plans"][f]["rooms"]
		for i in rooms.size():
			var a: Rect2 = rooms[i]["rect"]
			assert_bool(inner.grow(0.01).encloses(a)).override_failure_message("%s pokes out of its flat" % rooms[i]["kind"]).is_true()
			for j in range(i + 1, rooms.size()):
				assert_bool(a.grow(-0.01).intersects(rooms[j]["rect"])).override_failure_message("%s overlaps %s" % [rooms[i]["kind"], rooms[j]["kind"]]).is_false()


## Empty from just above the floor to head height over `r`, shrunk by a voxel each side.
func _clear(model: VoxelModel, r: Rect2, level: float, v: float) -> int:
	var inner := r.grow(-v)
	return _solid(model, AABB(Vector3(inner.position.x, level + 0.01, inner.position.y), Vector3(inner.size.x, 1.9, inner.size.y)))


func test_furniture_never_blocks_a_doorway_or_the_way_in() -> void:
	for seed in [1.0, 3.0, 8.0]:
		var p := {"stairwells": 2.0, "windows": 3.0, "floors": 2.0, "elevators": 0.0, "seed": seed}
		var model := _gen.build(p)
		var plan := _gen.layout(p)
		var v: float = plan["voxel"]
		for level: float in plan["levels"]:
			for fp: Dictionary in plan["flat_plans"]:
				assert_int(_clear(model, fp["entry"], level, v)).override_failure_message("the way in is blocked (seed %d)" % seed).is_equal(0)
				for door: Dictionary in fp["doors"]:
					var r: Rect2 = door["rect"]
					assert_int(_clear(model, r.grow(v), level, v)).override_failure_message("a doorway is blocked at %s" % r).is_equal(0)
					# Room to step through: 0.6 m either side of the opening.
					var sides: Array[Rect2] = []
					if int(door["across"]) == 1:
						sides = [Rect2(r.position.x, r.position.y - 0.6, r.size.x, 0.6 + v), Rect2(r.position.x, r.end.y - v, r.size.x, 0.6 + v)]
					else:
						sides = [Rect2(r.position.x - 0.4, r.position.y, 0.4 + v, r.size.y), Rect2(r.end.x - v, r.position.y, 0.4 + v, r.size.y)]
					for s in sides:
						assert_int(_clear(model, s.grow(v), level, v)).override_failure_message("furniture in front of the door at %s (seed %d)" % [r, seed]).is_equal(0)


func test_rooms_and_furniture_are_options() -> void:
	var p := {"stairwells": 1.0, "floors": 2.0, "elevators": 0.0}
	var empty := _gen.build(p.merged({"interior": 0.0})).voxel_count()
	var rooms := _gen.build(p.merged({"interior": 1.0})).voxel_count()
	var furnished := _gen.build(p.merged({"interior": 2.0})).voxel_count()
	assert_int(rooms).is_greater(empty)
	assert_int(furnished).is_greater(rooms)


func test_every_room_opens_onto_the_hall() -> void:
	for seed in 8:
		for windows in [1.0, 2.0, 3.0]:
			var plan := _gen.layout({"stairwells": 2.0, "windows": windows, "seed": float(seed)})
			for fp: Dictionary in plan["flat_plans"]:
				var rooms: Array = fp["rooms"]
				var hall: Rect2 = rooms.filter(func(r: Dictionary) -> bool: return r["kind"] == "hall")[0]["rect"]
				for room: Dictionary in rooms:
					if room["kind"] == "hall":
						continue
					var way_in := false
					for door: Dictionary in fp["doors"]:
						var d: Rect2 = (door["rect"] as Rect2).grow(0.05)
						if d.intersects(room["rect"]) and d.intersects(hall):
							way_in = true
					assert_bool(way_in).override_failure_message("a %s has no door onto the hall (seed %d, %d windows)" % [room["kind"], seed, windows]).is_true()


## The player's body from its own module's data, or empty when that module is gone.
func _player() -> Dictionary:
	var path := "res://modules/player/data/player.json"
	if not FileAccess.file_exists(path):
		return {}
	return Data.load_json(path)


func test_everything_is_sized_for_the_player() -> void:
	var body := _player()
	if body.is_empty():
		return
	var tall: float = body["stand_height"]
	var wide := float(body["radius"]) * 2.0
	var jump := pow(float(body["jump_velocity"]), 2.0) / (2.0 * 9.8)
	var eye := tall - float(body["eye_offset"])
	# Room to jump under every ceiling.
	assert_float(VoxApartment.STOREY - VoxApartment.SLAB).is_greater(tall + jump)
	# Every opening fits a person with room either side and over their head.
	var openings := {
		"front door": VoxApartment.DOOR, "flat door": VoxApartment.FLAT_DOOR,
		"room door": ApartmentRooms.DOOR, "bathroom door": Vector2(ApartmentRooms.BATH_DOOR, ApartmentRooms.DOOR.y),
	}
	for name: String in openings:
		var size: Vector2 = openings[name]
		assert_float(size.x).override_failure_message("the %s is %.2f m wide" % [name, size.x]).is_greater_equal(wide + 0.15)
		assert_float(size.y).override_failure_message("the %s is %.2f m high" % [name, size.y]).is_greater_equal(tall + 0.1)
	# Halls, stair flights and rooms leave room to pass and turn.
	assert_float(ApartmentRooms.HALL).is_greater_equal(wide + 0.3)
	var plan := _gen.layout({})
	var bay: Vector2 = (plan["bays"] as Array)[0]
	var flight := (bay.y - bay.x - float(plan["wall"])) / 2.0
	assert_float(flight).is_greater_equal(wide + 0.3)
	assert_float(ApartmentRooms.MIN_ROOM).is_greater_equal(wide * 3.0)
	# Furniture leaves ways through rooms for a body at least the player's size.
	assert_float(ApartmentRooms.BODY_RADIUS).is_greater_equal(float(body["radius"]))
	# Standing at a window you can see out of it: the sill below the eyes, the top above.
	assert_float(VoxApartment.WINDOW_SILL).is_less(eye - 0.3)
	assert_float(VoxApartment.WINDOW_SILL + VoxApartment.WINDOW.y).is_greater(eye + 0.2)
	# Balcony railings come to about the hip.
	assert_float(VoxApartment.RAIL_HEIGHT).is_between(tall * 0.5, tall * 0.65)


## Head room to keep clear over a tread: the player's height and a little, or 1.9 m.
func _headroom() -> float:
	var body := _player()
	return 1.9 if body.is_empty() else float(body["stand_height"]) + 0.1


func test_a_person_can_walk_between_every_door_of_every_furnished_room() -> void:
	for seed in [1.0, 5.0]:
		for width in [6.0, 7.5]:
			var p := {"stairwells": 1.0, "floors": 1.0, "elevators": 0.0, "seed": seed, "flat_width": width, "windows": 2.0 if width < 7.0 else 3.0}
			var model := _gen.build(p)
			var plan := _gen.layout(p)
			var v: float = plan["voxel"]
			for level: float in plan["levels"]:
				for fp: Dictionary in plan["flat_plans"]:
					for room: Dictionary in fp["rooms"]:
						if room["kind"] == "hall":
							continue
						var points := ApartmentRooms.walk_points(room, fp)
						var r: Rect2 = room["rect"]
						assert_bool(ApartmentRooms.connected(r, _blocked(model, r, level, v), points)).override_failure_message("no way through the %s at %s, level %.1f (seed %d)" % [room["kind"], r, level, seed]).is_true()


## Floor cells of `r` where a person's centre can't be, from the voxels actually built between
## ankle and head height. Voxel rounding can widen a piece by half a voxel, so the body is
## taken a little slimmer than the planner's.
func _blocked(model: VoxelModel, r: Rect2, level: float, v: float) -> PackedByteArray:
	var cell := ApartmentRooms.WALK_CELL
	var nx := maxi(1, int(ceilf(r.size.x / cell)))
	var nz := maxi(1, int(ceilf(r.size.y / cell)))
	var solid := PackedByteArray()
	solid.resize(nx * nz)
	for j in nz:
		for i in nx:
			var c := Vector3(r.position.x + (i + 0.5) * cell, level + 0.05, r.position.y + (j + 0.5) * cell)
			if _solid(model, AABB(c - Vector3(v / 2.0, 0.0, v / 2.0), Vector3(v, 1.65, v))) > 0:
				solid[j * nx + i] = 1
	var reach := int(floorf((ApartmentRooms.BODY_RADIUS - v / 2.0) / cell))
	var out := PackedByteArray()
	out.resize(nx * nz)
	for j in nz:
		for i in nx:
			if solid[j * nx + i] == 0:
				continue
			for dj in range(-reach, reach + 1):
				for di in range(-reach, reach + 1):
					var a := i + di
					var b := j + dj
					if a >= 0 and b >= 0 and a < nx and b < nz:
						out[b * nx + a] = 1
	return out


func test_windows_a_neighbour_stands_against_are_left_out_up_to_its_height() -> void:
	var open := {"elevators": 0.0, "stairwells": 1.0, "floors": 4.0, "balconies": 3.0}
	var covered := open.merged({"covered_width": 6.0, "covered_left": 2.0})
	var plan := _gen.layout(open)
	var glass := VoxMaterials.index_of("window_glass")
	var before := _gen.build(open)
	var after := _gen.build(covered)
	var z := float(plan["depth"]) / 2.0 - float(plan["wall"]) / 2.0
	var x := VoxApartment.window_x((plan["flats"] as Array)[0], 2, 0)
	var right := VoxApartment.window_x((plan["flats"] as Array)[1], 2, 1)
	for storey in 4:
		var y := float((plan["levels"] as Array)[storey]) + 1.2
		assert_bool(_has_glass(before, Vector3(x - 0.3, y, z), glass)).is_true()
		assert_bool(_has_glass(after, Vector3(x - 0.3, y, z), glass)).is_equal(storey >= 2)
		assert_bool(_has_glass(after, Vector3(right + 0.3, y, z), glass)).is_true()
		assert_bool(_has_glass(after, Vector3(x - 0.3, y, -z), glass)).is_true()


func test_a_neighbour_at_the_right_end_covers_stairs_and_balcony_doors_too() -> void:
	var open := {"elevators": 0.0, "stairwells": 1.0, "floors": 4.0, "balconies": 3.0}
	var plan := _gen.layout(open)
	var glass := VoxMaterials.index_of("window_glass")
	# Wide enough to reach past the stairwell in the middle, not to the left flat's window.
	var after := _gen.build(open.merged({"covered_width": float(plan["length"]) / 2.0 + 1.0, "covered_right": 2.0}))
	var z := float(plan["depth"]) / 2.0 - float(plan["wall"]) / 2.0
	var flats: Array = plan["flats"]
	var levels: Array = plan["levels"]
	var door := VoxApartment.window_x(flats[1], 2, VoxApartment.balcony_window(1, 2))
	for storey in 4:
		var level := float(levels[storey])
		assert_bool(_has_glass(after, Vector3(door - 0.3, level + 1.5, z), glass)).is_equal(storey >= 2)
		assert_bool(_has_glass(after, Vector3(VoxApartment.window_x(flats[1], 2, 1) - 0.3, level + 1.2, z), glass)).is_equal(storey >= 2)
		assert_bool(_has_glass(after, Vector3(VoxApartment.window_x(flats[0], 2, 0) - 0.3, level + 1.2, z), glass)).is_true()
		if storey < 3:
			assert_bool(_has_glass(after, Vector3(0.0, level + VoxApartment.STAIR_WINDOW_SILL + 0.6, z), glass)).is_equal(storey >= 2)


func _has_glass(model: VoxelModel, at: Vector3, glass: int) -> bool:
	for step: float in [-0.15, 0.0, 0.15]:
		if model.material_at(at + Vector3(0.0, 0.0, step)) == glass:
			return true
	return false


## The colours you see on the filled voxels inside the box, looking at it along x from `side`:
## only the outermost faces, not the plaster behind them.
func _face_colours(model: VoxelModel, box: AABB, side: float) -> PackedColorArray:
	var copy: Dictionary = model.copy_box(box.position, box.end)
	var arrays := (copy["model"] as VoxelModel).mesh_arrays()
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var colours: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var outermost := -INF
	for p in points:
		outermost = maxf(outermost, p.x * side)
	var out := PackedColorArray()
	for i in points.size():
		if normals[i].x * side > 0.9 and points[i].x * side > outermost - 0.001:
			out.append(colours[i])
	return out


func _saturation(model: VoxelModel, box: AABB, side: float) -> float:
	var colours := _face_colours(model, box, side)
	var sum := 0.0
	for colour in colours:
		sum += colour.s
	return sum / float(maxi(colours.size(), 1))


func test_windowless_end_walls_have_framed_blind_windows_and_are_never_cut() -> void:
	for voxel: float in [0.12, 0.15, 0.2, 0.25]:
		var values := {"walls": 1.0, "floors": 2.0, "interior": 1.0, "voxel": voxel}
		var plan := _gen.layout(values)
		var model := _gen.build(values)
		var v := float(plan["voxel"])
		var thick := float(plan["wall"])
		var x := float(plan["length"]) / 2.0
		var cz := float(plan["depth"]) / 4.0
		var middle := float((plan["levels"] as Array)[1]) + VoxApartment.WINDOW_SILL + VoxApartment.WINDOW.y / 2.0
		var half := VoxApartment.WINDOW.x / 2.0
		for side: float in [-1.0, 1.0]:
			var at := "voxel %s, side %s" % [voxel, side]
			var proud := minf(side * (x + v * 0.6), side * (x + v * 1.4))
			assert_int(_solid(model, AABB(Vector3(proud - v, middle, cz - half - v * 1.5), Vector3(v * 2.0, v * 2.0, v * 2.0)))).override_failure_message("no frame at " + at).is_greater(0)
			var inner := minf(side * x, side * (x - thick))
			var size := Vector3(thick, v * 2.0, v * 3.0)
			var infill := _solid(model, AABB(Vector3(inner, middle, cz - v * 1.5), size))
			var beside := _solid(model, AABB(Vector3(inner, middle, cz - half - v * 7.0), size))
			assert_int(infill).override_failure_message("wall cut at " + at).is_greater_equal(beside)
			var skin := AABB(Vector3(minf(side * (x - v), side * (x + v)), middle, cz - v), Vector3(v * 2.0, v, v * 2.0))
			var plain := AABB(skin.position + Vector3(0.0, 0.0, -half - v * 5.0), skin.size)
			assert_float(_saturation(model, skin, side)).override_failure_message("infill is not brick at " + at).is_equal_approx(_saturation(model, plain, side), 0.05)


func test_brick_walls_have_burnt_bricks_and_rendered_ones_do_not() -> void:
	for walls: int in [1, VoxApartment.FIRST_RENDER]:
		var values := {"walls": float(walls), "floors": 2.0, "interior": 0.0}
		var plan := _gen.layout(values)
		var x := float(plan["length"]) / 2.0
		var level := float((plan["levels"] as Array)[1])
		# Between the blind windows, on the end wall's face.
		var face := AABB(Vector3(x - 0.15, level, -1.0), Vector3(0.3, 2.0, 2.0))
		var base: Color = VoxApartment.WALL_COLOURS[walls]
		var dark := 0
		for colour in _face_colours(_gen.build(values), face, 1.0):
			dark += 1 if colour.v < base.v * 0.8 else 0
		if walls < VoxApartment.FIRST_RENDER:
			assert_int(dark).is_greater(0)
		else:
			assert_int(dark).is_equal(0)


func test_wall_colours_are_fired_clay_and_render_not_paint() -> void:
	for colour: Color in VoxApartment.WALL_COLOURS:
		assert_float(colour.s).override_failure_message("%s is too strong a colour for a wall" % colour).is_less(0.53)


func test_rooms_are_painted_in_more_than_one_colour_and_the_same_each_time() -> void:
	var seen: Dictionary[Color, bool] = {}
	for storey in 4:
		for i in 6:
			var room := {"kind": "bedroom", "rect": Rect2(i * 3.1 - 8.0, -4.0, 3.0, 4.0)}
			var paint := ApartmentRooms.paint_of(room, storey * 3.0)
			assert_that(ApartmentRooms.paint_of(room, storey * 3.0)).is_equal(paint)
			seen[paint] = true
	assert_int(seen.size()).is_greater(3)


func test_no_window_is_cut_in_half_by_a_gateway() -> void:
	var glass := VoxMaterials.index_of("window_glass")
	for width: float in [2.5, 3.0, 3.6]:
		var values := {"stairwells": 2.0, "floors": 3.0, "basement": 1.0, "gateway": 1.0, "gateway_width": width, "flat_width": 4.6}
		var m := _gen.build(values)
		var kept := _gen.windows(values)
		var gone := 0
		for w: Dictionary in _gen.windows(values.merged({"gateway": 0.0}, true)):
			if kept.any(func(k: Dictionary) -> bool: return k["at"] == w["at"]):
				continue
			gone += 1
			var at: Vector3 = w["at"]
			var half := Vector3((w["size"] as Vector2).x / 2.0, 0.0, 0.5)
			assert_int(m.count_material(at - half, at + half + Vector3.UP * (w["size"] as Vector2).y, glass)).is_equal(0)
		assert_int(gone).is_greater(0)


func test_end_windows_are_glazed_open_into_rooms_and_meet_no_partition() -> void:
	var glass := VoxMaterials.index_of("window_glass")
	for seed in 6:
		var values := {"end_windows": 1.0, "floors": 3.0, "interior": 1.0, "seed": float(seed), "stairwells": float(1 + seed % 3), "windows": float(1 + seed % 3), "flat_width": 6.0 + 0.5 * (seed % 3)}
		var plan := _gen.layout(values)
		var model := _gen.build(values)
		var wall := float(plan["wall"])
		var ends := _gen.windows(values).filter(func(w: Dictionary) -> bool: return w.has("across"))
		assert_int(ends.size()).override_failure_message("seed %d" % seed).is_greater_equal(12)
		for window: Dictionary in ends:
			var at: Vector3 = window["at"]
			var size: Vector2 = window["size"]
			var way: float = window["across"]
			assert_float(absf(at.x)).is_equal_approx(float(plan["length"]) / 2.0, 0.001)
			var hole := AABB(Vector3(minf(at.x, at.x - way * wall), at.y, at.z - size.x / 2.0), Vector3(wall, size.y, size.x)).grow(-0.05)
			assert_int(model.count_material(hole.position, hole.end, glass)).override_failure_message("no glass at %s" % at).is_greater(0)
			var behind := AABB(Vector3(minf(at.x - way * wall, at.x - way * (wall + 0.6)), at.y, at.z - size.x / 2.0), Vector3(0.6, size.y, size.x)).grow(-0.05)
			assert_int(_solid(model, behind)).override_failure_message("something stands behind %s" % at).is_equal(0)


func test_ends_have_no_windows_unless_asked_for() -> void:
	assert_int(_gen.windows({}).filter(func(w: Dictionary) -> bool: return w.has("across")).size()).is_equal(0)
