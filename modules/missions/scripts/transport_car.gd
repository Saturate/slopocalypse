class_name TransportCar
extends StaticBody3D
## The car that takes the group out to a mission and back: parked by the camp's gate, and
## waiting at the drop-off point while a mission runs. Nobody drives it yet; F rides. The voxel
## kit's car (`VoxCar`), sized as a bigger off-roader in army green with a roof rack; solid, so it
## gives cover. The server builds no meshes, only its collision.

## The car's look, as `VoxCar` parameters.
const LOOK := {"seed": 7, "paint": 1, "length": 4.8, "width": 2.15, "wheel_x": 0.9, "wheel_z": 1.6, "wheel_radius": 0.45, "wheel_width": 0.32, "wear": 0.6, "rack": 1}
const LAMP_COLOUR := Color(1.0, 0.86, 0.6)
const LAMP_ENERGY := 1.4
const LAMP_RANGE := 6.0


func _ready() -> void:
	add_to_group(&"transport_cars")
	var length := float(LOOK["length"])
	var width := float(LOOK["width"])
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(width, VoxCar.ROOF, length)
	shape.shape = box
	shape.position.y = VoxCar.ROOF / 2.0
	add_child(shape)
	if DisplayServer.get_name() != "headless":
		var looks := VoxCar.new().looks(LOOK)
		looks.name = "Looks"
		add_child(looks)
	var top := VoxCar.ROOF
	var label := Label3D.new()
	label.text = "Transport"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 40
	label.pixel_size = 0.003
	label.outline_size = 10
	label.position.y = top + 0.4
	label.visibility_range_end = 12.0
	add_child(label)
	# Lit from above so it stands out at night, in the camp and on the road.
	var lamp := OmniLight3D.new()
	lamp.light_color = LAMP_COLOUR
	lamp.light_energy = LAMP_ENERGY
	lamp.omni_range = LAMP_RANGE
	lamp.position.y = top + 1.2
	# Counted against the light budget (lights module) when it is there.
	lamp.add_to_group(&"light_points")
	add_child(lamp)
