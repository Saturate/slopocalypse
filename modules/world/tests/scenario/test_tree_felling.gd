extends GdUnitTestSuite
## Trees come down: enough bullets in one trunk, or an explosion close by. A felled tree is
## cut where it was shot: its collision becomes a stump, clients see a stump and the top
## lying where it fell, and it is still down when its chunk loads again.

const CONFIG := "res://modules/world/data/world.json"

var _scatter: SceneryScatter


func _make(visual: bool) -> void:
	_scatter = auto_free(SceneryScatter.new())
	_scatter.config_path = _near_config(64.0)
	_scatter.set(&"_visual", visual)
	_scatter.set_process(false)
	add_child(_scatter)
	# Round the camp, where the scatter keeps its chunks with nobody about.
	_scatter.update_around([_scatter.home], INF)


## The first chunk with trees in it, and its collision body.
func _chunk_with_trees() -> int:
	for i: int in _scatter.loaded_chunks():
		if _scatter.tree_count(i) > 0:
			return i
	return -1


func _body(chunk: int) -> Node:
	return ((_scatter.get(&"_chunks") as Dictionary)[chunk] as Node).get_node("Collision")


func _trunk_shapes(chunk: int) -> int:
	var count := 0
	for child: Node in _body(chunk).get_children():
		if child is CollisionShape3D and (child as CollisionShape3D).shape is CapsuleShape3D and not child.has_meta(&"stump"):
			count += 1
	return count


func test_enough_bullets_fell_a_tree() -> void:
	_make(false)
	var chunk := _chunk_with_trees()
	assert_int(chunk).is_not_equal(-1)
	var id := Vector2i(chunk, 0)
	var at: Vector3 = _scatter.tree_position(id)
	var hits := int(Data.load_json(CONFIG)["scatter"]["tree_hits"])
	for n in hits - 1:
		assert_object(_scatter.server_shoot_tree(_body(chunk), at + Vector3(0.1, 1.2, 0.0))).is_null()
	var felled: Variant = _scatter.server_shoot_tree(_body(chunk), at + Vector3(0.1, 1.2, 0.0))
	assert_object(felled).is_not_null()
	assert_object((felled as Dictionary)["id"]).is_equal(id)
	# Cut where the bullets went in, give or take the tree's own scale and the dip at its foot.
	assert_float(float((felled as Dictionary)["cut"])).is_between(0.8, 1.8)


func test_a_shot_beside_a_tree_misses_it() -> void:
	_make(false)
	var chunk := _chunk_with_trees()
	var at: Vector3 = _scatter.tree_position(Vector2i(chunk, 0))
	assert_object(_scatter.tree_at(_body(chunk), at + Vector3(5.0, 1.0, 5.0))).is_not_equal(Vector2i(chunk, 0))


func test_an_explosion_knocks_down_trees_close_to_it() -> void:
	_make(false)
	var chunk := _chunk_with_trees()
	var id := Vector2i(chunk, 0)
	var at: Vector3 = _scatter.tree_position(id)
	var blasted := _scatter.server_blast_trees(at + Vector3(1.0, 0.0, 0.0), 3.0)
	assert_bool(blasted.has(id)).is_true()
	# Falls away from the blast, cut low, with a chunk blown out of it.
	assert_float((blasted[id]["direction"] as Vector3).x).is_less(0.0)
	assert_float(float(blasted[id]["cut"])).is_less_equal(TreeDamage.BLAST_CUT_MAX)
	assert_float((blasted[id]["blast"] as Vector4).w).is_greater(0.0)
	assert_bool(_scatter.server_blast_trees(at + Vector3(200.0, 0.0, 0.0), 3.0).has(id)).is_false()


func test_a_felled_tree_loses_its_collision_and_stays_down() -> void:
	_make(false)
	var chunk := _chunk_with_trees()
	var id := Vector2i(chunk, 0)
	var standing := _trunk_shapes(chunk)
	_scatter.fell_tree(id, Vector3.RIGHT, 0.8)
	assert_bool(_scatter.is_felled(id)).is_true()
	assert_int(_trunk_shapes(chunk)).is_equal(standing - 1)
	# What is left is a stump about as high as the cut.
	var stump := (_scatter.tree_record(id)["trunk"] as CollisionShape3D).shape as CapsuleShape3D
	assert_float(stump.height).is_less(1.5)
	# Gone and back: the chunk rebuilds with the tree still down.
	_scatter.call(&"_free_chunk", chunk)
	await get_tree().process_frame
	var area: Rect2 = _scatter.call(&"_chunk_area", chunk)
	_scatter.update_around([Vector3(area.get_center().x, 0, area.get_center().y)], INF)
	assert_int(_trunk_shapes(chunk)).is_equal(standing - 1)
	assert_object(_scatter.server_shoot_tree(_body(chunk), _scatter.tree_position(id))).is_not_equal(id)


func test_clients_see_it_lying_down() -> void:
	_make(true)
	var chunk := _chunk_with_trees()
	var id := Vector2i(chunk, 0)
	_scatter.fell_tree(id, Vector3.RIGHT, 1.0)
	await _until_drawn()
	var node := (_scatter.get(&"_chunks") as Dictionary)[chunk] as Node
	assert_object(node.get_node_or_null("Stump0")).is_not_null()
	var fallen := node.get_node_or_null("Felled0") as Node3D
	assert_object(fallen).is_not_null()
	await get_tree().create_timer(float(Data.load_json(CONFIG)["scatter"]["tree_fall_seconds"]) + 0.3).timeout
	# Its up axis now points mostly sideways, towards where it fell.
	var up := fallen.transform.basis.y.normalized()
	assert_float(up.y).is_less(0.3)
	assert_float(up.x).is_greater(0.5)


## The parts are drawn on worker threads, which take as long as they take.
func _until_drawn() -> void:
	var damage: TreeDamage = _scatter.get(&"_damage")
	await get_tree().process_frame
	await get_tree().process_frame
	for i in 600:
		if damage.is_drawn():
			return
		await get_tree().process_frame
	fail("the felled tree was never drawn")


func _wither_seconds() -> float:
	return float(Data.load_json(CONFIG)["scatter"]["tree_wither_seconds"])


func _fallen(chunk: int) -> Node3D:
	return ((_scatter.get(&"_chunks") as Dictionary)[chunk] as Node).get_node_or_null("Felled0") as Node3D


func _fallen_top(chunk: int) -> TreeDamage.Fallen:
	return ((_scatter.get(&"_damage") as TreeDamage).get(&"_fallen") as Dictionary).get(Vector2i(chunk, 0))


func test_the_crown_squashes_when_it_lands() -> void:
	_make(true)
	var chunk := _chunk_with_trees()
	_scatter.fell_tree(Vector2i(chunk, 0), Vector3.RIGHT, 1.0)
	await _until_drawn()
	var fall := float(Data.load_json(CONFIG)["scatter"]["tree_fall_seconds"])
	await get_tree().create_timer(fall + TreeDamage.COLLAPSE_SECONDS + 0.3).timeout
	var fallen := _fallen_top(chunk)
	assert_float(fallen.leaves.transform.basis.determinant()).is_less(fallen.trunk.transform.basis.determinant() * 0.9)
	# The trunk is as thick as the stump it broke off.
	assert_float(fallen.pivot.transform.basis.determinant()).is_equal_approx(1.0, 0.001)


func test_a_fallen_top_dries_out_in_steps_and_keeps_its_trunk() -> void:
	_make(true)
	var chunk := _chunk_with_trees()
	var id := Vector2i(chunk, 0)
	_scatter.fell_tree(id, Vector3.RIGHT, 1.0)
	assert_float(_scatter.felled_wither(id)).is_equal(0.0)
	await _until_drawn()
	var fresh := _fallen_top(chunk)
	var fresh_mesh := fresh.leaves.mesh
	assert_object(fresh_mesh).is_not_null()
	# Pretend it fell a full wither time ago.
	var info: Dictionary = _scatter.felled()[id]
	info["since"] = int(info["since"]) - int(_wither_seconds() * 1000.0) - 10
	assert_float(_scatter.felled_wither(id)).is_equal(1.0)
	await _until_drawn()
	var top := _fallen_top(chunk)
	assert_float(top.wither).is_equal(1.0)
	assert_object(top.leaves.mesh).is_null()
	# Bare branches and trunk are still there.
	assert_int(top.trunk.mesh.get_surface_count()).is_greater(0)
	assert_object(((_scatter.get(&"_chunks") as Dictionary)[chunk] as Node).get_node_or_null("Stump0")).is_not_null()


func test_a_late_joiner_sees_an_old_tree_already_dry_and_lying_still() -> void:
	_make(true)
	var chunk := _chunk_with_trees()
	var id := Vector2i(chunk, 0)
	_scatter.fell_tree(id, Vector3.RIGHT, 1.0, Vector4.ZERO, _wither_seconds() * 0.5)
	# Halfway through drying, in steps of a third.
	assert_float(_scatter.felled_wither(id)).is_equal_approx(1.0 / 3.0, 0.001)
	await _until_drawn()
	# No fall animation: already on the ground.
	assert_float(_fallen(chunk).transform.basis.y.normalized().y).is_less(0.3)
	assert_float(_fallen_top(chunk).wither).is_equal_approx(1.0 / 3.0, 0.001)


## world.json with scenery built only `reach` metres round whoever needs it: the map has
## many roads, and building every piece within the full load distance costs seconds a test.
static func _near_config(reach: float) -> String:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CONFIG))
	(data["scatter"] as Dictionary)["load_distance"] = reach
	var path := "user://test_world_near.json"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()
	return path


func test_a_chunk_full_of_felled_trees_is_drawn_a_few_at_a_time() -> void:
	_make(true)
	var chunk := _chunk_with_trees()
	var count := _scatter.tree_count(chunk)
	for i in count:
		_scatter.fell_tree(Vector2i(chunk, i), Vector3.RIGHT, 1.0)
	var jobs: Array = (_scatter.get(&"_damage") as TreeDamage).get(&"_jobs")
	assert_int(jobs.size()).is_equal(count)
	assert_int(jobs.filter(func(j: Dictionary) -> bool: return j["task"] != TreeDamage.NOT_STARTED).size()).is_less_equal(TreeDamage.MOST_DRAWN)
	await _until_drawn()
	for i in count:
		assert_object((_scatter.get(&"_chunks")[chunk] as Node).get_node_or_null("Stump%d" % i)).is_not_null()


func test_a_felled_tree_lies_along_the_slope_it_falls_on() -> void:
	_make(true)
	var id := Vector2i.ZERO
	var way := Vector3.RIGHT
	var steepest := 0.0
	for chunk: int in _scatter.loaded_chunks():
		for i in _scatter.tree_count(chunk):
			var at: Vector3 = _scatter.tree_position(Vector2i(chunk, i))
			for to: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
				var rise := absf(_scatter.ground_height(at.x + to.x * 10.0, at.z + to.z * 10.0) - _scatter.ground_height(at.x, at.z))
				if rise > steepest:
					steepest = rise
					id = Vector2i(chunk, i)
					way = to
	assert_float(steepest).override_failure_message("no slope to fall on").is_greater(1.0)
	_scatter.fell_tree(id, way, 1.0, Vector4.ZERO, _wither_seconds() * 2.0)
	await _until_drawn()
	var fallen: TreeDamage.Fallen = ((_scatter.get(&"_damage") as TreeDamage).get(&"_fallen") as Dictionary).get(id)
	var tip := fallen.pivot.transform * Vector3(0.0, fallen.long, 0.0)
	# Bare, so nothing holds it up.
	assert_float(tip.y - _scatter.ground_height(tip.x, tip.z)).is_between(-0.5, 0.8)


func test_a_chunk_that_goes_takes_its_drying_trees_with_it() -> void:
	_make(true)
	var chunk := _chunk_with_trees()
	var id := Vector2i(chunk, 0)
	_scatter.fell_tree(id, Vector3.RIGHT, 1.0)
	await _until_drawn()
	# Due to be drawn drier in the very frame its chunk is freed.
	var info: Dictionary = _scatter.felled()[id]
	info["since"] = int(info["since"]) - int(_wither_seconds() * 1000.0) - 10
	_scatter.call(&"_free_chunk", chunk)
	var damage: TreeDamage = _scatter.get(&"_damage")
	damage.call(&"_process_tick", 0.0)
	assert_bool(damage.is_drawn()).is_true()
	assert_bool((damage.get(&"_fallen") as Dictionary).has(id)).is_false()
