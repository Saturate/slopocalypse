extends GdUnitTestSuite
## Scenery that streams in (a client behind its loading screen, #522) ends up as scenery built
## right away, and a chunk whose clearings change stands until its new plan is ready.

const CONFIG := "res://modules/world/data/world.json"
const REACH := 90.0


func _scenery(streamed: bool) -> SceneryScatter:
	var s: SceneryScatter = auto_free(SceneryScatter.new())
	s.config_path = CONFIG
	s.streamed = streamed
	s.set_process(false)
	add_child(s)
	s.set_process(false)
	return s


func _stream(s: SceneryScatter) -> void:
	for frame in 900:
		s.update_around([s.home], 20.0, true)
		if s.drawn_share(s.home, REACH) >= 1.0:
			return
		await get_tree().process_frame
	fail("scenery never finished")


static func _trees(s: SceneryScatter) -> Dictionary:
	var out := {}
	var all: Dictionary = s.get(&"_trees")
	for i: int in all:
		out[i] = (all[i] as Array).size()
	return out


func test_nothing_is_built_until_it_streams_in() -> void:
	var s := _scenery(true)
	assert_array(s.loaded_chunks()).is_empty()
	assert_float(s.drawn_share(s.home, REACH)).is_equal(0.0)


func test_it_ends_up_as_scenery_built_right_away() -> void:
	var streamed := _scenery(true)
	await _stream(streamed)
	assert_dict(_trees(streamed)).is_equal(_trees(_scenery(false)))


func test_a_chunk_stands_until_its_new_plan_is_ready() -> void:
	var s := _scenery(true)
	await _stream(s)
	var before := s.loaded_chunks()
	s.set_clearings([{"at": s.home, "radius": 80.0}])
	assert_array(s.loaded_chunks()).is_equal(before)
	assert_float(s.drawn_share(s.home, REACH)).is_less(1.0)
	await _stream(s)
	var now := _scenery(false)
	now.set_clearings([{"at": s.home, "radius": 80.0}])
	assert_dict(_trees(s)).is_equal(_trees(now))


func test_a_tree_felled_while_its_chunk_is_outdated_comes_down_with_the_new_plan() -> void:
	var s := _scenery(true)
	await _stream(s)
	s.set_clearings([{"at": s.home, "radius": 60.0}])
	var now := _scenery(false)
	now.set_clearings([{"at": s.home, "radius": 60.0}])
	var id := Vector2i(-1, 0)
	for i: int in now.loaded_chunks():
		if s.is_outdated(i) and not now.tree_record(Vector2i(i, 0)).is_empty():
			id = Vector2i(i, 0)
	assert_int(id.x).is_greater_equal(0)
	s.fell_tree(id, Vector3.RIGHT, 1.0)
	await _stream(s)
	assert_vector(s.tree_record(id)["at"]).is_equal(now.tree_record(id)["at"])
	assert_bool((s.tree_record(id)["trunk"] as CollisionShape3D).get_meta(&"stump", false)).is_true()
	assert_bool((s.tree_record(Vector2i(id.x, 1))["trunk"] as CollisionShape3D).has_meta(&"stump") if not s.tree_record(Vector2i(id.x, 1)).is_empty() else false).is_false()
