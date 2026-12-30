class_name FactionFlag
extends RefCounted
## Client: the cloth a faction hangs where it holds a place, in its colour and with its mark,
## hanging down from its top edge.

const SHADER := preload("res://core/flag.gdshader")
const FOLDS := 10
const MARKS := 3
## The cloth is darker than the faction's uniform tint, which only colours cloth over cloth.
const DYE := 0.5


static func cloth(size: Vector2, faction: String, tint: Array) -> PlaneMesh:
	var mesh := PlaneMesh.new()
	mesh.size = size
	mesh.orientation = PlaneMesh.FACE_Z
	mesh.subdivide_depth = FOLDS
	mesh.subdivide_width = 3
	mesh.center_offset = Vector3(0.0, -size.y / 2.0, 0.0)
	var dyed := ShaderMaterial.new()
	dyed.shader = SHADER
	dyed.set_shader_parameter(&"dye", Color(float(tint[0]), float(tint[1]), float(tint[2])) * DYE)
	dyed.set_shader_parameter(&"mark", absi(hash(faction)) % MARKS)
	dyed.set_shader_parameter(&"size", size)
	mesh.material = dyed
	return mesh
