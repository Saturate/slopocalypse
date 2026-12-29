extends "res://modules/city/capture/street.gd"
## Capture setup (#334): the streets with what stands in them: riding down a cycle track,
## along the parked cars of a side street, a bus stop, a courtyard with washing, the square,
## an avenue from a third floor, and a junction with its blue crossing from above.
## Then the painted bicycle at a track's end and a bus stop on an avenue.
## `--frames 540 --sheet 9`.


func _thing(generator: String, kind: int) -> Dictionary:
	for thing: Dictionary in _site.plan["things"]:
		if thing["generator"] == generator and int(thing["params"].get("kind", kind)) == kind:
			return thing
	return {}


func _shot(i: int) -> void:
	var plan := _site.plan
	var street: Rect2 = (plan["streets"] as Array)[2]
	match i:
		0:
			_look(Vector3(street.position.x + 1.2, 1.8, street.position.y + 13.0), Vector3(street.position.x + 2.6, 1.0, street.position.y + 32.0))
		1:
			var side: Rect2 = (plan["streets"] as Array)[1]
			_look(Vector3(side.position.x + 58.0, 1.7, side.get_center().y - 0.8), Vector3(side.position.x + 90.0, 1.4, side.end.y - 0.6))
		2:
			var stop := _thing("VoxStreetProp", VoxStreetProp.BUS_SHELTER)
			var at: Vector3 = stop["at"]
			var out := Basis(Vector3.UP, float(stop["yaw"]))
			_look(at + out * Vector3(3.6, 1.6, 5.2), at + out * Vector3(-0.6, 1.2, 0.0))
		3:
			var washing := _thing("VoxTownLife", VoxTownLife.WASHING)
			var at: Vector3 = washing["at"]
			# From the courtyard's middle side, so no wall stands between.
			var yard := Rect2()
			for one: Rect2 in plan["yards"]:
				if one.has_point(Vector2(at.x, at.z)):
					yard = one
			var from := yard.position + yard.size * Vector2(0.12, 0.15)
			_look(Vector3(from.x, 1.7, from.y), Vector3(at.x, 1.2, at.z))
		4:
			var square: Rect2 = (plan["squares"] as Array)[0]
			_look(Vector3(square.end.x - 2.0, 1.7, square.end.y - 2.0), Vector3(square.position.x + 8.0, 1.5, square.position.y + 8.0))
		7:
			var track: Dictionary = plan["cycle"]["tracks"][1]
			var strip: Rect2 = track["rect"]
			var ride: Vector2 = CycleTracks._riding(track["out"])
			var end := strip.get_center() + ride * (maxf(strip.size.x, strip.size.y) / 2.0 - 2.2)
			_look(Vector3(end.x - ride.x * 4.5, 2.0, end.y - ride.y * 4.5), Vector3(end.x + ride.x * 1.5, 0.0, end.y + ride.y * 1.5))
		8:
			for thing: Dictionary in plan["things"]:
				if thing.has("boarding"):
					var at: Vector3 = thing["at"]
					_look(at + Basis(Vector3.UP, float(thing["yaw"])) * Vector3(6.0, 2.6, 8.0), at)
					break
		5:
			_look(Vector3(street.position.x + 1.0, 9.5, street.position.y + 14.0), Vector3(street.get_center().x + 1.0, 0.0, street.position.y + 46.0))
		6:
			var blue: Rect2 = plan["cycle"]["blue"][0]["rect"]
			var middle := Vector3(blue.get_center().x, 0.0, blue.get_center().y)
			_look(middle + Vector3(6.0, 13.0, 19.0), middle + Vector3(3.0, 0.0, 1.0))
