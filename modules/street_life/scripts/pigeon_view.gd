class_name PigeonView
extends Node3D
## Client: every flock's birds. Sitting, they walk a step or two, peck and look about; sent up,
## they climb steeply, circle over the roofs and come down on the next perch, each a little
## after the last. All birds are in two multimeshes (wings folded, wings out).

const VOXEL := 0.03
const POSES := 2
const STILL := 0
const FLYING := 1
## The last bird leaves this long after the first, as a share of the flight.
const STRUNG_OUT := 0.12
## Sitting birds move this often: pigeons are jerky.
const SITTING_STEP := 0.09
const STEP_LONG := 0.05
const PECK := 0.95
## Share of the flight spent climbing, and spent coming down.
const CLIMB := 0.22
const CIRCLE := 8.0
const TURNS := 1.4
const ROOF_SPACING := 0.34

## street_life.json's `flocks`.
var config: Dictionary = {}

## Flock number -> {from, to, birds: [{...}], t (seconds since it went up, or -1)}.
var _flocks: Dictionary[int, Dictionary] = {}
var _poses: Array[MultiMeshInstance3D] = []
var _tick := 0.0


func _ready() -> void:
	for pose in POSES:
		var mesh := VoxGenerator.to_mesh(VoxTownLife.new().build({"kind": VoxTownLife.PIGEON, "pose": pose, "voxel": VOXEL}))
		var many := MultiMesh.new()
		many.transform_format = MultiMesh.TRANSFORM_3D
		many.use_custom_data = pose == FLYING
		many.mesh = mesh
		var view := MultiMeshInstance3D.new()
		view.name = "Flying" if pose == FLYING else "Sitting"
		view.multimesh = many
		view.top_level = true
		if pose == FLYING:
			var beating := ShaderMaterial.new()
			beating.shader = load("res://modules/street_life/shaders/pigeon.gdshader")
			view.material_override = beating
			view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(view)
		_poses.append(view)


## Puts flock `p` ({flock, to, birds, seed}) down on its perch.
func settle(p: Dictionary) -> void:
	_flocks[int(p["flock"])] = {"from": p["to"], "to": p["to"], "birds": _birds(p), "t": -1.0}


## Flock `p` ({flock, from, to, over, birds, seed}) goes up from where it sits.
func fly(p: Dictionary) -> void:
	var id := int(p["flock"])
	var old: Array = (_flocks[id]["birds"] as Array) if _flocks.has(id) else []
	var birds := _birds(p)
	for i in birds.size():
		birds[i]["start"] = old[i]["at"] if i < old.size() else (p["from"]["from"] as Vector3)
		birds[i]["at"] = birds[i]["start"]
	_flocks[id] = {"from": p["from"], "to": p["to"], "over": float(p["over"]), "birds": birds, "t": 0.0}


## Every flock here: [{flock, to, birds, in_air}].
func known() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in _flocks:
		var flock := _flocks[id]
		out.append({"flock": id, "to": flock["to"]["from"], "birds": (flock["birds"] as Array).size(), "in_air": float(flock["t"]) >= 0.0})
	return out


## How many birds are drawn sitting and flying now (tests).
func shown() -> Vector2i:
	return Vector2i(_poses[STILL].multimesh.visible_instance_count, _poses[FLYING].multimesh.visible_instance_count)


## Where bird `i` of flock `id` is (tests).
func bird_at(id: int, i: int) -> Vector3:
	return _flocks[id]["birds"][i]["at"]


func _birds(p: Dictionary) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(p["seed"]), int(p["flock"])])
	var perch: Dictionary = p["to"]
	var from: Vector3 = perch["from"]
	var along: Vector3 = (perch["to"] as Vector3) - from
	var out: Array[Dictionary] = []
	var count := int(p["birds"])
	var first := rng.randf_range(0.1, 0.5) * maxf(0.0, along.length() - count * ROOF_SPACING * 1.5)
	var on := 0.0
	for i in count:
		var spot := from
		var yaw := rng.randf() * TAU
		if along != Vector3.ZERO:
			spot += along.normalized() * minf(first + on, along.length())
			# Two or three together, then a gap.
			on += ROOF_SPACING * (rng.randf_range(0.6, 0.9) if rng.randf() < 0.6 else rng.randf_range(1.6, 3.4))
			yaw = atan2(along.z, -along.x) + (0.0 if rng.randf() < 0.6 else PI) + rng.randf_range(-0.8, 0.8)
		else:
			spot += Vector3.RIGHT.rotated(Vector3.UP, rng.randf() * TAU) * float(perch["reach"]) * sqrt(rng.randf())
		out.append({
			"at": spot, "home": spot, "start": spot, "yaw": yaw, "ground": along == Vector3.ZERO, "wait": rng.randf() * 2.0, "act": 0, "phase": rng.randf(),
			"late": rng.randf() * STRUNG_OUT, "off": Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.6, 0.6), rng.randf_range(-1, 1)) * 1.6, "size": rng.randf_range(0.92, 1.1), "pitch": 0.0,
		})
	return out


func _process(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or _flocks.is_empty():
		return
	var prof := Prof.start()
	_tick += delta
	var step := _tick >= SITTING_STEP
	if step:
		_tick = 0.0
	var sitting: Array[Transform3D] = []
	var flying: Array[Transform3D] = []
	var beats: Array[Color] = []
	var lasts := float(config["flight_seconds"])
	for id in _flocks:
		var flock := _flocks[id]
		var in_air := float(flock["t"]) >= 0.0
		if in_air:
			flock["t"] = float(flock["t"]) + delta
			if float(flock["t"]) >= lasts:
				flock["t"] = -1.0
				in_air = false
				for bird: Dictionary in flock["birds"]:
					bird["at"] = bird["home"]
		if minf(_far(flock["from"], camera), _far(flock["to"], camera)) > float(config["distance"]):
			continue
		for bird: Dictionary in flock["birds"]:
			if in_air:
				var t := clampf((float(flock["t"]) / lasts - float(bird["late"])) / (1.0 - STRUNG_OUT), 0.0, 1.0)
				if t > 0.0 and t < 1.0:
					var now := _in_the_air(flock, bird, t)
					var next := _in_the_air(flock, bird, minf(t + 0.01, 1.0))
					bird["at"] = now
					flying.append(_facing(now, next - now, bird))
					beats.append(Color(float(bird["phase"]), 1.0 if t < CLIMB * 1.4 or t > 0.86 else 0.55, 0.0))
					continue
				bird["at"] = bird["start"] if t <= 0.0 else bird["home"]
			elif step:
				_sit(bird)
			sitting.append(Transform3D(Basis(Vector3.UP, bird["yaw"]) * Basis(Vector3.RIGHT, bird["pitch"]) * float(bird["size"]), bird["at"]))
	_fill(_poses[STILL].multimesh, sitting)
	_fill(_poses[FLYING].multimesh, flying)
	for i in beats.size():
		_poses[FLYING].multimesh.set_instance_custom_data(i, beats[i])
	Prof.stop(&"street_life/pigeons:frame", prof)


func _far(perch: Dictionary, camera: Camera3D) -> float:
	return Flocks.distance_to(perch, camera.global_position)


## Steep up from the start, round once and a bit over the roofs, and down on its own spot.
func _in_the_air(flock: Dictionary, bird: Dictionary, t: float) -> Vector3:
	var from: Vector3 = bird["start"]
	var to: Vector3 = bird["home"]
	var top := maxf(from.y, to.y) + float(flock["over"])
	# Up before it goes anywhere and there before it comes down, so it clears the houses beside it.
	var across := smoothstep(0.12, 0.8, t)
	var up := sin(minf(t / CLIMB, 1.0) * PI / 2.0)
	var down := 1.0 - smoothstep(1.0 - CLIMB * 1.4, 1.0, t)
	var out := pow(sin(t * PI), 2.0)
	var turn := float(bird["phase"]) * 0.5 + t * TAU * TURNS + float((flock["from"]["from"] as Vector3).x)
	var place := from.lerp(to, across) + Vector3(cos(turn), 0.0, sin(turn)) * CIRCLE * out + (bird["off"] as Vector3) * out
	place.y = lerpf(from.y, top, up) if t < 0.5 else lerpf(to.y, top, down)
	place.y += (bird["off"] as Vector3).y * out
	return place


func _facing(at: Vector3, going: Vector3, bird: Dictionary) -> Transform3D:
	# The model looks along +Z.
	var look := Vector3(going.x, clampf(going.y, -going.length() * 0.6, going.length() * 0.6), going.z)
	if look.length() < 0.0001 or absf(look.normalized().dot(Vector3.UP)) > 0.99:
		look = Vector3.BACK
	return Transform3D(Basis.looking_at(-look.normalized()) * float(bird["size"]), at)


## A sitting bird's next small move.
func _sit(bird: Dictionary) -> void:
	bird["wait"] = float(bird["wait"]) - SITTING_STEP
	match int(bird["act"]):
		1:
			var next: Vector3 = (bird["at"] as Vector3) + Vector3(sin(bird["yaw"]), 0.0, cos(bird["yaw"])) * STEP_LONG
			if next.distance_to(bird["home"]) < 1.1:
				bird["at"] = next
			else:
				bird["yaw"] = float(bird["yaw"]) + 2.4
		2:
			bird["pitch"] = 0.0 if float(bird["pitch"]) > 0.0 else PECK
	if float(bird["wait"]) > 0.0:
		return
	bird["pitch"] = 0.0
	bird["act"] = randi() % 3 if bird["ground"] else 0
	bird["wait"] = randf_range(0.4, 1.6)
	if bird["ground"]:
		bird["yaw"] = float(bird["yaw"]) + randf_range(-0.9, 0.9)


func _fill(many: MultiMesh, places: Array[Transform3D]) -> void:
	if many.instance_count < places.size():
		many.instance_count = places.size() + 32
	many.visible_instance_count = places.size()
	for i in places.size():
		many.set_instance_transform(i, places[i])
