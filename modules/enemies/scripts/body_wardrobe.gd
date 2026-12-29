class_name BodyWardrobe
extends Node
## Clients: makes every look people can have, each faction's uniform and every civilian's clothes
## (CivilianClothes), while the game loads, so a street filling with people builds nothing (#416). Tells
## `player.look_made` {skeleton} for each, wearing it, for modules that work out something per
## body mesh. Goes away when it is done.

const BODY := "res://modules/player/scenes/player_body.tscn"
const WORN: Array[String] = ["Mesh", "Arms"]

## The usual body's meshes, before any dye.
static var _plain: Dictionary[String, Mesh] = {}

## enemies.json's `civilians.wardrobe`.
var wardrobe: Dictionary = {}

## The uniform tints soldiers can wear ([r, g, b] each).
var tints: Array = []

var _body: Node3D
var _next := 0


func _ready() -> void:
	_body = (load(BODY) as PackedScene).instantiate() as Node3D


func _exit_tree() -> void:
	if is_instance_valid(_body):
		_body.free()


func _process(_delta: float) -> void:
	var skeleton := _body.get_node(^"Skeleton") as Skeleton3D
	if _next < tints.size():
		dye(skeleton, tints[_next])
	elif _next - tints.size() < int(wardrobe.get("looks", 1.0)):
		CivilianClothes.wear(skeleton, _next - tints.size(), wardrobe)
	else:
		queue_free()
		set_process(false)
		return
	EventBus.publish(&"player.look_made", {"skeleton": skeleton})
	_next += 1


## Puts the usual body's meshes on `skeleton` with their cloth dyed `tint` ([r, g, b]).
static func dye(skeleton: Skeleton3D, tint: Array) -> void:
	if skeleton == null:
		return
	if _plain.is_empty():
		var body := (load(BODY) as PackedScene).instantiate()
		for part in WORN:
			_plain[part] = (body.get_node("Skeleton/" + part) as MeshInstance3D).mesh
		body.free()
	for part in WORN:
		(skeleton.get_node(part) as MeshInstance3D).mesh = BodyShape.tinted(_plain[part], Color(float(tint[0]), float(tint[1]), float(tint[2])))
