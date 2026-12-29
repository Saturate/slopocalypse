class_name Eating
extends Node
## Server: players eating. It takes the food's time and stops, with the food kept, when they
## sprint, fire, treat a wound or go under. Flat-pack food is assembled first, and moving then
## means starting over.

## Someone began, ended or gave up: `{item, seconds, assemble, note}`; `seconds` 0 when it is over.
signal changed(player: PlayerController, news: Dictionary)
signal smelled(player: PlayerController, stink: Dictionary)

const STEP_MISSING := "Step 7 missing. Start again."
const GAGGED := "It comes back up."

var config: Dictionary
## PlayerController -> their stomach (FoodRules), {} for nobody.
var stomach_of: Callable

## Eater -> {item, assembling, left}.
var _meals: Dictionary[PlayerController, Dictionary] = {}


## Returns why not, or "" when it has begun.
func start(player: PlayerController, item: String) -> String:
	var eating := _eating(item)
	var stomach: Dictionary = stomach_of.call(player)
	if eating.is_empty() or stomach.is_empty():
		return "Not food"
	if _unfit(player):
		return "Not now"
	if int(_inventory().call(&"count", _peer(player), item)) <= 0:
		return "None left"
	if _meals.has(player) and _meals[player]["item"] == item:
		return ""
	if not helps(stomach, eating):
		return "You are full"
	stop(player)
	var assembling := float(eating.get("assemble", 0.0))
	_meals[player] = {"item": item, "assembling": assembling, "left": float(eating["seconds"])}
	if eating.has("stink"):
		_open(player, item, eating)
	changed.emit(player, {"item": item, "seconds": FoodRules.seconds(eating), "assemble": assembling, "note": ""})
	return ""


## Whether eating it does anything for someone this full.
static func helps(stomach: Dictionary, eating: Dictionary) -> bool:
	for need: String in ["energy", "hydration"]:
		if float(eating[need]) > 0.0 and float(stomach[need]) < FoodRules.FULL - 1.0:
			return true
	return eating.has("pep") or eating.has("dulls_pain")


func is_eating(player: PlayerController) -> bool:
	return _meals.has(player)


func stop(player: PlayerController, note := "Stopped") -> void:
	if not _meals.has(player):
		return
	var item := str(_meals[player]["item"])
	_meals.erase(player)
	changed.emit(player, {"item": item, "seconds": 0.0, "assemble": 0.0, "note": note})


func tick(delta: float) -> void:
	for player: PlayerController in _meals.keys():
		var meal: Dictionary = _meals[player]
		# In a car the player is stopped as they were when they got in, sprint and all.
		var moving := player.can_process()
		if _unfit(player) or (moving and (player.intent().fire or player.is_sprinting())):
			stop(player)
		elif float(meal["assembling"]) > 0.0:
			if moving and player.horizontal_speed() > float(config["still_speed"]):
				stop(player, STEP_MISSING)
			else:
				meal["assembling"] = float(meal["assembling"]) - delta
		else:
			meal["left"] = float(meal["left"]) - delta
			if float(meal["left"]) <= 0.0:
				stop(player, _finish(player, str(meal["item"])))


## A tin smells from when it is opened, eaten or not, and only the once.
func _open(player: PlayerController, item: String, eating: Dictionary) -> void:
	var inventory := _inventory()
	var peer := _peer(player)
	var tin: Dictionary = inventory.call(&"server_most_used", peer, item, int(eating.get("uses", 1)))
	var data: Dictionary = (inventory.call(&"item_data", int(tin["uid"])) as Dictionary).duplicate(true)
	if data.has("opened"):
		return
	data["opened"] = true
	inventory.call(&"server_set_item_data", peer, int(tin["uid"]), data)
	smelled.emit(player, eating["stink"])


## Eats it, and returns what there is to say about it.
func _finish(player: PlayerController, item: String) -> String:
	var eating := _eating(item)
	var inventory := _inventory()
	var peer := _peer(player)
	var pack: Dictionary = inventory.call(&"server_most_used", peer, item, int(eating.get("uses", 1)))
	if pack.is_empty():
		return "None left"
	var left := int(pack["left"])
	# How many are really in the bag shows once it is opened.
	if eating.has("uses_range") and not (inventory.call(&"item_data", int(pack["uid"])) as Dictionary).has("uses"):
		left = randi_range(int(eating["uses_range"][0]), int(eating["uses_range"][1]))
	var pieces := FoodRules.bite(eating, left)
	if not bool(inventory.call(&"server_set_uses", peer, int(pack["uid"]), left - pieces)):
		return "None left"
	if left <= pieces:
		for id: String in eating.get("leaves", []):
			inventory.call(&"server_give", peer, id)
	if randf() < float(eating.get("gag", 0.0)):
		return GAGGED
	var extra := FoodRules.eat(stomach_of.call(player), item, pieces, config)
	if eating.has("dulls_pain"):
		var bodies := get_tree().get_first_node_in_group(&"body_api")
		if bodies != null:
			bodies.call(&"server_dull_pain", player, float(eating["dulls_pain"]))
	return "They go well together: +%d energy" % roundi(extra) if extra > 0.0 else ""


func _eating(item: String) -> Dictionary:
	return (config["foods"].get(item, {}) as Dictionary).get("eat", {})


## Sitting in a car is no reason not to eat.
func _unfit(player: PlayerController) -> bool:
	var bodies := get_tree().get_first_node_in_group(&"body_api")
	return bool(player.get_meta(&"dead", false)) or player.swimming or player.climbing \
		or (bodies != null and bool(bodies.call(&"server_is_treating", player)))


static func _peer(player: PlayerController) -> int:
	return int(player.get_meta(&"peer_id", 1))


func _inventory() -> Node:
	return get_tree().get_first_node_in_group(&"inventory_api")
