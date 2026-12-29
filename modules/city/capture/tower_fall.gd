extends "res://modules/city/capture/fall.gd"
## Capture setup (--frames 1560 --sheet 12): the city's highest tower loses its columns in the
## street storey, one charge each from the front to the back, and comes down.


func _which(buildings: Array) -> Dictionary:
	var highest: Dictionary = {}
	for b: Dictionary in buildings:
		if b.get("generator", "") == "VoxOffice" and (highest.is_empty() or float((b["params"] as Dictionary)["floors"]) > float((highest["params"] as Dictionary)["floors"])):
			highest = b
	return highest


func _watch(house: CityBuilding) -> void:
	close_at = 1440
	_camera.fov = 75.0
	_camera.global_position = house.global_transform * Vector3(-42.0, 9.0, -62.0)
	_camera.look_at(house.global_transform * Vector3(0.0, 27.0, 0.0))


func _watch_close(house: CityBuilding) -> void:
	_camera.global_position = house.global_transform * Vector3(-24.0, 5.0, -30.0)
	_camera.look_at(house.global_transform * Vector3(0.0, 3.0, 0.0))


func _charge_spots(house: CityBuilding) -> PackedVector3Array:
	var columns: Array = house.plan()["columns"]
	var out := PackedVector3Array()
	for column: AABB in columns:
		out.append(Vector3(column.get_center().x, 1.4, column.get_center().z))
	var spots := Array(out)
	spots.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.z < b.z)
	return PackedVector3Array(spots)
