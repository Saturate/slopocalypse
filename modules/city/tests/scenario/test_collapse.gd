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


func _new_site() -> CitySite:
	var site: CitySite = auto_free(CitySite.new())
	site.config = (Data.load_json("res://modules/city/data/city.json") as Dictionary)
	add_child(site)
	site.set_process(false)
	site.call(&"_put_up", (site.plan["buildings"] as Array)[0])
	return site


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
	var late := _new_site()
	late.cut("b0", _site.houses["b0"].edits())
	assert_int(late.houses["b0"].model.grid_hash()).is_equal(_site.houses["b0"].model.grid_hash())


func test_one_hole_in_a_front_brings_nothing_down() -> void:
	var house := _site.buildings[0]
	Net.server_broadcast(&"explosion", {"position": house.global_transform * Vector3(house.bounds().size.x * 0.2, 5.0, -float(house.plan()["depth"]) / 2.0), "radius": 2.0})
	var left := house.model.voxel_count()
	await _until_quiet()
	var gone := left - house.model.voxel_count()
	assert_int(gone).is_less(3000)


func test_whoever_is_under_it_is_hurt_and_who_is_not_is_not() -> void:
	var house := _site.buildings[0]
	var under := _person(house.global_transform * Vector3(0.0, 0.1, 0.0))
	var away := _person(house.global_transform * Vector3(0.0, 0.1, 30.0))
	await get_tree().physics_frame
	await get_tree().physics_frame
	_collapse().call(&"_crush", "b0", {"box": AABB(Vector3(-2.0, 2.6, -2.0), Vector3(4.0, 0.3, 4.0)), "drop": 2.6, "kilos": 9000.0})
	assert_float(under.health).is_less(under.max_health)
	assert_float(away.health).is_equal(away.max_health)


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
