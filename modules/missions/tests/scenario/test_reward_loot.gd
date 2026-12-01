extends GdUnitTestSuite
## A paid mission also hands each rider a roll on `reward_loot` (#563): rounds and the like,
## given through the inventory with found contents.

const PLAYER := "res://modules/player/scenes/player.tscn"
const INVENTORY := "res://modules/inventory/inventory_module.gd"
const MISSIONS := "res://modules/missions/missions_module.gd"


func test_a_rider_gets_a_roll_of_reward_loot() -> void:
	var inventory: Node = auto_free((load(INVENTORY) as GDScript).new())
	add_child(inventory)
	var missions: Node = auto_free((load(MISSIONS) as GDScript).new())
	add_child(missions)
	var player: PlayerController = auto_free((load(PLAYER) as PackedScene).instantiate())
	player.set_meta(&"peer_id", 61)
	player.add_to_group(&"players")
	add_child(player)
	EventBus.publish(&"player.spawned", {"player": player, "local": false})
	var before := (inventory.call(&"grid_of", 61) as InventoryGear).all_items().size()
	missions.call(&"_give_reward_loot", 61)
	assert_int((inventory.call(&"grid_of", 61) as InventoryGear).all_items().size()).is_greater(before)
