class_name HouseFlags
extends Node3D
## Client: the long flags a faction hangs on a house it holds (CityHold), in its colour. A flag
## goes with the wall it hangs on.

const SHADER := preload("res://modules/city/shaders/flag.gdshader")
const CLOTH := Vector2(1.1, 3.3)
const OFF_THE_WALL := 0.12
const FOLDS := 10
const LOOKS_EVERY := 0.5
## The cloth is darker than the faction's uniform tint, which only colours cloth over cloth.
const DYE := 0.5
## The pole a flag hangs from sticks out past the cloth by this much on each side.
const POLE_PAST := 0.08
const POLE_THICK := 0.045
const POLE_COLOUR := Color(0.16, 0.15, 0.14)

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
	var pole := _pole()
	for at: Vector3 in held["flags"]:
		var flag := MeshInstance3D.new()
		flag.mesh = mesh
		flag.position = at + Vector3.FORWARD * OFF_THE_WALL
		flags.add_child(flag)
		var rod := MeshInstance3D.new()
		rod.mesh = pole
		flag.add_child(rod)
	house.add_child(flags)
	return flags


## A rod across the top of the cloth on two arms from the wall.
static func _pole() -> ArrayMesh:
	var st := LowPoly.begin()
	var wide := CLOTH.x + POLE_PAST * 2.0
	LowPoly.chamfer_box(st, Vector3(wide, POLE_THICK, POLE_THICK), 0.01, Transform3D.IDENTITY, POLE_COLOUR)
	for side: float in [-1.0, 1.0]:
		var arm := Vector3(side * (wide / 2.0 - POLE_THICK), 0.0, OFF_THE_WALL / 2.0)
		LowPoly.chamfer_box(st, Vector3(POLE_THICK, POLE_THICK, OFF_THE_WALL), 0.008, Transform3D(Basis.IDENTITY, arm), POLE_COLOUR)
	return LowPoly.finish(st, LowPoly.material(0.6, 0.4))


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
