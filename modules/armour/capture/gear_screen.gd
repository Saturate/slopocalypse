extends Node3D
## Capture setup (#565): the gear screen with a fresh vest on, a nearly spent helmet, and
## another vest in the backpack, the mouse over the worn vest so the line below describes it.

const PLAYER := "res://modules/player/scenes/player.tscn"
const MODULES: Array[String] = ["res://modules/weapons/weapons_module.gd", "res://modules/inventory/inventory_module.gd", "res://modules/armour/armour_module.gd"]
const HOVER_AT := 20

var _screen: InventoryScreen
var _ticks := 0


func _ready() -> void:
	var inventory: Node
	for path in MODULES:
		var module: Node = (load(path) as GDScript).new()
		add_child(module)
		if path.contains("inventory"):
			inventory = module
	var player: Node = (load(PLAYER) as PackedScene).instantiate()
	player.set_meta(&"peer_id", 1)
	add_child(player)
	EventBus.publish(&"player.spawned", {"player": player, "local": false})
	inventory.call(&"server_wear", 1, "armour", "armour_4", {"durability": 61.0, "most": 70.0})
	inventory.call(&"server_wear", 1, "helmet", "helmet_light", {"durability": 4.0, "most": 25.0})
	inventory.call(&"server_give", 1, "armour_1")
	_screen = InventoryScreen.new()
	_screen.inventory = inventory
	_screen.peer = 1
	add_child(_screen)
	_screen.open()
	_screen.set_process_input(false)


func _process(_delta: float) -> void:
	_ticks += 1
	if _ticks == HOVER_AT:
		var worn := _screen.item_at(false, {"slot": "armour"})
		_screen.call(&"_show_info", str(worn["item"]), int(worn["uid"]))
