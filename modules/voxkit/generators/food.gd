class_name VoxFood
extends VoxGenerator
## Food and drink as small voxel models (#573), for inventory icons and items lying on the
## ground: each stands on its bottom edge with its front towards -Z. Told apart by outline
## first (loaf, tin, bottle, carton, wedge), then by what is on it. Every brand is made up.
## Labels are painted on both faces, since the icon of a long item may show its back.

const KINDS: Array[String] = [
	"Rugbrød", "Leverpostej", "Frikadeller", "Smørrebrød", "Rød pølse i svøb", "Spegepølse", "Gamle Olsen", "Wienerbrød", "Ga-Jøl", "Fakse Kongo", "Kokio", "Akva d'Ør", "Tøsborg Grøn", "Feltration",
	"KÖTTBOLLAR", "LINGONSYLT", "SNABBMIDDAG", "KORV", "DAJMTÅRTA", "VATTEN", "INSEXNYCKEL", "SPARE SCREW",
	"Surströmming", "Knäckebröd", "Olles Kaviar", "Marabö", "Pocko", "Julmust", "Brunost", "Grandiozza", "Kvikk Lønsj", "Sola", "Tørrfisk", "Lutefisk", "Lefse",
]
const MODELS: Array[String] = [
	"rugbroed", "leverpostej", "frikadeller", "smoerrebroed", "roed_poelse", "spegepoelse", "gamle_olsen", "wienerbroed", "ga_joel", "fakse_kongo", "kokio", "akva", "toesborg", "feltration",
	"koettbollar", "lingonsylt", "snabbmiddag", "korv", "dajmtarta", "vatten", "insexnyckel", "spare_screw",
	"surstroemming", "knaeckebroed", "olles_kaviar", "maraboe", "pocko", "julmust", "brunost", "grandiozza", "kvikk_loensj", "sola", "toerrfisk", "lutefisk", "lefse",
]
## Those that shrink as they are eaten (`left`).
const SHRINKS: Array[String] = ["rugbroed", "spegepoelse", "knaeckebroed", "brunost"]

const RYE := Color(0.3, 0.17, 0.09)
const CRUMB := Color(0.5, 0.33, 0.19)
const DOUGH := Color(0.86, 0.62, 0.32)
const CREAM := Color(0.95, 0.91, 0.8)
const WHITE := Color(0.94, 0.94, 0.92)
const BLACK := Color(0.1, 0.1, 0.11)
const TIN := Color(0.72, 0.74, 0.77)
const RED := Color(0.78, 0.12, 0.1)
const GREEN := Color(0.16, 0.45, 0.2)
const LEAF := Color(0.36, 0.62, 0.22)
const MEAT := Color(0.45, 0.24, 0.13)
const CHOCOLATE := Color(0.27, 0.14, 0.08)
const YELLOW := Color(0.97, 0.79, 0.12)
## The flat-pack store's own two colours.
const STORE_BLUE := Color(0.06, 0.27, 0.6)
const STORE_YELLOW := Color(0.98, 0.82, 0.1)

## Letters five dots tall and as wide as they need, rows from the top, the left dot first.
const FONT: Dictionary[String, String] = {
	"A": "010101111101101", "B": "110101110101110", "C": "011100100100011", "E": "111100110100111", "F": "111100110100100",
	"G": "011100101101011", "I": "111010010010111", "J": "001001001101010", "K": "101101110101101", "L": "100100100100111",
	"N": "10011101101110011001", "O": "010101101101010", "P": "110101110100100", "R": "110101110101101", "S": "011100010001110",
	"T": "111010010010010", "U": "101101101101111", "V": "101101101101010", "Y": "101101010010010", "Z": "111001010100111",
	"Ä": "101010101111101", "Ö": "101010101101010", "Ø": "0111110011101011100111110",
}

var _m: VoxelModel
var _v := 0.004
var _seed := 1
## What was lettered on the last model built: `{text, from, foot, dot, colour}`.
var lettering: Array[Dictionary] = []


func title() -> String:
	return "Food and drink"


func params() -> Array[Dictionary]:
	return [
		seed_param(),
		choice("kind", "Kind", KINDS, 0),
		param("left", "Left to eat", 0.2, 1.0, 0.05, 1.0),
		# Names are one voxel to a dot: any coarser and they outgrow their labels.
		voxel_param(0.002, 0.004, 0.004),
	]


## The kind index for an item's `model` name (one of MODELS), or -1.
static func kind_of(model: String) -> int:
	return MODELS.find(model)


func build(values: Dictionary) -> VoxelModel:
	var p := with_defaults(values)
	_seed = int(p["seed"])
	_v = p["voxel"]
	_m = new_model()
	lettering = []
	# An even number of voxels each way, so their edges lie on whole multiples of the voxel and
	# the letters, one voxel to a dot, land on them.
	_m.setup((Vector3(0.32, 0.32, 0.16) / (_v * 2.0)).ceil() * _v * 2.0, _v)
	var left := clampf(float(p["left"]), 0.2, 1.0)
	match MODELS[clampi(int(p["kind"]), 0, MODELS.size() - 1)]:
		"rugbroed": _rugbroed(left)
		"leverpostej": _leverpostej()
		"frikadeller": _frikadeller()
		"smoerrebroed": _smoerrebroed()
		"roed_poelse": _roed_poelse()
		"spegepoelse": _spegepoelse(left)
		"gamle_olsen": _gamle_olsen()
		"wienerbroed": _wienerbroed()
		"ga_joel": _ga_joel()
		"fakse_kongo": _fakse_kongo()
		"kokio": _kokio()
		"akva": _akva()
		"toesborg": _toesborg()
		"feltration": _feltration()
		"koettbollar": _koettbollar()
		"lingonsylt": _lingonsylt()
		"snabbmiddag": _snabbmiddag()
		"korv": _korv()
		"dajmtarta": _dajmtarta()
		"vatten": _vatten()
		"insexnyckel": _insexnyckel()
		"spare_screw": _spare_screw()
		"surstroemming": _surstroemming()
		"knaeckebroed": _knaeckebroed(left)
		"olles_kaviar": _olles_kaviar()
		"maraboe": _maraboe()
		"pocko": _pocko()
		"julmust": _julmust()
		"brunost": _brunost(left)
		"grandiozza": _grandiozza()
		"kvikk_loensj": _kvikk_loensj()
		"sola": _sola()
		"toerrfisk": _toerrfisk()
		"lutefisk": _lutefisk()
		"lefse": _lefse()
	return _m


# --- Shapes ---------------------------------------------------------------------------------

## A box from its middle in x and z, `y0` to `y1`.
func _block(x: float, y0: float, y1: float, half_x: float, half_z: float, colour: Color, noise := 0.03, z := 0.0) -> void:
	_m.fill_box(Vector3(x - half_x, y0, z - half_z), Vector3(x + half_x, y1, z + half_z), colour, noise, _seed)


## An upright round: a tin, a neck, a lid.
func _round(x: float, y0: float, y1: float, radius: float, colour: Color, noise := 0.02) -> void:
	var rows := ceili(radius * 2.0 / _v)
	for i in rows:
		var at := -radius + (i + 0.5) * _v
		var half := sqrt(maxf(0.0, radius * radius - at * at))
		_m.fill_box(Vector3(x - half, y0, at - _v * 0.5), Vector3(x + half, y1, at + _v * 0.5), colour, noise, _seed)


## A round slab facing the front.
func _disc(x: float, y: float, z: float, radius: float, half: float, colour: Color, noise := 0.02) -> void:
	var rows := ceili(radius * 2.0 / _v)
	for i in rows:
		var at := -radius + (i + 0.5) * _v
		var x_half := sqrt(maxf(0.0, radius * radius - at * at))
		_m.fill_box(Vector3(x - x_half, y + at - _v * 0.5, z - half), Vector3(x + x_half, y + at + _v * 0.5, z + half), colour, noise, _seed)


func _ball(at: Vector3, radius: float, colour: Color, noise := 0.05) -> void:
	_m.fill_ellipsoid(at, Vector3.ONE * radius, colour, noise, _seed)


## A flat label on a round thing, so a name on it does not run round the side.
func _plate(y0: float, y1: float, half_x: float, radius: float, colour: Color) -> void:
	_block(0.0, y0, y1, half_x, radius + _v * 0.5, colour, 0.0)


## A round bar lying along x.
func _bar(x0: float, x1: float, y: float, radius: float, colour: Color, noise := 0.0) -> void:
	var rows := ceili(radius * 2.0 / _v)
	for i in rows:
		var at := -radius + (i + 0.5) * _v
		var half := sqrt(maxf(0.0, radius * radius - at * at))
		_m.fill_box(Vector3(x0, y + at - _v * 0.5, -half), Vector3(x1, y + at + _v * 0.5, half), colour, noise, _seed)


## Colours what is there, right through, so both faces show it.
func _paint(x0: float, y0: float, x1: float, y1: float, colour: Color, noise := 0.0) -> void:
	_m.paint_box(Vector3(x0, y0, -1.0), Vector3(x1, y1, 1.0), colour, noise, _seed)


func _paint_disc(x: float, y: float, radius: float, colour: Color) -> void:
	_m.paint_ellipsoid(Vector3(x, y, 0.0), Vector3(radius, radius, 10.0), colour, 0.0, _seed)


## `text` painted across the middle at height `y` (its centre), readable from either side.
func _text(text: String, y: float, colour: Color, size := 1) -> void:
	var dot := _v * size
	var dots := lettered(text)
	var wide := 0
	for at in dots:
		wide = maxi(wide, at.x + 1)
	var from := roundf(-wide * dot * 0.5 / _v) * _v
	var foot := roundf((y - 2.5 * dot) / _v) * _v
	lettering.append({"text": text, "from": from, "foot": foot, "dot": dot, "colour": colour})
	for at in dots:
		var along := from + at.x * dot
		var up := foot + at.y * dot
		# Seen from the front +X is on the left; the back reads the other way.
		_m.paint_box(Vector3(-along - dot, up, -1.0), Vector3(-along, up + dot, 0.0), colour, 0.0, _seed)
		_m.paint_box(Vector3(along, up, 0.0), Vector3(along + dot, up + dot, 1.0), colour, 0.0, _seed)


## The dots of `text`: x from its left, y from its foot.
static func lettered(text: String) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var left := 0
	for letter in text:
		var wide := FONT[letter].length() / 5
		for i in FONT[letter].length():
			if FONT[letter][i] == "1":
				out.append(Vector2i(left + i % wide, 4 - i / wide))
		left += wide + 1
	return out


## Half an oval on top of a block, for a loaf.
func _dome(y: float, half_x: float, height: float, half_z: float, colour: Color) -> void:
	var rows := ceili(height / _v)
	for i in rows:
		var t := (i + 0.5) / rows
		_block(0.0, y + i * _v, y + (i + 1) * _v, half_x * sqrt(1.0 - t * t), half_z, colour, 0.14)


## A drinks can: a body with a narrower lid and foot, and the ring on top.
func _can(colour: Color) -> void:
	_round(0.0, 0.0, 0.008, 0.029, TIN)
	_round(0.0, 0.006, 0.112, 0.034, colour)
	_round(0.0, 0.11, 0.12, 0.029, TIN)
	_block(0.0, 0.118, 0.125, 0.011, 0.007, TIN.darkened(0.35), 0.0)


## A bottle: body to `shoulder`, neck to `top`, then a cap.
func _bottle(radius: float, shoulder: float, top: float, neck: float, glass: Color, cap: Color) -> void:
	_round(0.0, 0.0, shoulder, radius, glass)
	for i in 5:
		var t := (i + 1) / 5.0
		_round(0.0, shoulder + i * 0.007, shoulder + (i + 1) * 0.007 + _v, lerpf(radius, neck, t * t), glass)
	_round(0.0, shoulder + 0.03, top, neck, glass)
	_round(0.0, top - _v, top + 0.012, neck + 0.004, cap, 0.0)
	# Light along one side of the glass.
	_m.paint_box(Vector3(radius * 0.45, 0.012, -1.0), Vector3(radius * 0.45 + _v, shoulder, -radius * 0.3), glass.lightened(0.45), 0.0, _seed)


# --- Danish ---------------------------------------------------------------------------------

## A dark rye loaf on end in its paper, shorter as it is eaten.
func _rugbroed(left: float) -> void:
	var top := 0.075 + 0.185 * left
	# A crust with a domed top, and the cut face inside it, on both sides.
	for part: Array in [[0.052, 0.04, RYE, 0.0], [0.042, 0.046, CRUMB, 0.01]]:
		var half: float = part[0]
		_block(0.0, 0.0, top - 0.024, half, part[1], part[2], 0.14)
		_dome(top - 0.024, half, 0.024 - float(part[3]) * 0.8, part[1], part[2])
	for i in 14:
		var y := top - 0.018 - (i * 7 % 6) * 0.021
		var x := -0.036 + i * 0.0052
		_paint(x, y, x + 0.004, y + 0.004, CRUMB.lightened(0.45) if i % 2 == 0 else RYE.darkened(0.2))
	var paper := minf(0.092, top - 0.05)
	_paint(-1.0, 0.0, 1.0, paper, CREAM, 0.03)
	_paint(-1.0, paper, 1.0, paper + 0.008, RED)
	_text("RUG", paper * 0.5, RED, 2 if paper > 0.06 else 1)


## A foil tray of liver paste: ridged silver rim, brown baked top, a pig on the band.
func _leverpostej() -> void:
	_block(0.0, 0.0, 0.092, 0.066, 0.016, TIN)
	for i in 9:
		_paint(-0.066 + i * 0.016, 0.0, -0.06 + i * 0.016, 0.092, TIN.darkened(0.25))
	_block(0.0, 0.01, 0.082, 0.056, 0.02, Color(0.66, 0.42, 0.28), 0.14)
	_block(0.0, 0.01, 0.046, 0.058, 0.022, CREAM, 0.0)
	var pig := Color(0.93, 0.56, 0.58)
	_paint_disc(0.0, 0.029, 0.021, pig)
	_paint(-0.009, 0.018, 0.009, 0.028, pig.darkened(0.25))
	for side: float in [-1.0, 1.0]:
		_paint(side * 0.004 - 0.002, 0.021, side * 0.004 + 0.002, 0.025, BLACK)
		_paint(side * 0.01 - 0.002, 0.034, side * 0.01 + 0.002, 0.038, BLACK)
		_block(side * 0.014, 0.042, 0.052, 0.005, 0.022, pig, 0.0)


## An opened tin heaped with meatballs.
func _frikadeller() -> void:
	_round(0.0, 0.0, 0.072, 0.052, TIN)
	_round(0.0, 0.01, 0.06, 0.054, Color(0.75, 0.2, 0.14))
	_plate(0.018, 0.052, 0.036, 0.054, Color(0.75, 0.2, 0.14))
	_text("FRIK", 0.035, CREAM)
	for i in 6:
		var a := i * TAU / 6.0
		_ball(Vector3(cos(a) * 0.028, 0.078, sin(a) * 0.028), 0.019, MEAT, 0.16)
	_ball(Vector3(0.0, 0.096, 0.0), 0.021, MEAT.lightened(0.08), 0.16)
	# The lid, bent up behind.
	_disc(0.0, 0.108, 0.048, 0.042, 0.004, TIN.lightened(0.1))
	_block(0.0, 0.06, 0.09, 0.02, 0.006, TIN, 0.0, 0.048)


## An open sandwich in a tray: egg, shrimps and dill on rye.
func _smoerrebroed() -> void:
	_block(0.0, 0.0, 0.1, 0.064, 0.01, WHITE)
	_block(0.0, 0.01, 0.09, 0.054, 0.018, RYE, 0.12)
	_block(0.0, 0.016, 0.084, 0.048, 0.022, LEAF, 0.18)
	for x: float in [-0.024, 0.022]:
		_disc(x, 0.062, -0.02, 0.018, 0.01, WHITE)
		_disc(x, 0.062, -0.022, 0.009, 0.012, YELLOW)
	for i in 4:
		var at := Vector3(-0.034 + i * 0.022, 0.03 + (i % 2) * 0.006, -0.026)
		_ball(at, 0.0095, Color(0.96, 0.55, 0.42), 0.1)
		_ball(at + Vector3(0.008, 0.007, 0.0), 0.006, Color(0.98, 0.72, 0.6), 0.1)


## A bright red sausage baked into a twist of dough, both ends sticking out.
func _roed_poelse() -> void:
	_m.fill_capsule(Vector3(-0.068, 0.03, 0.0), Vector3(0.068, 0.03, 0.0), 0.017, 0.017, Color(0.86, 0.1, 0.09), 0.03, _seed)
	_m.fill_capsule(Vector3(-0.036, 0.03, 0.0), Vector3(0.036, 0.03, 0.0), 0.029, 0.029, DOUGH, 0.08, _seed)
	for turn in 4:
		for i in 14:
			var y := i * 0.0045
			var x := -0.05 + turn * 0.026 + y * 0.35
			_paint(x, y, x + 0.006, y + 0.0045, DOUGH.darkened(0.42))


## A salami hung by its string, with a cut slice in front.
func _spegepoelse(left: float) -> void:
	var top := 0.045 + 0.095 * left
	_m.fill_capsule(Vector3(0.02, 0.03, 0.01), Vector3(0.02, top, 0.01), 0.027, 0.025, Color(0.42, 0.13, 0.11), 0.12, _seed)
	for i in 7:
		_m.paint_box(Vector3(-0.02, 0.026 + i * 0.018, -1.0), Vector3(0.06, 0.03 + i * 0.018, 1.0), CREAM.darkened(0.2), 0.0, _seed)
	_block(0.02, top + 0.02, top + 0.034, 0.005, 0.005, CREAM.darkened(0.3), 0.0, 0.01)
	_disc(-0.022, 0.036, -0.022, 0.036, 0.008, Color(0.33, 0.09, 0.08))
	_disc(-0.022, 0.036, -0.024, 0.031, 0.009, Color(0.68, 0.16, 0.14), 0.08)
	for fat: Vector2 in [Vector2(-0.038, 0.046), Vector2(-0.016, 0.054), Vector2(-0.026, 0.032), Vector2(-0.006, 0.036), Vector2(-0.036, 0.02), Vector2(-0.014, 0.016)]:
		_m.paint_box(Vector3(fat.x - 0.004, fat.y - 0.004, -1.0), Vector3(fat.x + 0.004, fat.y + 0.004, -0.02), CREAM, 0.0, _seed)


## A wedge of very old cheese: round holes, a dark rind on its back and spots of mould.
func _gamle_olsen() -> void:
	var cheese := Color(0.96, 0.77, 0.27)
	var columns := ceili(0.12 / _v)
	for i in columns:
		var x := -0.066 + (i + 0.5) * _v
		_block(x, 0.0, 0.05 + 0.056 * (i + 0.5) / columns, _v * 0.5, 0.034, cheese, 0.03)
	_block(0.06, 0.0, 0.11, 0.007, 0.036, Color(0.45, 0.2, 0.1))
	for hole: Array in [[0.028, 0.064, 0.017], [-0.012, 0.03, 0.013], [-0.044, 0.034, 0.009], [0.038, 0.022, 0.009]]:
		for face: float in [-0.034, 0.034]:
			_m.carve_ellipsoid(Vector3(hole[0], hole[1], face), Vector3(hole[2], hole[2], 0.01))
			_m.paint_ellipsoid(Vector3(hole[0], hole[1], face), Vector3(hole[2], hole[2], 0.018), cheese.darkened(0.35), 0.0, _seed)
	for spot: Array in [[-0.008, 0.064, 0.006], [0.008, 0.012, 0.006], [-0.056, 0.012, 0.007], [0.046, 0.09, 0.006]]:
		for face: float in [-0.034, 0.034]:
			_m.paint_ellipsoid(Vector3(spot[0], spot[1], face), Vector3(spot[2], spot[2], 0.008), Color(0.3, 0.52, 0.42), 0.0, _seed)


## A Danish pastry: a golden swirl with a custard eye and icing across it.
func _wienerbroed() -> void:
	_disc(0.0, 0.056, 0.0, 0.056, 0.014, DOUGH, 0.08)
	_disc(0.0, 0.056, -0.004, 0.046, 0.015, DOUGH.darkened(0.42), 0.05)
	_disc(0.0, 0.056, -0.006, 0.04, 0.016, DOUGH.lightened(0.05), 0.08)
	_disc(0.0, 0.056, -0.008, 0.026, 0.016, DOUGH.darkened(0.42), 0.05)
	_disc(0.0, 0.056, -0.008, 0.021, 0.017, YELLOW, 0.05)
	_disc(0.0, 0.056, -0.01, 0.01, 0.018, RED)
	for i in 4:
		for step in 10:
			var x := -0.04 + i * 0.024 + step * 0.0022
			var y := 0.026 + step * 0.0066
			if Vector2(x, y - 0.056).length() < 0.05 and Vector2(x, y - 0.056).length() > 0.022:
				_m.paint_box(Vector3(x - 0.004, y - 0.004, -1.0), Vector3(x + 0.004, y + 0.004, -0.008), WHITE, 0.0, _seed)


## An open tin heaped with black lozenges, its lid up behind with the name on it.
func _ga_joel() -> void:
	var tin := Color(0.82, 0.2, 0.32)
	_block(0.0, 0.0, 0.03, 0.05, 0.026, TIN, 0.03, -0.026)
	_block(0.0, 0.004, 0.024, 0.052, 0.028, tin, 0.0, -0.026)
	_block(0.0, 0.0, 0.09, 0.05, 0.006, tin, 0.0)
	_paint(-0.044, 0.056, 0.044, 0.086, CREAM)
	_text("JØL", 0.071, BLACK)
	for i in 5:
		var x := -0.036 + i * 0.018
		for row in 2:
			var up := 0.034 + row * 0.01
			if row == 1 and i % 4 == 0:
				continue
			_block(x + row * 0.004, 0.02, up, 0.0075, 0.02 - row * 0.008, BLACK.lightened(0.06 * ((i + row) % 3)), 0.0, -0.028)


## A can of lemon and lime.
func _fakse_kongo() -> void:
	var lime := Color(0.42, 0.74, 0.16)
	_can(lime)
	_plate(0.028, 0.06, 0.028, 0.034, WHITE)
	_text("KON", 0.044, GREEN.darkened(0.2))
	_paint_disc(0.0, 0.082, 0.021, YELLOW)
	_paint_disc(0.0, 0.082, 0.016, Color(1.0, 0.95, 0.55))
	_paint(-0.002, 0.066, 0.002, 0.098, YELLOW)
	_paint(-0.016, 0.08, 0.016, 0.084, YELLOW)


## Chocolate milk in a squat glass bottle, a cocoa-brown fill under a yellow label.
func _kokio() -> void:
	_bottle(0.034, 0.082, 0.124, 0.017, Color(0.46, 0.27, 0.16), YELLOW)
	_plate(0.016, 0.068, 0.028, 0.034, CREAM)
	_paint(-0.028, 0.016, 0.028, 0.022, CHOCOLATE)
	_paint(-0.028, 0.062, 0.028, 0.068, CHOCOLATE)
	_text("KIO", 0.042, CHOCOLATE)


## A tall clear bottle of water.
func _akva() -> void:
	var water := Color(0.6, 0.83, 0.93)
	_bottle(0.036, 0.18, 0.226, 0.015, water, Color(0.12, 0.35, 0.72))
	for y: float in [0.02, 0.15, 0.165]:
		_paint(-1.0, y, 1.0, y + _v, water.darkened(0.2))
	_plate(0.05, 0.13, 0.034, 0.036, WHITE)
	_drop(0.0, 0.104, 0.016, Color(0.12, 0.45, 0.82))
	_text("AKVA", 0.067, Color(0.1, 0.3, 0.65))


## A drop painted on a label, `size` from its middle to its tip.
func _drop(x: float, y: float, size: float, colour: Color) -> void:
	_paint_disc(x, y - size * 0.3, size * 0.72, colour)
	for i in 5:
		var half := size * 0.55 * (1.0 - i / 5.0)
		_paint(x - half, y + i * size * 0.22, x + half, y + (i + 1) * size * 0.22, colour)


## A green beer bottle, long in the neck, with a gold cap.
func _toesborg() -> void:
	_bottle(0.029, 0.076, 0.142, 0.012, Color(0.1, 0.36, 0.16), Color(0.86, 0.68, 0.2))
	_plate(0.016, 0.066, 0.028, 0.029, CREAM)
	_paint(-0.028, 0.016, 0.028, 0.022, Color(0.86, 0.68, 0.2))
	_text("TØS", 0.042, GREEN)
	_m.paint_box(Vector3(-1.0, 0.116, -1.0), Vector3(1.0, 0.126, 1.0), Color(0.86, 0.68, 0.2), 0.0, _seed)


## An army ration: a wide olive pack, strapped, with a fork stencilled on.
func _feltration() -> void:
	var olive := Color(0.36, 0.38, 0.22)
	_block(0.0, 0.0, 0.096, 0.112, 0.024, olive, 0.07)
	for x: float in [-0.092, 0.092]:
		_block(x, 0.0, 0.098, 0.008, 0.027, olive.darkened(0.5), 0.0)
		_block(x, 0.05, 0.064, 0.011, 0.03, TIN, 0.0)
	var ink := Color(0.93, 0.9, 0.72)
	_text("FELT", 0.03, ink, 2)
	_paint(-0.05, 0.066, 0.02, 0.071, ink)
	for y: float in [0.058, 0.066, 0.074]:
		_paint(0.02, y, 0.046, y + _v, ink)
	_paint(0.018, 0.058, 0.024, 0.078, ink)


# --- BLÅGUL ---------------------------------------------------------------------------------

## The store's packaging: blue with a yellow band low down.
func _store_box(half_x: float, height: float, half_z: float, band: float) -> void:
	_block(0.0, 0.0, height, half_x, half_z, STORE_BLUE, 0.02)
	_paint(-1.0, 0.0, 1.0, band, STORE_YELLOW)


## A frozen bag, crimped at both ends, with meatballs showing in the window.
func _koettbollar() -> void:
	_store_box(0.058, 0.21, 0.024, 0.052)
	_block(0.0, 0.01, 0.2, 0.062, 0.018, STORE_BLUE, 0.02)
	_paint(-1.0, 0.0, 1.0, 0.052, STORE_YELLOW)
	for y: float in [0.0, 0.2]:
		_block(0.0, y, y + 0.012, 0.062, 0.008, STORE_YELLOW.darkened(0.15), 0.0)
	_text("KÖTT", 0.178, STORE_YELLOW)
	_paint(-0.046, 0.062, 0.046, 0.162, CREAM)
	for face: float in [-1.0, 1.0]:
		for row in 3:
			for column in 2:
				_ball(Vector3((column - 0.5) * 0.042, 0.08 + row * 0.032, face * 0.02), 0.0165, MEAT.lightened(0.12 + 0.08 * ((row + column) % 2)), 0.1)


## A jar of red jam: a yellow lid, berries on the glass and its name on a blue label.
func _lingonsylt() -> void:
	var jam := Color(0.62, 0.04, 0.09)
	_round(0.0, 0.0, 0.088, 0.044, jam, 0.14)
	_round(0.0, 0.086, 0.096, 0.038, jam.lightened(0.15))
	_round(0.0, 0.094, 0.114, 0.045, STORE_YELLOW, 0.0)
	_plate(0.01, 0.042, 0.036, 0.044, STORE_BLUE)
	_text("SYLT", 0.026, STORE_YELLOW)
	for face: float in [-1.0, 1.0]:
		for berry: Vector2 in [Vector2(-0.016, 0.058), Vector2(0.016, 0.058), Vector2(0.0, 0.07)]:
			_ball(Vector3(berry.x, berry.y, face * 0.04), 0.011, Color(0.96, 0.2, 0.16), 0.0)
		_block(0.014, 0.076, 0.084, 0.011, 0.004, LEAF, 0.0, face * 0.044)


## A flat-pack dinner: a big thin box with the meal drawn in parts, and its Allen key.
func _snabbmiddag() -> void:
	_store_box(0.12, 0.22, 0.022, 0.05)
	_text("SNABB", 0.024, STORE_BLUE, 2)
	_paint(-0.104, 0.064, 0.104, 0.204, WHITE)
	# A whole dinner on its plate, a fork beside it, and the key it is put together with.
	_paint_disc(0.0, 0.134, 0.062, STORE_BLUE)
	_paint_disc(0.0, 0.134, 0.055, WHITE.darkened(0.08))
	_paint_disc(-0.02, 0.15, 0.026, MEAT)
	_paint_disc(-0.024, 0.154, 0.014, MEAT.lightened(0.15))
	_paint_disc(0.026, 0.148, 0.017, DOUGH)
	for pea: Vector2 in [Vector2(-0.016, 0.104), Vector2(0.0, 0.1), Vector2(0.016, 0.106), Vector2(-0.006, 0.114), Vector2(0.01, 0.116)]:
		_paint_disc(pea.x, pea.y, 0.0075, LEAF)
	for x: float in [-0.094, -0.084, -0.074]:
		_paint(x - 0.002, 0.16, x + 0.002, 0.196, BLACK)
	_paint(-0.096, 0.154, -0.072, 0.162, BLACK)
	_paint(-0.088, 0.074, -0.08, 0.16, BLACK)
	_paint(0.074, 0.08, 0.082, 0.19, BLACK)
	_paint(0.074, 0.182, 0.1, 0.19, BLACK)


## A hot dog in the store's paper boat, mustard in a zigzag.
func _korv() -> void:
	_m.fill_capsule(Vector3(-0.056, 0.046, 0.0), Vector3(0.056, 0.046, 0.0), 0.027, 0.027, DOUGH, 0.06, _seed)
	_m.fill_capsule(Vector3(-0.07, 0.066, -0.008), Vector3(0.07, 0.066, -0.008), 0.017, 0.017, Color(0.72, 0.28, 0.16), 0.05, _seed)
	for i in 24:
		var x := -0.06 + i * 0.005
		var y := 0.066 + absf(fposmod(i / 6.0, 2.0) - 1.0) * 0.018 - 0.008
		_block(x, y, y + 0.006, 0.003, 0.004, YELLOW, 0.0, -0.026)
	_block(0.0, 0.0, 0.042, 0.066, 0.032, STORE_BLUE, 0.0)
	_paint(-1.0, 0.0, 1.0, 0.014, STORE_YELLOW)
	for i in 5:
		_m.paint_box(Vector3(-0.058 + i * 0.026, 0.014, -1.0), Vector3(-0.046 + i * 0.026, 0.042, 1.0), STORE_YELLOW, 0.0, _seed)


## A slice of almond cake on a blue plate: pale layers, cream and a chocolate top.
func _dajmtarta() -> void:
	_block(0.0, 0.0, 0.008, 0.066, 0.05, STORE_BLUE, 0.0)
	_block(0.0, 0.008, 0.014, 0.07, 0.054, STORE_YELLOW, 0.0)
	var layers: Array[Array] = [[0.014, 0.034, DOUGH], [0.034, 0.042, CREAM], [0.042, 0.062, DOUGH], [0.062, 0.07, CREAM], [0.07, 0.09, CHOCOLATE]]
	var rows := ceili(0.08 / _v)
	for i in rows:
		var z := -0.04 + (i + 0.5) * _v
		var half := 0.052 * (1.0 - 0.75 * (i + 0.5) / rows)
		for layer in layers:
			_block(0.0, layer[0], layer[1], half, _v * 0.5, layer[2], 0.08, z)
	for x: float in [-0.03, -0.004, 0.024]:
		_block(x, 0.088, 0.097, 0.007, 0.007, Color(0.85, 0.5, 0.15), 0.1, -0.024)


## Water in a flat gabled carton, still creased from the pack.
func _vatten() -> void:
	_store_box(0.05, 0.18, 0.02, 0.046)
	_text("VATT", 0.024, STORE_BLUE)
	var rows := ceili(0.036 / _v)
	for i in rows:
		_block(0.0, 0.18 + i * _v, 0.18 + (i + 1) * _v, 0.05, maxf(_v, 0.02 * (1.0 - float(i) / rows)), STORE_BLUE, 0.0)
	_block(0.0, 0.212, 0.23, 0.05, 0.005, STORE_YELLOW, 0.0)
	_paint(-0.036, 0.06, 0.036, 0.16, WHITE)
	_drop(0.0, 0.108, 0.03, Color(0.15, 0.55, 0.88))


## An Allen key lying on its long arm, the short one up, a yellow sleeve at the end.
func _insexnyckel() -> void:
	var steel := Color(0.5, 0.52, 0.56)
	_bar(-0.07, 0.056, 0.01, 0.0095, steel)
	_block(0.05, 0.0, 0.07, 0.0095, 0.0095, steel, 0.0)
	_m.paint_box(Vector3(-0.07, 0.012, -1.0), Vector3(0.042, 0.017, -0.002), steel.lightened(0.45), 0.0, _seed)
	_m.paint_box(Vector3(0.041, 0.012, -1.0), Vector3(0.045, 0.07, -0.002), steel.lightened(0.45), 0.0, _seed)
	_paint(-0.07, 0.0, -0.036, 0.03, STORE_YELLOW)
	_paint(-0.036, 0.0, -0.028, 0.03, STORE_BLUE)


## One screw left over, on its side: a broad head, a thread and a point.
func _spare_screw() -> void:
	var steel := Color(0.72, 0.74, 0.78)
	var y := 0.026
	_bar(-0.062, -0.048, y, 0.026, steel)
	_bar(-0.05, -0.036, y, 0.017, steel)
	for i in 11:
		var x := -0.036 + i * 0.008
		var thick := 0.014 if i % 2 == 0 else 0.0095
		_bar(x, x + 0.0085, y, thick, steel if i % 2 == 0 else steel.darkened(0.4))
	_bar(0.05, 0.06, y, 0.0085, steel.darkened(0.1))
	_bar(0.058, 0.07, y, 0.005, steel.darkened(0.1))


# --- Swedish and Norwegian ------------------------------------------------------------------

## A tin swollen by what is going on inside, with a fish on the label.
func _surstroemming() -> void:
	_m.fill_ellipsoid(Vector3(0.0, 0.05, 0.0), Vector3(0.05, 0.05, 0.05), TIN, 0.02, _seed)
	_round(0.0, 0.014, 0.086, 0.056, YELLOW)
	for y: float in [0.012, 0.084]:
		_round(0.0, y, y + 0.006, 0.059, TIN.darkened(0.15))
	_paint(-1.0, 0.02, 1.0, 0.026, RED)
	_paint(-1.0, 0.074, 1.0, 0.08, RED)
	_fish(0.0, 0.05, 0.042, RED)


## A fish painted side on, `length` from its middle to its nose.
func _fish(x: float, y: float, length: float, colour: Color) -> void:
	_m.paint_ellipsoid(Vector3(x + length * 0.2, y, 0.0), Vector3(length * 0.75, length * 0.36, 10.0), colour, 0.0, _seed)
	for i in 5:
		var at := x - length * (0.5 + i * 0.1)
		_paint(at - length * 0.1, y - length * 0.07 * (i + 1), at, y + length * 0.07 * (i + 1), colour)
	_paint(x + length * 0.6, y + _v * 0.5, x + length * 0.6 + _v, y + _v * 1.5, WHITE)


## Rounds of crispbread standing in their box, pricked all over, with the hole in the middle.
## Eating takes bites out of them from one side.
func _knaeckebroed(left: float) -> void:
	var crisp := Color(0.72, 0.5, 0.28)
	var middle := Vector2(0.0, 0.134)
	_disc(middle.x, middle.y, 0.0, 0.066, 0.026, crisp, 0.14)
	for i in 6:
		_m.paint_box(Vector3(-1.0, 0.0, -0.026 + i * 0.0104), Vector3(1.0, 1.0, -0.022 + i * 0.0104), crisp.darkened(0.3), 0.0, _seed)
	for ring: Array in [[0.026, 8], [0.04, 13], [0.054, 18]]:
		for i in int(ring[1]):
			var at := middle + Vector2.from_angle(i * TAU / int(ring[1])) * float(ring[0])
			_paint(at.x - 0.002, at.y - 0.002, at.x + 0.002, at.y + 0.002, crisp.darkened(0.5))
	_m.carve_ellipsoid(Vector3(middle.x, middle.y, 0.0), Vector3(0.012, 0.012, 10.0))
	var eaten := 1.0 - left
	for bite: Vector2 in [Vector2(-0.062, 0.196), Vector2(-0.016, 0.21), Vector2(0.034, 0.204)]:
		var wide := (eaten * 1.5 - (bite.x + 0.062) * 4.0) * 0.06
		if wide > _v:
			_m.carve_ellipsoid(Vector3(bite.x, bite.y, 0.0), Vector3(wide, wide * 1.2, 10.0))
	_block(0.0, 0.0, 0.082, 0.066, 0.034, Color(0.16, 0.36, 0.66), 0.0)
	_paint(-1.0, 0.014, 1.0, 0.068, CREAM)
	_text("KNÄK", 0.041, Color(0.16, 0.36, 0.66), 2)


## A squeezed tube standing on its cap, its end folded flat.
func _olles_kaviar() -> void:
	var tube := Color(0.1, 0.5, 0.42)
	_round(0.0, 0.0, 0.022, 0.018, WHITE, 0.0)
	var rows := ceili(0.11 / _v)
	for i in rows:
		var t := float(i) / rows
		var y := 0.02 + i * _v
		_block(0.0, y, y + _v, lerpf(0.034, 0.042, t), lerpf(0.022, 0.005, t), tube, 0.0)
	_block(0.0, 0.124, 0.138, 0.042, 0.007, TIN, 0.0)
	_paint(-1.0, 0.046, 1.0, 0.086, CREAM)
	_text("OLLE", 0.066, tube.darkened(0.4))
	for at: Vector2 in [Vector2(-0.018, 0.104), Vector2(0.0, 0.108), Vector2(0.018, 0.104), Vector2(-0.008, 0.098), Vector2(0.009, 0.098)]:
		_paint_disc(at.x, at.y, 0.005, Color(0.98, 0.5, 0.3))


## A chocolate bar with its wrapper torn back from the squares.
func _maraboe() -> void:
	_block(0.0, 0.0, 0.112, 0.042, 0.009, CHOCOLATE, 0.04)
	for x in 3:
		for y in 4:
			_block(-0.027 + x * 0.027, 0.004 + y * 0.028, 0.026 + y * 0.028, 0.0105, 0.0125, CHOCOLATE.lightened(0.1), 0.03)
	_block(0.0, 0.0, 0.058, 0.046, 0.016, Color(0.5, 0.2, 0.55), 0.0)
	for i in 6:
		_block(-0.038 + i * 0.0152, 0.056, 0.062 + (i % 2) * 0.008, 0.0076, 0.016, TIN.lightened(0.15), 0.0)
	_text("BÖ", 0.028, CREAM, 2)


## A small carton of chocolate milk with a straw.
func _pocko() -> void:
	_block(0.0, 0.0, 0.094, 0.036, 0.026, Color(0.45, 0.25, 0.14), 0.0)
	_paint(-1.0, 0.0, 1.0, 0.036, WHITE)
	for i in 6:
		_paint(-0.036 + i * 0.013, 0.034, -0.029 + i * 0.013, 0.044, WHITE)
	_text("POCK", 0.068, WHITE)
	# A cow's patches on the milk half.
	_paint_disc(-0.018, 0.016, 0.011, BLACK)
	_paint_disc(0.02, 0.022, 0.009, BLACK)
	_block(0.018, 0.09, 0.128, 0.004, 0.004, RED, 0.0)
	_block(0.026, 0.12, 0.128, 0.01, 0.004, RED, 0.0)


## A tall dark bottle of Christmas soda: red label, a star, a red cap.
func _julmust() -> void:
	_bottle(0.036, 0.16, 0.222, 0.014, Color(0.2, 0.1, 0.07), RED)
	_paint(-1.0, 0.03, 1.0, 0.132, RED)
	_paint(-1.0, 0.03, 1.0, 0.036, YELLOW)
	_paint(-1.0, 0.126, 1.0, 0.132, YELLOW)
	_text("JUL", 0.054, WHITE)
	# A star: an upright and a level diamond over each other.
	for i in 9:
		var t := absf(i - 4) / 4.0
		var y := 0.078 + i * 0.0045
		_paint(-0.022 * pow(1.0 - t, 2.0) - 0.002, y, 0.022 * pow(1.0 - t, 2.0) + 0.002, y + 0.0045, YELLOW)


## Brown cheese in its wrapper, the slicer it is shaved with stuck in the top.
func _brunost(left: float) -> void:
	var cheese := Color(0.68, 0.38, 0.15)
	var top := 0.05 + 0.06 * left
	_block(0.0, 0.0, top, 0.054, 0.034, cheese, 0.02)
	_paint(-1.0, top - 0.006, 1.0, top, cheese.lightened(0.25))
	_block(0.0, 0.0, 0.044, 0.058, 0.038, Color(0.2, 0.36, 0.6), 0.0)
	_paint(-1.0, 0.038, 1.0, 0.044, WHITE)
	_text("OST", 0.02, WHITE)
	var rows := ceili(0.05 / _v)
	for i in rows:
		_block(0.016, top - 0.004 + i * _v, top - 0.004 + (i + 1) * _v, lerpf(0.03, 0.008, float(i) / rows), 0.005, TIN, 0.0)
	_paint(-0.004, top + 0.008, 0.036, top + 0.013, BLACK)
	_block(0.016, top + 0.044, top + 0.09, 0.008, 0.008, Color(0.5, 0.26, 0.12), 0.05)


## A frozen pizza as big as its box.
func _grandiozza() -> void:
	_block(0.0, 0.0, 0.23, 0.115, 0.014, Color(0.1, 0.36, 0.2), 0.0)
	_paint(-1.0, 0.0, 1.0, 0.044, RED)
	_text("OZZA", 0.022, WHITE, 2)
	_disc(0.0, 0.138, -0.006, 0.086, 0.014, DOUGH, 0.08)
	_disc(0.0, 0.138, -0.01, 0.074, 0.014, Color(0.82, 0.26, 0.12), 0.05)
	_disc(0.0, 0.138, -0.012, 0.068, 0.014, Color(0.97, 0.79, 0.36), 0.1)
	for at: Vector2 in [Vector2(-0.036, 0.166), Vector2(0.02, 0.178), Vector2(0.044, 0.14), Vector2(-0.012, 0.134), Vector2(-0.044, 0.116), Vector2(0.018, 0.098)]:
		_disc(at.x, at.y, -0.016, 0.013, 0.014, Color(0.72, 0.16, 0.12), 0.05)
	for at: Vector2 in [Vector2(-0.01, 0.168), Vector2(0.028, 0.118), Vector2(-0.034, 0.142), Vector2(-0.012, 0.096)]:
		_block(at.x, at.y, at.y + 0.007, 0.007, 0.014, LEAF, 0.0, -0.017)


## A chocolate wafer bar, three fingers bared, a mountain on its paper for the walk it is for.
func _kvikk_loensj() -> void:
	_block(0.0, 0.0, 0.12, 0.034, 0.006, CHOCOLATE.darkened(0.35), 0.0)
	for x: float in [-0.024, 0.0, 0.024]:
		_block(x, 0.0, 0.122, 0.009, 0.013, CHOCOLATE.lightened(0.14), 0.04)
	var sky := Color(0.45, 0.75, 0.88)
	_block(0.0, 0.0, 0.074, 0.038, 0.016, sky, 0.0)
	_paint(-1.0, 0.0, 1.0, 0.014, Color(0.93, 0.45, 0.1))
	_block(0.0, 0.072, 0.08, 0.038, 0.014, TIN.lightened(0.15), 0.0)
	for i in 9:
		var half := 0.03 * (1.0 - i / 9.0)
		_paint(-half, 0.014 + i * 0.0055, half, 0.0195 + i * 0.0055, Color(0.24, 0.34, 0.45) if i < 6 else WHITE)


## Orange soda in a glass bottle with a sun on it.
func _sola() -> void:
	var orange := Color(0.97, 0.48, 0.08)
	_bottle(0.033, 0.086, 0.138, 0.014, orange, Color(0.12, 0.3, 0.65))
	_plate(0.012, 0.072, 0.033, 0.033, Color(0.12, 0.3, 0.65))
	_paint_disc(0.0, 0.054, 0.013, YELLOW)
	for side: float in [-1.0, 1.0]:
		_paint(side * 0.02 - 0.003, 0.052, side * 0.02 + 0.003, 0.056, YELLOW)
	_text("SOLA", 0.028, WHITE)


## A whole dried cod, split and stiff, tied at the tail.
func _toerrfisk() -> void:
	var dry := Color(0.8, 0.68, 0.46)
	var rows := ceili(0.2 / _v)
	for i in rows:
		var t := (i + 0.5) / rows
		var half := 0.012 + 0.036 * sin(clampf(t * 1.15, 0.0, 1.0) * PI) * (1.0 - t * 0.35)
		_block(0.0, 0.024 + t * 0.2, 0.024 + t * 0.2 + _v, half, 0.011, dry, 0.12)
	# The head end is cut square; the tail fans out at the top.
	_block(0.0, 0.0, 0.03, 0.02, 0.012, dry.darkened(0.15), 0.1)
	for i in 7:
		_block(0.0, 0.216 + i * 0.005, 0.2215 + i * 0.005, 0.014 + i * 0.0048, 0.007, dry.darkened(0.12), 0.1)
	_m.carve_box(Vector3(-0.006, 0.238, -1.0), Vector3(0.006, 0.26, 1.0))
	_block(0.0, 0.206, 0.217, 0.017, 0.014, RED, 0.0)
	_paint(-0.002, 0.03, 0.002, 0.2, dry.darkened(0.45))
	for i in 6:
		for side: float in [-1.0, 1.0]:
			_paint(side * 0.014 - 0.012, 0.05 + i * 0.022, side * 0.014 + 0.012, 0.0535 + i * 0.022, dry.darkened(0.25))


## Lye fish: a pale, trembling fish in a bowl, its tail over the rim, with peas.
func _lutefisk() -> void:
	var bowl := Color(0.24, 0.4, 0.62)
	_round(0.0, 0.0, 0.01, 0.034, bowl)
	for i in 6:
		_round(0.0, 0.008 + i * 0.006, 0.0145 + i * 0.006, 0.042 + i * 0.0045, bowl)
	_paint(-1.0, 0.032, 1.0, 0.037, WHITE)
	var jelly := Color(0.8, 0.87, 0.74)
	_m.fill_ellipsoid(Vector3(-0.012, 0.056, 0.0), Vector3(0.05, 0.026, 0.03), jelly, 0.03, _seed)
	_m.fill_capsule(Vector3(0.02, 0.058, 0.0), Vector3(0.05, 0.084, 0.0), 0.016, 0.008, jelly, 0.03, _seed)
	for i in 6:
		_block(0.054 + i * 0.003, 0.082 + i * 0.0045, 0.088 + i * 0.0045, 0.006 + i * 0.003, 0.006, jelly.darkened(0.18), 0.0)
		_block(0.058 + i * 0.0035, 0.084 - i * 0.003, 0.09 - i * 0.003, 0.005, 0.006, jelly.darkened(0.18), 0.0)
	for face: float in [-1.0, 1.0]:
		_block(-0.044, 0.06, 0.068, 0.004, 0.004, BLACK, 0.0, face * 0.02)
		for i in 6:
			_ball(Vector3(-0.04 + i * 0.014, 0.044 + (i % 2) * 0.004, face * (0.043 - absf(i - 2.5) * 0.003)), 0.0075, LEAF, 0.1)


## Soft flatbread rolled round butter: two rolls and one on top, browned in spots.
func _lefse() -> void:
	var bread := Color(0.92, 0.8, 0.58)
	for roll: Array in [[0.0, 0.026, -0.02, 0.07], [0.0, 0.026, 0.03, 0.07], [0.0, 0.066, 0.004, 0.06]]:
		var from := Vector3(-float(roll[3]), roll[1], roll[2])
		var to := Vector3(float(roll[3]), roll[1], roll[2])
		_m.fill_capsule(from, to, 0.026, 0.026, bread, 0.04, _seed)
		for end: float in [-1.0, 1.0]:
			var tip := end * (float(roll[3]) + 0.01)
			_m.fill_capsule(Vector3(0.0, roll[1], roll[2]), Vector3(tip, roll[1], roll[2]), 0.012, 0.012, Color(0.98, 0.9, 0.55), 0.0, _seed)
	for spot: Array in [[-0.05, 0.03, 0.009], [-0.024, 0.018, 0.007], [0.006, 0.034, 0.01], [0.036, 0.02, 0.008], [0.056, 0.036, 0.006], [-0.036, 0.07, 0.009], [-0.004, 0.08, 0.008], [0.026, 0.066, 0.01]]:
		_m.paint_ellipsoid(Vector3(spot[0], spot[1], 0.0), Vector3(spot[2] * 1.3, spot[2], 10.0), Color(0.68, 0.4, 0.2), 0.05, _seed)
	# The edge of the sheet, where each roll ends.
	_paint(-0.064, 0.044, 0.064, 0.047, bread.darkened(0.35))
	_paint(-0.05, 0.056, 0.05, 0.059, bread.darkened(0.35))