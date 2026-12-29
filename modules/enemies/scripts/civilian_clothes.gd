class_name CivilianClothes
extends RefCounted
## Client-side: what the people of the city wear (#416). Each look is two meshes on the same
## skeleton as every other body (PlayerBody), so they walk, run and fall like anyone else, but
## with everyday clothes and nothing that reads as gear. A look is picked by number and drawn
## from the colours in enemies.json's `civilians.wardrobe`, so one person looks the same to
## everybody; looks repeat after `looks` people, which keeps the meshes few.

enum Top { JACKET, COAT, HOODIE, PUFFER, CARDIGAN, WORKER }
enum Hair { SHORT, LONG, BUN, BALD, BEANIE, FLAT_CAP }

const SIDES := 8
const TAIL_SIDES := 10
const THIGH := 0.43
const SHIN := 0.5
const UPPER_ARM := 0.31
const FOREARM := 0.31
const SOLE := Color(0.82, 0.8, 0.76)
const DARK := Color(0.13, 0.12, 0.12)
const REFLECTIVE := Color(0.86, 0.87, 0.86)
## How far apart a coat and what is worn under it are in colour, so nobody is all one shade.
const LEAST_CONTRAST := 0.18
## No sleeve is thicker than this where the armband goes round it (it is 7 cm out).
const UNDER_BAND := 0.066
const HI_VIS := Color(0.93, 0.42, 0.1)

## Look number -> [body mesh, arms mesh]. Kept for the run: looks are few and shared.
static var _made: Dictionary[int, Array] = {}
static var _material: StandardMaterial3D

var _skeleton: Skeleton3D
var _st: SurfaceTool
var _bone := ""


## Dresses the body under `person` as look `number` out of `wardrobe`.
static func dress(person: Node, number: int, wardrobe: Dictionary) -> void:
	var skeleton := person.get_node_or_null(^"Body/Skeleton") as Skeleton3D
	if skeleton == null:
		return
	wear(skeleton, number, wardrobe)


## Puts look `number`'s meshes on `skeleton`.
static func wear(skeleton: Skeleton3D, number: int, wardrobe: Dictionary) -> void:
	var made := meshes(skeleton, posmod(number, maxi(1, int(wardrobe.get("looks", 1.0)))), wardrobe)
	(skeleton.get_node(^"Mesh") as MeshInstance3D).mesh = made[0]
	(skeleton.get_node(^"Arms") as MeshInstance3D).mesh = made[1]


## How tall look `number` is, against a soldier. The server needs it too, to know where their
## head is.
static func height_of(number: int, wardrobe: Dictionary) -> float:
	return float(describe(posmod(number, maxi(1, int(wardrobe.get("looks", 1.0)))), wardrobe)["height"])


static func meshes(skeleton: Skeleton3D, look: int, wardrobe: Dictionary) -> Array:
	if not _made.has(look):
		var prof := Prof.start()
		var tailor := CivilianClothes.new()
		tailor._skeleton = skeleton
		_made[look] = tailor._make(describe(look, wardrobe))
		Prof.stop(&"enemies/civilian_clothes", prof)
	return _made[look]


## What look `look` is: its cut, its colours and its build.
static func describe(look: int, wardrobe: Dictionary) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("civilian look %d" % look)
	# The cuts take turns, so a handful of people in a street never all wear the same one.
	var top := look % Top.size()
	var skirt := top in [Top.COAT, Top.CARDIGAN] and rng.randf() < 0.55
	var hair := rng.randi() % Hair.size()
	if skirt and hair in [Hair.BALD, Hair.FLAT_CAP]:
		hair = Hair.LONG
	if top == Top.HOODIE and hair == Hair.FLAT_CAP:
		hair = Hair.SHORT
	var coat := _pick(wardrobe, "coats", rng)
	var legs := _pick(wardrobe, "trousers", rng)
	for tries in 8:
		if _apart(coat, legs) >= LEAST_CONTRAST:
			break
		legs = _pick(wardrobe, "trousers", rng)
	return {
		"top": top, "skirt": skirt, "hair": hair, "bag": rng.randf() < 0.4 and top not in [Top.WORKER, Top.HOODIE],
		"scarf": top in [Top.COAT, Top.JACKET] and rng.randf() < 0.5,
		"height": rng.randf_range(0.94, 1.02), "girth": rng.randf_range(0.9, 1.14),
		"coat": coat, "shirt": _pick(wardrobe, "shirts", rng),
		"legs": legs, "shoes": _pick(wardrobe, "shoes", rng),
		"hair_colour": _pick(wardrobe, "hair", rng), "skin": _pick(wardrobe, "skin", rng),
		"accent": _pick(wardrobe, "accents", rng),
	}


static func _apart(a: Color, b: Color) -> float:
	return Vector3(a.r, a.g, a.b).distance_to(Vector3(b.r, b.g, b.b))


static func _pick(wardrobe: Dictionary, key: String, rng: RandomNumberGenerator) -> Color:
	var colours: Array = wardrobe.get(key, [])
	if colours.is_empty():
		return Color(0.5, 0.5, 0.5)
	var c: Array = colours[rng.randi() % colours.size()]
	return Color(float(c[0]), float(c[1]), float(c[2]))


static func material() -> StandardMaterial3D:
	if _material == null:
		_material = LowPoly.material(0.88)
		StencilMarks.mark(_material, StencilMarks.PERSON)
	return _material


func _make(look: Dictionary) -> Array:
	_st = LowPoly.begin()
	_legs(look)
	_torso(look)
	_head(look)
	if look["bag"]:
		_bag(look)
	var body := LowPoly.finish(_st, material())
	_st = LowPoly.begin()
	_arms(look)
	return [body, LowPoly.finish(_st, material())]


func _legs(look: Dictionary) -> void:
	var g := float(look["girth"])
	var legs: Color = look["legs"]
	var shoes: Color = look["shoes"]
	var long_coat := int(look["top"]) == Top.COAT
	var skirt: bool = look["skirt"]
	var bare: Color = DARK.lightened(0.06) if skirt else legs
	_on("Hips")
	_box(Vector3(0.31 * g, 0.2, 0.21 * g), 0.03, Vector3(0, -0.02, 0), legs)
	for side: Array in [["L", -1.0], ["R", 1.0]]:
		var out: float = side[1]
		_on("UpperLeg_" + str(side[0]))
		_tube(0.02, -THIGH * 0.5, 0.09 * g, 0.082 * g, bare)
		_tube(-THIGH * 0.5, -THIGH - 0.02, 0.082 * g, 0.062 * g, bare)
		# Coat-tails and skirts are cut in two, a half on each leg, so they open with the step.
		if long_coat:
			_tail(Vector2(0.115, 0.15) * g, 0.14, -0.36, out * -0.022, look["coat"], 1.16)
		elif skirt:
			_tail(Vector2(0.11, 0.135) * g, 0.12, -0.34, out * -0.02, legs, 1.24)
		_on("LowerLeg_" + str(side[0]))
		if skirt:
			_tube(0.03, -0.16, 0.055, 0.056, bare)
			_tube(-0.16, -0.42, 0.056, 0.037, bare)
		else:
			_tube(0.03, -0.44, 0.066 * g, 0.06, legs)
			# The hem sits on the shoe with a turn-up a shade lighter.
			_tube(-0.41, -0.445, 0.064, 0.064, legs.lightened(0.12))
		_box(Vector3(0.085, 0.07, 0.12), 0.02, Vector3(0, -SHIN + 0.055, 0.0), shoes)
		_box(Vector3(0.088, 0.055, 0.15), 0.022, Vector3(0, -SHIN + 0.045, -0.095), shoes)
		_box(Vector3(0.094, 0.022, 0.255), 0.006, Vector3(0, -SHIN + 0.011, -0.05), SOLE if shoes.v > 0.35 else DARK)


func _torso(look: Dictionary) -> void:
	var g := float(look["girth"])
	var coat: Color = look["coat"]
	var shirt: Color = look["shirt"]
	var top := int(look["top"])
	var hem := coat.darkened(0.16)
	_on("Hips")
	if top == Top.COAT:
		# Over the tops of both coat-tails, so they come out from under one edge when it sits low.
		_box(Vector3(0.4 * g, 0.12, 0.33 * g), 0.03, Vector3(0, -0.02, 0), coat)
	if top == Top.CARDIGAN or top == Top.COAT:
		_box(Vector3(0.352 * g, 0.2, 0.248 * g), 0.02, Vector3(0, 0.04, 0), coat)
		if look["skirt"]:
			# Wider than the skirt where it comes out, so the edge between them stays straight.
			_box(Vector3(0.405 * g, 0.06, 0.312 * g), 0.012, Vector3(0, -0.045, 0), hem)
	else:
		_box(Vector3(0.345 * g, 0.075, 0.245 * g), 0.02, Vector3(0, 0.055, 0), hem)
	_on("Spine")
	# Nearly as wide as the chest and well up into it, so a bend shows a crease and no gap.
	_box(Vector3(0.35 * g, 0.34, 0.236 * g), 0.02, Vector3(0, 0.11, 0), coat)
	_on("Chest")
	_box(Vector3(0.365 * g, 0.33, 0.245 * g), 0.022, Vector3(0, 0.02, 0), coat)
	_box(Vector3(0.39, 0.09, 0.19), 0.035, Vector3(0, 0.145, 0), coat)
	_tube(0.17, 0.29, 0.054, 0.049, look["skin"])
	var front := -0.123 * g
	match top:
		Top.JACKET, Top.COAT, Top.CARDIGAN:
			# Open at the neck: the shirt in a wedge between two lapels.
			_box(Vector3(0.1, 0.2, 0.012), 0.003, Vector3(0, 0.09, front), shirt)
			for x: float in [-0.066, 0.066]:
				_box(Vector3(0.045, 0.22, 0.018), 0.006, Vector3(x, 0.085, front - 0.003), hem)
			_box(Vector3(0.18, 0.055, 0.17), 0.015, Vector3(0, 0.195, 0.008), hem)
			_on("Spine")
			for i in 2:
				_box(Vector3(0.016, 0.016, 0.01), 0.003, Vector3(0.02, 0.0 + i * 0.09, -0.12 * g), DARK)
			for x: float in [-0.095, 0.095]:
				_box(Vector3(0.09, 0.022, 0.012), 0.003, Vector3(x * g, 0.0, -0.119 * g), hem)
		Top.HOODIE:
			_box(Vector3(0.2, 0.12, 0.09), 0.035, Vector3(0, 0.185, 0.095 * g), coat.darkened(0.08))
			_box(Vector3(0.17, 0.05, 0.16), 0.015, Vector3(0, 0.195, 0.0), hem)
			for x: float in [-0.035, 0.035]:
				_box(Vector3(0.01, 0.12, 0.01), 0.002, Vector3(x, 0.1, front), REFLECTIVE)
			_on("Spine")
			_box(Vector3(0.21, 0.11, 0.02), 0.008, Vector3(0, 0.03, -0.12 * g), hem)
		Top.PUFFER:
			for i in 3:
				_box(Vector3(0.405 * g, 0.092, 0.285 * g), 0.035, Vector3(0, -0.075 + i * 0.095, 0), coat)
			_box(Vector3(0.2, 0.085, 0.19), 0.03, Vector3(0, 0.215, 0.0), coat.darkened(0.08))
			_box(Vector3(0.014, 0.27, 0.01), 0.002, Vector3(0, 0.03, -0.145 * g), DARK)
			_on("Spine")
			for i in 2:
				_box(Vector3(0.39 * g, 0.092, 0.27 * g), 0.035, Vector3(0, 0.0 + i * 0.095, 0), coat)
		Top.WORKER:
			_box(Vector3(0.395 * g, 0.29, 0.262 * g), 0.03, Vector3(0, 0.03, 0), HI_VIS)
			_box(Vector3(0.4 * g, 0.045, 0.268 * g), 0.01, Vector3(0, -0.03, 0), REFLECTIVE)
			for x: float in [-0.115, 0.115]:
				_box(Vector3(0.045, 0.2, 0.268 * g), 0.008, Vector3(x * g, 0.085, 0), REFLECTIVE)
			_box(Vector3(0.09, 0.11, 0.268 * g), 0.01, Vector3(0, 0.13, -0.003), shirt)
			_box(Vector3(0.17, 0.07, 0.165), 0.02, Vector3(0, 0.205, 0.0), coat)
			_on("Spine")
			_box(Vector3(0.372 * g, 0.2, 0.254 * g), 0.02, Vector3(0, 0.06, 0), HI_VIS)
	if look["scarf"]:
		_on("Chest")
		_box(Vector3(0.17, 0.075, 0.17), 0.03, Vector3(0, 0.225, 0.0), look["accent"])
		_box(Vector3(0.06, 0.22, 0.03), 0.01, Vector3(0.045, 0.1, front - 0.012), look["accent"])


func _head(look: Dictionary) -> void:
	var skin: Color = look["skin"]
	var hair: Color = look["hair_colour"]
	var style := int(look["hair"])
	_on("Head")
	_box(Vector3(0.165, 0.215, 0.195), 0.04, Vector3(0, 0.1, -0.005), skin)
	_box(Vector3(0.028, 0.045, 0.03), 0.008, Vector3(0, 0.075, -0.108), skin.darkened(0.08))
	_box(Vector3(0.05, 0.009, 0.01), 0.002, Vector3(0, 0.032, -0.1), skin.darkened(0.3))
	for x: float in [-0.036, 0.036]:
		_box(Vector3(0.024, 0.016, 0.01), 0.002, Vector3(x, 0.1, -0.1), DARK)
		_box(Vector3(0.036, 0.009, 0.012), 0.002, Vector3(x, 0.12, -0.1), hair.darkened(0.15))
		_box(Vector3(0.016, 0.045, 0.03), 0.005, Vector3(signf(x) * 0.086, 0.09, 0.005), skin.darkened(0.06))
	if style != Hair.BALD:
		_box(Vector3(0.176, 0.13, 0.06), 0.02, Vector3(0, 0.12, 0.075), hair)
		for x: float in [-0.084, 0.084]:
			_box(Vector3(0.014, 0.075, 0.075), 0.004, Vector3(x, 0.15, 0.035), hair)
	match style:
		Hair.SHORT, Hair.LONG, Hair.BUN:
			_box(Vector3(0.174, 0.07, 0.195), 0.034, Vector3(0, 0.2, 0.008), hair)
			_box(Vector3(0.12, 0.035, 0.03), 0.012, Vector3(0.018, 0.193, -0.09), hair)
		Hair.BALD:
			_box(Vector3(0.172, 0.05, 0.03), 0.01, Vector3(0, 0.09, 0.09), hair)
		Hair.BEANIE:
			_box(Vector3(0.186, 0.085, 0.212), 0.035, Vector3(0, 0.2, 0.0), look["accent"])
			_box(Vector3(0.194, 0.04, 0.22), 0.012, Vector3(0, 0.162, 0.0), (look["accent"] as Color).darkened(0.18))
			_box(Vector3(0.05, 0.045, 0.05), 0.018, Vector3(0, 0.255, 0.0), SOLE)
		Hair.FLAT_CAP:
			_box(Vector3(0.196, 0.05, 0.23), 0.022, Vector3(0, 0.196, -0.01), look["accent"])
			_box(Vector3(0.15, 0.014, 0.07), 0.005, Vector3(0, 0.178, -0.135), (look["accent"] as Color).darkened(0.2))
	if style == Hair.LONG:
		_box(Vector3(0.18, 0.2, 0.06), 0.022, Vector3(0, 0.02, 0.08), hair)
		for x: float in [-0.086, 0.086]:
			_box(Vector3(0.022, 0.2, 0.09), 0.008, Vector3(x, 0.06, 0.04), hair)
	elif style == Hair.BUN:
		_box(Vector3(0.085, 0.08, 0.08), 0.028, Vector3(0, 0.17, 0.13), hair)


## A small backpack in everyday colours. It rides on the chest's bone alone, so it stays put
## however its wearer bends.
func _bag(look: Dictionary) -> void:
	var cloth: Color = look["accent"]
	var strap := cloth.darkened(0.25)
	var g := float(look["girth"])
	var back := (0.1425 if int(look["top"]) == Top.PUFFER else 0.1225) * g
	_on("Chest")
	_box(Vector3(0.25, 0.33, 0.12), 0.04, Vector3(0, 0.02, back + 0.055), cloth)
	_box(Vector3(0.18, 0.13, 0.05), 0.018, Vector3(0, -0.05, back + 0.125), cloth.darkened(0.12))
	for x: float in [-0.105, 0.105]:
		_box(Vector3(0.036, 0.29, 0.014), 0.003, Vector3(x, 0.045, -back - 0.004), strap)
		_box(Vector3(0.036, 0.016, back * 2.0 + 0.02), 0.003, Vector3(x, 0.193, 0), strap)


func _arms(look: Dictionary) -> void:
	var coat: Color = look["coat"]
	var top := int(look["top"])
	var g := lerpf(1.0, float(look["girth"]), 0.6) * (1.22 if top == Top.PUFFER else 1.0)
	for side: String in ["R", "L"]:
		_on("UpperArm_" + side)
		_box(Vector3(minf(0.13 * g, UNDER_BAND * 2.0), 0.15, minf(0.13 * g, UNDER_BAND * 2.0)), 0.035, Vector3(0, 0.04, 0), coat)
		_tube(0.0, UPPER_ARM + 0.01, minf(0.063 * g, UNDER_BAND), minf(0.051 * g, UNDER_BAND), coat)
		_on("LowerArm_" + side)
		_tube(-0.01, FOREARM - 0.04, 0.05 * g, 0.044 * g, coat)
		_tube(FOREARM - 0.05, FOREARM - 0.015, 0.047 * g, 0.045 * g, coat.darkened(0.16))
		if top == Top.WORKER:
			_tube(0.1, 0.14, 0.052 * g, 0.051 * g, REFLECTIVE)
		_on("Hand_" + side)
		_box(Vector3(0.05, 0.095, 0.075), 0.016, Vector3(0, 0.03, 0), look["skin"])
		_box(Vector3(0.022, 0.05, 0.022), 0.007, Vector3(0.0, 0.01, -0.045), look["skin"])


func _on(bone: String) -> void:
	_bone = bone
	_st.set_bones(PackedInt32Array([_skeleton.find_bone(bone), 0, 0, 0]))
	_st.set_weights(PackedFloat32Array([1.0, 0.0, 0.0, 0.0]))


func _rest() -> Transform3D:
	return _skeleton.get_bone_global_rest(_skeleton.find_bone(_bone))


func _box(size: Vector3, bevel: float, at: Vector3, colour: Color) -> void:
	LowPoly.chamfer_box(_st, size, bevel, _rest() * Transform3D(Basis.IDENTITY, at), colour)


## Half a coat-tail or skirt round one leg, from `from_y` down to `to_y`: `half` its half width and
## depth at the waist, `flare` times that at the hem. The halves overlap in the middle.
func _tail(half: Vector2, from_y: float, to_y: float, x: float, colour: Color, flare: float) -> void:
	var oval := Basis.IDENTITY.scaled(Vector3(1.0, 1.0, half.y / half.x)) * Basis(Vector3.UP, PI / TAIL_SIDES)
	var xf := _rest() * Transform3D(oval, Vector3(x, (from_y + to_y) / 2.0, 0.0))
	LowPoly.cylinder(_st, half.x * flare, from_y - to_y, TAIL_SIDES, xf, colour, half.x)
	# A hem a shade darker, so the edge reads against the legs.
	var hem := _rest() * Transform3D(oval, Vector3(x, to_y + 0.012, 0.0))
	LowPoly.cylinder(_st, half.x * flare * 1.015, 0.024, TAIL_SIDES, hem, colour.darkened(0.16))


## A tapered tube along the bone's Y axis, from `from_y` to `to_y`.
func _tube(from_y: float, to_y: float, r_from: float, r_to: float, colour: Color) -> void:
	var xf := _rest() * Transform3D(Basis.IDENTITY, Vector3(0, (from_y + to_y) * 0.5, 0))
	var low := r_from if from_y < to_y else r_to
	var high := r_to if from_y < to_y else r_from
	LowPoly.cylinder(_st, low, absf(to_y - from_y), SIDES, xf, colour, high)
