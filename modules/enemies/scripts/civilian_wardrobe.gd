class_name CivilianWardrobe
extends Node
## Clients: makes every look civilians can have (CivilianClothes) a mesh at a time while the
## game loads, one look a frame, so a street filling with people builds nothing (#416). Tells
## `player.look_made` {skeleton} for each, wearing it, for modules that work out something per
## body mesh. Goes away when it is done.

const BODY := "res://modules/player/scenes/player_body.tscn"

## enemies.json's `civilians.wardrobe`.
var wardrobe: Dictionary = {}

var _body: Node3D
var _next := 0


func _ready() -> void:
	_body = (load(BODY) as PackedScene).instantiate() as Node3D


func _exit_tree() -> void:
	if is_instance_valid(_body):
		_body.free()


func _process(_delta: float) -> void:
	if _next >= int(wardrobe.get("looks", 1.0)):
		queue_free()
		set_process(false)
		return
	var skeleton := _body.get_node(^"Skeleton") as Skeleton3D
	CivilianClothes.wear(skeleton, _next, wardrobe)
	EventBus.publish(&"player.look_made", {"skeleton": skeleton})
	_next += 1
