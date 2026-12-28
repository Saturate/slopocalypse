class_name VoxMedical
extends VoxGenerator
## Medical supplies as small voxel models (#572), for inventory icons and items lying on the
## ground: each stands on its bottom edge with its front towards -Z. They are told apart by
## shape first, then colour: a roll, a looped strap, a torn-open sachet, bound boards, a
## card of tablets, an open tray of instruments and a red bag. Sizes are real-world metres.

const KINDS: Array[String] = ["Bandage", "Tourniquet", "Hemostatic dressing", "Splint", "Painkillers", "Surgery kit", "First-aid kit"]
const MODELS: Array[String] = ["bandage", "tourniquet", "hemostatic", "splint", "painkillers", "surgery_kit", "first_aid"]
const GAUZE := Color(0.88, 0.85, 0.76)
const RED := Color(0.72, 0.14, 0.12)
const WHITE := Color(0.93, 0.92, 0.88)
const BLACK := Color(0.12, 0.12, 0.13)
## Straps: light enough to read on a dark inventory tile.
const WEBBING := Color(0.52, 0.55, 0.6)
const ORANGE := Color(0.9, 0.42, 0.1)
const FOIL := Color(0.68, 0.7, 0.74)
const STEEL := Color(0.75, 0.77, 0.8)
const GREEN := Color(0.2, 0.42, 0.32)
const DRAPE := Color(0.3, 0.62, 0.66)
const TABLET := Color(0.92, 0.55, 0.62)
const CARD := Color(0.2, 0.32, 0.58)


func title() -> String:
	return "Medical supplies"


func params() -> Array[Dictionary]:
	return [
		seed_param(),
		choice("kind", "Kind", KINDS, 0),
		voxel_param(0.002, 0.007, 0.004),
	]


## The kind index for an item's `model` name (one of MODELS), or -1.
static func kind_of(model: String) -> int:
	return MODELS.find(model)


func build(values: Dictionary) -> VoxelModel:
	var p := with_defaults(values)
	var seed := int(p["seed"])
	var v: float = p["voxel"]
	var m := new_model()
	m.setup(Vector3(0.3, 0.3, 0.16) + Vector3.ONE * v * 4.0, v)
	match clampi(int(p["kind"]), 0, KINDS.size() - 1):
		0:
			_bandage(m, seed)
		1:
			_tourniquet(m, seed)
		2:
			_hemostatic(m, seed)
		3:
			_splint(m, seed)
		4:
			_painkillers(m, seed)
		5:
			_surgery_kit(m, seed)
		_:
			_first_aid(m, seed)
	return m


func _cross(m: VoxelModel, middle: Vector3, arm: float, half: float, depth: float, colour: Color) -> void:
	m.fill_box(middle + Vector3(-half, -arm, -depth), middle + Vector3(half, arm, 0.0), colour, 0.0, 1)
	m.fill_box(middle + Vector3(-arm, -half, -depth), middle + Vector3(arm, half, 0.0), colour, 0.0, 1)


## A roll of gauze seen on its end, so the winding shows, with its loose end trailing.
func _bandage(m: VoxelModel, seed: int) -> void:
	var middle := Vector3(0.0, 0.05, 0.0)
	_disc(m, middle, 0.05, 0.03, GAUZE, seed)
	for ring: float in [0.04, 0.026]:
		_disc(m, middle, ring, 0.034, GAUZE.darkened(0.3), seed)
		_disc(m, middle, ring - 0.005, 0.034, GAUZE, seed)
	_disc(m, middle, 0.011, 0.035, GAUZE.darkened(0.6), seed)
	m.fill_box(Vector3(0.0, 0.0, -0.03), Vector3(0.105, 0.01, 0.03), GAUZE, 0.04, seed)
	m.fill_box(Vector3(0.095, 0.0, -0.03), Vector3(0.105, 0.014, 0.03), GAUZE.darkened(0.2), 0.0, seed)


## A round slab facing -Z, `half` thick each way.
func _disc(m: VoxelModel, middle: Vector3, radius: float, half: float, colour: Color, seed: int) -> void:
	var steps := 24
	for i in steps:
		var y0 := -radius + 2.0 * radius * i / steps
		var y1 := -radius + 2.0 * radius * (i + 1) / steps
		var x := sqrt(maxf(0.0, radius * radius - pow((y0 + y1) * 0.5, 2.0)))
		m.fill_box(middle + Vector3(-x, y0, -half), middle + Vector3(x, y1, half), colour, 0.03, seed)


## A grey strap pulled into a loop, with the windlass stick across it in orange.
func _tourniquet(m: VoxelModel, seed: int) -> void:
	var middle := Vector3(0.0, 0.075, 0.0)
	_disc(m, middle, 0.072, 0.02, WEBBING, seed)
	m.carve_box(middle + Vector3(-0.042, -0.042, -0.03), middle + Vector3(0.042, 0.042, 0.03))
	for corner: Vector2 in [Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1)]:
		var at := middle + Vector3(corner.x, corner.y, 0.0) * 0.036
		m.carve_box(at - Vector3(0.024, 0.024, 0.03), at + Vector3(0.024, 0.024, 0.03))
	# The strap's tail, hanging past the buckle.
	m.fill_box(Vector3(0.0, 0.0, -0.02), Vector3(0.12, 0.016, 0.02), WEBBING, 0.03, seed)
	m.fill_box(Vector3(0.104, 0.0, -0.021), Vector3(0.12, 0.017, 0.021), RED, 0.0, seed)
	m.fill_box(middle + Vector3(-0.024, 0.05, -0.03), middle + Vector3(0.024, 0.082, 0.024), WEBBING.darkened(0.45), 0.0, seed)
	m.fill_box(middle + Vector3(-0.075, 0.058, -0.045), middle + Vector3(0.075, 0.074, -0.028), ORANGE, 0.0, seed)


## A flat foil sachet torn open, a red drop on it and gauze folded out over the front.
func _hemostatic(m: VoxelModel, seed: int) -> void:
	m.fill_box(Vector3(-0.055, 0.0, -0.012), Vector3(0.055, 0.13, 0.012), GREEN, 0.04, seed)
	for y: float in [0.0, 0.106]:
		m.fill_box(Vector3(-0.055, y, -0.014), Vector3(0.055, y + 0.01, 0.014), FOIL, 0.02, seed)
	# Torn right across the top, with the gauze drawn out and hanging over the front.
	m.carve_box(Vector3(-0.07, 0.118, -0.03), Vector3(0.07, 0.14, 0.03))
	m.fill_box(Vector3(-0.044, 0.1, -0.01), Vector3(0.044, 0.138, 0.01), GAUZE, 0.05, seed)
	m.fill_box(Vector3(-0.044, 0.126, -0.028), Vector3(0.012, 0.138, 0.0), GAUZE, 0.05, seed)
	m.fill_box(Vector3(-0.044, 0.07, -0.028), Vector3(0.012, 0.138, -0.018), GAUZE, 0.05, seed)
	for y: float in [0.084, 0.1, 0.116]:
		m.fill_box(Vector3(-0.044, y, -0.029), Vector3(0.012, y + 0.004, -0.027), GAUZE.darkened(0.25), 0.0, seed)
	# A white panel with a drop: this one is for blood.
	m.fill_box(Vector3(-0.036, 0.012, -0.016), Vector3(0.036, 0.068, -0.012), WHITE, 0.0, seed)
	var drop := Vector3(0.0, 0.034, -0.016)
	for i in 12:
		var up := i / 11.0
		var half := 0.02 * (sqrt(maxf(0.0, 1.0 - pow(1.0 - up * 2.6, 2.0))) if up < 0.385 else 1.0 - (up - 0.385) / 0.615)
		m.fill_box(drop + Vector3(-half - 0.002, -0.02 + up * 0.046, -0.004), drop + Vector3(half + 0.002, -0.015 + up * 0.046, 0.0), RED, 0.0, seed)


## Two broad padded boards bound together with gauze: wide uneven wraps with a knot, so it never
## reads as a ladder.
func _splint(m: VoxelModel, seed: int) -> void:
	for board: Array in [[-0.056, 0.0, 0.25], [0.004, 0.03, 0.285]]:
		var x: float = board[0]
		m.fill_box(Vector3(x, board[1], -0.012), Vector3(x + 0.052, board[2], 0.012), ORANGE, 0.05, seed)
		m.fill_box(Vector3(x + 0.008, float(board[1]) + 0.01, -0.017), Vector3(x + 0.044, float(board[2]) - 0.01, -0.012), ORANGE.lightened(0.25), 0.03, seed)
	for wrap: Array in [[0.045, 0.05], [0.165, 0.065]]:
		var y: float = wrap[0]
		var height: float = wrap[1]
		m.fill_box(Vector3(-0.064, y, -0.024), Vector3(0.064, y + height, 0.02), GAUZE, 0.05, seed + 1)
		# The turns of the bandage, slanting across the wrap.
		for turn in 2:
			for step in 8:
				var x := -0.064 + step * 0.016
				var at := y + height * (0.2 + turn * 0.4) + step * 0.0016
				m.fill_box(Vector3(x, at, -0.025), Vector3(x + 0.016, at + 0.004, -0.024), GAUZE.darkened(0.35), 0.0, seed)
	m.fill_box(Vector3(0.012, 0.18, -0.036), Vector3(0.036, 0.202, -0.024), GAUZE.darkened(0.12), 0.0, seed)
	m.fill_box(Vector3(0.03, 0.155, -0.032), Vector3(0.042, 0.186, -0.024), GAUZE.darkened(0.12), 0.0, seed)


## A card of tablets, two rows of four, one already pushed out.
func _painkillers(m: VoxelModel, seed: int) -> void:
	m.fill_box(Vector3(-0.04, 0.0, -0.003), Vector3(0.04, 0.12, 0.005), FOIL, 0.02, seed)
	m.fill_box(Vector3(-0.04, 0.1, -0.006), Vector3(0.04, 0.12, 0.005), CARD, 0.0, seed)
	for row in 4:
		for side: float in [-1.0, 1.0]:
			var at := Vector3(side * 0.019, 0.014 + row * 0.024, -0.003)
			var used := row == 3 and side > 0.0
			_disc(m, at, 0.0105, 0.009, FOIL.darkened(0.45) if used else TABLET, seed)
	# Pushed out: only its dark hole is left, flat on the card.
	m.carve_box(Vector3(0.005, 0.074, -0.02), Vector3(0.034, 0.099, -0.006))


## An open steel tray on a blue-green drape: scalpel, clamp and scissors laid side by side.
func _surgery_kit(m: VoxelModel, seed: int) -> void:
	m.fill_box(Vector3(-0.11, 0.0, -0.01), Vector3(0.11, 0.15, 0.014), DRAPE, 0.04, seed)
	for edge: Array in [[-0.11, 0.0, 0.11, 0.01], [-0.11, 0.14, 0.11, 0.15], [-0.11, 0.0, -0.1, 0.15], [0.1, 0.0, 0.11, 0.15]]:
		m.fill_box(Vector3(edge[0], edge[1], -0.028), Vector3(edge[2], edge[3], 0.014), STEEL.darkened(0.35), 0.02, seed)
	# Scalpel: a dark handle and a bright blade.
	m.fill_box(Vector3(-0.078, 0.02, -0.02), Vector3(-0.064, 0.085, -0.01), BLACK, 0.0, seed)
	m.fill_box(Vector3(-0.078, 0.085, -0.02), Vector3(-0.066, 0.128, -0.01), WHITE, 0.0, seed)
	# Clamp: two shanks that meet, with finger loops.
	for side: float in [-1.0, 1.0]:
		m.fill_box(Vector3(side * 0.012 - 0.005, 0.045, -0.02), Vector3(side * 0.012 + 0.005, 0.09, -0.01), STEEL, 0.0, seed)
		_loop(m, Vector3(side * 0.016, 0.032, -0.015), 0.014, STEEL)
	m.fill_box(Vector3(-0.007, 0.086, -0.021), Vector3(0.007, 0.13, -0.01), STEEL, 0.0, seed)
	# Scissors: open blades over red loops.
	for side: float in [-1.0, 1.0]:
		_loop(m, Vector3(0.07 + side * 0.014, 0.034, -0.015), 0.014, RED)
		for i in 9:
			var x := 0.07 + side * (0.012 - i * 0.0032)
			m.fill_box(Vector3(x - 0.004, 0.046 + i * 0.009, -0.02), Vector3(x + 0.004, 0.056 + i * 0.009, -0.01), STEEL, 0.0, seed)


func _loop(m: VoxelModel, middle: Vector3, radius: float, colour: Color) -> void:
	_disc(m, middle, radius, 0.006, colour, 1)
	_disc(m, middle + Vector3.FORWARD * 0.001, radius * 0.55, 0.0065, BLACK, 1)


## A red soft bag with a white cross, a carry handle, a zip and side pockets.
func _first_aid(m: VoxelModel, seed: int) -> void:
	m.fill_box(Vector3(-0.11, 0.0, -0.045), Vector3(0.11, 0.15, 0.045), RED, 0.05, seed)
	for x: float in [-0.13, 0.11]:
		m.fill_box(Vector3(x, 0.01, -0.032), Vector3(x + 0.02, 0.1, 0.032), RED.darkened(0.25), 0.05, seed)
	m.fill_box(Vector3(-0.111, 0.122, -0.047), Vector3(0.111, 0.13, 0.047), BLACK, 0.0, seed)
	m.fill_box(Vector3(0.07, 0.108, -0.052), Vector3(0.08, 0.13, -0.045), STEEL, 0.0, seed)
	for x: float in [-0.05, 0.038]:
		m.fill_box(Vector3(x, 0.15, -0.008), Vector3(x + 0.012, 0.178, 0.008), BLACK, 0.0, seed)
	m.fill_box(Vector3(-0.05, 0.17, -0.008), Vector3(0.05, 0.182, 0.008), BLACK, 0.0, seed)
	# White on red: a red cross on white is a protected emblem.
	_cross(m, Vector3(0.0, 0.062, -0.045), 0.042, 0.015, 0.006, WHITE)
