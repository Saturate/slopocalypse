class_name HousePosts
extends RefCounted
## Where the men of a squad that holds a house stand (#343), in the house's own space: at the
## street windows of the flats either side of one staircase, inside its front door looking out,
## and on the landing above looking down the stairs. Their supplies lie at a courtyard window
## one floor up, out of the street's sight. Seeded, for apartment blocks (VoxApartment).

const BEHIND_DOOR := 0.9
const HIGHEST := 3
## A flag hangs from this far over the floor of the second storey, on the pier beside the stairs.
const FLAG_TOP := 0.85
const FLAG_BESIDE := 0.25
const DECK_OVER_RIDGE := 0.05


## Returns {windows, door, stairs, supplies, lookout (none on a flat roof): each an Array of
## {at: Vector3, yaw}, flags: Array[Vector3] (the top middle of each, on the wall's face),
## stairwell: which one}.
static func of(params: Dictionary, window_posts: int, seed: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed, "house posts"])
	var gen := VoxApartment.new()
	var p := gen.with_defaults(params)
	var plan := gen.layout(p)
	var levels: Array = plan["levels"]
	var flats: Array = plan["flats"]
	var bays: Array = plan["bays"]
	var half := float(plan["depth"]) / 2.0
	var wall := float(plan["wall"])
	var s := rng.randi() % bays.size()
	var bay: Vector2 = bays[s]
	var count := int(p["windows"])
	var windows: Array[Dictionary] = []
	var supplies: Array[Dictionary] = []
	for f in [s * 2, s * 2 + 1]:
		for k in count:
			var x := VoxApartment.window_x(flats[f], count, k)
			for level in range(1, mini(HIGHEST + 1, levels.size())):
				windows.append({"at": Vector3(x, float(levels[level]), -half + wall + CityGuards.BEHIND_WINDOW), "yaw": 0.0})
			supplies.append({"at": Vector3(x, float(levels[1]), half - wall - CityGuards.BEHIND_WINDOW), "yaw": PI})
	var door: Vector3 = (plan["doors"] as Array)[s]
	var landing := -half + wall + VoxApartment.LANDING / 2.0
	return {
		"windows": CityGuards.pick(windows, window_posts, rng),
		"door": [{"at": Vector3(door.x, float(plan["ground"]), -half + wall + BEHIND_DOOR), "yaw": 0.0}],
		"stairs": [{"at": Vector3(lerpf(bay.x, bay.y, 0.7), float(levels[1]), landing), "yaw": PI}],
		"supplies": CityGuards.pick(supplies, 1, rng),
		"lookout": _lookout(params, flats[s * 2 + 1]),
		"stairwell": s,
		"flags": PackedVector3Array([
			Vector3(bay.x + FLAG_BESIDE, float(levels[2]) + FLAG_TOP, -half), Vector3(bay.y - FLAG_BESIDE, float(levels[2]) + FLAG_TOP, -half),
		]),
	}


## On a deck over the ridge, above the middle of `flat`.
static func _lookout(params: Dictionary, flat: Vector2) -> Array[Dictionary]:
	var roof := VoxApartment.roof_spots(params)
	if roof.is_empty():
		return []
	var ridge: Vector3 = roof["ridge"][0]
	return [{"at": Vector3((flat.x + flat.y) / 2.0, ridge.y + DECK_OVER_RIDGE, 0.0), "yaw": 0.0}]
