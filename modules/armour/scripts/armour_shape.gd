class_name ArmourShape
extends RefCounted
## Draws vests and helmets with the same parts as the bodies they are worn on (#710): padding
## laid over the clothes and shells over the head, carried by the same bones, so they follow a
## body as it bends. Six vests: soft (1 and 2), plate carriers (3 and 4) and heavy armour with
## guards for the neck and shoulders (5 and 6). Three things for the head: a cap, a light
## helmet and a heavy one with a clear visor.

const BODY := "res://modules/player/scenes/player_body.tscn"
const VESTS: Array[String] = ["armour_1", "armour_2", "armour_3", "armour_4", "armour_5", "armour_6"]
const HEADGEAR: Array[String] = ["cap_soft", "helmet_light", "helmet_heavy"]

const NAVY := Color(0.18, 0.23, 0.35)
const CHARCOAL := Color(0.15, 0.15, 0.16)
const OLIVE := Color(0.29, 0.33, 0.21)
const FOREST := Color(0.17, 0.25, 0.12)
const UMBER := Color(0.3, 0.2, 0.14)
const COYOTE := Color(0.5, 0.41, 0.28)
const STEEL := Color(0.33, 0.35, 0.37)
const STRAP := Color(0.13, 0.13, 0.12)
const VISOR := Color(0.62, 0.72, 0.76, 0.24)

## Heights over the ground, metres: where a plate starts and ends, and the middle of the neck
## opening.
const PLATE_FROM := 1.13
const PLATE_TO := 1.425
const NECK := 1.53
## Half the neck opening, and how far down it goes in front and behind.
const NECK_WIDE := 0.068
const NECK_FRONT := 0.085
const NECK_BACK := 0.05
## The same in front on heavy armour, whose neck guard stands in it.
const NECK_CLOSED := 0.035
## How far out the straps reach over the shoulder, and the heights the arm holes open over.
const STRAP_OUT := 0.142
const HEAVY_STRAP_OUT := 0.16
const ARMPIT := Vector2(1.3, 1.42)
## How far a plate reaches sideways, and the height its top corners are cut from.
const PLATE_HALF := 0.125
const PLATE_CUT := 1.35
const VISOR_FROM := 0.03
const VISOR_TO := 0.168
const SIDES := 64
const COLLAR_SIDES := 26
## No plate in front stands further out than this: the pouches of the chest rig go over it.
const FRONT_MOST := 0.054
const INSIDE := -0.012
const EDGE := 0.001
## How far the flap leans in at the bottom, where the body does.
const FLAP_TILT := -0.16
## The belt of the chest rig (05_player_body.gd), over the Chest bone, and what it lifts a vest by.
const RIG_BELT := -0.07
const RIG_BULGE := 0.004

## vest -> how thick its cloth is, how far its plates stand out, its hem and colour.
const CUTS := {
	"armour_1": {"cloth": 0.018, "plate": 0.0, "hem": 1.12, "colour": NAVY},
	"armour_2": {"cloth": 0.023, "plate": 0.0, "hem": 1.08, "colour": UMBER},
	"armour_3": {"cloth": 0.02, "plate": 0.02, "hem": 1.09, "colour": FOREST},
	"armour_4": {"cloth": 0.021, "plate": 0.028, "hem": 1.08, "colour": COYOTE},
	"armour_5": {"cloth": 0.03, "plate": 0.03, "hem": 1.05, "colour": CHARCOAL},
	"armour_6": {"cloth": 0.036, "plate": 0.038, "hem": 1.04, "colour": STEEL},
}

## What `meshes` returns, in order.
enum Drawn { WORN, ALONE, VISOR_WORN, VISOR_ALONE }

## Item -> its meshes, drawn once: many people wear the same piece.
static var _made: Dictionary[String, BodyMeshJob] = {}
static var _cloth: StandardMaterial3D
static var _clear: StandardMaterial3D

var _parts := BodyParts.new()
var _shape: BodyShape
var _cut: Dictionary
var _number := 0


static func is_vest(item: String) -> bool:
	return VESTS.has(item)


## Starts drawing every piece on worker threads. One takes about 20 ms, too long for the frame
## in which somebody first walks up wearing it.
static func prepare() -> void:
	_start((VESTS + HEADGEAR).filter(func(item: String) -> bool: return not _made.has(item)))


## Waits for whatever is still being drawn: the game must not close over a running thread.
static func settle() -> void:
	for item in _made:
		_made[item].wait()


## `item` as worn: a mesh carried by the bones of any body.
static func worn(item: String) -> Mesh:
	return _meshes(item)[Drawn.WORN]


## `item` on its own: a vest stands on its hem, a helmet on where the neck meets the head.
static func alone(item: String) -> Mesh:
	return _meshes(item)[Drawn.ALONE]


## The clear part of `item`, or null: `worn` and `alone` leave it out.
static func visor(item: String, on_body: bool) -> Mesh:
	var made := _meshes(item)
	var wanted := Drawn.VISOR_WORN if on_body else Drawn.VISOR_ALONE
	return made[wanted] if wanted < made.size() else null


static func _meshes(item: String) -> Array[ArrayMesh]:
	# An item nothing here draws (added in tweaks/, or by a newer server) looks like a cap.
	var known := item if is_vest(item) or HEADGEAR.has(item) else HEADGEAR[0]
	if not _made.has(known):
		_start([known])
	return _made[known].meshes()


static func _start(items: Array[String]) -> void:
	if items.is_empty():
		return
	var body := (load(BODY) as PackedScene).instantiate()
	var cloth := material()
	var clear := clear_material()
	for item in items:
		var tailor := ArmourShape.new()
		tailor._shape = BodyShape.on(body.get_node(^"Skeleton") as Skeleton3D)
		tailor._parts.shape = tailor._shape
		# A lambda, as it keeps the tailor: a bound method would not.
		_made[item] = BodyMeshJob.start(func() -> Array[ImporterMesh]: return tailor._draw(item, cloth, clear))
	body.free()


## The cloth of the bodies, with the mark that keeps lit windows from glowing over a person.
static func material() -> StandardMaterial3D:
	if _cloth == null:
		_cloth = LowPoly.material(0.8)
		StencilMarks.mark(_cloth, StencilMarks.PERSON)
	return _cloth


static func clear_material() -> StandardMaterial3D:
	if _clear == null:
		_clear = StandardMaterial3D.new()
		_clear.albedo_color = VISOR
		_clear.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_clear.roughness = 0.08
		_clear.metallic_specular = 0.8
		_clear.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _clear


func _draw(item: String, cloth: Material, clear: Material) -> Array[ImporterMesh]:
	var foot := Vector3(0.0, float((CUTS[item] as Dictionary)["hem"]), 0.0) if is_vest(item) else _shape.rest("Head").origin
	_piece(item, false)
	var out: Array[ImporterMesh] = [_shape.mesh(cloth)]
	_piece(item, true)
	out.append(_shape.loose(cloth, foot))
	if item == "helmet_heavy":
		_shape.clear()
		_visor()
		out.append(_shape.mesh(clear))
		out.append(_shape.loose(clear, foot))
	return out


func _piece(item: String, lined: bool) -> void:
	_shape.clear()
	if is_vest(item):
		_number = VESTS.find(item) + 1
		_cut = CUTS[item]
		_vest(lined)
	else:
		_headgear(HEADGEAR.find(item), lined)


# --- Vests -------------------------------------------------------------------------------

func _vest(lined: bool) -> void:
	# The shirt it lies on, for its shape only.
	_parts.trunk(Color.WHITE, 1.0, 1.0, 0.0, 0.035)
	_shape.clear()
	var heights := PackedFloat32Array()
	var h := float(_cut["hem"]) - 0.012
	while h < 1.532:
		heights.append(h)
		h += 0.012 if h < ARMPIT.x else (0.008 if h < 1.46 else 0.004)
	_parts.padding(heights, SIDES, _thick, _tint, _inside, lined)
	if float(_cut["plate"]) > 0.0:
		_plates()
	match _number:
		2:
			_side_straps(2)
		3:
			_side_straps(1)
		4:
			_side_straps(1)
			_pouches()
		5, 6:
			_guards()


## Metres inside the vest's outline at `at`; below zero is outside.
func _inside(at: Vector3) -> float:
	var x := absf(at.x)
	var heavy := _number >= 5
	var deep := NECK_BACK if at.z > 0.0 else (NECK_CLOSED if heavy else NECK_FRONT)
	var neck := (sqrt(pow(x / NECK_WIDE, 2.0) + pow((at.y - NECK) / deep, 2.0)) - 1.0) * 0.07
	var arm := lerpf(0.26, HEAVY_STRAP_OUT if heavy else STRAP_OUT, smoothstep(ARMPIT.x, ARMPIT.y, at.y)) - x
	return minf(at.y - float(_cut["hem"]), minf(neck, arm))


func _thick(at: Vector3) -> float:
	var out := float(_cut["cloth"])
	# Over the belt of the chest rig that the body wears.
	out += RIG_BULGE * smoothstep(0.05, 0.025, absf(at.y - _shape.rest("Chest").origin.y - RIG_BELT))
	if _number <= 2:
		# Quilted cloth gives a little between its seams.
		out += 0.0015 * sin(at.y * 85.0)
	# Its edge is as thick as cloth folded over; past it there is nothing.
	var edge := _inside(at)
	return INSIDE if edge < -0.003 else lerpf(EDGE, out, smoothstep(0.0, 0.009, edge))


func _tint(at: Vector3) -> Color:
	var colour: Color = _cut["colour"]
	var edge := _inside(at)
	if edge < 0.016:
		return colour.darkened(0.1)
	if _number >= 3:
		return _webbed(at.y)
	return colour


## Plate carriers have webbing in rows to hang things on.
func _webbed(height: float) -> Color:
	var colour: Color = _cut["colour"]
	return colour.darkened(0.17) if _number <= 4 and height < 1.4 and fposmod(height, 0.036) < 0.014 else colour


## A plate in front and one behind, their top corners cut for the arms.
func _plates() -> void:
	var tint := _webbed if _number <= 4 else func(_height: float) -> Color: return (_cut["colour"] as Color).lightened(0.07)
	for behind: bool in [false, true]:
		_parts.plate(PLATE_FROM, PLATE_TO, func(height: float) -> float: return PLATE_HALF - maxf(height - PLATE_CUT, 0.0) * 0.6, float(_cut["cloth"]) - 0.002, float(_cut["plate"]) if behind else minf(float(_cut["plate"]), FRONT_MOST - float(_cut["cloth"])), tint, behind)


## Straps that close the sides, with a buckle each.
func _side_straps(count: int) -> void:
	for side: float in [-1.0, 1.0]:
		for i in count:
			var y := -0.02 - 0.09 * i
			_shape.pad("Chest", Vector3(0.012, 0.034, 0.13), 0.004, Vector3(side * (0.168 + float(_cut["cloth"])), y, 0.0), STRAP)
			_shape.pad("Chest", Vector3(0.01, 0.024, 0.026), 0.003, Vector3(side * (0.173 + float(_cut["cloth"])), y, -0.02), STRAP.lightened(0.15))


func _pouches() -> void:
	var colour: Color = (_cut["colour"] as Color).darkened(0.12)
	# A radio and a kit on the sides, and a flat pouch high on the chest.
	_shape.pad("Chest", Vector3(0.05, 0.12, 0.06), 0.012, Vector3(-0.19, -0.05, -0.05), colour)
	_shape.pad("Chest", Vector3(0.014, 0.11, 0.014), 0.005, Vector3(-0.192, 0.05, -0.06), STRAP)
	_shape.pad("Chest", Vector3(0.055, 0.1, 0.085), 0.014, Vector3(0.19, -0.07, 0.03), colour)
	_shape.pad("Chest", Vector3(0.12, 0.05, 0.026), 0.008, Vector3(0.0, 0.055, -0.162), colour)
	_shape.pad("Chest", Vector3(0.19, 0.13, 0.05), 0.02, Vector3(0.0, -0.03, 0.172), colour)


## Heavy armour's neck, shoulder and groin guards; the heaviest has more of each.
func _guards() -> void:
	var colour: Color = _cut["colour"]
	var most := _number == 6
	var top := 0.272 if most else 0.25
	var grid: Array[PackedVector3Array] = []
	var tints: Array[PackedColorArray] = []
	var riding: Array[BodyShape.Ring] = []
	var chest := _shape.rest("Chest")
	# Up outside, over the edge and down inside. Not a sweep: that turns round where its rings do.
	for step: Vector3 in [Vector3(0.175, 0.106, 0.0), Vector3(0.2, 0.108, 0.0), Vector3(top - 0.006, 0.101, 0.0), Vector3(top, 0.096, 0.1), Vector3(top - 0.004, 0.086, 0.25), Vector3(0.21, 0.082, 0.4)]:
		var row := PackedVector3Array()
		var tint := PackedColorArray()
		for i in COLLAR_SIDES:
			var a := TAU * i / COLLAR_SIDES
			row.append(chest * Vector3(cos(a) * step.y, step.x, 0.012 + sin(a) * step.y * 0.97))
			tint.append(Color(colour.darkened(0.12 + step.z), 0.0))
		grid.append(row)
		tints.append(tint)
		riding.append(BodyShape.Ring.new("Chest", Vector3.ZERO, Vector2.ONE, colour))
	_shape.skin(grid, tints, riding, true)
	for side: String in ["L", "R"]:
		var bone := "UpperArm_" + side
		# Plates over the ball of the shoulder that end above the armband.
		_shape.ball(bone, Vector3(0.069, 0.05, 0.072), Vector3(0.0, 0.004, 0.0), colour.darkened(0.06), 18, 9)
		if most:
			_shape.ball(bone, Vector3(0.074, 0.026, 0.077), Vector3(0.0, 0.038, 0.0), colour.darkened(0.16), 18, 6)
	_shape.pad("Hips", Vector3(0.17 if most else 0.15, 0.15, 0.024), 0.011, Vector3(0.0, 0.002, -0.128), colour.darkened(0.1), Basis(Vector3.RIGHT, FLAP_TILT))
	if most:
		for side: float in [-1.0, 1.0]:
			_shape.pad("Spine", Vector3(0.026, 0.16, 0.15), 0.011, Vector3(side * 0.205, 0.14, 0.0), colour.lightened(0.05))


# --- Headgear ----------------------------------------------------------------------------

func _headgear(kind: int, lined: bool) -> void:
	match kind:
		0:
			_shell(OLIVE.lightened(0.1), 0.019, func(_a: float) -> float: return 0.142, 0.0, lined)
			_brim(OLIVE)
		1:
			_shell(OLIVE, 0.027, func(a: float) -> float: return _rim(a, 0.146, 0.098, 0.052), 0.0035, lined)
			_shape.pad("Head", Vector3(0.042, 0.036, 0.014), 0.004, Vector3(0.0, 0.176, -0.111), STRAP)
			for side: float in [-1.0, 1.0]:
				_shape.pad("Head", Vector3(0.012, 0.022, 0.085), 0.004, Vector3(side * 0.106, 0.128, 0.008), STRAP)
			_chin_strap()
		_:
			_shell(CHARCOAL, 0.036, func(a: float) -> float: return _rim(a, 0.152, 0.052, 0.028), 0.005, lined)
			for side: float in [-1.0, 1.0]:
				_shape.ball("Head", Vector3(0.02, 0.026, 0.026), Vector3(side * 0.112, 0.13, -0.022), CHARCOAL.lightened(0.12), 14, 6)
			_visor_frame()
			_chin_strap()


## How high a helmet's edge is at `angle` from the front: over the brow, over or past the ears,
## and down the back of the head.
static func _rim(angle: float, brow: float, ears: float, nape: float) -> float:
	var a := absf(angle)
	return lerpf(lerpf(brow, ears, smoothstep(0.75, 1.35, a)), nape, smoothstep(1.8, 2.5, a))


## A shell standing `thick` off the head above `edge` (a height by the angle from the front), with
## a rim `lip` thicker.
func _shell(colour: Color, thick: float, edge: Callable, lip: float, lined: bool) -> void:
	var grid: Array[PackedVector3Array] = []
	var tints: Array[PackedColorArray] = []
	var riding: Array[BodyShape.Ring] = []
	var rest := _shape.rest("Head")
	const ROWS := 26
	for k in ROWS + 1:
		var row := PackedVector3Array()
		var tint := PackedColorArray()
		var t := float(k) / ROWS
		for i in BodyParts.HEAD_SIDES:
			var a := TAU * i / BodyParts.HEAD_SIDES - PI
			var from := float(edge.call(a))
			# The first row turns in under the rim.
			var y := lerpf(from, BodyParts.ROWS[-1], pow(maxf(t - 1.0 / ROWS, 0.0) / (1.0 - 1.0 / ROWS), 0.9))
			var at := _smooth(a, y)
			var out := Vector3(at.x, (at.y - 0.09) * 0.9 if y > 0.15 else 0.0, at.z).normalized()
			var off := 0.012 if k == 0 else thick + lip * smoothstep(0.014, 0.008, y - from)
			row.append(rest * (at + out * off))
			tint.append(Color(colour.darkened(0.3 if k <= 1 or y - from < 0.011 else 0.0), 0.0))
		grid.append(row)
		tints.append(tint)
		riding.append(BodyShape.Ring.new("Head", Vector3.ZERO, Vector2.ONE, colour))
	_shape.skin(grid, tints, riding, true)
	_shape.lid(grid[-1], rest.basis.y, riding[-1])
	if lined:
		for row in tints:
			for i in row.size():
				row[i] = Color(row[i].darkened(0.4), 0.0)
		_shape.skin(grid, tints, riding, false)
		_shape.lid(grid[-1], -rest.basis.y, riding[-1])


## The head without a face at `angle` and height `y`.
func _smooth(angle: float, y: float) -> Vector3:
	var side := _parts.surface(PI / 2.0, y).x
	var front := _parts.surface(0.0, maxf(y, 0.145)).z
	var back := _parts.surface(PI, y).z
	return Vector3(sin(angle) * side, y, cos(angle) * (front if cos(angle) > 0.0 else -back))


func _brim(colour: Color) -> void:
	var rings: Array[BodyShape.Ring] = []
	for step: Array in [[-0.085, 0.062, 0.152], [-0.115, 0.066, 0.151], [-0.145, 0.055, 0.146], [-0.162, 0.034, 0.142]]:
		rings.append(BodyShape.Ring.new("Head", Vector3(0.0, step[2], step[0]), Vector2(step[1], 0.0035), colour.darkened(0.1)))
	_shape.sweep(rings, 16, Vector3.RIGHT)


func _chin_strap() -> void:
	for side: float in [-1.0, 1.0]:
		var points := PackedVector3Array()
		for step: Vector2 in [Vector2(1.45, 0.11), Vector2(1.35, 0.075), Vector2(1.2, 0.045), Vector2(1.0, 0.02), Vector2(0.75, 0.005)]:
			var on_jaw := _parts.surface(side * step.x, step.y)
			points.append(on_jaw + Vector3(on_jaw.x, 0.0, on_jaw.z).normalized() * 0.002)
		points.append(Vector3(0.0, points[-1].y - 0.008, points[-1].z - 0.006))
		_shape.strand("Head", points, [Vector2(0.007, 0.0025)], STRAP, Vector3.BACK, 6, 4.0)


## A point on the visor, `side` from -1 to 1 across it.
static func _on_visor(side: float, y: float) -> Vector3:
	var a := side * 1.45
	return Vector3(sin(a) * 0.121, y, -cos(a) * 0.139 - 0.004)


## The dark strips the visor is held by, along its top and bottom.
func _visor_frame() -> void:
	for y: float in [VISOR_FROM, VISOR_TO]:
		var points := PackedVector3Array()
		for i in 13:
			points.append(_on_visor(lerpf(-1.0, 1.0, i / 12.0), y))
		_shape.strand("Head", points, [Vector2(0.004, 0.007) if y == VISOR_TO else Vector2(0.0025, 0.0035)], STRAP, Vector3.UP, 6, 4.0)


## A curved pane before the face, hung from the brow of the heavy helmet.
func _visor() -> void:
	const COLUMNS := 18
	var rest := _shape.rest("Head")
	var grid: Array[PackedVector3Array] = []
	var tints: Array[PackedColorArray] = []
	var riding: Array[BodyShape.Ring] = []
	for y: float in [VISOR_FROM, 0.06, 0.09, 0.12, 0.15, VISOR_TO]:
		var row := PackedVector3Array()
		var tint := PackedColorArray()
		for i in COLUMNS + 1:
			row.append(rest * _on_visor(lerpf(-1.0, 1.0, float(i) / COLUMNS), y))
			tint.append(Color(Color.WHITE, 1.0))
		grid.append(row)
		tints.append(tint)
		riding.append(BodyShape.Ring.new("Head", Vector3.ZERO, Vector2.ONE, Color.WHITE))
	_shape.sheet(grid, tints, riding)
