class_name SandBags
extends RefCounted
## Filled bags lying in courses: where each one lies, and the curved mesh of them all. A bag of
## cubes has corners, and a stack of those looks like cut stone.

const BAG := Vector3(0.48, 0.15, 0.27)
## Close to one another: bags in many browns read as a stack of firewood.
const BURLAP: Array[Color] = [Color(0.56, 0.49, 0.34), Color(0.53, 0.465, 0.33), Color(0.59, 0.515, 0.365), Color(0.52, 0.47, 0.35)]
const COURSES := 7
## Points round a bag and steps along it.
const ROUND := 8
const STEPS := 6
## Two bags on one another press flat, so each is drawn this much taller than its course.
const PRESSED := 1.16
const TIE := 0.05


## Courses along `path`, each half a bag on from the one under it. `keep` ((course, middle) ->
## bool) leaves bags out. Each is {middle, along, long (in whole bags), seed}.
static func courses(path: Curve3D, count: int, shift: float, keep: Callable, rng: RandomNumberGenerator) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var length := path.get_baked_length()
	for course in count:
		var at := 0.0
		var first := 0.55 if fposmod(course + shift * 2.0, 2.0) >= 1.0 else 1.0
		while at < length - BAG.x * 0.3:
			var long := minf(first, (length - at) / BAG.x)
			var here := at + BAG.x * long / 2.0
			at += BAG.x * long
			first = 1.0
			var middle := path.sample_baked(here)
			var along := (path.sample_baked(minf(here + 0.1, length)) - path.sample_baked(maxf(here - 0.1, 0.0))).normalized()
			var turned := rng.randf_range(-0.07, 0.07)
			var out_by := rng.randf_range(-0.022, 0.022)
			var seed := rng.randi()
			if not bool(keep.call(course, middle)):
				continue
			var across := Vector3(along.z, 0.0, -along.x)
			out.append({"middle": middle + across * out_by + Vector3.UP * BAG.y * (course + 0.5), "along": along.rotated(Vector3.UP, turned), "long": long, "seed": seed})
	return out


static func straight(from: Vector3, to: Vector3) -> Curve3D:
	var path := Curve3D.new()
	path.add_point(from)
	path.add_point(to)
	return path


static func mesh(bags: Array[Dictionary]) -> PanelMesh:
	var m := PanelMesh.new()
	for bag in bags:
		_bag(m, bag)
	return m


## The same as voxels, for what is not drawn as a mesh.
static func fill(m: VoxelModel, bags: Array[Dictionary]) -> void:
	for bag in bags:
		var along: Vector3 = bag["along"]
		var across := Vector3(along.z, 0.0, -along.x)
		var reach := along * (BAG.x * float(bag["long"]) - BAG.y) / 2.0
		var middle: Vector3 = bag["middle"]
		var colour := BURLAP[int(bag["seed"]) % BURLAP.size()]
		for side: float in [-0.5, 0.0, 0.5]:
			var by := across * side * (BAG.z - BAG.y)
			m.fill_capsule(middle + by - reach, middle + by + reach, BAG.y * 0.52, BAG.y * 0.52, colour, 0.05, int(bag["seed"]) % 97)


## Flat where bags press on it, round at its sides, narrowing to a sewn end and a tied one.
static func _bag(m: PanelMesh, bag: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(bag["seed"])
	var along: Vector3 = bag["along"]
	if rng.randf() < 0.5:
		along = -along
	var half := Vector3(BAG.x * float(bag["long"]) * 0.5, BAG.y * 0.5 * PRESSED, BAG.z * 0.5) * Vector3(1.0, 1.0, rng.randf_range(0.95, 1.08))
	var frame := Transform3D(Basis(along, Vector3.UP, along.cross(Vector3.UP)), bag["middle"])
	m.use(PanelMesh.FABRIC, BURLAP[int(bag["seed"]) % BURLAP.size()] * rng.randf_range(0.94, 1.05))
	var bulge := rng.randf_range(-0.15, 0.15)
	var wave := rng.randf() * TAU
	var on := func(u: float, t: float) -> Vector3:
		var full := pow(maxf(1.0 - pow(absf(t), 4.6), 0.0), 0.45)
		var c := cos(u)
		var s := sin(u)
		# A squarish oval: flat above and below.
		var side := signf(c) * pow(absf(c), 0.75)
		var up := signf(s) * pow(absf(s), 0.62)
		var crease := 1.0 + 0.035 * sin(t * 9.0 + u * 2.0 + wave)
		return Vector3(t * half.x, up * half.y * (0.25 + 0.75 * full) * full, side * half.z * (0.45 + 0.55 * full) * full * (1.0 + bulge * t) * crease)
	var rows: Array[PackedInt32Array] = []
	for i in STEPS + 1:
		# Closer together toward the ends, where it curves.
		var t := sin((float(i) / STEPS * 2.0 - 1.0) * PI / 2.0) * 0.995
		var row := PackedInt32Array()
		for k in ROUND:
			var u := TAU * k / ROUND
			var at: Vector3 = on.call(u, t)
			var round := (on.call(u + 0.05, t) as Vector3) - (on.call(u - 0.05, t) as Vector3)
			var on_by := (on.call(u, minf(t + 0.03, 0.999)) as Vector3) - (on.call(u, maxf(t - 0.03, -0.999)) as Vector3)
			var normal := on_by.cross(round)
			if normal.dot(at * Vector3(0.3, 1.0, 1.0)) < 0.0:
				normal = -normal
			row.append(m.add(frame * at, frame.basis * normal.normalized(), 0.0))
		rows.append(row)
	for i in STEPS:
		for k in ROUND:
			var j := (k + 1) % ROUND
			m.quad(rows[i][k], rows[i][j], rows[i + 1][j], rows[i + 1][k])
	# The neck, bunched up past the string that ties it.
	if float(bag["long"]) > 0.9:
		var end := frame * Vector3(half.x * 0.97, -half.y * 0.1, 0.0)
		m.tube(PackedVector3Array([end - along * 0.02, end + along * TIE + Vector3.DOWN * 0.015]), 0.024, 5)
