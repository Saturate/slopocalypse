class_name VoxArmour
extends VoxGenerator
## Body armour in six classes (#565): soft vests (1 and 2), plate carriers (3 and 4) and heavy
## plated armour (5 and 6). Each is a shell hollowed to fit over the body's torso
## (05_player_body.gd: chest 0.36 x 0.30 x 0.23 m, front towards -Z), so the same model is
## worn and lies on the ground. Higher classes cover more and look heavier, so the class reads
## at a glance. Sizes are real-world metres; the origin is the bottom middle.

const KINDS: Array[String] = ["Class 1 soft vest", "Class 2 soft vest", "Class 3 plate carrier", "Class 4 plate carrier", "Class 5 heavy armour", "Class 6 heavy armour"]
## The torso it fits over, with a little room.
const TORSO := Vector3(0.37, 0.4, 0.24)
const NAVY := Color(0.17, 0.2, 0.27)
const BLACK := Color(0.12, 0.12, 0.13)
const COYOTE := Color(0.5, 0.42, 0.29)
const OLIVE := Color(0.33, 0.37, 0.25)
const STEEL := Color(0.36, 0.38, 0.4)
const STRAP := Color(0.16, 0.16, 0.14)
const BUCKLE := Color(0.08, 0.08, 0.08)
const POUCH_DARK := 0.15
## Heavy armour's groin flap hangs below the torso; models start at y 0, so heavy armour is
## built this much higher to keep the flap in.
const FLAP := 0.1
## Half the neckline's width and how deep it is cut, the outer edge of the shoulder straps, and
## where the arm holes start, as a share of the panel's height.
const NECK := 0.075
const NECK_DEPTH := 0.06
const STRAP_OUT := 0.15
const ARM_HOLE := 0.64
## Hard plates lose their top corners from this share of the height, outside this half width:
## the arms cross there when a rifle is held, and would come through a square plate.
const PLATE_CUT := 0.66
const PLATE_TOP := 0.085
## The yoke over each shoulder of the heavy vests: its top above the vest, just clear of the
## shoulder, and how far out it reaches (the shoulder's edge: past it, it would hang in the air).
const YOKE_RISE := 0.08
const YOKE_REACH := 0.195

## How far up this build is drawn (FLAP for heavy armour, else 0).
var _lift := 0.0


func title() -> String:
	return "Body armour"


func params() -> Array[Dictionary]:
	return [
		seed_param(),
		choice("kind", "Class", KINDS, 2),
		voxel_param(0.005, 0.03, 0.01),
	]


## The class index (0 for class 1) for an armour item's `model` (`armour_1` to `armour_6`),
## or -1.
static func kind_of(model: String) -> int:
	return ["armour_1", "armour_2", "armour_3", "armour_4", "armour_5", "armour_6"].find(model)


func build(values: Dictionary) -> VoxelModel:
	var p := with_defaults(values)
	var seed := int(p["seed"])
	var v: float = p["voxel"]
	var kind := clampi(int(p["kind"]), 0, KINDS.size() - 1)
	var m := new_model()
	m.setup(Vector3(TORSO.x + 0.2, TORSO.y + 0.16 + (FLAP if kind >= 4 else 0.0), TORSO.z + 0.2) + Vector3.ONE * v * 4.0, v)
	_lift = FLAP if kind >= 4 else 0.0
	match kind:
		0, 1:
			_soft(m, v, seed, kind == 1)
		2, 3:
			_carrier(m, v, seed, kind == 3)
		_:
			_heavy(m, v, seed, kind == 5)
	return m


## Fabric panels front and back joined at the shoulders and sides, thin and close-fitting.
func _soft(m: VoxelModel, v: float, seed: int, wraps: bool) -> void:
	var t := 0.015 if not wraps else 0.022
	var colour := NAVY if not wraps else BLACK
	_shell(m, v, seed, t, TORSO.y * 0.8, colour)
	if wraps:
		# Class 2 closes round the sides too.
		for side: float in [-1.0, 1.0]:
			var x := side * TORSO.x / 2
			_box(m, Vector3(minf(x, x + side * t), TORSO.y * 0.1, -TORSO.z / 2), Vector3(maxf(x, x + side * t), TORSO.y * 0.7, TORSO.z / 2), colour, 0.05, seed + 3)
	_straps(m, v, seed, t, TORSO.y * 0.8)


## A carrier with a hard plate front and back (the bulge), a cummerbund round the sides and,
## on class 4, three magazine pouches across the front.
func _carrier(m: VoxelModel, v: float, seed: int, pouches: bool) -> void:
	var colour := COYOTE if pouches else OLIVE
	var t := 0.025
	_shell(m, v, seed, t, TORSO.y * 0.85, colour)
	for z_sign: float in [-1.0, 1.0]:
		var z := z_sign * (TORSO.z / 2 + t)
		_box(m, Vector3(-0.13, TORSO.y * 0.2, minf(z, z + z_sign * 0.02)), Vector3(0.13, TORSO.y * 0.8, maxf(z, z + z_sign * 0.02)), colour.darkened(0.08), 0.05, seed + 4)
		_cut_plate(m, z, z_sign)
	for side: float in [-1.0, 1.0]:
		var x := side * TORSO.x / 2
		_box(m, Vector3(minf(x, x + side * t), TORSO.y * 0.15, -TORSO.z / 2), Vector3(maxf(x, x + side * t), TORSO.y * 0.5, TORSO.z / 2), colour.darkened(0.12), 0.05, seed + 5)
	if pouches:
		var front := -(TORSO.z / 2 + t + 0.02)
		for i in 3:
			var x0 := -0.12 + i * 0.085
			_box(m, Vector3(x0, TORSO.y * 0.2, front - 0.04), Vector3(x0 + 0.075, TORSO.y * 0.5, front), colour.darkened(POUCH_DARK), 0.06, seed + 10 + i)
			_box(m, Vector3(x0 + 0.03, TORSO.y * 0.42, front - 0.045), Vector3(x0 + 0.045, TORSO.y * 0.48, front - 0.04), BUCKLE, 0.0, seed)
	_straps(m, v, seed, t, TORSO.y * 0.85)


## Thick steel-grey plates over most of the torso, a high collar, a yoke over the shoulders and a groin
## flap; class 6 adds side plates and a second plate layer, so it looks heavier still.
func _heavy(m: VoxelModel, v: float, seed: int, heavier: bool) -> void:
	var colour := STEEL if heavier else BLACK
	var t := 0.035 if heavier else 0.03
	_shell(m, v, seed, t, TORSO.y, colour)
	for z_sign: float in [-1.0, 1.0]:
		var z := z_sign * (TORSO.z / 2 + t)
		# In front it covers the pouches of the rig worn underneath.
		var deep := 0.05 if z_sign < 0.0 else 0.025
		_box(m, Vector3(-0.15, TORSO.y * 0.1, minf(z, z + z_sign * deep)), Vector3(0.15, TORSO.y * 0.9, maxf(z, z + z_sign * deep)), colour.lightened(0.08), 0.04, seed + 4)
		if heavier:
			_box(m, Vector3(-0.11, TORSO.y * 0.25, minf(z, z + z_sign * (deep + 0.015))), Vector3(0.11, TORSO.y * 0.75, maxf(z, z + z_sign * (deep + 0.015))), colour.darkened(0.1), 0.04, seed + 6)
		_cut_plate(m, z, z_sign)
	# Collar round the neck: front and back, open at the sides.
	_box(m, Vector3(-0.11, TORSO.y - NECK_DEPTH, -TORSO.z / 2 - t), Vector3(0.11, TORSO.y + 0.06, -TORSO.z / 2 + 0.03), colour.darkened(0.1), 0.05, seed + 7)
	_box(m, Vector3(-0.11, TORSO.y - NECK_DEPTH, TORSO.z / 2 - 0.03), Vector3(0.11, TORSO.y + 0.08, TORSO.z / 2 + t), colour.darkened(0.1), 0.05, seed + 7)
	for side: float in [-1.0, 1.0]:
		# A thick yoke closed round the shoulder, from the front plate over the top to the back.
		var inner := side * NECK
		var outer := side * YOKE_REACH
		var deep := TORSO.z / 2 + t
		_box(m, Vector3(minf(inner, outer), TORSO.y - 0.05, -deep), Vector3(maxf(inner, outer), TORSO.y + YOKE_RISE, deep), colour.darkened(0.15), 0.05, seed + 8)
		_carve(m, Vector3(minf(inner, outer) - 0.001, TORSO.y - 0.06, -TORSO.z / 2 + 0.005), Vector3(maxf(inner, outer) + 0.001, TORSO.y + YOKE_RISE - 0.025, TORSO.z / 2 - 0.005))
		if heavier:
			var sx := side * TORSO.x / 2
			_box(m, Vector3(minf(sx, sx + side * t), TORSO.y * 0.1, -TORSO.z / 2), Vector3(maxf(sx, sx + side * t), TORSO.y * 0.75, TORSO.z / 2), colour, 0.05, seed + 9)
	# Groin flap below the front.
	_box(m, Vector3(-0.08, -FLAP, -TORSO.z / 2 - t), Vector3(0.08, 0.0, -TORSO.z / 2), colour.darkened(0.12), 0.05, seed + 11)
	_straps(m, v, seed, t, TORSO.y)


## The top corners off a plate standing out from `z`.
func _cut_plate(m: VoxelModel, z: float, z_sign: float) -> void:
	var out := z + z_sign * 0.1
	for side: float in [-1.0, 1.0]:
		var near := side * PLATE_TOP
		_carve(m, Vector3(minf(near, side * 0.2), TORSO.y * PLATE_CUT, minf(z, out)), Vector3(maxf(near, side * 0.2), TORSO.y * 0.95, maxf(z, out)))


## Front and back panels `t` thick, `height` tall, joined over the shoulders, with the torso's
## room carved out so it fits over the body.
func _shell(m: VoxelModel, _v: float, seed: int, t: float, height: float, colour: Color) -> void:
	# Past the torso's sides by a wrap's thickness: side wraps and plates there overlap the
	# panels rather than meeting them at a corner, so the vest is one piece.
	var half_x := TORSO.x / 2 + 0.035
	_box(m, Vector3(-half_x, 0, -TORSO.z / 2 - t), Vector3(half_x, height, -TORSO.z / 2), colour, 0.06, seed)
	_box(m, Vector3(-half_x, 0, TORSO.z / 2), Vector3(half_x, height, TORSO.z / 2 + t), colour, 0.06, seed + 1)
	for side: float in [-1.0, 1.0]:
		# Over the collarbone, clear of the neck and of the arms.
		var x0 := side * STRAP_OUT
		_box(m, Vector3(minf(x0, x0 - side * 0.07), height - 0.02, -TORSO.z / 2 - t), Vector3(maxf(x0, x0 - side * 0.07), height + t, TORSO.z / 2 + t), colour.darkened(0.05), 0.05, seed + 2)
	_carve(m, Vector3(-TORSO.x / 2, -0.01, -TORSO.z / 2), Vector3(TORSO.x / 2, height - 0.02, TORSO.z / 2))
	# The outline of a vest: a neckline, arm holes, and lower corners cut off.
	var deep := TORSO.z / 2 + t + 0.01
	_carve(m, Vector3(-NECK, height - NECK_DEPTH, -deep), Vector3(NECK, height + t + 0.01, deep))
	for side: float in [-1.0, 1.0]:
		var out := side * (half_x + 0.01)
		var arm := side * (STRAP_OUT + 0.005)
		_carve(m, Vector3(minf(arm, out), height * ARM_HOLE, -deep), Vector3(maxf(arm, out), height + t + 0.01, deep))
		var corner := side * (half_x - 0.03)
		_carve(m, Vector3(minf(corner, out), -0.01, -deep), Vector3(maxf(corner, out), 0.035, deep))


## Dark straps and buckles where the panels meet at the sides.
func _straps(m: VoxelModel, v: float, seed: int, t: float, height: float) -> void:
	for side: float in [-1.0, 1.0]:
		var x := side * (TORSO.x / 2 - 0.03)
		_box(m, Vector3(x - 0.012, height * 0.3, -TORSO.z / 2 - t - v), Vector3(x + 0.012, height * 0.42, -TORSO.z / 2 - t), STRAP, 0.0, seed)
		_box(m, Vector3(x - 0.008, height * 0.34, -TORSO.z / 2 - t - v * 2.0), Vector3(x + 0.008, height * 0.38, -TORSO.z / 2 - t - v), BUCKLE, 0.0, seed)


func _box(m: VoxelModel, lo: Vector3, hi: Vector3, colour: Color, jitter: float, seed: int) -> void:
	m.fill_box(lo + Vector3.UP * _lift, hi + Vector3.UP * _lift, colour, jitter, seed)


func _carve(m: VoxelModel, lo: Vector3, hi: Vector3) -> void:
	m.carve_box(lo + Vector3.UP * _lift, hi + Vector3.UP * _lift)
