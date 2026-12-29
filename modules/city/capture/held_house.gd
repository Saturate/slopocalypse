extends "res://modules/city/capture/fall.gd"
## Capture setup (--frames 360 --sheet 6): a house held by each faction in turn, from across the
## street and from near its door, with player bodies standing in for the men (CityHold).

const BODY := "res://modules/player/scenes/player.tscn"
const FACTIONS := "res://modules/factions/data/factions.json"
const SHOT := 60

var _flags: HouseFlags
var _fort: HouseFort
var _men: Array[Node] = []


func _process(_delta: float) -> void:
	if _frame % SHOT == 0:
		_shot(_frame / SHOT)
	_frame += 1


func _shot(i: int) -> void:
	var house := _site.buildings[0]
	var factions: Dictionary = (Data.load_json(FACTIONS) as Dictionary)["factions"]
	var id := str(factions.keys()[(i / 2) % factions.size()])
	if i % 2 == 0:
		if _flags != null:
			_flags.free()
		if _fort != null:
			_fort.free()
		for man in _men:
			man.free()
		_men.clear()
		var posts := HousePosts.of(house.params, 4, i)
		_flags = HouseFlags.on(house, {"faction": id, "tint": factions[id]["tint"], "flags": posts["flags"]})
		_fort = HouseFort.on(house, HouseFort.of(house.params, posts, i, PackedVector3Array()))
		for kind: String in ["windows", "door", "stairs", "lookout"]:
			for post: Dictionary in posts[kind]:
				var man: PlayerController = (load(BODY) as PackedScene).instantiate()
				man.set_physics_process(false)
				add_child(man)
				(man.get_node("Body/Skeleton/Band") as Node3D).hide()
				man.global_transform = house.global_transform * Transform3D(Basis(Vector3.UP, float(post["yaw"])), post["at"])
				_men.append(man)
		var flag: Vector3 = (posts["flags"] as PackedVector3Array)[0]
		_camera.global_position = house.global_transform * Vector3(flag.x - 6.0, 1.7, flag.z - 15.0)
		_camera.look_at(house.global_transform * Vector3(flag.x + 1.5, 5.5, flag.z))
	elif i == 5:
		var deck: Vector3 = HousePosts.of(house.params, 4, i - 1)["lookout"][0]["at"]
		_camera.global_position = house.global_transform * (deck + Vector3(-5.0, 1.0, -8.0))
		_camera.look_at(house.global_transform * (deck + Vector3.UP * 0.3))
	else:
		var flag := _flags.get_child(0) as Node3D
		_camera.global_position = house.global_transform * (flag.position + Vector3(-1.5, -4.0, -6.0))
		_camera.look_at(house.global_transform * (flag.position + Vector3(1.5, -2.0, 0.0)))
