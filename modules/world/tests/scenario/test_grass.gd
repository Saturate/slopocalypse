extends GdUnitTestSuite
## Grass grows tall in patches and short between them, and only where grass can.

const CFG := "res://modules/world/data/world.json"

var _shape: MapShape
var _cfg: Dictionary


func before() -> void:
	WorldMaps.select("grassland", 1)
	_shape = WorldMaps.shape_or_default()
	_cfg = (Data.load_json(CFG) as Dictionary)["grass"]


func _maps(seed_value := 7) -> GrassMap:
	return GrassMap.new(_shape, _shape.biomes(), _cfg, seed_value)


func _bake(cell: Vector2i, digs: Array = [], clearings: Array[Vector3] = [], yards: Array[Rect2] = []) -> Dictionary:
	return _maps().bake(cell, _shape.height_at, digs, clearings, yards)


static func _cell_of(at: Vector2) -> Vector2i:
	return Vector2i((at / GrassMap.CELL).floor())


## The grass at `at`, read from its map as the shader does.
func _stands(map: Dictionary, at: Vector2) -> float:
	var inside := at - Vector2(_cell_of(at)) * GrassMap.CELL
	return (map["image"] as Image).get_pixelv(Vector2i((inside / GrassMap.STEP).round())).g


## Open meadow: the middle of a square with grass over all of it.
func _meadow() -> Vector2:
	for ring in range(4, 60):
		for k in 16:
			var at := Vector2(_shape.camp().x, _shape.camp().z) + Vector2.from_angle(TAU * k / 16.0) * ring * 12.0
			var middle := (Vector2(_cell_of(at)) + Vector2.ONE * 0.5) * GrassMap.CELL
			if _shape.road_edge_distance(middle.x, middle.y) < 25.0:
				continue
			var least := INF
			var image: Image = _bake(_cell_of(middle))["image"]
			for j in GrassMap.SIDE:
				for i in GrassMap.SIDE:
					least = minf(least, image.get_pixel(i, j).g)
			if least > 0.0:
				return middle
	fail("no open meadow near the camp")
	return Vector2.ZERO


func test_there_is_tall_grass_and_short_grass() -> void:
	var maps := _maps()
	var tall := 0
	var short := 0
	for i in 60:
		for j in 60:
			var stands := maps.open_height(i * 9.0, j * 9.0)
			tall += 1 if stands > float(_cfg["tall"]) * 0.7 else 0
			short += 1 if stands < float(_cfg["short"]) * 1.5 else 0
	assert_int(tall).is_greater(3600 / 10)
	assert_int(short).is_greater(3600 / 10)


func test_every_machine_grows_the_same_grass() -> void:
	var cell := _cell_of(_meadow())
	var a: Image = _bake(cell)["image"]
	var b: Image = _bake(cell)["image"]
	assert_array(a.get_data()).is_equal(b.get_data())


func test_neighbouring_squares_agree_along_their_edge() -> void:
	var cell := _cell_of(_meadow())
	var here := _bake(cell)
	var next := _bake(cell + Vector2i.RIGHT)
	for j in range(0, GrassMap.SIDE, 4):
		var a := (here["image"] as Image).get_pixel(GrassMap.SIDE - 1, j)
		var b := (next["image"] as Image).get_pixel(0, j)
		assert_float(a.r + float(here["low"])).is_equal_approx(b.r + float(next["low"]), 0.02)
		assert_float(a.g).is_equal_approx(b.g, 0.01)


func test_none_grows_on_a_road_and_it_is_short_beside_one() -> void:
	var on := _shape.road_point(120.0)
	var map := _bake(_cell_of(Vector2(on.x, on.z)))
	assert_float(_stands(map, Vector2(on.x, on.z))).is_equal(0.0)
	var seen := 0
	for k in range(100, 400, 10):
		var road := _shape.road_point(k)
		for turn in 16:
			var at := Vector2(road.x, road.z) + Vector2.from_angle(TAU * turn / 16.0) * 6.0
			var edge := _shape.road_edge_distance(at.x, at.y)
			if edge > 0.5 and edge < 1.2:
				seen += 1
				assert_float(_stands(_bake(_cell_of(at)), at)).is_less(float(_cfg["short"]) * 2.5)
	assert_int(seen).is_greater(0)


func test_none_grows_in_a_crater_a_clearing_or_a_yard() -> void:
	var at := _meadow()
	var cell := _cell_of(at)
	var away := at + Vector2(6.0, 0.0)
	var clearings: Array[Vector3] = [Vector3(at.x, at.y, 3.0)]
	var yards: Array[Rect2] = [Rect2(at - Vector2.ONE * 3.0, Vector2.ONE * 6.0)]
	for map: Dictionary in [_bake(cell, [Vector4(at.x, 1.0, at.y, 3.0)]), _bake(cell, [], clearings), _bake(cell, [], [] as Array[Vector3], yards)]:
		assert_float(_stands(map, at)).is_equal(0.0)
		assert_float(_stands(map, away)).is_greater(0.0)


func test_a_clearing_takes_the_grass_already_standing_there() -> void:
	var at := _meadow()
	var eye := Vector3(at.x, 0.0, at.y)
	var field: GrassField = auto_free(GrassField.create(_cfg, _shape, _shape.biomes(), 7, CFG))
	add_child(field)
	field.update_around(eye, true)
	var grown := field.get_child_count()
	assert_int(grown).is_greater(4)
	field.clearings = [Vector3(at.x, at.y, 40.0)]
	field.refresh(Rect2(at - Vector2.ONE * 40.0, Vector2.ONE * 80.0))
	for frame in 600:
		field.update_around(eye)
		await get_tree().process_frame
		if not field.is_busy():
			break
	assert_bool(field.is_busy()).is_false()
	assert_int(field.get_child_count()).is_less(grown)


## Walking a long way must not use up the squares' textures.
func test_grass_left_behind_makes_room_for_the_grass_ahead() -> void:
	var at := _meadow()
	var cfg := _cfg.duplicate()
	cfg["distance"] = 20.0
	cfg["near"] = 5.0
	var field: GrassField = auto_free(GrassField.create(cfg, _shape, _shape.biomes(), 7, CFG))
	add_child(field)
	field.update_around(Vector3(at.x, 0.0, at.y), true)
	var free: int = (field.get(&"_free") as Array).size() + (field.get(&"_cells") as Dictionary).values().filter(func(c: Dictionary) -> bool: return c["node"] != null).size()
	for step in 12:
		field.update_around(Vector3(at.x + step * 15.0, 0.0, at.y), true)
		assert_int((field.get(&"_free") as Array).size()).is_greater(0)
	var after: int = (field.get(&"_free") as Array).size() + (field.get(&"_cells") as Dictionary).values().filter(func(c: Dictionary) -> bool: return c["node"] != null).size()
	assert_int(after).is_equal(free)


func test_a_bullet_hole_redoes_only_the_grass_round_it() -> void:
	var at := _meadow()
	var field: GrassField = auto_free(GrassField.create(_cfg, _shape, _shape.biomes(), 7, CFG))
	add_child(field)
	field.update_around(Vector3(at.x, 0.0, at.y), true)
	field.refresh(Rect2(at - Vector2.ONE * 0.4, Vector2.ONE * 0.8))
	assert_int((field.get(&"_stale") as Dictionary).size()).is_equal(1)
	field.update_around(Vector3(at.x, 0.0, at.y), true)
	assert_dict(field.get(&"_stale")).is_empty()


func test_the_ground_says_where_a_crater_changed_it() -> void:
	var world: Node3D = auto_free(VoxelWorld.new())
	add_child(world)
	var areas: Array[Rect2] = []
	world.connect(&"ground_changed", func(area: Rect2) -> void: areas.append(area))
	var home := _shape.camp()
	world.call(&"server_dig", Vector3(home.x + 40.0, float(world.call(&"ground_height", home.x + 40.0, home.z)), home.z), 0.5)
	assert_array(areas).has_size(1)
	assert_float(areas[0].size.x).is_equal(1.0)


func test_grass_counts_towards_what_is_drawn() -> void:
	var at := _meadow()
	var eye := Vector3(at.x, 0.0, at.y)
	var field: GrassField = auto_free(GrassField.create(_cfg, _shape, _shape.biomes(), 7, CFG))
	add_child(field)
	assert_float(field.grown_share(eye, 40.0)).is_equal(0.0)
	field.update_around(eye, true)
	assert_float(field.grown_share(eye, 40.0)).is_equal(1.0)


func test_yards_reach_the_grass() -> void:
	var scenery: SceneryScatter = auto_free(SceneryScatter.new())
	scenery.streamed = true
	scenery.set(&"_visual", true)
	add_child(scenery)
	scenery.set_process(false)
	var field: GrassField = scenery.get(&"_grass")
	var home := scenery.home
	scenery.set_yards_for(&"test", [{"from": Vector2(home.x - 10.0, home.z), "to": Vector2(home.x + 10.0, home.z), "width": 6.0, "level": home.y}])
	assert_int(field.yards.size()).is_equal(1)
	assert_bool(field.yards[0].has_point(Vector2(home.x + 9.0, home.z + 2.5))).is_true()


func test_a_blast_chars_the_grass_round_its_crater_and_a_bullet_does_not() -> void:
	var at := _meadow()
	var beside := at + Vector2(3.0, 0.0)
	var plain := _bake(_cell_of(at))
	var blasted := _bake(_cell_of(at), [Vector4(at.x, 1.0, at.y, 2.5)])
	var shot := _bake(_cell_of(at), [Vector4(at.x, 0.1, at.y, 0.35)])
	assert_float(_stands(blasted, beside)).is_less(_stands(plain, beside) * 0.7)
	assert_float(_stands(blasted, beside)).is_greater(0.0)
	assert_float(_stands(shot, beside)).is_equal_approx(_stands(plain, beside), 0.001)


func test_a_crater_over_the_edge_of_a_tile_is_known_on_the_other_side() -> void:
	var world: Node3D = auto_free(VoxelWorld.new())
	add_child(world)
	var home := _shape.camp()
	var edge := ceilf((home.x + 40.0) / VoxelWorld.TILE) * VoxelWorld.TILE
	world.call(&"server_dig", Vector3(edge + 3.0, float(world.call(&"ground_height", edge + 3.0, home.z)), home.z), 2.5)
	var now: Dictionary = world.call(&"ground_now", Vector2(edge - 2.0, home.z))
	assert_int((now["digs"] as Array).size()).is_equal(1)


func test_the_cover_a_server_works_out_is_the_grass_clients_draw() -> void:
	var middle := _meadow()
	var none: Array[Vector3] = []
	var no_yards: Array[Rect2] = []
	var digs := [Vector4(middle.x, 1.0, middle.y, 2.5)]
	var image: Image = _bake(_cell_of(middle), digs)["image"]
	var corner := Vector2(_cell_of(middle)) * GrassMap.CELL
	for j in range(0, GrassMap.SIDE, GrassMap.BIOME_STEP):
		for i in range(0, GrassMap.SIDE, GrassMap.BIOME_STEP):
			var at := corner + Vector2(i, j) * GrassMap.STEP
			var drawn := image.get_pixel(i, j)
			assert_float(_maps().cover_at(at.x, at.y, _shape.height_at, digs, none, no_yards)).is_equal_approx(drawn.g * drawn.a, 0.01)


func test_thick_grass_switched_off_draws_fewer_clumps_at_once() -> void:
	var field := GrassField.create(_cfg, _shape, _shape.biomes(), 7, "test")
	add_child(auto_free(field))
	var levels: Array[MultiMesh] = field.get(&"_levels")
	assert_int(levels[0].visible_instance_count).is_equal(levels[0].instance_count)
	Settings.set_value("thick_grass", false)
	for mm in levels:
		assert_int(mm.visible_instance_count).is_equal(ceili(mm.instance_count * float(_cfg["light_share"])))
	Settings.set_value("thick_grass", true)
	assert_int(levels[0].visible_instance_count).is_equal(levels[0].instance_count)
