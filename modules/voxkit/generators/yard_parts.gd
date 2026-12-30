class_name YardParts
extends RefCounted
## The yard props (VoxYardProp) that are cloth or wire: drawn as cut sheets and bent tubes,
## since canvas made of cubes looks like planks and a wire is thinner than a voxel.

const ROPE := Color(0.62, 0.57, 0.43)
const POLE := Color(0.42, 0.33, 0.22)
const PEG := Color(0.16, 0.16, 0.16)
const THICK := 0.012
## How far the canvas hangs in between its poles, metres.
const SAG := 0.07
## Half the way in at its foot, and how high it is in a tent with walls.
const WAY_IN := 0.72
const WAY_IN_HIGH := 2.05
## How far the roof reaches past the walls.
const EAVE := 0.14

const TURNS_A_METRE := 4.4
const TURN_POINTS := 12
const COIL := 0.28
const STRAND := 0.008
const BARB := 0.035

var _m := PanelMesh.new()
var _cloth: Color
## The tent's half width and half length, how high its walls are (0: none) and its ridge.
var _half: Vector2
var _wall: float
var _ridge: float


## What cloth, wire and bags are drawn with, muddy up to `mud` metres; for `PartedModel.of`.
static func surface(seed: int, mud: float) -> Array[Material]:
	var out := ShaderMaterial.new()
	out.shader = load(VoxParkedCar.SURFACE_SHADER)
	out.set_shader_parameter("wear", 0.3)
	out.set_shader_parameter("seed", fmod(float(seed), 97.0))
	out.set_shader_parameter("mud_top", mud)
	return [out]


## One part with everything in it, as `PartedModel.of` wants its parts.
static func whole(solid: PanelMesh, material: Material) -> Array[Dictionary]:
	return [{"name": &"Prop", "at": Transform3D.IDENTITY, "mesh": PartedModel.mesh_from(solid, null, Vector3.ZERO, material, null)}]


## Canvas over a ridge on walls `wall` high, or down to the ground, open at -Z.
static func tent(half: Vector2, wall: float, ridge: float, cloth: Color) -> PanelMesh:
	var maker := YardParts.new()
	maker._half = half
	maker._wall = wall
	maker._ridge = ridge
	maker._cloth = cloth
	maker._tent()
	return maker._m


## Loops one after another along X, `long` metres, on brackets that lean out over -Z.
static func wire(long: float, steel: Color, seed: int) -> PanelMesh:
	var maker := YardParts.new()
	maker._wire(long, steel, seed)
	return maker._m


## A point of the roof: `q` is how far down from the ridge (one side below 0) and z.
func _over(q: Vector2) -> Vector3:
	var slope := Vector2(_half.x, _ridge - _wall).length()
	var down := absf(q.x) / slope
	var between := absf(sin(q.y / _half.y * PI))
	var hang := SAG * between * (0.35 + 0.65 * sin(clampf(down, 0.0, 1.0) * PI))
	var crease := 0.008 * sin(q.y * 9.0 + q.x * 2.0) * sin(clampf(down, 0.0, 1.0) * PI)
	return Vector3(signf(q.x) * down * _half.x, maxf(lerpf(_ridge, _wall, down) - hang + crease, 0.01), q.y)


func _tent() -> void:
	var slope := Vector2(_half.x, _ridge - _wall).length()
	var foot := slope + (EAVE if _wall > 0.0 else 0.0)
	var along: Array[float] = []
	for i in range(1, 24):
		along.append(lerpf(-_half.y, _half.y, i / 24.0))
	var across: Array[float] = [0.0]
	for i in range(1, 7):
		across.append_array([slope * i / 7.0, -slope * i / 7.0])
	var cuts := PanelMesh.rows(along)
	cuts.append_array(PanelMesh.columns(across))
	_m.use(PanelMesh.FABRIC, _cloth)
	var ends := _half.y + 0.06
	_m.panel(PanelMesh.rectangle(Vector2(-foot, -ends), Vector2(foot, ends), 0.03, 2), [], cuts, _over, Vector3.UP, 0.005, THICK, 0.01)
	if _wall > 0.0:
		for side: float in [-1.0, 1.0]:
			_side(side, along)
	_end(1.0, [Vector2(-_half.x, 0.0), Vector2(_half.x, 0.0)])
	var top := Vector2(WAY_IN * 0.92, WAY_IN_HIGH) if _wall > 0.0 else Vector2(0.03, _ridge * 0.86)
	var low := WAY_IN if _wall > 0.0 else _half.x * 0.6
	_end(-1.0, [Vector2(-_half.x, 0.0), Vector2(-low, 0.0), Vector2(-top.x, top.y), top, Vector2(low, 0.0), Vector2(_half.x, 0.0)])
	_seams(foot)
	# The flaps, rolled back and tied beside the way in.
	for side: float in [-1.0, 1.0]:
		var foot_at := Vector3(side * (low + 0.05), 0.04, -_half.y - 0.05)
		var head := Vector3(side * (top.x + 0.05), top.y * 0.97, -_half.y - 0.05)
		_m.use(PanelMesh.FABRIC, _cloth.lightened(0.07))
		_m.tube(PackedVector3Array([foot_at, foot_at.lerp(head, 0.5) + Vector3(side * 0.02, 0.0, -0.01), head]), 0.06, 10)
		_m.use(PanelMesh.FABRIC, ROPE)
		for t: float in [0.3, 0.7]:
			_m.box(foot_at.lerp(head, t) + Vector3(side * 0.01, 0.0, 0.0), Vector3(0.14, 0.03, 0.14), 0.012)
	_m.use(PanelMesh.WOOD, POLE)
	for end: float in [-1.0, 1.0]:
		# In a tent one can walk into, the pole by the way in stops over it.
		var from := WAY_IN_HIGH if _wall > 0.0 and end < 0.0 else 0.0
		_m.tube(PackedVector3Array([Vector3(0.0, from, end * (_half.y - 0.03)), Vector3(0.0, _ridge + 0.11, end * (_half.y - 0.03))]), 0.028, 8)
	_ropes()


## A wall hanging from the eave, in folds that open toward its foot.
func _side(side: float, along: Array[float]) -> void:
	var face := func(q: Vector2) -> Vector3:
		return Vector3(side * (_half.x - 0.02 + 0.035 * sin(q.x * 6.3) * (1.0 - 0.8 * q.y / _wall)), q.y, q.x)
	var folds := along.duplicate()
	for i in along.size() - 1:
		folds.append((along[i] + along[i + 1]) / 2.0)
	_m.use(PanelMesh.FABRIC, _cloth.darkened(0.1))
	_m.panel(PanelMesh.rectangle(Vector2(-_half.y, 0.0), Vector2(_half.y, _wall), 0.01, 1), [], PanelMesh.columns(folds), face, Vector3(side, 0.0, 0.0), 0.004, THICK, 0.01)


## The cloth across one end, under the roof; `foot` is its lower edge from one side to the other.
func _end(end: float, foot: Array[Vector2]) -> void:
	var outline := PackedVector2Array(foot)
	if _wall > 0.0:
		outline.append_array([Vector2(_half.x, _wall), Vector2(0.0, _ridge - 0.01), Vector2(-_half.x, _wall)])
	else:
		outline.append(Vector2(0.0, _ridge - 0.01))
	var folds: Array[float] = []
	for i in range(1, 16):
		folds.append(lerpf(-_half.x, _half.x, i / 16.0))
	var face := func(q: Vector2) -> Vector3:
		return Vector3(q.x, q.y, end * (_half.y - 0.01 + 0.025 * sin(q.x * 8.0) * (1.0 - q.y / _ridge)))
	_m.use(PanelMesh.FABRIC, _cloth.darkened(0.07))
	_m.panel(outline, [], PanelMesh.columns(folds), face, Vector3(0.0, 0.0, end), 0.004, THICK, 0.01)


## Sewn bands over the roof where its poles are, and along the ridge.
func _seams(foot: float) -> void:
	_m.use(PanelMesh.FABRIC, _cloth.darkened(0.25))
	for z: float in [-_half.y, 0.0, _half.y]:
		var band := PackedVector3Array()
		for i in 25:
			band.append(_over(Vector2(lerpf(-foot + 0.02, foot - 0.02, i / 24.0), z)))
		_m.tube(band, 0.012, 5)
	var ridge := PackedVector3Array()
	for i in 17:
		ridge.append(_over(Vector2(0.0, lerpf(-_half.y, _half.y, i / 16.0))))
	_m.tube(ridge, 0.014, 5)


func _ropes() -> void:
	for side: float in [-1.0, 1.0]:
		for z: float in [-_half.y + 0.1, 0.0, _half.y - 0.1]:
			var peg := Vector3(side * (_half.x + (0.55 if _wall > 0.0 else 0.12)), 0.05, z)
			if _wall > 0.0:
				_m.use(PanelMesh.FABRIC, ROPE)
				_m.tube(PackedVector3Array([Vector3(side * (_half.x + EAVE * 0.8), _wall - 0.09, z), peg]), 0.008, 5)
			_m.use(PanelMesh.STEEL, PEG)
			_m.tube(PackedVector3Array([peg + Vector3(-side * 0.03, -0.08, 0.0), peg + Vector3(side * 0.02, 0.05, 0.0)]), 0.012, 6)


func _wire(long: float, steel: Color, seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	_m.use(PanelMesh.STEEL, steel.darkened(0.35))
	var brackets := maxi(ceili(long / 2.0), 1)
	for i in brackets:
		var x := ((i + 0.5) / brackets - 0.5) * long
		_m.tube(PackedVector3Array([Vector3(x, 0.0, 0.0), Vector3(x, 0.32, -0.04), Vector3(x, 0.66, -0.3)]), 0.018, 6)
	_m.use(PanelMesh.STEEL, steel)
	var strand := PackedVector3Array()
	var count := roundi(TURNS_A_METRE * long) * TURN_POINTS
	var wild := rng.randf() * TAU
	for i in count + 1:
		var a := TAU * i / TURN_POINTS
		var out := COIL * (1.0 + 0.07 * sin(a * 0.37 + wild))
		strand.append(Vector3(-long / 2.0 + long * i / count + 0.03 * sin(a * 0.5 + wild), COIL + 0.05 + sin(a) * out, cos(a) * out - 0.02))
	_m.tube(strand, STRAND, 4)
	for i in range(1, count, 3):
		var along := (strand[i + 1] - strand[i - 1]).normalized()
		var across := along.cross(Vector3(1.0, rng.randf(), rng.randf())).normalized() * BARB
		_m.tube(PackedVector3Array([strand[i] - across, strand[i] + across]), STRAND * 0.7, 3)
