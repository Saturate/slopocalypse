extends Node
## The factions' main bases (#343): each of the map's base sites belongs to a faction, which
## keeps soldiers on its walls, at its gate and walking round inside, and flies its flag there.
## The site's buildings come from the sites module. The server posts the soldiers one at a time;
## those who fell or gave up are replaced one by one while no player is near enough to see it, so
## a base that was cleared stays quiet as long as somebody is there.

const CONFIG := "res://modules/bases/data/bases.json"

var config: Dictionary = {}

## Each {site, frame, faction, posts (BasePlan.garrison), men (who has each post, null for
## nobody), replace_in (seconds)}.
var _bases: Array[Dictionary] = []
## Server: posts still to be manned for the first time, as [base, post].
var _to_man: Array[Vector2i] = []
var _squads: BaseSquads


func _ready() -> void:
	var data: Variant = Data.load_json(CONFIG)
	if not (data is Dictionary and BasePlan.valid(CONFIG, data)):
		return
	config = data
	EventBus.subscribe(&"world.ready", _on_world_ready)


func _exit_tree() -> void:
	EventBus.unsubscribe(&"world.ready", _on_world_ready)


## Server: the squads out on an errand (BaseSquads.report).
func squads() -> Array:
	return _squads.report() if _squads != null else []


## The bases as they are now: [{faction, at, yaw, alive, men (paths of those who hold it)}].
func bases() -> Array:
	return _bases.map(func(base: Dictionary) -> Dictionary:
		var frame: Transform3D = base["frame"]
		var men := (base["men"] as Array).filter(_holds)
		return {"faction": base["faction"], "at": frame.origin, "yaw": frame.basis.get_euler().y, "alive": men.size(), "men": men.map(func(man: Node) -> String: return str(man.get_path()))})


## Whether `man` still holds his post: one who gave up is alive, but does not.
static func _holds(man: Variant) -> bool:
	return is_instance_valid(man) and not (man as Node).get_meta(&"dead", false) and not (man as Node).get_meta(&"surrendered", false)


func _on_world_ready(_payload: Dictionary) -> void:
	var ground := get_tree().get_first_node_in_group(&"ground")
	var factions := get_tree().get_first_node_in_group(&"factions_api")
	if not _bases.is_empty() or factions == null or ground == null or not ground.has_method(&"map_site_list"):
		return
	_bases = BasePlan.of(ground.call(&"map_site_list"), factions.call(&"ids"))
	for i in _bases.size():
		var base := _bases[i]
		var posts := BasePlan.garrison(base["frame"], config)
		base["posts"] = posts
		base["men"] = posts.map(func(_post: Dictionary) -> Variant: return null)
		base["replace_in"] = float(config["replace"]["seconds"])
		if multiplayer.is_server():
			for k in posts.size():
				_to_man.append(Vector2i(i, k))
			var soldiers := get_tree().get_first_node_in_group(&"enemies_api")
			if soldiers != null:
				soldiers.call(&"server_keep_clear", (base["frame"] as Transform3D).origin, float(config["clear"]))
		if DisplayServer.get_name() != "headless":
			var flag := BaseFlag.of(base["faction"], (factions.call(&"info", base["faction"]) as Dictionary).get("tint", [1.0, 1.0, 1.0]), config["flag"])
			add_child(flag)
			flag.transform = (base["frame"] as Transform3D).translated_local(BasePlan.point(config["flag"]["at"]))

	if multiplayer.is_server() and not _bases.is_empty():
		_squads = BaseSquads.new()
		_squads.name = "Squads"
		_squads.config = config["squads"]
		_squads.bases = _bases
		add_child(_squads)


func _physics_process(delta: float) -> void:
	if _bases.is_empty() or not multiplayer.is_server():
		return
	var prof := Prof.start()
	if not _to_man.is_empty():
		var next: Vector2i = _to_man.pop_front()
		_man(_bases[next.x], next.y)
	else:
		for base in _bases:
			_replace(base, delta)
	Prof.stop(&"bases/garrison", prof)


func _man(base: Dictionary, k: int) -> void:
	var soldiers := get_tree().get_first_node_in_group(&"enemies_api")
	if soldiers == null:
		return
	var before: Variant = base["men"][k]
	if is_instance_valid(before) and (before as Node).get_meta(&"surrendered", false):
		(before as Node).queue_free()
	var post: Dictionary = base["posts"][k]
	base["men"][k] = soldiers.call(&"server_spawn_guard", post["at"], post["yaw"], post["route"], base["faction"])


func _replace(base: Dictionary, delta: float) -> void:
	var men: Array = base["men"]
	var empty := men.find_custom(func(man: Variant) -> bool: return not _holds(man))
	if empty < 0:
		base["replace_in"] = float(config["replace"]["seconds"])
		return
	base["replace_in"] = float(base["replace_in"]) - delta
	if float(base["replace_in"]) > 0.0 or _player_near((base["frame"] as Transform3D).origin):
		return
	base["replace_in"] = float(config["replace"]["seconds"])
	_man(base, empty)


func _player_near(at: Vector3) -> bool:
	var cars := PlayerSpot.cars_api(get_tree())
	return get_tree().get_nodes_in_group(&"players").any(func(p: Node) -> bool:
		return p is Node3D and PlayerSpot.of(p, cars).distance_to(at) < float(config["replace"]["away"]))
