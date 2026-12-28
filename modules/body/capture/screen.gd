extends Node3D
## Capture setup: the inventory with a badly hurt body beside the gear (`--view=hud`: the game
## view instead, with a treatment under way and a bleeding teammate ahead).

const WORLD := "res://modules/world/scenes/world.tscn"
const PLAYER := "res://modules/player/scenes/player.tscn"
const INVENTORY := "res://modules/inventory/inventory_module.gd"
const BODY := "res://modules/body/body_module.gd"

var _body: Node


func _ready() -> void:
	var hud := "--view=hud" in OS.get_cmdline_user_args()
	var world := await VoxelWorld.add_and_wait(self, WORLD)
	var inventory: Node = (load(INVENTORY) as GDScript).new()
	add_child(inventory)
	_body = (load(BODY) as GDScript).new()
	add_child(_body)
	var at := VoxelWorld.spawn_of(world, Vector3(0.0, 0.1, 0.0))
	var me := _person(1, "Ana", at, true)
	var mate := _person(2, "Bo", at + Vector3(0.7, 0.0, -1.9 if not hud else -5.0), false)
	(mate.get_node("Body") as Node3D).visible = true
	for wound: Array in [["left_leg", "health", 0.0], ["left_leg", "gone", 1.0], ["left_leg", "bleeding", 2.0], ["right_arm", "health", 14.0], ["right_arm", "fracture", 1.0], ["right_arm", "pain", 30.0], ["chest", "health", 50.0], ["stomach", "health", 0.0], ["stomach", "bleeding", 1.0]]:
		if not hud or wound[0] != "left_leg":
			_body.call(&"server_set_part", me, wound[0], wound[1], wound[2])
	_body.call(&"server_set_part", mate, "chest", "bleeding", 2.0)
	(me.get_node("Body") as Node3D).visible = false
	(me.get_node("Head/Camera") as Camera3D).current = true
	if hud:
		var player_hud := PlayerHud.new()
		player_hud.player = me
		add_child(player_hud)
		_body.call_deferred(&"server_treat", 1, 1, "medkit")
		return
	var screen := InventoryScreen.new()
	screen.inventory = inventory
	screen.peer = 1
	add_child(screen)
	screen.open()
	_body.set(&"picked_part", "right_arm")


func _person(peer: int, named: String, at: Vector3, local: bool) -> PlayerController:
	var person := (load(PLAYER) as PackedScene).instantiate() as PlayerController
	person.set_meta(&"peer_id", peer)
	person.set_meta(&"player_name", named)
	person.add_to_group(&"players")
	add_child(person)
	person.global_position = at
	EventBus.publish(&"player.spawned", {"player": person, "local": local})
	return person
