extends Node3D
## Capture setup (#709): finds what pops. The camera goes along a road in small, even steps;
## a part of the picture that changes far more in one frame than in the ones round it has
## something in it that switched at once. Prints how much each such frame stands out and where,
## and saves the worst with the one before it, beside `--out`. `--path=road` (the highway toward the city, the default) or `--path=street`.
## It ends itself: `--frames 100000 -- --path=street`.

const WORLD := "res://modules/world/scenes/world.tscn"
const CITY := "res://modules/city/city_module.gd"
const STEP := 0.1
const STEPS := 900
const SETTLE_FRAMES := 240
## Half as many frames as each one is measured against, and how many times their middle it takes.
const AROUND := 8
const STANDS_OUT := 4.0
## Changes smaller than this (mean squared, of 255) nobody sees.
const SEEN := 25.0
const SMALL := Vector2i(480, 270)
const BLOCK := 30
## From this row down it is the ground at your feet, which rushes by.
const FEET := 180
const WORST := 6
const SHIFTS: Array[Vector2i] = [Vector2i.ZERO, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN, Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]

var _camera := Camera3D.new()
## Per step, how much each block of the picture changed.
var _changes: Array[PackedFloat32Array] = []
var _shots: Array[Image] = []


func _ready() -> void:
	var world := await VoxelWorld.add_and_wait(self, WORLD)
	var voxels := world.get_node("Terrain") as VoxelWorld
	print("pops: world after %d ms" % Time.get_ticks_msec())
	var scatter := world.get_node("Scenery") as SceneryScatter
	var city: Node = (load(CITY) as GDScript).new()
	add_child(city)
	city.call(&"_on_world_ready", {})
	var site := city.get(&"site") as CitySite
	site.build_all()
	print("pops: city after %d ms" % Time.get_ticks_msec())
	var from := site.global_transform * Vector3(0.0, 0.0, -float(site.config["size"]) / 2.0 - 150.0)
	var to := site.global_transform * Vector3(0.0, 0.0, -float(site.config["size"]) / 2.0)
	if OS.get_cmdline_user_args().has("--path=street"):
		var street: Rect2 = (site.plan["streets"] as Array)[2]
		from = site.global_transform * Vector3(street.get_center().x, 0.0, street.position.y + 6.0)
		to = site.global_transform * Vector3(street.get_center().x, 0.0, street.end.y - 6.0)
	add_child(_camera)
	_camera.fov = 75.0
	_camera.far = 1200.0
	_camera.current = true
	_camera.add_child(voxels.make_viewer())
	var ahead := (to - from).normalized()
	_stand(voxels, from, ahead)
	scatter.update_around([_camera.global_position], INF)
	print("pops: scenery after %d ms" % Time.get_ticks_msec())
	voxels.update_around([_camera.global_position], INF)
	print("pops: ground after %d ms" % Time.get_ticks_msec())
	for i in SETTLE_FRAMES:
		await get_tree().process_frame
	print("pops: settled after %d ms" % Time.get_ticks_msec())
	var before: Image = null
	for i in STEPS:
		_stand(voxels, from + ahead * STEP * i, ahead)
		await RenderingServer.frame_post_draw
		var shot := get_viewport().get_texture().get_image()
		shot.convert(Image.FORMAT_RGB8)
		shot.resize(SMALL.x, SMALL.y, Image.INTERPOLATE_BILINEAR)
		if before != null:
			_changes.append(_change(before, shot))
		_shots.append(shot)
		before = shot
	_report()
	get_tree().quit(0)


func _stand(voxels: VoxelWorld, at: Vector3, ahead: Vector3) -> void:
	_camera.global_position = Vector3(at.x, voxels.surface_height(at.x, at.z) + 1.7, at.z)
	_camera.look_at(_camera.global_position + Vector3(ahead.x, 0.0, ahead.z))


func _change(before: Image, after: Image) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for y in range(0, FEET, BLOCK):
		for x in range(0, SMALL.x, BLOCK):
			var now := after.get_region(Rect2i(x, y, BLOCK, BLOCK))
			# Edges that moved on by a pixel are motion, not something new.
			var least := INF
			for shift in SHIFTS:
				var from := (Vector2i(x, y) + shift).clamp(Vector2i.ZERO, SMALL - Vector2i(BLOCK, BLOCK))
				least = minf(least, float(now.compute_image_metrics(before.get_region(Rect2i(from, Vector2i(BLOCK, BLOCK))), false)["mean_squared"]))
			out.append(least)
	return out


func _report() -> void:
	var out: Array[Dictionary] = []
	for i in _changes.size():
		var most := {"step": i + 1, "times": 0.0, "block": Vector2i.ZERO}
		for b in _changes[i].size():
			if _changes[i][b] < SEEN:
				continue
			var near: Array[float] = []
			for k in range(maxi(i - AROUND, 0), mini(i + AROUND + 1, _changes.size())):
				near.append(_changes[k][b])
			near.sort()
			var times := _changes[i][b] / maxf(near[near.size() / 2], SEEN / STANDS_OUT)
			if times > float(most["times"]):
				most["times"] = times
				most["block"] = Vector2i(b % (SMALL.x / BLOCK), b / (SMALL.x / BLOCK))
		if float(most["times"]) > STANDS_OUT:
			out.append(most)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["times"] > b["times"])
	print("pops: %d of %d steps stand out" % [out.size(), _changes.size()])
	var args := OS.get_cmdline_user_args()
	var base := args[args.find("--out") + 1].trim_suffix(".png")
	for i in out.size():
		var step: int = out[i]["step"]
		print("  at %.1f m: %.1f times its neighbours, block %s" % [step * STEP, out[i]["times"], out[i]["block"]])
		if i < WORST:
			var pair := Image.create(SMALL.x, SMALL.y * 2, false, Image.FORMAT_RGB8)
			pair.blit_rect(_shots[step - 1], Rect2i(Vector2i.ZERO, SMALL), Vector2i.ZERO)
			pair.blit_rect(_shots[step], Rect2i(Vector2i.ZERO, SMALL), Vector2i(0, SMALL.y))
			pair.save_png("%s-%d.png" % [base, i])
	_shots[-1].save_png(base + ".png")
