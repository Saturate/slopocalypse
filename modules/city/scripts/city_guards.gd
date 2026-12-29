class_name CityGuards
extends RefCounted
## Where the city's guards stand (#220), worked out from its plan (CityLayout), in city
## metres: behind street-facing windows on upper floors looking out, on flat roofs at the
## street edge, on the pavement at block corners looking out across the junction, and
## routes round blocks on the pavement for patrols. Pure and seeded; the server spawns
## guards on them (CityGarrison).

## How far behind the outer wall's face a window post stands, and inside a corner a pavement
## post stands.
const BEHIND_WINDOW := 1.0
const CORNER_INSET := 1.4
const ROUTE_INSET := 1.5
## Where a bus shelter stands on the pavement they pass behind it this far in, and have
## stepped aside this far before it.
const BEHIND_SHELTER := 2.05
const STEP_ASIDE := 0.7
## In a tower, this far behind the front of its roof (its fans stand further in), and on storeys up to this one: from higher
## up nobody in the street is in range.
const ROOF_INSET := 1.2
const HIGHEST_POST := 5
const ROOM := 0.5
## Nobody is posted on a roof over more storeys than this: they would see no street in range.
const HIGHEST_ROOF := 10


## `counts`: window_posts, roof_posts, corner_posts, patrols. Returns {windows, roofs,
## corners: Array of {at: Vector3, yaw, building (for windows and roofs)}, routes: Array of
## Array[Vector3]}. Roof posts' `at.y` is the eaves; the server sets them on the roof it finds.
static func spots(plan: Dictionary, counts: Dictionary, seed: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var gen := VoxApartment.new()
	var windows: Array[Dictionary] = []
	var roofs: Array[Dictionary] = []
	for b: Dictionary in plan["buildings"]:
		if b.get("generator", "") == "VoxOffice":
			_in_tower(b, windows, roofs)
			continue
		var p := gen.with_defaults(b["params"])
		var layout := gen.layout(p)
		var basis := Basis(Vector3.UP, float(b["yaw"]))
		var centre := (b["footprint"] as Rect2).get_center()
		var place := func(local: Vector3) -> Vector3:
			return Vector3(centre.x, CitySite.KERB, centre.y) + basis * local
		var depth := float(layout["depth"])
		var wall := float(layout["wall"])
		var levels: Array = layout["levels"]
		var count := int(p["windows"])
		for f: int in (layout["flats"] as Array).size():
			var flat: Vector2 = layout["flats"][f]
			for k in count:
				for li in range(1, levels.size()):
					windows.append({"at": place.call(Vector3(VoxApartment.window_x(flat, count, k), float(levels[li]), -depth / 2.0 + wall + BEHIND_WINDOW)), "yaw": float(b["yaw"]), "building": b})
		if int(p["roof"]) == 2:
			roofs.append({"at": place.call(Vector3(0.0, float(layout["eaves"]), -depth / 2.0 + 1.5)), "yaw": float(b["yaw"]), "building": b})
	var corners: Array[Dictionary] = []
	var routes: Array[Array] = []
	# Hand-made blocks say where their guards stand: those join the ground posts.
	for h: Dictionary in plan.get("handmade", []):
		for m: Dictionary in h["markers"]:
			if m["kind"] == "spawn":
				var at: Vector3 = m["at"]
				corners.append({"at": Vector3(at.x, CitySite.KERB + at.y, at.z), "yaw": float(m["yaw"])})
	var squares: Array = plan["squares"]
	for block: Rect2 in plan["blocks"]:
		var c := block.get_center()
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				var at := Vector2(c.x + sx * (block.size.x / 2.0 - CORNER_INSET), c.y + sz * (block.size.y / 2.0 - CORNER_INSET))
				var out := Vector2(sx, sz).normalized()
				corners.append({"at": Vector3(at.x, CitySite.KERB, at.y), "yaw": atan2(-out.x, -out.y)})
		if not squares.has(block):
			var r := block.grow(-ROUTE_INSET)
			routes.append(round_block(block, r, plan.get("things", [])))
	return {
		"windows": pick(windows, int(counts.get("window_posts", 0)), rng),
		"roofs": pick(roofs, int(counts.get("roof_posts", 0)), rng),
		"corners": pick(corners, int(counts.get("corner_posts", 0)), rng),
		"routes": pick(routes, int(counts.get("patrols", 0)), rng),
	}


## Round the block's pavement along `r`, stepping behind any bus shelter in the way.
static func round_block(block: Rect2, r: Rect2, things: Array) -> Array:
	var corners: Array[Vector2] = [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	var shelters := things.filter(func(thing: Dictionary) -> bool:
		return thing["generator"] == "VoxStreetProp" and int(thing["params"]["kind"]) == VoxStreetProp.BUS_SHELTER and block.encloses(thing["foot"]))
	var out: Array = []
	for i in corners.size():
		var from := corners[i]
		var to := corners[(i + 1) % corners.size()]
		var along := (to - from).normalized()
		# The block's middle lies to the right of the way round.
		shelters.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return (a["foot"] as Rect2).get_center().dot(along) < (b["foot"] as Rect2).get_center().dot(along))
		var inward := Vector2(-along.y, along.x) * (BEHIND_SHELTER - ROUTE_INSET)
		out.append(Vector3(from.x, CitySite.KERB, from.y))
		for thing: Dictionary in shelters:
			var foot: Rect2 = thing["foot"]
			if not foot.grow(0.4).intersects(Rect2(from, Vector2.ZERO).expand(to)):
				continue
			var middle := (foot.get_center() - from).dot(along)
			var half := absf(foot.size.dot(along)) / 2.0 + STEP_ASIDE
			for step: Array in [[middle - half - STEP_ASIDE, Vector2.ZERO], [middle - half, inward], [middle + half, inward], [middle + half + STEP_ASIDE, Vector2.ZERO]]:
				var at: Vector2 = from + along * float(step[0]) + (step[1] as Vector2)
				out.append(Vector3(at.x, CitySite.KERB, at.y))
	return out


## Posts in an office tower: behind one pane in each bay or so of its lower storeys, and at the
## front of its roof.
static func _in_tower(b: Dictionary, windows: Array[Dictionary], roofs: Array[Dictionary]) -> void:
	var gen := VoxOffice.new()
	var layout := gen.layout(b["params"])
	var centre := (b["footprint"] as Rect2).get_center()
	var where := Transform3D(Basis(Vector3.UP, float(b["yaw"])), Vector3(centre.x, CitySite.KERB, centre.y))
	var levels: Array = layout["levels"]
	var columns: Array = layout["columns"]
	var last := Vector2(-INF, -INF)
	for window in gen.windows(b["params"]):
		var at: Vector3 = window["at"]
		var storey := levels.size() - 1
		while storey > 0 and float(levels[storey]) > at.y:
			storey -= 1
		if float(window["side"]) >= 0.0 or storey < 2 or storey > HIGHEST_POST:
			continue
		if storey == int(last.x) and absf(at.x - last.y) < VoxOffice.BAY:
			continue
		# A column or a wall between two rooms stands behind this one.
		if columns.any(func(c: AABB) -> bool: return absf(c.get_center().x - at.x) < c.size.x / 2.0 + ROOM):
			continue
		last = Vector2(storey, at.x)
		windows.append({"at": where * Vector3(at.x, float(levels[storey]), at.z + BEHIND_WINDOW), "yaw": float(b["yaw"]), "building": b})
	if levels.size() > HIGHEST_ROOF:
		return
	var top: Rect2 = (layout["outlines"] as Array).back()
	roofs.append({"at": where * Vector3(top.get_center().x, float(layout["eaves"]), top.position.y + ROOF_INSET), "yaw": float(b["yaw"]), "building": b})


## `n` of `from`, chosen by the seed, in a fixed order.
static func pick(from: Array, n: int, rng: RandomNumberGenerator) -> Array:
	var pool := from.duplicate()
	var out: Array = []
	while out.size() < n and not pool.is_empty():
		out.append(pool.pop_at(rng.randi() % pool.size()))
	return out
