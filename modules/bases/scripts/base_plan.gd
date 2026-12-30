class_name BasePlan
extends RefCounted
## Which faction has which of the map's bases, and where its soldiers and its flag stand there
## (bases.json). Pure and the same on every machine, since the map is.

const REQUIRED := {"posts": TYPE_ARRAY, "routes": TYPE_ARRAY, "replace": TYPE_DICTIONARY, "flag": TYPE_DICTIONARY, "clear": TYPE_FLOAT}
const KIND := "base"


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
