extends GdUnitTestSuite
## Street lamps stand along the highway out of the camp with their arms over it; a round on
## the bulb puts the lamp out for good (and only the bulb does), and someone joining later
## sees it out too.

const MODULE := "res://modules/lights/lights_module.gd"

var _events: Array[Dictionary] = []


func before_test() -> void:
	_events.clear()
	EventBus.subscribe(&"lights.lamp_broken", _on_broken)


func after_test() -> void:
	EventBus.unsubscribe(&"lights.lamp_broken", _on_broken)


func _on_broken(p: Dictionary) -> void:
	_events.append(p)


func _module() -> Node:
	var module: Node = auto_free((load(MODULE) as GDScript).new())
	add_child(module)
	module.call(&"place", [Transform3D(Basis.IDENTITY, Vector3(0, 0, -10)), Transform3D(Basis(Vector3.UP, PI), Vector3(8, 0, -40))] as Array[Transform3D])
	return module


func _bulb_point(lamp: StreetLamp) -> Vector3:
	# The underside of the bulb, as a round from the street below would strike it.
	var h := float(lamp.config["height"])
	var local := Vector3(float(lamp.config["reach"]), h - VoxStreetLamp.HEAD.y - VoxStreetLamp.BULB_SIZE.y, 0.0)
	return lamp.global_transform * local


func test_lamps_stand_beside_the_road_reaching_over_it() -> void:
	var straight := func(m: float) -> Vector3: return Vector3(0.0, 0.0, -m)
	var flat := func(_x: float, _z: float) -> float: return 2.0
	var spots: Array[Transform3D] = _road_spots(straight, flat, {"first": 10.0, "spacing": 20.0, "count": 3, "side": 5.0})
	assert_int(spots.size()).is_equal(3)
	assert_vector(spots[0].origin).is_equal_approx(Vector3(5.0, 2.0, -10.0), Vector3.ONE * 0.001)
	assert_vector(spots[1].origin).is_equal_approx(Vector3(-5.0, 2.0, -30.0), Vector3.ONE * 0.001)
	# Each arm (+x) points back across the road's middle.
	for spot in spots:
		var arm := spot.basis * Vector3.RIGHT
		assert_float(arm.dot(-Vector3(spot.origin.x, 0, 0).normalized())).is_greater(0.99)


func _road_spots(road_at: Callable, height_at: Callable, road: Dictionary) -> Array[Transform3D]:
	return (load(MODULE) as GDScript).call(&"road_spots", road_at, height_at, road)


func test_a_round_on_the_bulb_puts_the_lamp_out_and_only_the_bulb_does() -> void:
	var module := _module()
	var lamps: Array = module.get(&"lamps")
	var first: StreetLamp = lamps[0]
	var second: StreetLamp = lamps[1]
	# Into the post: nothing.
	EventBus.publish(&"weapon.landed", {"from": Vector3(0, 1, 0), "to": first.global_position + Vector3(0, 2, 0.075), "collider": first})
	assert_array(_events).is_empty()
	assert_bool(first.broken).is_false()
	EventBus.publish(&"weapon.landed", {"from": Vector3(0, 1, 0), "to": _bulb_point(second), "collider": second})
	assert_array(_events).is_equal([{"id": 1}])
	assert_bool(second.broken).is_true()
	assert_bool(second.hits_bulb(_bulb_point(second))).is_false()
	assert_bool(first.broken).is_false()


func test_someone_joining_later_sees_it_out() -> void:
	var module: Node = auto_free((load(MODULE) as GDScript).new())
	add_child(module)
	# The server's word arrives before the world is up here.
	module.call(&"apply_broken", [1])
	module.call(&"place", [Transform3D.IDENTITY, Transform3D(Basis.IDENTITY, Vector3(0, 0, -30))] as Array[Transform3D])
	var lamps: Array = module.get(&"lamps")
	assert_bool((lamps[0] as StreetLamp).broken).is_false()
	assert_bool((lamps[1] as StreetLamp).broken).is_true()


func test_lamps_go_up_wherever_another_module_says() -> void:
	var module: Node = auto_free((load(MODULE) as GDScript).new())
	add_child(module)
	var spots: Array[Transform3D] = [Transform3D(Basis.IDENTITY, Vector3(40, 0.15, 3)), Transform3D(Basis(Vector3.UP, PI), Vector3(52, 0.15, 3))]
	EventBus.publish(&"city.lamp_spots", {"spots": spots})
	var lamps: Array = module.get(&"lamps")
	assert_int(lamps.size()).is_equal(2)
	assert_vector((lamps[1] as StreetLamp).global_position).is_equal_approx(Vector3(52, 0.15, 3), Vector3.ONE * 0.001)
	assert_int((lamps[1] as StreetLamp).lamp_id).is_equal(1)


func test_a_lamp_shines_straight_down_as_wide_as_the_data_says() -> void:
	var lamp: StreetLamp = auto_free(StreetLamp.new())
	lamp.config = {"light_angle": 50.0, "light_range": 12.0}
	lamp._add_light(Color.WHITE)
	var light := lamp.get_node("Light") as SpotLight3D
	assert_vector(-light.transform.basis.z).is_equal_approx(Vector3.DOWN, Vector3.ONE * 0.001)
	assert_float(light.spot_angle).is_equal(50.0)
	assert_float(light.spot_range).is_equal(12.0)


func _drawn(lamp: StreetLamp) -> Array[Mesh]:
	var out: Array[Mesh] = []
	for part: MeshInstance3D in (lamp.get(&"_mesh") as Node3D).get_children():
		out.append(part.mesh)
	return out


func test_lamps_share_their_meshes_and_a_broken_one_leaves_the_others_whole() -> void:
	var lamps: Array[StreetLamp] = []
	for i in 2:
		var lamp: StreetLamp = auto_free(StreetLamp.new())
		lamp.lamp_id = i * StreetLamp.LOOKS
		lamp.set(&"_visual", true)
		add_child(lamp)
		lamps.append(lamp)
	var whole := _drawn(lamps[0])
	assert_array(whole).is_not_empty()
	assert_array(_drawn(lamps[1])).is_equal(whole)
	lamps[0].break_bulb(false)
	assert_int(_drawn(lamps[0]).size()).is_less(whole.size())
	assert_array(_drawn(lamps[1])).is_equal(whole)
