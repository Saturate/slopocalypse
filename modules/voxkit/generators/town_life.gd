class_name VoxTownLife
extends VoxGenerator
## Small signs that people live here: washing on a line, a street's name on a wall, a pigeon,
## a newspaper sheet and a plastic bag the wind takes. A pigeon stands, or has its wings out
## to fly. Each on y 0, centred; the washing hangs along x, the sign's face is toward +Z.

const KINDS: Array[String] = ["Washing line", "Street name sign", "Pigeon", "Newspaper", "Plastic bag"]
const WASHING := 0
const NAME_SIGN := 1
const PIGEON := 2
const NEWSPAPER := 3
const BAG := 4
const POSES: Array[String] = ["Still", "Wings out"]
## Width, height and depth of each kind, metres.
const SIZES: Array[Vector3] = [Vector3(4.0, 2.15, 0.12), Vector3(0.9, 0.2, 0.05), Vector3(0.72, 0.3, 0.42), Vector3(0.42, 0.06, 0.6), Vector3(0.34, 0.3, 0.28)]
const CLOTH: Array[Color] = [Color(0.86, 0.85, 0.8), Color(0.26, 0.37, 0.52), Color(0.62, 0.22, 0.18), Color(0.78, 0.62, 0.3), Color(0.36, 0.42, 0.33), Color(0.62, 0.66, 0.7)]
const ROPE := Color(0.72, 0.68, 0.58)
const POST := Color(0.4, 0.45, 0.42)
const PEG := Color(0.62, 0.47, 0.28)
const ENAMEL := Color(0.07, 0.15, 0.36)
const LETTER := Color(0.92, 0.92, 0.88)
## Plain words any town has streets by; a city's own names come with #352.
const NAMES: Array[String] = ["KIRKEGADE", "HAVNEGADE", "NYGADE", "TORVEGADE", "SKOLEVEJ", "STRANDVEJ"]
## One dot of a letter, metres.
const DOT := 0.02
const GLYPHS := {
	"A": [".#.", "#.#", "###", "#.#", "#.#"], "D": ["##.", "#.#", "#.#", "#.#", "##."], "E": ["###", "#..", "##.", "#..", "###"],
	"G": [".##", "#..", "#.#", "#.#", ".##"], "H": ["#.#", "#.#", "###", "#.#", "#.#"], "I": ["#", "#", "#", "#", "#"],
	"J": ["..#", "..#", "..#", "#.#", ".#."], "K": ["#.#", "#.#", "##.", "#.#", "#.#"], "L": ["#..", "#..", "#..", "#..", "###"],
	"N": ["#..#", "##.#", "#.##", "#..#", "#..#"], "O": [".#.", "#.#", "#.#", "#.#", ".#."], "R": ["##.", "#.#", "##.", "#.#", "#.#"],
	"S": [".##", "#..", ".#.", "..#", "##."], "T": ["###", ".#.", ".#.", ".#.", ".#."], "V": ["#.#", "#.#", "#.#", "#.#", ".#."],
	"Y": ["#.#", "#.#", ".#.", ".#.", ".#."],
}
const GREY := Color(0.47, 0.5, 0.55)
const PALE := Color(0.63, 0.66, 0.7)
const BAR := Color(0.13, 0.14, 0.17)
const NECK := Color(0.3, 0.39, 0.39)
const LEG := Color(0.45, 0.26, 0.24)
const BEAK := Color(0.2, 0.19, 0.19)
const PAPER := Color(0.83, 0.81, 0.74)
const INK := Color(0.33, 0.33, 0.33)
const FILM := Color(0.85, 0.87, 0.88)


func title() -> String:
	return "Town life"


func params() -> Array[Dictionary]:
	return [
		seed_param(),
		choice("kind", "Kind", KINDS, WASHING),
		choice("pose", "Pigeon's pose", POSES, 0),
		voxel_param(0.01, 0.04, 0.02),
	]


## Nothing here stops anyone but the sign.
static func collision(values: Dictionary) -> Array[AABB]:
	var kind := int(VoxTownLife.new().with_defaults(values)["kind"])
	if kind != NAME_SIGN:
		return []
	var s := SIZES[kind]
	return [AABB(Vector3(-s.x / 2.0, 0.0, -s.z / 2.0), s)]


func build(values: Dictionary) -> VoxelModel:
	var p := with_defaults(values)
	var kind := int(p["kind"])
	var v: float = p["voxel"]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(p["seed"]), kind])
	var m := new_model()
	m.setup(SIZES[kind] + Vector3(0.08, 0.06, 0.08) + Vector3.ONE * v * 2.0, v)
	m.set_material(VoxMaterials.index_of("furniture"))
	match kind:
		WASHING:
			_washing(m, v, rng)
		NAME_SIGN:
			_name_sign(m, v, rng)
		PIGEON:
			_pigeon(m, int(p["pose"]) == 1, v)
		NEWSPAPER:
			_newspaper(m, v, rng)
		BAG:
			_bag(m, v, rng)
	return m


## Shirts, trousers, towels and socks pegged to a line that sags between two posts.
func _washing(m: VoxelModel, v: float, rng: RandomNumberGenerator) -> void:
	var half := SIZES[WASHING].x / 2.0
	var top := SIZES[WASHING].y - 0.05
	var thin := v * 0.8
	var sag := func(x: float) -> float: return top - 0.1 * (1.0 - pow(x / half, 2.0))
	for side: float in [-1.0, 1.0]:
		m.set_material(VoxMaterials.index_of("sheet_metal"))
		m.fill_box(Vector3(side * (half - 0.03) - 0.025, 0.0, -0.025), Vector3(side * (half - 0.03) + 0.025, top + 0.05, 0.025), POST, 0.05, 8)
	m.set_material(VoxMaterials.index_of("furniture"))
	# One cell thick each way however it sags: a round rope this thin would slip between them.
	for i in ceili(half * 2.0 / v):
		var at := -half + (i + 0.5) * v
		var y: float = sag.call(at)
		m.fill_box(Vector3(at - v * 0.51, y - v * 0.55, -v * 0.55), Vector3(at + v * 0.51, y + v * 0.55, v * 0.55), ROPE, 0.05, 1)
	var x := -half + 0.25
	var piece := rng.randi()
	while x < half - 0.6:
		# In turn, so no line is all shirts.
		piece += 1
		var colour := CLOTH[(piece * 5 + rng.randi() % 2) % CLOTH.size()]
		var y: float = sag.call(x + 0.25)
		var wide := 0.0
		match piece % 4:
			0:
				wide = 0.5
				m.fill_box(Vector3(x + 0.08, y - 0.62, -thin), Vector3(x + 0.42, y, thin), colour, 0.05, 2)
				for side: float in [0.0, 1.0]:
					var from := x + 0.02 + side * 0.36
					m.fill_box(Vector3(from - 0.02, y - 0.3, -thin), Vector3(from + 0.1, y - 0.02, thin), colour.darkened(0.06), 0.05, 3)
				m.carve_box(Vector3(x + 0.19, y - 0.06, -0.1), Vector3(x + 0.31, y - v * 0.5, 0.1))
			1:
				wide = 0.42
				m.fill_box(Vector3(x, y - 0.3, -thin), Vector3(x + 0.38, y, thin), colour, 0.05, 4)
				m.fill_box(Vector3(x, y - 0.95, -thin), Vector3(x + 0.16, y - 0.3, thin), colour, 0.05, 4)
				m.fill_box(Vector3(x + 0.22, y - 0.95, -thin), Vector3(x + 0.38, y - 0.3, thin), colour, 0.05, 4)
			2:
				wide = 0.7
				m.fill_box(Vector3(x, y - 0.8, -thin), Vector3(x + 0.66, y, thin), colour, 0.04, 5)
				for i in 3:
					m.paint_box(Vector3(x, y - 0.7 + i * 0.07, -0.1), Vector3(x + 0.66, y - 0.67 + i * 0.07, 0.1), colour.darkened(0.35), 0.04, 5)
			3:
				wide = 0.28
				for i in 2:
					m.fill_box(Vector3(x + i * 0.13, y - 0.24, -thin), Vector3(x + 0.08 + i * 0.13, y, thin), colour, 0.05, 6)
					m.fill_box(Vector3(x + i * 0.13, y - 0.28, -thin), Vector3(x + 0.12 + i * 0.13, y - 0.2, thin), colour, 0.05, 6)
		for at: float in [x + 0.06, x + wide - 0.1]:
			m.fill_box(Vector3(at, y - 0.04, -thin - v * 0.5), Vector3(at + maxf(v, 0.02), y + 0.04, thin + v * 0.5), PEG, 0.05, 7)
		x += wide + rng.randf_range(0.06, 0.3)


## An enamelled plate with a pale rim and the street's name, one of `NAMES`.
func _name_sign(m: VoxelModel, v: float, rng: RandomNumberGenerator) -> void:
	m.set_material(VoxMaterials.index_of("sheet_metal"))
	var s := SIZES[NAME_SIGN]
	var face := maxf(v, 0.02)
	m.fill_box(Vector3(-s.x / 2.0, 0.0, -face), Vector3(s.x / 2.0, s.y, face), LETTER, 0.02, 1)
	m.paint_box(Vector3(-s.x / 2.0 + 0.02, 0.02, -0.1), Vector3(s.x / 2.0 - 0.02, s.y - 0.02, 0.1), ENAMEL, 0.03, 2)
	var text := NAMES[rng.randi() % NAMES.size()]
	var wide := -1
	for letter in text:
		wide += (GLYPHS[letter] as Array)[0].length() + 1
	var x := -float(wide / 2) * DOT
	for letter in text:
		var rows: Array = GLYPHS[letter]
		for row in rows.size():
			var line: String = rows[row]
			for i in line.length():
				if line[i] == "#":
					var at := Vector2(x + i * DOT, 0.14 - row * DOT)
					m.paint_box(Vector3(at.x, at.y, 0.0), Vector3(at.x + DOT * 0.99, at.y + DOT * 0.99, 0.1), LETTER, 0.0, 0)
		x += (float((rows[0] as String).length()) + 1.0) * DOT


## Grey with two dark bars on each wing, a green sheen at the neck and red feet.
func _pigeon(m: VoxelModel, flying: bool, v: float) -> void:
	var body := Vector3(0.0, 0.13, -0.01)
	m.fill_ellipsoid(body, Vector3(0.062, 0.062, 0.115), GREY, 0.05, 1)
	m.fill_ellipsoid(body + Vector3(0.0, -0.005, 0.06), Vector3(0.056, 0.06, 0.06), PALE.darkened(0.1), 0.05, 2)
	m.fill_capsule(body + Vector3(0.0, 0.03, 0.085), body + Vector3(0.0, 0.1, 0.115), 0.036, 0.026, NECK, 0.12, 3)
	m.fill_ellipsoid(body + Vector3(0.0, 0.118, 0.125), Vector3(0.029, 0.028, 0.034), GREY.darkened(0.12), 0.05, 4)
	m.fill_box(body + Vector3(-v * 0.6, 0.106, 0.15), body + Vector3(v * 0.6, 0.106 + v, 0.185), BEAK, 0.0, 0)
	for side: float in [-1.0, 1.0]:
		m.paint_box(body + Vector3(side * 0.024 - v * 0.5, 0.118, 0.128), body + Vector3(side * 0.024 + v * 0.5, 0.118 + v, 0.128 + v), Color(0.75, 0.35, 0.1), 0.0, 0)
	m.fill_box(body + Vector3(-0.035, -0.015, -0.2), body + Vector3(0.035, 0.005, -0.09), GREY.darkened(0.1), 0.05, 5)
	m.paint_box(body + Vector3(-0.05, -0.03, -0.2), body + Vector3(0.05, 0.03, -0.17), BAR, 0.0, 0)
	for side: float in [-1.0, 1.0]:
		if flying:
			for i in ceili(0.27 / v):
				var t := i * v / 0.27
				var x := side * (0.05 + i * v)
				var y := body.y + 0.035 + 0.09 * sin(t * PI * 0.6)
				var chord := lerpf(0.09, 0.035, t * t)
				m.fill_box(Vector3(x - v * 0.51, y, -chord - 0.04 * t), Vector3(x + v * 0.51, y + v, chord - 0.05 * t), PALE if t < 0.65 else GREY.darkened(0.25), 0.05, 6)
				m.paint_box(Vector3(x - v * 0.51, y - v, -chord - 0.04 * t), Vector3(x + v * 0.51, y + v * 2.0, -chord - 0.04 * t + v * 1.5), BAR, 0.0, 0)
			continue
		m.fill_ellipsoid(body + Vector3(side * 0.05, 0.012, -0.035), Vector3(0.022, 0.045, 0.11), PALE, 0.05, 7)
		for z: float in [-0.055, -0.095]:
			m.paint_box(body + Vector3(side * 0.06 - 0.02, -0.03, z), body + Vector3(side * 0.06 + 0.02, 0.05, z + maxf(v, 0.014)), BAR, 0.0, 0)
		m.fill_capsule(Vector3(side * 0.025, 0.0, 0.0), Vector3(side * 0.025, 0.08, -0.01), v * 0.6, v * 0.6, LEG, 0.0, 0)
		m.fill_box(Vector3(side * 0.025 - v * 0.5, 0.0, 0.0), Vector3(side * 0.025 + v * 0.5, v, 0.04), LEG, 0.0, 0)


## Two pages open on the ground, a corner lifting, columns of print and a picture.
func _newspaper(m: VoxelModel, v: float, rng: RandomNumberGenerator) -> void:
	var cells := Vector2i(ceili(0.42 / v), ceili(0.58 / v))
	for i in cells.x:
		for k in cells.y:
			var at := Vector2(-0.21 + (i + 0.5) * v, -0.29 + (k + 0.5) * v)
			var lift := maxf(0.0, at.x + at.y - 0.3) * 0.22 + 0.006 * absf(sin(at.x * 9.0))
			m.fill_box(Vector3(at.x - v * 0.51, maxf(0.0, lift - v), at.y - v * 0.51), Vector3(at.x + v * 0.51, lift + v, at.y + v * 0.51), PAPER, 0.04, 1)
	for column in 4:
		var x := -0.19 + column * 0.1
		for row in 14:
			var z := -0.17 + row * 0.032
			if column < 2 and row in range(3, 9):
				continue
			m.paint_box(Vector3(x, 0.0, z), Vector3(x + rng.randf_range(0.055, 0.08), 0.2, z + v * 0.6), INK.lightened(0.2), 0.0, 0)
	m.paint_box(Vector3(-0.18, 0.0, -0.265), Vector3(0.17, 0.2, -0.215), INK.darkened(0.4), 0.0, 0)
	m.paint_box(Vector3(-0.19, 0.0, -0.075), Vector3(-0.02, 0.2, 0.09), INK, 0.25, 2)


## A thin carrier bag slumped on the ground, creased, its two handles standing over its mouth.
func _bag(m: VoxelModel, v: float, rng: RandomNumberGenerator) -> void:
	m.fill_blob(Vector3(0.01, 0.06, 0.0), Vector3(0.13, 0.065, 0.085), 0.35, 11.0, FILM, 0.05, rng.randi())
	m.fill_blob(Vector3(-0.01, 0.13, 0.0), Vector3(0.095, 0.05, 0.05), 0.3, 13.0, FILM, 0.05, rng.randi())
	for z: float in [-0.025, 0.03]:
		var from := Vector3(-0.055, 0.15, z)
		for i in 6:
			var a := PI * i / 6.0
			var b := PI * (i + 1) / 6.0
			var reach := Vector3(0.05, 0.075, z * 0.8)
			var middle := Vector3(from.x + 0.05, from.y, z)
			m.fill_capsule(middle + Vector3(-cos(a), sin(a), sin(a)) * reach, middle + Vector3(-cos(b), sin(b), sin(b)) * reach, maxf(v * 0.8, 0.009), maxf(v * 0.8, 0.009), FILM.darkened(0.04), 0.03, 3)
	for i in 7:
		var x := -0.12 + i * 0.038 + rng.randf_range(-0.008, 0.008)
		m.paint_box(Vector3(x, 0.03 + rng.randf() * 0.04, -0.12), Vector3(x + v * 0.7, 0.16, 0.12), FILM.darkened(0.17), 0.03, 4)
	m.paint_box(Vector3(-0.05, 0.045, 0.03), Vector3(0.055, 0.095, 0.2), Color(0.7, 0.2, 0.16), 0.05, 5)
