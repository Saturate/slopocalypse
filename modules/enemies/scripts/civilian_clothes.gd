class_name CivilianClothes
extends RefCounted
## Client-side: what the people of the city wear (#416). Each look is two meshes on the same
## skeleton as every other body, drawn with the same parts (BodyParts), so they walk, run and fall like anyone else, but
## with everyday clothes and nothing that reads as gear. A look is picked by number and drawn
## from the colours in enemies.json's `civilians.wardrobe`, so one person looks the same to
## everybody; looks repeat after `looks` people, which keeps the meshes few.

enum Top { JACKET, COAT, HOODIE, PUFFER, CARDIGAN, WORKER }
enum Hair { SHORT, LONG, BUN, BALD, BEANIE, FLAT_CAP }

const SOLE := Color(0.82, 0.8, 0.76)
const DARK := Color(0.13, 0.12, 0.12)
const REFLECTIVE := Color(0.86, 0.87, 0.86)
## How far apart a coat and what is worn under it are in colour, so nobody is all one shade.
const LEAST_CONTRAST := 0.18
## No sleeve is thicker than this where the armband goes round it (it is 7 cm out).
const UNDER_BAND := 0.066
const HI_VIS := Color(0.93, 0.42, 0.1)

## Look number -> its body mesh and arms mesh. Kept for the run: looks are few and shared.
static var _made: Dictionary[int, BodyMeshJob] = {}
static var _material: StandardMaterial3D

var _parts: BodyParts
var _shape: BodyShape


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


static func meshes(skeleton: Skeleton3D, look: int, wardrobe: Dictionary) -> Array[ArrayMesh]:
	var prof := Prof.start()
	var made := job(skeleton, look, wardrobe).meshes()
	Prof.stop(&"enemies/civilian_clothes", prof)
	return made


## Look `look` being drawn, started now if nobody has asked for it.
static func job(skeleton: Skeleton3D, look: int, wardrobe: Dictionary) -> BodyMeshJob:
	if not _made.has(look):
		var tailor := CivilianClothes.new()
		tailor._parts = BodyParts.on(skeleton)
		tailor._shape = tailor._parts.shape
		var wanted := describe(look, wardrobe)
		var cloth := material()
		# A lambda, as it keeps the tailor: a bound method would not.
		_made[look] = BodyMeshJob.start(func() -> Array[ImporterMesh]: return tailor._make(wanted, cloth))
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
		"face": look, "top": top, "skirt": skirt, "hair": hair, "bag": rng.randf() < 0.4 and top not in [Top.WORKER, Top.HOODIE],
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


func _make(look: Dictionary, cloth: Material) -> Array[ImporterMesh]:
	_legs(look)
	_torso(look)
	_head(look)
	if look["bag"]:
		_bag(look)
	var body := _shape.mesh(cloth)
	_shape.clear()
	_arms(look)
	return [body, _shape.mesh(cloth)]


func _legs(look: Dictionary) -> void:
	var g := float(look["girth"])
	var legs: Color = look["legs"]
	var shoes: Color = look["shoes"]
	var skirt: bool = look["skirt"]
	var folds := 0.0 if skirt else 0.006
	var worn: Color = DARK.lightened(0.06) if skirt else legs
	_parts.seat(worn if skirt else legs, g * (0.96 if skirt else 1.0), folds * 0.5)
	for side: String in ["L", "R"]:
		_parts.leg(side, worn, g * (0.88 if skirt else 1.0), folds, -0.425, 0.041 if skirt else 0.054)
		_parts.shoe(side, shoes, SOLE if shoes.v > 0.35 else DARK, 0.0 if shoes.v > 0.35 else 0.02, shoes.lightened(0.3))
	if int(look["top"]) == Top.COAT:
		_shape.skirt(0.02, -0.43, Vector2(0.176, 0.126) * g, Vector2(0.212, 0.172) * g, look["coat"], 0.005, true)
	elif skirt:
		_shape.skirt(0.05, -0.4, Vector2(0.158, 0.108) * g, Vector2(0.215, 0.17) * g, legs, 0.008)


func _torso(look: Dictionary) -> void:
	var g := float(look["girth"])
	var coat: Color = look["coat"]
	var shirt: Color = look["shirt"]
	var hem := coat.darkened(0.16)
	_parts.neck(look["skin"])
	match int(look["top"]):
		Top.JACKET:
			_parts.trunk(coat, g * 1.03, g * 1.06, 0.006, 0.0)
			_open_neck(coat, shirt, 1.27)
			_parts.strip(PackedVector2Array([Vector2(0.004, 1.02), Vector2(0.004, 1.15), Vector2(0.002, 1.27)]), [0.004], DARK, 0.004)
			for x: float in [-0.09, 0.09]:
				_parts.strip(PackedVector2Array([Vector2(x * 0.86, 1.13), Vector2(x * 1.15, 1.07)]), [0.007], hem)
		Top.COAT:
			_parts.trunk(coat, g * 1.05, g * 1.09, 0.004, -0.06)
			_open_neck(coat, shirt, 1.22)
			for i in 3:
				_button(0.03, 1.19 - i * 0.1)
			for x: float in [-0.1, 0.1]:
				_parts.strip(PackedVector2Array([Vector2(x - 0.04, 1.02), Vector2(x + 0.04, 1.02)]), [0.012], hem, 0.006)
		Top.CARDIGAN:
			_parts.trunk(coat, g * 1.03, g * 1.05, 0.007, -0.09)
			_parts.strip(PackedVector2Array([Vector2(0, 0.915), Vector2(0, 1.1), Vector2(0, 1.3), Vector2(0, 1.42), Vector2(0, 1.5)]), [0.012, 0.014, 0.022, 0.034, 0.045], shirt, 0.004)
			for side: float in [-1.0, 1.0]:
				_parts.strip(PackedVector2Array([Vector2(side * 0.024, 0.913), Vector2(side * 0.026, 1.1), Vector2(side * 0.034, 1.3), Vector2(side * 0.047, 1.42), Vector2(side * 0.058, 1.5)]), [0.011], hem, 0.007)
			for i in 4:
				_button(0.026, 0.97 + i * 0.09)
			_parts.collar(hem, Vector2(0.064, 0.062), 0.21, 0.236)
		Top.HOODIE:
			_parts.trunk(coat, g * 1.05, g * 1.07, 0.008, 0.0)
			_parts.hoop(1.025, 0.05, hem)
			_parts.collar(coat.darkened(0.06), Vector2(0.07, 0.066), 0.205, 0.243)
			_hood(coat.darkened(0.06))
			for x: float in [-0.03, 0.03]:
				_parts.strip(PackedVector2Array([Vector2(x, 1.5), Vector2(x * 1.15, 1.44), Vector2(x * 1.1, 1.36)]), [0.0035], REFLECTIVE, 0.006)
			_parts.strip(PackedVector2Array([Vector2(0, 1.07), Vector2(0, 1.09), Vector2(0, 1.15), Vector2(0, 1.19)]), [0.11, 0.115, 0.09, 0.072], hem, 0.01)
		Top.PUFFER:
			_parts.trunk(coat, g * 1.1, g * 1.2, 0.0, 0.0, 0.013)
			_parts.collar(coat.darkened(0.08), Vector2(0.082, 0.078), 0.2, 0.275)
			_parts.strip(PackedVector2Array([Vector2(0, 1.02), Vector2(0, 1.12), Vector2(0, 1.22), Vector2(0, 1.32), Vector2(0, 1.42), Vector2(0, 1.5)]), [0.007], DARK, 0.016)
		Top.WORKER:
			_parts.trunk(HI_VIS, g * 1.06, g * 1.08, 0.005, 0.0, 0.0, coat)
			_parts.collar(coat, Vector2(0.069, 0.066), 0.205, 0.255)
			for height: float in [1.11, 1.25]:
				_parts.hoop(height, 0.045, REFLECTIVE)
			for x: float in [-0.108, 0.108]:
				_parts.strap(x, 0.022, 1.26, 1.26, REFLECTIVE)
	if look["scarf"]:
		var wool: Color = look["accent"]
		_parts.collar(wool, Vector2(0.092, 0.088), 0.2, 0.262)
		_parts.collar(wool.darkened(0.08), Vector2(0.084, 0.082), 0.235, 0.285)
		_parts.strip(PackedVector2Array([Vector2(0.035, 1.5), Vector2(0.042, 1.43), Vector2(0.046, 1.34), Vector2(0.044, 1.24)]), [0.03, 0.033, 0.034, 0.035], wool, 0.012)


## The shirt in a wedge down to `down` between two lapels, and the collar they grow out of.
func _open_neck(coat: Color, shirt: Color, down: float) -> void:
	var lapel := coat.darkened(0.14)
	_parts.strip(PackedVector2Array([Vector2(0, down), Vector2(0, lerpf(down, 1.5, 0.5)), Vector2(0, 1.5)]), [0.003, 0.028, 0.055], shirt)
	for side: float in [-1.0, 1.0]:
		_parts.strip(PackedVector2Array([
			Vector2(side * 0.006, down), Vector2(side * 0.034, lerpf(down, 1.5, 0.35)), Vector2(side * 0.056, lerpf(down, 1.5, 0.7)), Vector2(side * 0.068, 1.5),
		]), [0.005, 0.018, 0.026, 0.018], lapel, 0.008)
	_parts.collar(shirt, Vector2(0.06, 0.059), 0.215, 0.25)
	_parts.collar(lapel, Vector2(0.078, 0.073), 0.2, 0.24)


func _button(x: float, height: float) -> void:
	_parts.strip(PackedVector2Array([Vector2(x, height - 0.008), Vector2(x, height + 0.008)]), [0.008], DARK, 0.007)


## A hood lying down the back, thickest behind the neck.
func _hood(colour: Color) -> void:
	var rings: Array[BodyShape.Ring] = []
	for k in 11:
		var a := lerpf(-2.35, 2.35, k / 10.0)
		var behind := 0.5 + 0.5 * cos(a)
		rings.append(BodyShape.Ring.new("Chest", Vector3(sin(a) * 0.088, 0.206 + 0.012 * behind, 0.012 + cos(a) * 0.09), Vector2(lerpf(0.014, 0.036, behind), lerpf(0.016, 0.05, behind)), colour).folded(0.003))
	_shape.sweep(rings, 12)


func _head(look: Dictionary) -> void:
	var skin: Color = look["skin"]
	var hair: Color = BodyParts.bare(look["hair_colour"])
	var accent: Color = look["accent"]
	_parts.head(skin, hair, int(look["face"]))
	match int(look["hair"]):
		Hair.SHORT:
			_parts.shell(hair, 0.011, 0.0024)
		Hair.LONG:
			_parts.shell(hair, 0.013, 0.0016)
			_parts.long_hair(hair)
		Hair.BUN:
			_parts.shell(hair, 0.008, 0.0012)
			_shape.ball("Head", Vector3(0.036, 0.034, 0.032), Vector3(0, 0.178, 0.118), hair, 14, 8)
		Hair.BALD:
			_parts.shell(BodyParts.bare(skin.lerp(hair, 0.55)), 0.0025, 0.0006, 0.0, -1.0, 0.125)
		Hair.BEANIE:
			_parts.shell(hair, 0.008, 0.0014)
			_parts.shell(accent, 0.0155, 0.0008, 0.0, 0.142)
			_parts.shell(accent.darkened(0.16), 0.02, 0.001, 0.0, 0.14, 0.172)
			_shape.ball("Head", Vector3(0.024, 0.022, 0.024), Vector3(0, 0.244, 0.0), SOLE, 12, 7)
		Hair.FLAT_CAP:
			_parts.shell(hair, 0.007, 0.0014)
			_parts.shell(accent, 0.0165, 0.0008, 0.0, 0.158)
			_shape.ball("Head", Vector3(0.069, 0.007, 0.05), Vector3(0, 0.164, -0.096), accent.darkened(0.2), 18, 6)


## A small backpack in everyday colours. It rides on the chest's bone alone, so it stays put
## however its wearer bends.
func _bag(look: Dictionary) -> void:
	var cloth: Color = look["accent"]
	var thick := 0.022 if int(look["top"]) == Top.PUFFER else 0.0
	var back := 0.116 * float(look["girth"]) + thick
	_shape.pad("Chest", Vector3(0.25, 0.34, 0.12), 0.05, Vector3(0, 0.02, back + 0.05), cloth, Basis.IDENTITY, 20)
	_shape.pad("Chest", Vector3(0.19, 0.14, 0.055), 0.024, Vector3(0, -0.055, back + 0.11), cloth.darkened(0.12), Basis.IDENTITY, 16)
	_shape.pad("Chest", Vector3(0.21, 0.006, 0.1), 0.002, Vector3(0, 0.115, back + 0.067), DARK)
	for x: float in [-0.1, 0.1]:
		_parts.strap(x, 0.019, 1.2, 1.4, cloth.darkened(0.25), 0.009 + thick * 0.5)


func _arms(look: Dictionary) -> void:
	var coat: Color = look["coat"]
	var top := int(look["top"])
	var g := lerpf(1.0, float(look["girth"]), 0.6) * (1.2 if top == Top.PUFFER else 1.04)
	for side: String in ["R", "L"]:
		_parts.sleeve(side, coat, g, 0.007 if top != Top.COAT else 0.005, 0.295, UNDER_BAND)
		if top == Top.WORKER:
			_parts.band("LowerArm_" + side, REFLECTIVE, Vector2(0.054, 0.056) * g, 0.12, 0.04, 2.0, 18)
		_parts.hand(side, BodyParts.bare(look["skin"]), Vector3.RIGHT if side == "R" else Vector3.LEFT, Vector3.FORWARD, 0.3)
