class_name BasePlan
extends RefCounted
## Which faction has which of the map's bases, and where its soldiers and its flag stand there
## (bases.json). The same on every machine, since the map is.

const REQUIRED := {"posts": TYPE_ARRAY, "routes": TYPE_ARRAY, "replace": TYPE_DICTIONARY, "flag": TYPE_DICTIONARY, "clear": TYPE_FLOAT, "squads": TYPE_DICTIONARY}
const POST := {"at": TYPE_ARRAY, "yaw": TYPE_FLOAT}
const REPLACE := {"seconds": TYPE_FLOAT, "away": TYPE_FLOAT}
const FLAG := {"at": TYPE_ARRAY, "height": TYPE_FLOAT, "cloth": TYPE_ARRAY}
const KIND := "base"


## Whether bases.json has what it needs, down to every post and route; says what is missing.
static func valid(path: String, cfg: Dictionary) -> bool:
	if not (Data.require(path, cfg, REQUIRED) and Data.require(path + " replace", cfg["replace"], REPLACE) and Data.require(path + " flag", cfg["flag"], FLAG) and Data.require(path + " squads", cfg["squads"], BaseSquads.REQUIRED) and Data.require(path + " squads.carry", cfg["squads"]["carry"], BaseSquads.CARRY)):
		return false
	var points: Array = [cfg["flag"]["at"]]
	for post: Variant in cfg["posts"]:
		if not (post is Dictionary and Data.require(path + " posts", post, POST)):
			return false
		points.append(post["at"])
	for route: Variant in cfg["routes"]:
		if not route is Array or (route as Array).is_empty():
			Log.error(&"bases", "%s: every route needs points" % path)
			return false
		points.append_array(route)
	points.append_array(cfg["squads"]["muster"])
	if (cfg["flag"]["cloth"] as Array).size() != 2 or not points.all(_is_point):
		Log.error(&"bases", "%s: a place is [x, y, z] and the flag's cloth [width, height]" % path)
		return false
	return true


static func _is_point(at: Variant) -> bool:
	return at is Array and (at as Array).size() == 3 and (at as Array).all(func(v: Variant) -> bool: return v is float)


## The bases among `sites` (VoxelWorld.map_site_list), each {faction, frame (Transform3D: its
## site's), site (its place in the list)}. The factions are dealt out from the map's own places,
## so who sits where differs from map to map. With more bases than factions some have two.
static func of(sites: Array, factions: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if factions.is_empty():
		return out
	for i in sites.size():
		var site: Dictionary = sites[i]
		if site["kind"] == KIND:
			out.append({"site": i, "frame": Transform3D(Basis(Vector3.UP, SiteLayout.site_yaw(site["toward"])), site["centre"])})
	if out.is_empty():
		return out
	var first: Vector3 = (out[0]["frame"] as Transform3D).origin
	var from := absi(hash([roundi(first.x), roundi(first.z)]))
	for k in out.size():
		out[k]["faction"] = str(factions[(from + k) % factions.size()])
	return out


## Everyone who belongs at the base at `frame`: {at, yaw, route (points, or empty for a post)}.
static func garrison(frame: Transform3D, cfg: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var turned := frame.basis.get_euler().y
	for post: Dictionary in cfg["posts"]:
		out.append({"at": frame * point(post["at"]), "yaw": turned + deg_to_rad(float(post["yaw"])), "route": []})
	for route: Array in cfg["routes"]:
		var points: Array = route.map(func(at: Array) -> Vector3: return frame * BasePlan.point(at))
		out.append({"at": points[0], "yaw": turned, "route": points})
	return out


static func point(at: Array) -> Vector3:
	return Vector3(float(at[0]), float(at[1]), float(at[2]))
