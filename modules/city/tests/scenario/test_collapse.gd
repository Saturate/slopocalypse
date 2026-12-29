extends GdUnitTestSuite
## What blasts leave hanging in a city house comes down for everyone, after a warning.

const CITY := "res://modules/city/city_module.gd"
const LONGEST := 1500

var _city: Node
var _site: CitySite
var _strained: Array[Dictionary] = []
var _fell: Array[Dictionary] = []


func before_test() -> void:
	_strained.clear()
	_fell.clear()
	_city = auto_free((load(CITY) as GDScript).new())
	# Every hole is torn by chance, and one in a few brings down more than crumbs.
	(_city.get(&"_rng") as RandomNumberGenerator).seed = 1
	seed(1)
	add_child(_city)
	_site = _new_site()
	_city.set(&"site", _site)
	_city.call(&"start_collapsing")
	EventBus.subscribe(&"city.building_strains", _on_strains)
	EventBus.subscribe(&"city.building_fell", _on_fell)


func after_test() -> void:
	EventBus.unsubscribe(&"city.building_strains", _on_strains)
	EventBus.unsubscribe(&"city.building_fell", _on_fell)


func _on_strains(p: Dictionary) -> void:
	_strained.append(p)


func _on_fell(p: Dictionary) -> void:
	_fell.append(p)


func _new_site(with_house := true) -> CitySite:
	var site: CitySite = auto_free(CitySite.new())
	site.config = (Data.load_json("res://modules/city/data/city.json") as Dictionary)
	add_child(site)
	site.set_process(false)
	if with_house:
		_put_up_first(site)
	return site


func _put_up_first(site: CitySite) -> void:
	site.call(&"_put_up", (site.plan["buildings"] as Array)[0])


func _collapse() -> CityCollapse:
	return _city.get(&"collapse")


func _until_quiet() -> void:
	for i in LONGEST:
		if _collapse().is_quiet():
			return
		await get_tree().process_frame
	fail("the house never came to rest")


## Charges along the foot of the street wall.
func _blow_away_the_foot() -> void:
	var house := _site.buildings[0]
	var x := house.bounds().size.x / 2.0
	var at := -x
	while at <= x:
		Net.server_broadcast(&"explosion", {"position": house.global_transform * Vector3(at, 1.0, -float(house.plan()["depth"]) / 2.0), "radius": 3.0})
		at += 2.0


func test_a_front_without_its_foot_groans_and_then_falls() -> void:
	var house := _site.buildings[0]
	_blow_away_the_foot()
	var cut := house.model.voxel_count()
	while _strained.is_empty() and not _collapse().is_quiet():
		await get_tree().process_frame
	assert_int(_strained.size()).is_greater(0)
	assert_int(_fell.size()).is_equal(0)
	assert_int(house.model.voxel_count()).is_equal(cut)
	await _until_quiet()
	assert_int(_fell.size()).is_greater(0)
	assert_int(house.model.voxel_count()).is_less(cut)


func test_the_same_falls_replayed_give_the_same_house() -> void:
	_blow_away_the_foot()
	await _until_quiet()
	assert_int(_fell.size()).is_greater(0)
	var late := _new_site()
	late.cut("b0", _site.houses["b0"].edits())
	assert_int(late.houses["b0"].model.grid_hash()).is_equal(_site.houses["b0"].model.grid_hash())


func test_falls_that_come_before_the_house_or_the_city_stands_are_kept() -> void:
	var early := _new_site(false)
	var loading: Node = auto_free((load(CITY) as GDScript).new())
	var keep_early := func(p: Dictionary) -> void: early.cut(p["house"], p["edits"], p["around"])
	var fall_early := func(p: Dictionary) -> void: early.fall(p["house"], p["parts"])
	EventBus.subscribe(&"city.building_cut", keep_early)
	EventBus.subscribe(&"city.building_fell", fall_early)
	add_child(loading)
	_blow_away_the_foot()
	await _until_quiet()
	EventBus.unsubscribe(&"city.building_cut", keep_early)
	EventBus.unsubscribe(&"city.building_fell", fall_early)
	assert_int(_fell.size()).is_greater(0)
	var wanted := _site.houses["b0"].model.grid_hash()
	_put_up_first(early)
	assert_int(early.houses["b0"].model.grid_hash()).is_equal(wanted)
	var later := _new_site()
	for cut: Dictionary in loading.get(&"_missed"):
		later.cut(cut["house"], cut["edits"], cut["around"], true)
	assert_int(later.houses["b0"].model.grid_hash()).is_equal(wanted)


func test_one_hole_in_a_front_brings_down_no_more_than_crumbs() -> void:
	var house := _site.buildings[0]
	var whole := house.model.voxel_count()
	Net.server_broadcast(&"explosion", {"position": house.global_transform * Vector3(house.bounds().size.x * 0.2, 5.0, -float(house.plan()["depth"]) / 2.0), "radius": 2.0})
	assert_int(whole - house.model.voxel_count()).is_greater(200)
	await _until_quiet()
	for fall in _fell:
		for part: Dictionary in fall["parts"]:
			assert_bool(part["crumb"]).override_failure_message("%d kg at %s" % [part["kilos"], part["box"]]).is_true()


func test_whoever_is_under_it_is_hurt_once_and_who_is_not_is_not() -> void:
	var house := _site.buildings[0]
	var under := _person(house.global_transform * Vector3(-1.5, 0.1, 0.0))
	var in_the_corner := _person(house.global_transform * Vector3(1.8, 0.1, 1.8))
	var away := _person(house.global_transform * Vector3(0.0, 0.1, 30.0))
	await get_tree().physics_frame
	await get_tree().physics_frame
	# An L: along one side and across the end, nothing in the corner.
	var footprint := PackedVector2Array()
	for i in 7:
		footprint.append(Vector2(-1.8, -1.8 + 0.6 * i))
		footprint.append(Vector2(-1.8 + 0.6 * i, -1.8))
	var part := {"box": AABB(Vector3(-2.1, 2.6, -2.1), Vector3(4.2, 0.3, 4.2)), "drop": 2.6, "kilos": 1500.0}
	var hurt: Array[HealthComponent] = []
	_collapse().call(&"_crush", "b0", part, footprint, hurt)
	var left := under.health
	assert_float(left).is_between(1.0, under.max_health - 1.0)
	_collapse().call(&"_crush", "b0", part, footprint, hurt)
	assert_float(under.health).is_equal(left)
	assert_float(in_the_corner.health).is_equal(in_the_corner.max_health)
	assert_float(away.health).is_equal(away.max_health)


func test_a_fallen_front_leaves_a_solid_heap() -> void:
	var house := _site.buildings[0]
	var front := -float(house.plan()["depth"]) / 2.0
	var in_the_way := Node3D.new()
	house.add_child(in_the_way)
	in_the_way.add_to_group(&"vehicles")
	in_the_way.position = Vector3(0.0, 0.0, front - 1.0)
	_blow_away_the_foot()
	await _until_quiet()
	var heap: Dictionary = house.rubble["heap"]
	var highest := -INF
	for i in (heap["tops"] as PackedByteArray).size():
		highest = maxf(highest, RubbleHeap.middle_of(heap, i).y)
	assert_float(highest).is_between(0.7, 4.0)
	assert_float(in_the_way.position.y).is_greater(0.2)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var at := house.global_transform * Vector3(0.0, 5.0, front - 1.0)
	var ray := PhysicsRayQueryParameters3D.create(at, at + Vector3.DOWN * 8.0, PhysicsLayers.SOLID)
	var hit := house.get_world_3d().direct_space_state.intersect_ray(ray)
	assert_object(hit["collider"]).is_instanceof(RubbleHeap)
	assert_float((house.global_transform.affine_inverse() * (hit["position"] as Vector3)).y).is_equal_approx(RubbleHeap.height_at(heap, VoxelModel.heap_heights(heap), Vector3(0.0, 0.0, front - 1.0)), 0.05)


func test_someone_on_foot_can_walk_over_the_heap() -> void:
	var house := _site.buildings[0]
	var front := -float(house.plan()["depth"]) / 2.0
	_blow_away_the_foot()
	await _until_quiet()
	var walker := CharacterBody3D.new()
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 1.8
	shape.shape = capsule
	shape.position.y = 0.9
	walker.add_child(shape)
	walker.collision_mask = PhysicsLayers.SOLID
	house.add_child(walker)
	var ground := StaticBody3D.new()
	var flat := CollisionShape3D.new()
	flat.shape = WorldBoundaryShape3D.new()
	ground.add_child(flat)
	ground.collision_layer = PhysicsLayers.SOLID
	house.add_child(ground)
	walker.position = Vector3(0.0, 0.05, front - 7.0)
	var highest := 0.0
	for i in 240:
		await get_tree().physics_frame
		walker.velocity = house.global_basis * Vector3(0.0, 0.0, 4.0) + Vector3.UP * (walker.velocity.y - 0.3)
		walker.move_and_slide()
		highest = maxf(highest, walker.position.y)
	assert_float(highest).is_greater(0.6)
	assert_float(walker.position.z).is_greater(front - 1.2)


func test_everyone_gets_the_same_heap_however_late() -> void:
	_blow_away_the_foot()
	await _until_quiet()
	var rubble := _site.houses["b0"].rubble
	var wanted := VoxelModel.heap_heights(rubble["heap"])
	assert_int(wanted.size()).is_greater(100)
	var early := _new_site(false)
	early.pile_up("b0", rubble)
	_put_up_first(early)
	assert_array(_surface_of(early)).is_equal(_surface_of(_site))
	var loading: Node = auto_free((load(CITY) as GDScript).new())
	add_child(loading)
	EventBus.publish(&"city.rubble", {"house": "b0", "rubble": rubble, "long_ago": true})
	assert_dict(loading.get(&"_missed_rubble")).contains_keys(["b0"])


func _surface_of(site: CitySite) -> PackedFloat32Array:
	var heap := site.houses["b0"].get_node("Rubble") as RubbleHeap
	return ((heap.get_child(0) as CollisionShape3D).shape as HeightMapShape3D).map_data


class Car:
	extends Node3D
	var who: Node

	func seat_of(body: Node) -> StringName:
		return &"driver" if body == who else &""


func test_gear_is_dug_out_and_someone_driving_elsewhere_is_left_alone() -> void:
	var house := _site.buildings[0]
	var there := Vector3(0.0, 0.05, -float(house.plan()["depth"]) / 2.0 - 1.0)
	var gear := _thing(house, &"loot_bodies", there)
	var driver := _thing(house, &"enemies", there)
	var walker := _thing(house, &"enemies", there + Vector3.RIGHT)
	var car := Car.new()
	car.who = driver
	house.add_child(car)
	car.add_to_group(&"vehicles")
	car.position = Vector3(0.0, 0.0, 60.0)
	_blow_away_the_foot()
	await _until_quiet()
	assert_float(gear.position.y).is_equal_approx(RubbleHeap.height_at(house.rubble["heap"], VoxelModel.heap_heights(house.rubble["heap"]), there), 0.01)
	assert_float(walker.position.y).is_greater(0.2)
	assert_vector(driver.position).is_equal_approx(there, Vector3.ONE * 0.01)
	assert_vector(car.position).is_equal_approx(Vector3(0.0, 0.0, 60.0), Vector3.ONE * 0.01)


func _thing(house: CityBuilding, group: StringName, at: Vector3) -> Node3D:
	var out := Node3D.new()
	house.add_child(out)
	out.add_to_group(group)
	out.position = at
	return out


func test_crumbs_drop_without_warning() -> void:
	var part := {"box": AABB(Vector3(0.0, 3.0, 0.0), Vector3.ONE * 0.15), "drop": 3.0, "kilos": 6.0, "edits": PackedByteArray(), "footprint": PackedVector2Array([Vector2.ZERO])}
	_collapse().call(&"_answered", "b0", {"falls": [part], "strained": [], "unfinished": false})
	await _until_quiet()
	assert_int(_strained.size()).is_equal(0)
	assert_int(_fell.size()).is_equal(1)


func _person(at: Vector3) -> HealthComponent:
	var body: CharacterBody3D = auto_free(CharacterBody3D.new())
	body.collision_layer = PhysicsLayers.BODIES
	var shape := CollisionShape3D.new()
	shape.shape = CapsuleShape3D.new()
	shape.position.y = 1.0
	body.add_child(shape)
	var health := HealthComponent.new()
	body.add_child(health)
	add_child(body)
	body.global_position = at
	return health


func test_heavier_and_further_hurts_more() -> void:
	var cfg: Dictionary = _collapse().config
	var part := func(kilos: float, drop: float) -> Dictionary: return {"box": AABB(Vector3.ZERO, Vector3(2.0, 0.3, 2.0)), "kilos": kilos, "drop": drop}
	var slab := CityCollapse.damage_of(part.call(2000.0, 2.6), cfg)
	assert_float(slab).is_greater(100.0)
	assert_float(CityCollapse.damage_of(part.call(60.0, 2.6), cfg)).is_less(slab / 5.0)
	assert_float(CityCollapse.damage_of(part.call(2000.0, 0.3), cfg)).is_less(slab / 5.0)
	assert_float(CityCollapse.damage_of(part.call(2000.0, 0.0), cfg)).is_equal(0.0)


func test_a_tower_that_comes_down_takes_its_bare_stairs_with_it() -> void:
	var site := _new_site(false)
	var towers := (site.plan["buildings"] as Array).filter(func(b: Dictionary) -> bool: return b.get("generator", "") == "VoxOffice")
	towers.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float((a["params"] as Dictionary)["floors"]) < float((b["params"] as Dictionary)["floors"]))
	site.call(&"_put_up", towers[0])
	_city.set(&"site", site)
	_collapse().site = site
	var tower := site.buildings[0]
	var plan := tower.plan()
	var top := float(plan["eaves"])
	for column: AABB in plan["columns"]:
		Net.server_broadcast(&"explosion", {"position": tower.global_transform * (column.get_center() * Vector3(1.0, 0.0, 1.0) + Vector3.UP * 1.4), "radius": 3.0})
	await _until_quiet()
	assert_int(_fell.size()).is_greater(1)
	assert_int(tower.standing_at(top * 0.8, tower.bounds(), 1.0).size()).is_equal(0)
	assert_int(tower.standing_at(1.0, tower.bounds(), 1.0).size()).is_greater(0)
