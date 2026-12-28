class_name VoxHelmet
extends VoxGenerator
## Headgear (#565): a soft cap, a light helmet and a heavy helmet with a visor. Each is hollowed
## to fit the body's head (05_player_body.gd: 0.17 x 0.21 x 0.2 m above the Head bone, face
## towards -Z), so one model is worn and lies on the ground. Sizes are real-world metres; the
## origin is the Head bone, where the neck meets the head.

const KINDS: Array[String] = ["Soft cap", "Light helmet", "Heavy helmet"]
## The head it fits over: half sizes, and its middle above the Head bone.
const HEAD := Vector3(0.09, 0.11, 0.105)
const HEAD_MIDDLE := 0.1
const CLOTH := Color(0.36, 0.38, 0.27)
const OLIVE := Color(0.3, 0.33, 0.22)
const BLACK := Color(0.13, 0.13, 0.14)
const VISOR := Color(0.16, 0.24, 0.28)
const STRAP := Color(0.15, 0.15, 0.13)


func title() -> String:
	return "Helmet"


func params() -> Array[Dictionary]:
	return [
		seed_param(),
		choice("kind", "Kind", KINDS, 1),
		voxel_param(0.004, 0.02, 0.008),
	]


## The kind index for a headgear item's `model` (`cap_soft`, `helmet_light`,
## `helmet_heavy`), or -1.
static func kind_of(model: String) -> int:
	return ["cap_soft", "helmet_light", "helmet_heavy"].find(model)


func build(values: Dictionary) -> VoxelModel:
	var p := with_defaults(values)
	var seed := int(p["seed"])
	var v: float = p["voxel"]
	var m := new_model()
	m.setup(Vector3(0.3, 0.3, 0.38) + Vector3.ONE * v * 4.0, v)
	var middle := Vector3(0.0, HEAD_MIDDLE, 0.0)
	match clampi(int(p["kind"]), 0, KINDS.size() - 1):
		0:
			# A cloth cap over the crown with a brim out over the eyes.
			m.fill_ellipsoid(middle + Vector3.UP * 0.03, HEAD + Vector3(0.012, 0.0, 0.012), CLOTH, 0.06, seed)
			m.carve_box(Vector3(-0.2, 0.0, -0.2), Vector3(0.2, HEAD_MIDDLE + 0.04, 0.2))
			m.fill_box(Vector3(-0.07, HEAD_MIDDLE + 0.035, -HEAD.z - 0.07), Vector3(0.07, HEAD_MIDDLE + 0.05, -HEAD.z + 0.02), CLOTH.darkened(0.15), 0.05, seed + 1)
		1:
			# A close dome down to the ears, a front mount for night sights, and a chin strap.
			m.fill_ellipsoid(middle + Vector3.UP * 0.02, HEAD + Vector3(0.025, 0.02, 0.028), OLIVE, 0.06, seed)
			m.carve_box(Vector3(-0.2, 0.0, -0.2), Vector3(0.2, HEAD_MIDDLE - 0.01, 0.2))
			m.fill_box(Vector3(-0.025, HEAD_MIDDLE + 0.04, -HEAD.z - 0.035), Vector3(0.025, HEAD_MIDDLE + 0.07, -HEAD.z - 0.015), STRAP, 0.02, seed + 1)
			for x: float in [-HEAD.x - 0.005, HEAD.x - 0.005]:
				m.fill_box(Vector3(x, 0.0, -0.02), Vector3(x + 0.01, HEAD_MIDDLE, 0.0), STRAP, 0.0, seed)
		_:
			# A thick shell down past the ears, ear guards, and a dark visor over the face.
			m.fill_ellipsoid(middle + Vector3.UP * 0.015, HEAD + Vector3(0.04, 0.035, 0.04), BLACK, 0.05, seed)
			m.carve_box(Vector3(-0.2, 0.0, -0.2), Vector3(0.2, HEAD_MIDDLE - 0.04, 0.2))
			for side: float in [-1.0, 1.0]:
				var x := side * (HEAD.x + 0.03)
				m.fill_box(Vector3(minf(x, x + side * 0.025), HEAD_MIDDLE - 0.07, -0.05), Vector3(maxf(x, x + side * 0.025), HEAD_MIDDLE + 0.04, 0.05), BLACK.lightened(0.1), 0.04, seed + 2)
			# The visor wraps back to the ear cups, so it never reads as a plate hung in the air.
			m.fill_box(Vector3(-HEAD.x - 0.02, HEAD_MIDDLE - 0.07, -HEAD.z - 0.035), Vector3(HEAD.x + 0.02, HEAD_MIDDLE + 0.045, -HEAD.z - 0.015), VISOR, 0.02, seed + 3)
			for side: float in [-1.0, 1.0]:
				var x := side * (HEAD.x + 0.02)
				m.fill_box(Vector3(minf(x, x - side * 0.014), HEAD_MIDDLE - 0.05, -HEAD.z - 0.02), Vector3(maxf(x, x - side * 0.014), HEAD_MIDDLE + 0.045, -0.04), VISOR, 0.02, seed + 3)
	# Room for the head itself.
	m.carve_ellipsoid(middle, HEAD)
	return m
