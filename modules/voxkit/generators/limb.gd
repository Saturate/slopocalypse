class_name VoxLimb
extends VoxGenerator
## A severed lower arm or lower leg (#572), for its inventory icon and the item on the ground:
## the size of the body's own (05_player_body.gd), in the sleeve or trouser its owner wore, cut off
## just below the elbow or knee. The boot is darker and the fingers bare, unlike the body's, so both
## read at icon size. Stands on the hand or boot, front towards -Z.

const KINDS: Array[String] = ["Lower arm", "Lower leg"]
const MODELS: Array[String] = ["limb_arm", "limb_leg"]
## Whose clothes: a player's, or a soldier's with the default uniform tint (enemies.json).
const CLOTHS: Array[String] = ["Player", "Soldier"]
const SOLDIER_TINT := Color(0.75, 0.55, 0.5)
const SLEEVE := Color(0.3, 0.32, 0.25)
const TROUSER := Color(0.31, 0.33, 0.27)
const GLOVE := Color(0.14, 0.13, 0.12)
const BOOT := Color(0.15, 0.115, 0.085)
const SOLE := Color(0.09, 0.09, 0.09)
const SKIN := Color(0.7, 0.54, 0.43)
const FLESH := Color(0.55, 0.08, 0.07)
const SOAKED := Color(0.32, 0.06, 0.05)
const BONE := Color(0.9, 0.86, 0.74)


func title() -> String:
	return "Severed limb"


func params() -> Array[Dictionary]:
	return [
		seed_param(),
		choice("kind", "Kind", KINDS, 0),
		choice("cloth", "Cloth", CLOTHS, 0),
		voxel_param(0.004, 0.016, 0.008),
	]


## The kind index for an item's `model` name (one of MODELS), or -1.
static func kind_of(model: String) -> int:
	return MODELS.find(model)


## `tint` in `values` (a Color, instead of the `cloth` choice) multiplies the cloth, glove and
## boot, as a faction's uniform tint does on the living body; skin and the cut keep theirs.
func build(values: Dictionary) -> VoxelModel:
	var p := with_defaults(values)
	var seed := int(p["seed"])
	var v: float = p["voxel"]
	var tint: Color = p.get("tint", SOLDIER_TINT if int(p["cloth"]) == 1 else Color.WHITE)
	var m := new_model()
	if int(p["kind"]) == 0:
		m.setup(Vector3(0.16, 0.44, 0.16) + Vector3.ONE * v * 4.0, v)
		_arm(m, seed, SLEEVE * tint, GLOVE * tint)
	else:
		m.setup(Vector3(0.18, 0.5, 0.34) + Vector3.ONE * v * 4.0, v)
		_leg(m, seed, TROUSER * tint, BOOT * tint)
	return m


func _arm(m: VoxelModel, seed: int, cloth: Color, glove: Color) -> void:
	# A slack hand in a fingerless glove: bare fingers a little apart, and a thumb.
	m.fill_box(Vector3(-0.044, 0.06, -0.024), Vector3(0.044, 0.11, 0.024), glove.lightened(0.1), 0.05, seed)
	for i in 4:
		var x := -0.044 + i * 0.024
		var reach := [0.014, 0.0, 0.004, 0.02][i] as float
		m.fill_box(Vector3(x, reach, -0.018), Vector3(x + 0.016, 0.062, 0.006), SKIN, 0.04, seed + i)
	m.fill_box(Vector3(0.044, 0.045, -0.03), Vector3(0.062, 0.09, -0.008), SKIN, 0.04, seed)
	m.fill_capsule(Vector3(0.0, 0.13, 0.0), Vector3(0.0, 0.31, 0.0), 0.04, 0.05, cloth, 0.07, seed)
	m.fill_box(Vector3(-0.045, 0.1, -0.045), Vector3(0.045, 0.125, 0.045), cloth.darkened(0.25), 0.04, seed)
	_stump(m, 0.31, 0.046, seed)


func _leg(m: VoxelModel, seed: int, cloth: Color, boot: Color) -> void:
	m.fill_box(Vector3(-0.047, 0.0, -0.165), Vector3(0.047, 0.022, 0.08), SOLE, 0.02, seed)
	m.fill_box(Vector3(-0.044, 0.022, -0.16), Vector3(0.044, 0.085, 0.07), boot, 0.06, seed)
	m.fill_box(Vector3(-0.045, 0.085, -0.055), Vector3(0.045, 0.16, 0.07), boot, 0.06, seed)
	for y: float in [0.075, 0.1, 0.125]:
		m.fill_box(Vector3(-0.02, y, -0.062), Vector3(0.02, y + 0.008, -0.05), SOLE, 0.0, seed)
	m.fill_capsule(Vector3(0.0, 0.17, 0.005), Vector3(0.0, 0.36, 0.005), 0.05, 0.066, cloth, 0.07, seed)
	_stump(m, 0.37, 0.062, seed)


## The cut: cloth cut square and soaked dark, raw flesh inside and the bone standing out.
func _stump(m: VoxelModel, y: float, radius: float, seed: int) -> void:
	m.carve_box(Vector3(-0.2, y, -0.2), Vector3(0.2, y + 0.2, 0.2))
	m.paint_box(Vector3(-0.2, y - 0.045, -0.2), Vector3(0.2, y, 0.2), SOAKED, 0.12, seed + 1)
	m.fill_cylinder(Vector3(0.0, y - 0.01, 0.0), radius * 0.8, 0.022, FLESH, 0.12, seed + 2)
	m.fill_cylinder(Vector3(0.0, y, 0.0), radius * 0.3, 0.045, BONE, 0.04, seed + 3)
