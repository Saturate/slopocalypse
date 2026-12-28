class_name VoxAmmo
extends VoxGenerator
## A box of rounds per calibre, for the ammo items (#563, #564): the box's size and make tell
## the calibre (a long carton for rifle rounds, a short one for pistol rounds, a squat box of
## shells for 12 gauge), the open end shows the rounds, and a band on the lid tells the round
## type. Sizes are real-world metres.

const CALIBRES: Array[String] = ["5.56x45", "7.62x51", "9x19", "5.7x28", ".50 AE", ".357 Magnum", "12 gauge"]
## Round types. FMJ, the plain round, has no band, so marks only show rounds that do something
## different. Six colours cannot all stay apart for every kind of colour blindness, so a mark
## is a colour and a pattern: a solid band or two thin stripes. Within each pattern the three
## colours stay apart for normal, red-green and blue-yellow colour-blind eyes (worst pair
## 0.19 in OKLab); colours come from the Okabe-Ito set. No striped colour is near a solid one
## either (tracer's vermillion has no orange beside it), since on a small icon the pattern can
## be lost.
const TYPES: Array[String] = ["FMJ", "AP", "Tracer", "Soft point", "Hollow point", "JSP", "JHP"]
const BANDS: Array[Color] = [
	Color(0, 0, 0, 0),
	Color(0.08, 0.08, 0.08),
	Color(0.84, 0.37, 0.0),
	Color(0.94, 0.89, 0.26),
	Color(0.0, 0.45, 0.7),
	Color(0.34, 0.71, 0.91),
	Color(0.92, 0.92, 0.92),
]
## Whether each type's mark is two thin stripes rather than one solid band.
const STRIPED: Array[bool] = [false, false, false, false, true, true, true]
const CARTON := Color(0.55, 0.45, 0.3)
const CARTON_DARK := Color(0.42, 0.34, 0.22)
const PLASTIC := Color(0.2, 0.22, 0.2)
const BRASS := Color(0.78, 0.62, 0.3)
const COPPER := Color(0.72, 0.42, 0.25)
const LEAD := Color(0.5, 0.5, 0.52)
const HULL := Color(0.62, 0.14, 0.12)
const BLACK_BOX := Color(0.1, 0.1, 0.11)
const MAROON := Color(0.45, 0.16, 0.14)
## Box (w, h, d) per calibre and how its rounds stand in it: rows across, round length.
const BOXES := {
	"5.56x45": {"size": Vector3(0.11, 0.06, 0.07), "round": 0.057, "across": 5, "box": CARTON},
	"7.62x51": {"size": Vector3(0.13, 0.08, 0.075), "round": 0.071, "across": 4, "box": CARTON_DARK},
	"9x19": {"size": Vector3(0.08, 0.035, 0.06), "round": 0.029, "across": 5, "box": CARTON},
	"5.7x28": {"size": Vector3(0.08, 0.045, 0.06), "round": 0.04, "across": 6, "box": PLASTIC},
	".50 AE": {"size": Vector3(0.1, 0.05, 0.075), "round": 0.04, "across": 4, "box": BLACK_BOX},
	".357 Magnum": {"size": Vector3(0.07, 0.04, 0.07), "round": 0.04, "across": 4, "box": MAROON},
	"12 gauge": {"size": Vector3(0.11, 0.07, 0.065), "round": 0.07, "across": 3, "box": CARTON},
}


func title() -> String:
	return "Ammo box"


func params() -> Array[Dictionary]:
	return [
		seed_param(),
		choice("calibre", "Calibre", CALIBRES, 0),
		choice("type", "Round type", TYPES, 0),
		voxel_param(0.002, 0.01, 0.004),
	]


## The (calibre, round type) an ammo item's `model` names (#564), or (-1, -1). The plain
## round of a calibre is the bare name (`ammo_556`); the others carry the type
## (`ammo_556_ap`, `ammo_556_tracer`, `ammo_556_sp`, `ammo_9mm_hp`, `ammo_357_jsp`, ...).
## The .50 AE's only round is the JHP, so its bare name is one.
static func round_of(model: String) -> Vector2i:
	var known := {
		"ammo_556": Vector2i(0, 0),
		"ammo_556_ap": Vector2i(0, 1),
		"ammo_556_tracer": Vector2i(0, 2),
		"ammo_556_sp": Vector2i(0, 3),
		"ammo_762": Vector2i(1, 0),
		"ammo_762_ap": Vector2i(1, 1),
		"ammo_762_tracer": Vector2i(1, 2),
		"ammo_9mm": Vector2i(2, 0),
		"ammo_9mm_ap": Vector2i(2, 1),
		"ammo_9mm_hp": Vector2i(2, 4),
		"ammo_57": Vector2i(3, 0),
		"ammo_57_ap": Vector2i(3, 1),
		"ammo_50ae": Vector2i(4, 6),
		"ammo_357": Vector2i(5, 0),
		"ammo_357_jsp": Vector2i(5, 5),
		"ammo_12g": Vector2i(6, 0),
	}
	return known.get(model, Vector2i(-1, -1))


func build(values: Dictionary) -> VoxelModel:
	var p := with_defaults(values)
	var seed := int(p["seed"])
	var v: float = p["voxel"]
	var calibre: String = CALIBRES[clampi(int(p["calibre"]), 0, CALIBRES.size() - 1)]
	var type := clampi(int(p["type"]), 0, TYPES.size() - 1)
	var spec: Dictionary = BOXES[calibre]
	var s: Vector3 = spec["size"]
	var m := new_model()
	m.setup(s + Vector3(0.0, 0.03, 0.0) + Vector3.ONE * v * 4.0, v)
	var box: Color = spec["box"]
	# The box, with its front third open so the rounds show; the lid folds back over the rest.
	var open_z := -s.z / 2 + s.z * 0.35
	m.fill_box(Vector3(-s.x / 2, 0, -s.z / 2), Vector3(s.x / 2, s.y * 0.55, s.z / 2), box, 0.05, seed)
	m.fill_box(Vector3(-s.x / 2, s.y * 0.55, open_z), Vector3(s.x / 2, s.y, s.z / 2), box, 0.05, seed + 1)
	m.fill_box(Vector3(-s.x / 2, s.y, open_z - v), Vector3(s.x / 2, s.y + v, open_z + 0.012), box.darkened(0.2), 0.04, seed + 2)
	if calibre == "12 gauge":
		_shells(m, v, seed, s, spec, open_z)
	else:
		_rounds(m, v, seed, s, spec, open_z, type)
	if BANDS[type].a > 0.0:
		_mark(m, v, seed, s, BANDS[type], STRIPED[type])
	return m


## The round type's mark across the lid and down the front, so it reads from above (an icon)
## and from the side: one solid band, or two thin stripes with a gap the box shows through.
func _mark(m: VoxelModel, v: float, seed: int, s: Vector3, colour: Color, striped: bool) -> void:
	# Stripes and the gap between them at least two voxels each, or the gap does not show.
	var stripe := maxf(s.z * 0.1, v * 2.0)
	var z1 := s.z / 2 - 0.008
	var spans: Array[Vector2] = [Vector2(z1 - stripe * 3.0, z1)]
	if striped:
		spans = [Vector2(z1 - stripe * 3.0, z1 - stripe * 2.0), Vector2(z1 - stripe, z1)]
	for span in spans:
		m.fill_box(Vector3(-s.x / 2 - v, s.y * 0.15, span.x), Vector3(s.x / 2 + v, s.y + v, span.y), colour, 0.0, seed)
	var high := maxf(s.y * 0.1, v * 2.0)
	var heights: Array[Vector2] = [Vector2(0.0, high * 3.0)]
	if striped:
		heights = [Vector2(0.0, high), Vector2(high * 2.0, high * 3.0)]
	for h in heights:
		m.fill_box(Vector3(-s.x / 2 - v, h.x, -s.z / 2 - v), Vector3(s.x / 2 + v, h.y, -s.z / 2), colour, 0.0, seed)


## Cartridges standing in the open end, bullets up: brass cases, a copper or lead tip, and
## a coloured tip on tracer and AP rounds as on the real ones.
func _rounds(m: VoxelModel, v: float, seed: int, s: Vector3, spec: Dictionary, open_z: float, type: int) -> void:
	var across := int(spec["across"])
	var length: float = spec["round"]
	var rows := 2
	# Inside the open end with a wall's width to spare, rows a round apart, so they neither
	# bulge out of the box nor fuse into one blob.
	var room := open_z + s.z / 2 - v * 2.0
	var r := maxf(minf(s.x / (across * 2.4), room / (rows * 2.2)), v)
	var tip := LEAD if type == 3 or type == 5 else COPPER
	for row in rows:
		var z := -s.z / 2 + v * 2.0 + r * 1.1 + row * r * 2.2
		for i in across:
			var x := -s.x / 2 + s.x * (i + 0.5) / across
			var top := s.y * 0.55 + length * 0.45
			m.fill_cylinder(Vector3(x, s.y * 0.2, z), r, top - s.y * 0.2 - length * 0.25, BRASS, 0.03, seed + i)
			m.fill_cylinder(Vector3(x, top - length * 0.25, z), r * 0.7, length * 0.22, tip, 0.02, seed + i)
			if type == 1 or type == 2:
				m.fill_cylinder(Vector3(x, top - length * 0.05, z), r * 0.55, v, BANDS[type], 0.0, seed)


## Shotgun shells standing in the open end: brass bases down, red hulls up.
func _shells(m: VoxelModel, _v: float, seed: int, s: Vector3, spec: Dictionary, open_z: float) -> void:
	var across := int(spec["across"])
	var length: float = spec["round"]
	var r := minf(s.x / (across * 2.2), (open_z + s.z / 2) * 0.45)
	var z := (-s.z / 2 + open_z) / 2
	for i in across:
		var x := -s.x / 2 + s.x * (i + 0.5) / across
		var base := s.y * 0.15
		m.fill_cylinder(Vector3(x, base, z), r * 1.05, length * 0.22, BRASS, 0.03, seed + i)
		m.fill_cylinder(Vector3(x, base + length * 0.22, z), r, length * 0.5, HULL, 0.04, seed + i)
