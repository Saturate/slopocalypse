class_name CityHold
extends Node
## Server: a squad hostile to the city's guards has taken one of its houses (#343) and holds it
## until every one of them is dead or has given up: men at the windows, one behind the door, one on the stairs,
## and their supplies upstairs. They board up the windows they can be reached by, put sandbags by
## the door and a lookout on the roof (`city.fortified`). Some time later, with no player near,
## another house is taken: by a squad that walks there (`server_move_in`) when the bases module
## sends them, else by one that is simply there.
## Everyone is told which house and whose (`city.held`), so their flags hang on it.

const REQUIRED := {"window_posts": TYPE_FLOAT, "again_seconds": TYPE_FLOAT, "again_distance": TYPE_FLOAT}

## city.json's `hold` block.
var config: Dictionary = {}
var site: CitySite
var men: Array[Node] = []
## What everyone was last told: {house, faction, tint, flags}, or empty when no house is held.
var held: Dictionary = {}

## What they put up on it: {house, pieces (HouseFort.of)}. It stays when they are gone, until
## another house is taken.
var fort: Dictionary = {}

var _crate: Node
var _taken := 0
var _quiet_for := 0.0
## Men a house is held by at the least: behind the door, on the stairs, on the roof, at a window.
const FEWEST := 4


func _process(delta: float) -> void:
	if not multiplayer.is_server() or site == null or site.pending() > 0:
		return
	if _taken == 0:
		server_take()
	elif not held.is_empty():
		if alive() == 0:
			_give_up()
	elif _player_near():
		_quiet_for = 0.0
	else:
		_quiet_for += delta
		if _quiet_for >= float(config["again_seconds"]) and get_tree().get_first_node_in_group(&"squads_api") == null:
			_quiet_for = 0.0
			server_take()


## `strong` men of `faction` who walked to `at` move into the whole house nearest there. False,
## and they stay outside, when a house is held or was not long ago, a player could see them do
## it, they are too few, or the city's guards are their friends.
func server_move_in(faction: String, strong: int, at: Vector3) -> bool:
	if _taken == 0 or not held.is_empty() or strong < FEWEST or _quiet_for < float(config["again_seconds"]) or _player_near():
		return false
	var factions := get_tree().get_first_node_in_group(&"factions_api")
	if factions == null or not (factions.call(&"rivals_of", factions.call(&"guard_faction")) as Array).has(faction):
		return false
	if not server_take(faction, at, strong):
		return false
	_quiet_for = 0.0
	return true


## A rival squad takes a house now; false when there is no rival, no soldiers or no house left
## whole. `by`, `near` and `strong` say who, the house nearest where, and how many of them there
## are; left out, chance decides and every post is manned.
func server_take(by := "", near := Vector3.INF, strong := 0) -> bool:
	_taken += 1
	var soldiers := get_tree().get_first_node_in_group(&"enemies_api")
	var factions := get_tree().get_first_node_in_group(&"factions_api")
	if soldiers == null or factions == null:
		return false
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(site.config.get("seed", 1)), "hold", _taken])
	var rivals: Array = factions.call(&"rivals_of", factions.call(&"guard_faction"))
	var houses := _whole_houses()
	if rivals.is_empty() or houses.is_empty():
		return false
	var faction := str(rivals[rng.randi() % rivals.size()])
	var id := houses[rng.randi() % houses.size()]
	if not by.is_empty():
		faction = by
		for other in houses:
			if site.houses[other].global_position.distance_squared_to(near) < site.houses[id].global_position.distance_squared_to(near):
				id = other
	var house := site.houses[id]
	var seed := rng.randi()
	var posts := HousePosts.of(house.params, int(config["window_posts"]), seed)
	if strong > 0:
		var elsewhere := (posts["door"] as Array).size() + (posts["stairs"] as Array).size() + (posts["lookout"] as Array).size()
		posts["windows"] = (posts["windows"] as Array).slice(0, strong - elsewhere)
	var turned := house.global_basis.get_euler().y
	_clear_the_last()
	# First, since the lookout stands on what they built.
	fort = {"house": id, "pieces": HouseFort.of(house.params, posts, seed, _in_the_way(house))}
	Net.server_broadcast(&"city.fortified", fort)
	for kind: String in ["windows", "door", "stairs", "lookout"]:
		for post: Dictionary in posts[kind]:
			var man: Node = soldiers.call(&"server_spawn_guard", house.global_transform * (post["at"] as Vector3), float(post["yaw"]) + turned, [], faction)
			if man != null:
				men.append(man)
	_put_out_supplies(house, posts["supplies"])
	held = {"house": id, "faction": faction, "tint": (factions.call(&"info", faction) as Dictionary).get("tint", [1.0, 1.0, 1.0]), "flags": posts["flags"]}
	Net.server_broadcast(&"city.held", held)
	return true


## How many still hold it: one who gave up holds nothing.
func alive() -> int:
	return men.filter(func(m: Variant) -> bool: return is_instance_valid(m) and not (m as Node).get_meta(&"dead", false) and not (m as Node).get_meta(&"surrendered", false)).size()


## Those who gave up in the last house are still sitting there; nobody is near to see them go.
func _clear_the_last() -> void:
	for man: Variant in men:
		if is_instance_valid(man) and (man as Node).get_meta(&"surrendered", false) and not (man as Node).get_meta(&"dead", false):
			(man as Node).queue_free()
	men.clear()


func _give_up() -> void:
	held = {}
	Net.server_broadcast(&"city.held", held)


## Where things already stand by `house`, in its own space.
func _in_the_way(house: CityBuilding) -> PackedVector3Array:
	var out := PackedVector3Array()
	for thing in site.things:
		out.append(house.global_transform.affine_inverse() * thing.global_position)
	return out


func _whole_houses() -> Array[String]:
	var out: Array[String] = []
	for id in site.houses:
		var house := site.houses[id]
		if house.generator == "VoxApartment" and float(house.params["floors"]) >= 3.0 and house.edits().is_empty():
			out.append(id)
	return out


func _put_out_supplies(house: CityBuilding, spots: Array) -> void:
	var inventory := get_tree().get_first_node_in_group(&"inventory_api")
	if inventory == null:
		return
	if is_instance_valid(_crate):
		inventory.call(&"server_remove_container", _crate)
	for spot: Dictionary in spots:
		_crate = inventory.call(&"server_spawn_mission_crate", house.global_transform * (spot["at"] as Vector3), inventory.call(&"roll_crate_loot"))


func _player_near() -> bool:
	var cars := PlayerSpot.cars_api(get_tree())
	for p: Node in get_tree().get_nodes_in_group(&"players"):
		if p is Node3D and PlayerSpot.of(p as Node3D, cars).distance_to(site.global_position) < float(config["again_distance"]):
			return true
	return false
