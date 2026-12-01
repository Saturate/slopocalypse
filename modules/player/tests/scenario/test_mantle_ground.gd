extends GdUnitTestSuite
## Climbing never puts you under the ground (#601). The ground is a height map, a surface
## with nothing inside it, so a ledge below it (something buried, or under terrain whose
## collision is not built yet around you) looked like room to stand. Every kind of ledge the
## world has is climbed onto and ends on top; a climb that would end below the ground's
## height there is refused.

const PLAYER := "res://modules/player/scenes/player.tscn"

var _nodes: Array[Node] = []


func after_test() -> void:
	for n in _nodes:
		if is_instance_valid(n):
			n.free()
	_nodes.clear()


## The world's ground as other code asks it (`surface_height`), and, when `solid`, its
## collision: a height map one metre a sample, like the terrain's tiles.
func _ground(height: Callable, solid := true) -> void:
	var script := GDScript.new()
	script.source_code = "extends Node\nvar height: Callable\nfunc ground_height(x: float, z: float) -> float:\n\treturn height.call(x, z)\nfunc surface_height(x: float, z: float) -> float:\n\treturn height.call(x, z)\n"
	script.reload()
	var ground := Node.new()
	ground.set_script(script)
	ground.set(&"height", height)
	ground.add_to_group(&"ground")
	add_child(ground)
	_nodes.append(ground)
	if not solid:
		return
	var n := 33
	var shape := HeightMapShape3D.new()
	shape.map_width = n
	shape.map_depth = n
	var data := PackedFloat32Array()
	data.resize(n * n)
	for j in n:
		for i in n:
			data[j * n + i] = height.call(float(i - 16), float(j - 16))
	shape.map_data = data
	var body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	add_child(body)
	_nodes.append(body)


func _box(size: Vector3, center: Vector3, rigid := false) -> void:
	var body: PhysicsBody3D = RigidBody3D.new() if rigid else StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	add_child(body)
	body.global_position = center
	_nodes.append(body)


## A player at `at` facing +X, who presses jump once settled.
func _climb(at: Vector3) -> PlayerController:
	var player: PlayerController = (load(PLAYER) as PackedScene).instantiate()
	add_child(player)
	_nodes.append(player)
	player.global_position = at
	player.rotation.y = -PI / 2.0
	for i in 20:
		await get_tree().physics_frame
	player.intent().jump = true
	for i in 60:
		await get_tree().physics_frame
	return player


static func _flat(_x: float, _z: float) -> float:
	return 0.0


func test_every_kind_of_ledge_is_climbed_onto_and_ends_on_top() -> void:
	# [what, ground, boxes [size, centre, rigid], start, where the top is]. The terrain's tiles
	# sample one height a metre, so its steps and crater walls are slopes you walk up or hop
	# (no room to stand mid-slope): for them only where the player ends counts, not a climb.
	var cases: Array = [
		["crate", _flat, [[Vector3(1.0, 1.2, 1.0), Vector3(1.4, 0.6, 0.0), false]], Vector3(0.0, 0.05, 0.0), 1.2],
		["building", _flat, [[Vector3(4.0, 1.5, 4.0), Vector3(3.0, 0.75, 0.0), false]], Vector3(0.0, 0.05, 0.0), 1.5],
		["crate in a crater", func(_x: float, _z: float) -> float: return -2.0, [[Vector3(1.0, 1.2, 1.0), Vector3(1.4, -1.4, 0.0), false]], Vector3(0.0, -1.95, 0.0), -0.8],
		["crate on a raised pad", func(_x: float, _z: float) -> float: return 1.5, [[Vector3(1.0, 1.2, 1.0), Vector3(1.4, 2.1, 0.0), false]], Vector3(0.0, 1.55, 0.0), 2.7],
		["car", _flat, [[Vector3(2.0, 1.1, 1.6), Vector3(1.9, 0.55, 0.0), true]], Vector3(0.0, 0.05, 0.0), 1.1],
		["terrain step", func(x: float, _z: float) -> float: return 0.0 if x <= 1.0 else 0.6, [], Vector3(0.7, 0.05, 0.0), -INF],
		["crater wall", func(x: float, _z: float) -> float: return -0.8 if x <= 1.0 else 0.0, [], Vector3(0.7, -0.75, 0.0), -INF],
	]
	for c: Array in cases:
		var height: Callable = c[1]
		_ground(height)
		for b: Array in c[2]:
			_box(b[0], b[1], b[2])
		var start: Vector3 = c[3]
		var player := await _climb(start)
		var at := player.global_position
		assert_float(at.y).override_failure_message("%s: did not climb, at %s" % [c[0], at]).is_greater_equal(float(c[4]) - 0.1)
		assert_float(at.y).override_failure_message("%s: ended at %s, under the ground (%.2f)" % [c[0], at, height.call(at.x, at.z)]).is_greater_equal(float(height.call(at.x, at.z)) - 0.05)
		after_test()


## The repro: ground three metres high from x = 1 whose collision is not built yet, and a
## buried block in it, its top a metre up. The block was taken for a ledge and climbed, which
## put the player two metres under the ground.
func test_a_ledge_under_the_ground_is_not_climbed() -> void:
	_box(Vector3(30.0, 1.0, 30.0), Vector3(0.0, -0.5, 0.0))
	_box(Vector3(3.0, 1.0, 3.0), Vector3(2.7, 0.5, 0.0))
	# The same block with the ground level is a ledge like any other.
	_ground(_flat, false)
	var climber := await _climb(Vector3(0.5, 0.05, 0.0))
	assert_float(climber.global_position.y).override_failure_message("the block is no ledge even in the open").is_greater(0.9)
	climber.free()
	get_tree().get_first_node_in_group(&"ground").free()
	var hill := func(x: float, _z: float) -> float: return 0.0 if x <= 1.0 else 3.0
	_ground(hill, false)
	var player := await _climb(Vector3(0.5, 0.05, 0.0))
	assert_float(player.global_position.y).override_failure_message("climbed into the ground, to %s" % player.global_position).is_less(0.5)


## The guard on where a climb ends, on its own: the look down starts above the ground (two
## metres high from x = 1, collision not built), but the block's top it finds is under it.
func test_a_ledge_found_from_above_but_under_the_ground_is_refused() -> void:
	_box(Vector3(30.0, 1.0, 30.0), Vector3(0.0, -0.5, 0.0))
	_box(Vector3(3.0, 1.0, 3.0), Vector3(2.7, 0.5, 0.0))
	var raised := func(x: float, _z: float) -> float: return 0.0 if x <= 1.0 else 2.0
	_ground(raised, false)
	var player := await _climb(Vector3(0.5, 0.05, 0.0))
	assert_float(player.global_position.y).override_failure_message("climbed into the ground, to %s" % player.global_position).is_less(0.5)


## The guard itself: no climb ends below the ground's height where it lands, ledge or vault.
func test_the_guard_refuses_ledges_and_landings_below_the_ground() -> void:
	# Level up to past the wall, two metres high only where the vault would land.
	var raised := func(x: float, _z: float) -> float: return 0.0 if x <= 1.7 else 2.0
	_ground(raised, false)
	_box(Vector3(30.0, 1.0, 30.0), Vector3(0.0, -0.5, 0.0))
	var player: PlayerController = (load(PLAYER) as PackedScene).instantiate()
	add_child(player)
	_nodes.append(player)
	assert_bool(PlayerMantle.below_ground(player, player.config, Vector3(0.5, 0.0, 0.0))).is_false()
	assert_bool(PlayerMantle.below_ground(player, player.config, Vector3(3.0, 1.0, 0.0))).is_true()
	# Within the margin of the ground's height still counts as on it (the height map is coarser).
	assert_bool(PlayerMantle.below_ground(player, player.config, Vector3(3.0, 2.0 - float(player.config["mantle_ground_margin"]) * 0.5, 0.0))).is_false()
	# A low wall to vault, landing on the floor beyond, which the ground's height says is
	# two metres under it.
	_box(Vector3(0.3, 0.8, 3.0), Vector3(1.4, 0.4, 0.0))
	player.global_position = Vector3(0.6, 0.05, 0.0)
	player.rotation.y = -PI / 2.0
	for i in 5:
		await get_tree().physics_frame
	assert_object(PlayerMantle.find_vault(player, player.config)).is_null()
	# With the ground level beyond the wall, the same vault is found.
	(get_tree().get_first_node_in_group(&"ground")).set(&"height", Callable(_flat))
	assert_object(PlayerMantle.find_vault(player, player.config)).is_not_null()
