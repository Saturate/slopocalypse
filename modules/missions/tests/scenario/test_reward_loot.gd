extends GdUnitTestSuite
## A paid mission also hands each rider a roll of the inventory's reward loot (#563): rounds
## and the like with found contents; what does not fit lands at the rider's feet.

const PLAYER := "res://modules/player/scenes/player.tscn"
const INVENTORY := "res://modules/inventory/inventory_module.gd"
const MISSIONS := "res://modules/missions/missions_module.gd"
const PEER := 61

var _inventory: Node
var _missions: Node


func before_test() -> void:
	_inventory = auto_free((load(INVENTORY) as GDScript).new())
	add_child(_inventory)
	_missions = auto_free((load(MISSIONS) as GDScript).new())
	add_child(_missions)
	var player: PlayerController = auto_free((load(PLAYER) as PackedScene).instantiate())
	player.set_meta(&"peer_id", PEER)
	player.add_to_group(&"players")
	add_child(player)
	EventBus.publish(&"player.spawned", {"player": player, "local": false})


func _reward_items() -> Array:
	return (((_inventory.get(&"_data") as Dictionary)["reward_loot"] as Dictionary)["items"] as Dictionary).keys()


func _carried() -> Array:
	return (_inventory.call(&"grid_of", PEER) as InventoryGear).all_items().map(func(p: Dictionary) -> String: return str(p["item"]))


func test_a_rider_gets_a_roll_of_reward_loot() -> void:
	var before := _carried()
	_missions.call(&"_give_reward_loot", PEER)
	var gained := _carried()
	for item: String in before:
		gained.erase(item)
	assert_int(gained.size()).is_greater(0)
	for item: String in gained:
		assert_bool(_reward_items().has(item)).override_failure_message("%s is not reward loot" % item).is_true()


func test_reward_loot_that_does_not_fit_lands_at_the_riders_feet() -> void:
	while _inventory.call(&"server_give", PEER, "breach_charge"):
		pass
	var loose := get_tree().get_nodes_in_group(&"loot").size()
	_missions.call(&"_give_reward_loot", PEER)
	await get_tree().process_frame
	assert_int(get_tree().get_nodes_in_group(&"loot").size()).is_greater(loose)
