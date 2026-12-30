class_name BaseFlag
extends Node3D
## Client: a faction's flag on a pole in its base, tall enough to tell from outside whose it is.

const POLE_THICK := 0.12
const ARM_THICK := 0.07
const ARM_PAST := 0.15
const FOOT := Vector3(0.7, 0.3, 0.7)
const FOOT_COLOUR := Color(0.5, 0.49, 0.46)
const POLE_COLOUR := Color(0.55, 0.56, 0.56)


static func of(faction: String, tint: Array, cfg: Dictionary) -> BaseFlag:
	var flag := BaseFlag.new()
	flag.name = "Flag"
	var height := float(cfg["height"])
	var size := Vector2(float(cfg["cloth"][0]), float(cfg["cloth"][1]))
	var st := LowPoly.begin()
	LowPoly.chamfer_box(st, Vector3(POLE_THICK, height, POLE_THICK), 0.03, Transform3D(Basis.IDENTITY, Vector3.UP * height / 2.0), POLE_COLOUR)
	LowPoly.chamfer_box(st, FOOT, 0.04, Transform3D(Basis.IDENTITY, Vector3.UP * FOOT.y / 2.0), FOOT_COLOUR)
	var arm := size.x + ARM_PAST * 2.0
	LowPoly.chamfer_box(st, Vector3(arm, ARM_THICK, ARM_THICK), 0.015, Transform3D(Basis.IDENTITY, Vector3(arm / 2.0, height - 0.25, 0.0)), POLE_COLOUR)
	var pole := MeshInstance3D.new()
	pole.mesh = LowPoly.finish(st, LowPoly.material(0.5, 0.5))
	flag.add_child(pole)
	var cloth := MeshInstance3D.new()
	cloth.mesh = FactionFlag.cloth(size, faction, tint)
	cloth.position = Vector3(ARM_PAST + size.x / 2.0, height - 0.25, 0.0)
	flag.add_child(cloth)
	return flag
