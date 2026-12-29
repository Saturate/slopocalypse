extends GdUnitTestSuite
## The lorry missions start and end at gives cover where it looks solid, and its bed can be
## walked into from behind.

var _lorry: TransportCar


func before_test() -> void:
	_lorry = auto_free(TransportCar.new())
	add_child(_lorry)
	await get_tree().physics_frame
	await get_tree().physics_frame


func _hit(from: Vector3, to: Vector3, mask: int) -> Node:
	var query := PhysicsRayQueryParameters3D.create(from, to, mask)
	return _lorry.get_world_3d().direct_space_state.intersect_ray(query).get("collider") as Node


func test_the_cab_stops_a_bullet_and_the_canvas_does_not() -> void:
	assert_object(_hit(Vector3(4.0, 1.2, 0.9), Vector3(-4.0, 1.2, 0.9), PhysicsLayers.BULLETS)).is_same(_lorry)
	var over_the_side := TruckParts.RAVE + 0.2
	assert_object(_hit(Vector3(4.0, over_the_side, -1.5), Vector3(-4.0, over_the_side, -1.5), PhysicsLayers.BULLETS)).is_null()


func test_the_canvas_hides_who_sits_behind_it() -> void:
	var head := Vector3(0.7, TruckParts.BED + 1.1, -1.5)
	assert_object(_hit(Vector3(8.0, 1.6, -1.5), head, PhysicsLayers.SOLID | PhysicsLayers.SIGHT)).is_not_null()
	# From behind the way in is open.
	assert_object(_hit(Vector3(0.7, 1.9, -8.0), head, PhysicsLayers.SOLID | PhysicsLayers.SIGHT)).is_null()


func test_nothing_solid_stands_above_the_bonnet() -> void:
	var over := TruckParts.BELT + 0.1
	assert_object(_hit(Vector3(3.0, over, 2.2), Vector3(-3.0, over, 2.2), PhysicsLayers.BULLETS)).is_null()


func test_it_is_faced_at_the_cab_door_at_the_tail_and_from_the_bed() -> void:
	var reach := 2.6
	assert_float(_lorry.faced_by(Vector3(2.6, 1.6, 0.9), Vector3.LEFT, reach)).is_greater(0.95)
	assert_float(_lorry.faced_by(Vector3(0.0, 1.6, -4.8), Vector3.BACK, reach)).is_greater(0.95)
	assert_float(_lorry.faced_by(Vector3(0.0, 2.5, -1.4), Vector3.RIGHT, reach)).is_equal(1.0)
	assert_float(_lorry.faced_by(Vector3(2.6, 1.6, 0.9), Vector3.RIGHT, reach)).is_less(0.0)
	assert_float(_lorry.faced_by(Vector3(7.0, 1.6, 0.9), Vector3.LEFT, reach)).is_equal(-1.0)
