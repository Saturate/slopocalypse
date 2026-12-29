extends GdUnitTestSuite
## What stands in the city's streets (#334): the same for a seed, never in a doorway, a
## gateway, a crossing, on each other or in the lane patrols walk, and enough of it.

const SEEDS: Array[int] = [2601, 5, 9, 23, 41]


func _config(seed_value: int) -> Dictionary:
	var cfg: Dictionary = Data.load_json("res://modules/city/data/city.json").duplicate(true)
	cfg["seed"] = float(seed_value)
	return cfg


func _city(seed_value: int, handmade := true) -> Dictionary:
	var cfg := _config(seed_value)
	var plan := CityLayout.make(cfg, seed_value, CityBlock.catalogue() if handmade else [])
	plan["things"] = StreetThings.make(plan, cfg, CitySite.KERB)
	return plan


func _named(thing: Dictionary) -> String:
	return "%s %s at %s" % [thing["generator"], thing["params"], thing["at"]]


func test_the_same_seed_puts_the_same_things_out() -> void:
	assert_str(var_to_str(_city(5)["things"])).is_equal(var_to_str(_city(5)["things"]))
	assert_str(var_to_str(_city(5)["things"])).is_not_equal(var_to_str(_city(6)["things"]))


func test_nothing_blocks_a_door_a_gateway_or_a_crossing() -> void:
	for seed_value in SEEDS:
		var plan := _city(seed_value)
		for thing: Dictionary in plan["things"]:
			if thing.get("overhead", false):
				continue
			var clear: Array = StreetThings.street_keep(plan, 3.0) if thing["in_street"] else plan["keep"]
			for keep: Rect2 in clear:
				assert_bool(keep.intersects(thing["foot"])).override_failure_message("seed %d: %s is in the way" % [seed_value, _named(thing)]).is_false()


## Measured from the houses themselves, whichever way they face.
func test_the_way_out_of_every_gateway_is_clear_across_the_street() -> void:
	var sideways := 0
	for seed_value in SEEDS:
		var plan := _city(seed_value)
		for b: Dictionary in plan["buildings"]:
			if not b.has("gateway"):
				continue
			var facing: Vector2 = b["facing"]
			sideways += int(facing.x != 0.0)
			var gate: Rect2 = b["gateway"]
			var way := gate.merge(Rect2(gate.position + facing * (3.0 + StreetThings.GATE_REACH), gate.size))
			for thing: Dictionary in plan["things"]:
				if not thing.get("overhead", false):
					assert_bool(way.intersects(thing["foot"])).override_failure_message("seed %d: %s stands before a gateway" % [seed_value, _named(thing)]).is_false()
	assert_int(sideways).is_greater(0)


func test_nothing_stands_against_a_hand_made_house() -> void:
	var houses := 0
	for seed_value in SEEDS:
		var plan := _city(seed_value)
		for h: Dictionary in plan["handmade"]:
			houses += 1
			for thing: Dictionary in plan["things"]:
				assert_bool((h["rect"] as Rect2).grow(0.6).intersects(thing["foot"])).override_failure_message("seed %d: %s is against %s" % [seed_value, _named(thing), h["name"]]).is_false()
	assert_int(houses).is_greater(0)


## By what a round would hit, not the ground set aside for it.
func test_no_bicycle_is_in_a_wall() -> void:
	for seed_value in SEEDS:
		var plan := _city(seed_value)
		for thing: Dictionary in plan["things"]:
			if thing["generator"] != "VoxBicycle":
				continue
			var turn := Transform3D(Basis(Vector3.UP, float(thing["yaw"])), thing["at"])
			for box: AABB in VoxBicycle.new().collision(thing["params"]):
				var solid := turn * box
				var foot := Rect2(solid.position.x, solid.position.z, solid.size.x, solid.size.z)
				for b: Dictionary in plan["buildings"]:
					assert_bool((b["footprint"] as Rect2).intersects(foot)).override_failure_message("seed %d: %s is in a wall" % [seed_value, _named(thing)]).is_false()


func test_a_street_has_one_name() -> void:
	var plan := _city(2601, false)
	var names: Dictionary[int, Dictionary] = {}
	for thing: Dictionary in plan["things"]:
		if thing["generator"] != "VoxTownLife" or int(thing["params"]["kind"]) != VoxTownLife.NAME_SIGN:
			continue
		var out := Vector3.BACK.rotated(Vector3.UP, float(thing["yaw"]))
		var before: Vector3 = (thing["at"] as Vector3) + out * 4.0
		for i in (plan["streets"] as Array).size():
			var street: Rect2 = plan["streets"][i]
			if street.has_point(Vector2(before.x, before.z)) and (street.size.x > street.size.y) == (absf(out.z) > 0.5):
				if not names.has(i):
					names[i] = {}
				names[i][thing["params"]["seed"]] = true
	assert_int(names.size()).is_equal((plan["streets"] as Array).size())
	for i in names:
		assert_int(names[i].size()).override_failure_message("street %d has names %s" % [i, names[i]]).is_equal(1)


func test_nothing_stands_in_anything_else() -> void:
	for seed_value in SEEDS:
		var plan := _city(seed_value)
		var feet: Array[Rect2] = []
		for thing: Dictionary in plan["things"]:
			# Bicycles in a rack share its ground.
			if (thing["foot"] as Rect2).size == Vector2.ZERO or feet.has(thing["foot"]):
				continue
			for other in feet:
				assert_bool(other.intersects(thing["foot"])).override_failure_message("seed %d: %s stands in something" % [seed_value, _named(thing)]).is_false()
			for b: Dictionary in plan["buildings"]:
				assert_bool((b["footprint"] as Rect2).grow(-0.05).intersects(thing["foot"])).override_failure_message("seed %d: %s is in a wall" % [seed_value, _named(thing)]).is_false()
			feet.append(thing["foot"])


func test_the_lane_patrols_walk_stays_clear() -> void:
	for seed_value in SEEDS:
		var plan := _city(seed_value)
		for block: Rect2 in plan["blocks"]:
			if (plan["squares"] as Array).has(block):
				continue
			var route := CityGuards.round_block(block, block.grow(-CityGuards.ROUTE_INSET), plan["things"])
			for thing: Dictionary in plan["things"]:
				var foot: Rect2 = (thing["foot"] as Rect2).grow(StreetThings.LANE)
				if (thing["foot"] as Rect2).size == Vector2.ZERO or not block.intersects(foot):
					continue
				for i in route.size():
					var from := Vector2(route[i].x, route[i].z)
					var to := Vector2(route[(i + 1) % route.size()].x, route[(i + 1) % route.size()].z)
					for step in ceili(from.distance_to(to) / 0.2):
						if foot.has_point(from.move_toward(to, step * 0.2)):
							fail("seed %d: %s, foot %s, is on a patrol's way" % [seed_value, _named(thing), foot])
							break


func test_cars_stand_in_the_street_and_leave_a_lane_to_drive() -> void:
	for seed_value in SEEDS:
		var plan := _city(seed_value)
		var cars := 0
		for thing: Dictionary in plan["things"]:
			if thing["generator"] != "VoxParkedCar":
				continue
			cars += 1
			var foot: Rect2 = thing["foot"]
			for block: Rect2 in plan["blocks"]:
				assert_bool(block.intersects(foot)).override_failure_message(_named(thing) + " is on the pavement").is_false()
			for street: Rect2 in plan["streets"]:
				if street.intersects(foot) and street.encloses(foot):
					var across := 0 if street.size.x < street.size.y else 1
					if foot.size[across] > foot.size[1 - across]:
						continue
					var middle := street.get_center()[across]
					assert_bool(foot.position[across] < middle - 1.5 and foot.end[across] > middle - 1.5 or foot.position[across] < middle + 1.5 and foot.end[across] > middle + 1.5).override_failure_message(_named(thing) + " is in the driving lane").is_false()
		assert_int(cars).override_failure_message("seed %d: %d cars" % [seed_value, cars]).is_between(45, 130)


func test_bicycles_and_racks_stay_off_the_road() -> void:
	for seed_value in SEEDS:
		var plan := _city(seed_value, false)
		var bicycles := 0
		for thing: Dictionary in plan["things"]:
			var is_rack: bool = thing["generator"] == "VoxStreetProp" and int(thing["params"]["kind"]) == VoxStreetProp.CYCLE_RACK
			if thing["generator"] != "VoxBicycle" and not is_rack:
				continue
			bicycles += 1
			var on_block := (plan["blocks"] as Array).any(func(block: Rect2) -> bool: return block.encloses(thing["foot"]))
			assert_bool(on_block).override_failure_message("seed %d: %s is in the road" % [seed_value, _named(thing)]).is_true()
		assert_int(bicycles).is_greater(40)


func test_the_cycle_tracks_are_kept_clear() -> void:
	for seed_value in SEEDS:
		var plan := _city(seed_value)
		for thing: Dictionary in plan["things"]:
			for track: Dictionary in plan["cycle"]["tracks"]:
				assert_bool((track["rect"] as Rect2).intersects(thing["foot"])).override_failure_message("seed %d: %s is on a cycle track" % [seed_value, _named(thing)]).is_false()


func test_no_car_stands_within_ten_metres_of_a_corner() -> void:
	for seed_value in SEEDS:
		var plan := _city(seed_value)
		for thing: Dictionary in plan["things"]:
			if thing["generator"] != "VoxParkedCar":
				continue
			for lines: Array in [plan["streets"]]:
				var crossing := lines.filter(func(street: Rect2) -> bool: return street.grow(StreetThings.CAR_CORNER - 0.01).intersects(thing["foot"]))
				assert_int(crossing.size()).override_failure_message("seed %d: %s is by a corner" % [seed_value, _named(thing)]).is_equal(1)


func test_the_streets_have_some_of_everything() -> void:
	var seen: Dictionary[String, int] = {}
	for seed_value in SEEDS:
		for thing: Dictionary in _city(seed_value, false)["things"]:
			var kind := str(thing["generator"])
			if thing["params"].has("kind"):
				kind += str(int(thing["params"]["kind"]))
			seen[kind] = seen.get(kind, 0) + 1
	for kind in VoxStreetProp.KINDS.size():
		assert_int(seen.get("VoxStreetProp%d" % kind, 0)).override_failure_message("no %s in any city: %s" % [VoxStreetProp.KINDS[kind], seen]).is_greater(0)
	for kind: String in ["VoxBicycle0", "VoxBicycle1", "VoxTownLife0", "VoxTownLife1"]:
		assert_int(seen.get(kind, 0)).override_failure_message("no %s in any city" % kind).is_greater(0)
