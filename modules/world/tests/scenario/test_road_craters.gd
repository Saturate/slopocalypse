extends GdUnitTestSuite
## Explosions on the road break the road itself, not only the ground under it, and road
## pieces that load in after the explosion come with the crater already in them.

const CONFIG := "res://modules/world/data/world.json"
## Metres along the highway from the camp.
const ALONG := 40.0

var _scatter: SceneryScatter


func before_test() -> void:
	_scatter = auto_free(SceneryScatter.new())
	_scatter.config_path = _near_config(48.0)
	# Headless runs skip visuals; the road is a visual, so build it anyway.
	_scatter.set(&"_visual", true)
	_scatter.set_process(false)
	add_child(_scatter)


func _road_point() -> Vector3:
	return WorldMaps.shape_or_default().road_point(ALONG)


func _road_voxels() -> int:
	var roads: Dictionary = _scatter.get(&"_roads")
	var total := 0
	for i: int in roads:
		total += ((roads[i] as Dictionary)["model"] as VoxelModel).voxel_count()
	return total


func test_a_crater_takes_a_bite_out_of_the_road() -> void:
	var at := _road_point()
	_scatter.update_around([at], INF)
	var whole := _road_voxels()
	assert_int(whole).is_greater(0)
	_scatter.on_dug(at, 2.0)
	assert_int(_road_voxels()).is_less(whole)
	assert_dict(_scatter.get(&"_roads_dirty") as Dictionary).is_not_empty()


func test_a_crater_off_the_road_leaves_it_alone() -> void:
	var at := _road_point()
	_scatter.update_around([at], INF)
	var whole := _road_voxels()
	var side := WorldMaps.shape_or_default().forward().cross(Vector3.UP)
	_scatter.on_dug(at + side * 30.0, 2.0)
	assert_int(_road_voxels()).is_equal(whole)


func test_road_loaded_later_has_the_old_crater() -> void:
	var at := _road_point()
	_scatter.update_around([at], INF)
	var whole := _road_voxels()
	for i: int in _scatter.loaded_chunks():
		_scatter.call(&"_free_chunk", i)
	assert_dict(_scatter.get(&"_roads") as Dictionary).is_empty()
	_scatter.on_dug(at, 2.0)
	_scatter.update_around([at], INF)
	assert_int(_road_voxels()).is_less(whole)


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


func test_a_blast_throws_asphalt_on_the_road_and_earth_beside_it() -> void:
	var land: VoxelWorld = auto_free(VoxelWorld.new())
	land.heights = WorldMaps.shape_or_default()
	var at := _road_point()
	var side := WorldMaps.shape_or_default().forward().cross(Vector3.UP)
	assert_that(land.debris_colour_at(at, Vector3.UP)).is_equal(VoxelWorld.ASPHALT_CHIPS)
	assert_that(land.debris_colour_at(at + side * 30.0, Vector3.UP)).is_equal(VoxelWorld.DIRT)


func test_a_road_far_off_is_far_lighter_and_lies_where_the_near_one_does() -> void:
	_scatter.update_around([_road_point()], INF)
	var roads: Dictionary = _scatter.get(&"_roads")
	assert_dict(roads).is_not_empty()
	for i: int in roads:
		var near: Mesh = ((roads[i] as Dictionary)["mesh"] as MeshInstance3D).mesh
		var away: Mesh = ((roads[i] as Dictionary)["far"] as MeshInstance3D).mesh
		assert_int(away.get_faces().size() * 5).is_less(near.get_faces().size())
		var a := near.get_aabb()
		var b := away.get_aabb()
		assert_float(b.get_center().distance_to(a.get_center())).is_less(0.6)
		assert_float(absf(b.end.y - a.end.y)).is_less(0.15)


## Without fading, Godot holds a mesh back until it is a whole margin inside its range, so with
## margins on both, whatever loads near the change shows neither.
func test_near_and_far_versions_leave_no_distance_with_neither() -> void:
	_scatter.update_around([_road_point()], INF)
	var pairs := {"roads": 0, "trees": 0}
	for node: Node in _scatter.find_children("*", "GeometryInstance3D", true, false):
		var far := node as GeometryInstance3D
		if far.visibility_range_fade_mode != GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED:
			continue
		assert_float(far.visibility_range_end_margin).is_equal(0.0)
		assert_float(far.visibility_range_begin_margin).is_equal(0.0)
		if far.visibility_range_begin <= 0.0:
			continue
		# The near one of a pair is put in just before the far one.
		var near := far.get_parent().get_child(far.get_index() - 1) as GeometryInstance3D
		assert_float(near.visibility_range_begin).is_equal(0.0)
		if far is MultiMeshInstance3D:
			pairs["trees"] += 1
			# Trees change over one by one and roads bit by bit, so both are there while any of it may
			# need either.
			assert_float(near.visibility_range_end - far.visibility_range_begin).is_greater_equal(TreeLook.BLEND * 2.0)
		else:
			pairs["roads"] += 1
			# Godot measures to the middle of a piece, whose corners change this much sooner or later.
			var reach := near.get_aabb().size.length() / 2.0
			assert_float(near.visibility_range_end - far.visibility_range_begin).is_greater_equal(WetGround.CHANGE + reach * 2.0 - 0.5)
	assert_int(pairs["roads"]).is_greater(0)
	assert_int(pairs["trees"]).is_greater(0)


func test_rocks_are_faded_out_before_they_leave() -> void:
	var gone := float((_scatter.get(&"_cfg") as Dictionary)["load_distance"])
	for rock: Dictionary in _scatter.get(&"_rocks"):
		var look := (rock["mesh"] as Mesh).surface_get_material(0) as ShaderMaterial
		assert_float(float(look.get_shader_parameter(&"gone_by"))).is_equal(gone)
		assert_float(float(look.get_shader_parameter(&"whole_to"))).is_less(gone)
		# In a shadow pass the camera is the shadow's, far away: only this one is the player's.
		assert_str(look.shader.code).contains("MAIN_CAM_INV_VIEW_MATRIX")
