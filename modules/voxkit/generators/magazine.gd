class_name VoxMagazine
extends VoxGenerator
## Magazines as items you load by hand (#563): one per magazine part (parts.json), and the
## machine gun's 100-round belt in its can. `fill` (0 to 1) shows how loaded it is: rounds
## behind a witness slot down the side, a round on the feed lips when there is one, and the
## orange follower on top when it is empty. Sizes are real-world metres; the magazine stands
## upright, feed lips at the top, front towards -Z.

const KINDS: Array[String] = ["Rifle 30", "Rifle 45", "Bolt rifle 5", "Desert Eagle 7", "Five-seveN 20", "Pistol 15", "Pistol 21", "Five-seveN 30", "MG belt 100"]
## Magazine part id (parts.json) per kind, the belt box last.
const PARTS: Array[String] = ["mag_ar_30", "mag_ar_45", "mag_bolt_5", "mag_deagle_7", "mag_fn57_20", "mag_pistol_15", "mag_pistol_21", "mag_fn57_30", "belt_mg_100"]
## w, h, d of the body, how far it curves forward over its height, and its colour.
const BODIES: Array[Dictionary] = [
	{"size": Vector3(0.024, 0.18, 0.065), "curve": 0.03, "colour": Color(0.17, 0.17, 0.16)},
	{"size": Vector3(0.024, 0.26, 0.065), "curve": 0.05, "colour": Color(0.17, 0.17, 0.16)},
	{"size": Vector3(0.03, 0.05, 0.08), "curve": 0.0, "colour": Color(0.12, 0.12, 0.12)},
	{"size": Vector3(0.018, 0.12, 0.034), "curve": 0.0, "colour": Color(0.6, 0.61, 0.63)},
	{"size": Vector3(0.02, 0.135, 0.032), "curve": 0.0, "colour": Color(0.14, 0.14, 0.14), "pad": Color(0.6, 0.52, 0.36)},
	{"size": Vector3(0.022, 0.115, 0.03), "curve": 0.0, "colour": Color(0.14, 0.14, 0.14)},
	{"size": Vector3(0.022, 0.16, 0.03), "curve": 0.0, "colour": Color(0.14, 0.14, 0.14), "pad": Color(0.62, 0.14, 0.12)},
	{"size": Vector3(0.02, 0.18, 0.032), "curve": 0.0, "colour": Color(0.14, 0.14, 0.14), "pad": Color(0.6, 0.52, 0.36)},
]
const BRASS := Color(0.78, 0.62, 0.3)
const COPPER := Color(0.72, 0.42, 0.25)
const FOLLOWER := Color(0.92, 0.48, 0.12)
const SLOT := Color(0.05, 0.05, 0.05)
const CAN := Color(0.3, 0.34, 0.22)
const LINK := Color(0.35, 0.35, 0.37)
## Steps the curved body is built from: enough that the curve reads, few enough to stay cheap.
const STEPS := 8


func title() -> String:
	return "Magazine"


func params() -> Array[Dictionary]:
	return [
		seed_param(),
		choice("kind", "Kind", KINDS, 0),
		param("fill", "Rounds loaded", 0.0, 1.0, 0.05, 1.0),
		voxel_param(0.002, 0.01, 0.003),
	]


## The kind index for a magazine part id or the belt's item id, or -1.
static func kind_of(part: String) -> int:
	return PARTS.find(part)


func build(values: Dictionary) -> VoxelModel:
	var p := with_defaults(values)
	var seed := int(p["seed"])
	var v: float = p["voxel"]
	var fill := clampf(float(p["fill"]), 0.0, 1.0)
	var kind := clampi(int(p["kind"]), 0, KINDS.size() - 1)
	var m := new_model()
	if kind == KINDS.size() - 1:
		_belt(m, v, seed, fill)
	else:
		_box_magazine(m, v, seed, BODIES[kind], fill)
	return m


## A box magazine built in steps up its height, each a little further forward for a curved
## one; a witness slot down the side shows brass as far as it is loaded.
func _box_magazine(m: VoxelModel, v: float, seed: int, body: Dictionary, fill: float) -> void:
	var s: Vector3 = body["size"]
	var curve: float = body["curve"]
	var colour: Color = body["colour"]
	m.setup(Vector3(s.x, s.y + 0.02, s.z + curve) + Vector3.ONE * v * 4.0, v)
	var step := s.y / STEPS
	for i in STEPS:
		# Curves forward towards the bottom, as a rifle magazine hangs from the well.
		var z0 := -curve * pow(1.0 - float(i) / STEPS, 2.0) + curve / 2
		m.fill_box(Vector3(-s.x / 2, i * step, z0 - s.z / 2), Vector3(s.x / 2, (i + 1) * step + v, z0 + s.z / 2), colour, 0.04, seed + i)
	# Base plate, a little wider. The pistol magazines look alike, so some carry a coloured
	# base pad (never orange, which means empty) and a taller one, to tell them apart.
	var base_z := -curve + curve / 2
	var pad: Color = body.get("pad", colour.darkened(0.3))
	var pad_h := v * 2.0 if not body.has("pad") else maxf(v * 4.0, s.y * 0.08)
	m.fill_box(Vector3(-s.x / 2 - v, 0.0, base_z - s.z / 2 - v), Vector3(s.x / 2 + v, pad_h, base_z + s.z / 2 + v), pad, 0.03, seed)
	# A wide window on both sides, from the bottom; brass fills it up to the load. Wide, so
	# half full still reads as half on a small icon. It follows the curve with the body.
	var slot_lo := s.y * 0.1
	var slot_hi := s.y * 0.9
	var half_w := s.z * 0.28
	for i in STEPS:
		var y0 := i * step
		var y1 := (i + 1) * step + v
		if y1 < slot_lo or y0 > slot_hi:
			continue
		var zc := -curve * pow(1.0 - float(i) / STEPS, 2.0) + curve / 2
		var lo := maxf(y0, slot_lo)
		var hi := minf(y1, slot_hi)
		var loaded_to := slot_lo + (slot_hi - slot_lo) * fill
		for side: float in [-1.0, 1.0]:
			var x0 := side * s.x / 2
			var xa := minf(x0, x0 + side * v)
			var xb := maxf(x0, x0 + side * v)
			m.fill_box(Vector3(xa, lo, zc - half_w), Vector3(xb, hi, zc + half_w), SLOT, 0.0, seed)
			if fill > 0.0 and lo < loaded_to:
				m.fill_box(Vector3(xa, lo, zc - half_w + v), Vector3(xb, minf(hi, loaded_to), zc + half_w - v), BRASS, 0.02, seed)
	# On top: the next round on the feed lips, or the bright follower when it is empty.
	var top_z := curve / 2
	if fill > 0.0:
		m.fill_box(Vector3(-s.x * 0.3, s.y, top_z - s.z * 0.45), Vector3(s.x * 0.3, s.y + s.x * 0.5, top_z + s.z * 0.3), BRASS, 0.02, seed)
		m.fill_box(Vector3(-s.x * 0.22, s.y, top_z - s.z * 0.5 - v * 2.0), Vector3(s.x * 0.22, s.y + s.x * 0.42, top_z - s.z * 0.45), COPPER, 0.02, seed)
	else:
		m.fill_box(Vector3(-s.x * 0.4, s.y - v, top_z - s.z * 0.45), Vector3(s.x * 0.4, s.y + v, top_z + s.z * 0.45), FOLLOWER, 0.0, seed)


## The machine gun's belt: an ammo can with its lid open and a belt of linked rounds hanging
## over the edge, longer the more it holds.
func _belt(m: VoxelModel, v: float, seed: int, fill: float) -> void:
	var s := Vector3(0.1, 0.14, 0.26)
	m.setup(Vector3(s.x + 0.1, s.y + 0.04, s.z) + Vector3.ONE * v * 4.0, v)
	m.fill_box(Vector3(-s.x / 2, 0, -s.z / 2), Vector3(s.x / 2, s.y, s.z / 2), CAN, 0.05, seed)
	m.carve_box(Vector3(-s.x / 2 + v * 2.0, s.y * 0.3, -s.z / 2 + v * 2.0), Vector3(s.x / 2 - v * 2.0, s.y + v, s.z / 2 - v * 2.0))
	# Handle on the lid's hinge side, lid standing open.
	m.fill_box(Vector3(s.x / 2, s.y - 0.005, -s.z / 2), Vector3(s.x / 2 + v * 2.0, s.y + 0.03, s.z / 2), CAN.darkened(0.15), 0.04, seed + 1)
	var rounds := int(round(12.0 * fill))
	if rounds == 0:
		return
	# Rounds across the can's mouth, then down its outside wall: bullets towards -Z.
	var pitch := 0.012
	for i in rounds:
		# Resting on the can's rim, not floating in its open top.
		var on_top := i < 6
		var y := s.y + 0.005 if on_top else s.y - 0.006 - (i - 5) * pitch
		var x := -s.x / 2 + 0.01 + i * pitch if on_top else -s.x / 2 - 0.006
		m.fill_box(Vector3(x - 0.004, y - 0.004, -0.03), Vector3(x + 0.004, y + 0.004, 0.025), BRASS, 0.02, seed + i)
		m.fill_box(Vector3(x - 0.003, y - 0.003, -0.042), Vector3(x + 0.003, y + 0.003, -0.03), COPPER, 0.02, seed + i)
		m.fill_box(Vector3(x - 0.005, y - 0.005, 0.0), Vector3(x + 0.005, y + 0.005, 0.008), LINK, 0.0, seed)
