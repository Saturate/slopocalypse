extends Node3D
## Capture setup: a tall meadow from a little above. A car's shape drives through it, then a
## person's walks across, then a blast goes off. Boxes stand in for both.
##   node tools/capture.ts --setup res://modules/world/capture/grass_press.gd
##     --out screenshots/grass-press.png --frames 540 --sheet 9

const WORLD := "res://modules/world/scenes/world.tscn"
const CAR_SPEED := 9.0
const WALK_SPEED := 3.0

var _camera := Camera3D.new()
var _terrain: VoxelWorld
var _scenery: SceneryScatter
var _mid := Vector3.ZERO
var _t := 0.0
var _car: MeshInstance3D
var _person: MeshInstance3D
var _blasted := false


func _ready() -> void:
	var world := await VoxelWorld.add_and_wait(self, WORLD)
	_terrain = world.get_node("Terrain")
	_scenery = world.get_node("Scenery")
	_mid = _tall_spot((_scenery.get_node("Grass") as GrassField).maps)
	_car = _box(Vector3(1.8, 1.0, 4.2), &"vehicles", Color(0.6, 0.15, 0.1))
	_person = _box(Vector3(0.5, 1.7, 0.4), &"players", Color(0.2, 0.25, 0.3))
	_camera.fov = 65.0
	_camera.far = 900.0
	add_child(_camera)
	_camera.current = true
	_camera.add_child(_terrain.make_viewer())
	_camera.global_position = _mid + Vector3(9.0, 6.0, 9.0)
	_camera.look_at(_mid)
	_scenery.update_around([_mid], INF)
	_terrain.update_around([_mid], INF)


func _tall_spot(maps: GrassMap) -> Vector3:
	var home := _terrain.home
	for ring in range(3, 60):
		for k in 24:
			var at := home + Vector3.FORWARD.rotated(Vector3.UP, TAU * k / 24.0) * ring * 12.0
			var land := _terrain.heights
			if land.near_road(at.x, at.z, 14.0) or land.in_water(at.x, at.z) or land.biomes().forest(at.x, at.z) > 0.2:
				continue
			var least := INF
			for side: Vector2 in [Vector2.ZERO, Vector2(6, 0), Vector2(-6, 0), Vector2(0, 6), Vector2(0, -6)]:
				least = minf(least, maps.open_height(at.x + side.x, at.z + side.y))
			if least > 0.4:
				at.y = _terrain.surface_height(at.x, at.z)
				return at
	push_error("no tall meadow near the camp")
	return home


func _box(size: Vector3, group: StringName, colour: Color) -> MeshInstance3D:
	var box := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	var look := StandardMaterial3D.new()
	look.albedo_color = colour
	mesh.material = look
	box.mesh = mesh
	box.add_to_group(group)
	add_child(box)
	box.global_position = _mid + Vector3(0.0, 50.0, 0.0)
	return box


func _process(delta: float) -> void:
	if _person == null:
		return
	_t += delta
	var drive := _t * CAR_SPEED - 14.0
	_stand(_car, _mid + Vector3(-2.0, 0.0, -minf(drive, 60.0)), 0.75)
	_stand(_person, _mid + Vector3(-9.0 + maxf(_t - 2.0, 0.0) * WALK_SPEED, 0.0, 2.5), 0.85)
	if _t > 6.0 and not _blasted:
		_blasted = true
		_terrain.server_dig(_mid + Vector3(2.0, 0.0, -3.0), 1.6)
		_scenery.blast_grass(_mid + Vector3(2.0, 0.0, -3.0), 3.0)


func _stand(node: Node3D, at: Vector3, lift: float) -> void:
	node.global_position = Vector3(at.x, _terrain.surface_height(at.x, at.z) + lift, at.z)
