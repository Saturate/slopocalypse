class_name HouseFlags
extends Node3D
## Client: the long flags a faction hangs on a house it holds (CityHold), in its colour. A flag
## goes with the wall it hangs on.

const SHADER := preload("res://modules/city/shaders/flag.gdshader")
const CLOTH := Vector2(1.0, 2.7)
const OFF_THE_WALL := 0.12
const FOLDS := 10
const LOOKS_EVERY := 0.5
## The cloth is darker than the faction's uniform tint, which only colours cloth over cloth.
const DYE := 0.62

var _house: CityBuilding
var _looked := 0.0


static func on(house: CityBuilding, held: Dictionary) -> HouseFlags:
	var flags := HouseFlags.new()
	flags._house = house
	flags.name = "HouseFlags"
	var tint: Array = held["tint"]
	var colour := Color(float(tint[0]), float(tint[1]), float(tint[2])) * DYE
	var mesh := PlaneMesh.new()
	mesh.size = CLOTH
	mesh.orientation = PlaneMesh.FACE_Z
	mesh.subdivide_depth = FOLDS
	mesh.subdivide_width = 3
	mesh.center_offset = Vector3(0.0, -CLOTH.y / 2.0, 0.0)
	var cloth := ShaderMaterial.new()
	cloth.shader = SHADER
	cloth.set_shader_parameter(&"dye", colour)
	cloth.set_shader_parameter(&"mark", absi(hash(held["faction"])) % 3)
	cloth.set_shader_parameter(&"size", CLOTH)
	mesh.material = cloth
	for at: Vector3 in held["flags"]:
		var flag := MeshInstance3D.new()
		flag.mesh = mesh
		flag.position = at + Vector3.FORWARD * OFF_THE_WALL
		flags.add_child(flag)
	house.add_child(flags)
	return flags


func _process(delta: float) -> void:
	_looked += delta
	if _looked < LOOKS_EVERY:
		return
	_looked = 0.0
	for flag: Node3D in get_children():
		if not hangs(flag.position):
			flag.queue_free()


## Whether there is wall left behind the top of a flag at `at`.
func hangs(at: Vector3) -> bool:
	return _house.model.colour_at(Vector3(at.x, at.y - 0.1, at.z + OFF_THE_WALL + _house.model.voxel_size() * 1.5)).a > 0.0
