extends Node3D
## Capture setup: the inventory of someone low on water with a bag of food, the energy and
## water bars under their gear (`--view=trader`: the trader's food shelf instead).

const WORLD := "res://modules/world/scenes/world.tscn"
const PLAYER := "res://modules/player/scenes/player.tscn"
const INVENTORY := "res://modules/inventory/inventory_module.gd"
const BODY := "res://modules/body/body_module.gd"
const FOOD := "res://modules/food/food_module.gd"
const TRADER := "res://modules/trader/trader_module.gd"
const WEAPONS := "res://modules/weapons/weapons_module.gd"
const MISSIONS := "res://modules/missions/missions_module.gd"
## Enough for some of the shelf and not for all of it.
const TOKENS := 5
const CARRIED: Array[String] = ["rugbroed", "koettbollar", "akva", "lefse", "surstroemming", "insexnyckel"]


func _ready() -> void:
	var shopping := "--view=trader" in OS.get_cmdline_user_args()
	var world := await VoxelWorld.add_and_wait(self, WORLD)
	_module(WEAPONS)
	var inventory := _module(INVENTORY)
	_module(MISSIONS).call(&"server_set_tokens", 1, TOKENS)
	_module(BODY)
	var food := _module(FOOD)
	var trader := _module(TRADER)
	var me := (load(PLAYER) as PackedScene).instantiate() as PlayerController
	me.set_meta(&"peer_id", 1)
	me.set_meta(&"player_name", "Ana")
	me.add_to_group(&"players")
	add_child(me)
	me.global_position = VoxelWorld.spawn_of(world, Vector3(0.0, 0.1, 0.0))
	EventBus.publish(&"player.spawned", {"player": me, "local": true})
	(me.get_node("Body") as Node3D).visible = false
	(me.get_node("Head/Camera") as Camera3D).current = true
	inventory.call(&"server_give", 1, "bag_large")
	for item in CARRIED:
		inventory.call(&"server_give", 1, item, {"uses": 1} if item == "rugbroed" else {})
	food.call(&"server_set_need", me, "energy", 62.0)
	food.call(&"server_set_need", me, "hydration", 14.0)
	if shopping:
		EventBus.publish(&"trader.opened", {"peer": 1})
		var shop := trader.get_node("TraderScreen") as TraderScreen
		shop.set_category("food")
		return
	var screen := InventoryScreen.new()
	screen.inventory = inventory
	screen.peer = 1
	add_child(screen)
	screen.open()


func _module(path: String) -> Node:
	var module: Node = (load(path) as GDScript).new()
	add_child(module)
	return module
