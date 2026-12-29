class_name TransportCar
extends StaticBody3D
## The lorry that takes the group out to a mission and back: parked by the camp's gate, and
## waiting at the drop-off point while a mission runs. Nobody drives it yet; F rides. The voxel
## kit's lorry (`VoxTruck`), solid where it looks solid, so it gives cover and its bed can be
## stood in. The server builds no meshes, only its collision.

## The lorry's look, as `VoxTruck` parameters.
const LOOK := {"seed": 7, "paint": 0, "number": 7, "wear": 0.45, "lamps": 1}
const HEADLIGHT_COLOUR := Color(1.0, 0.9, 0.72)
const HEADLIGHT_ENERGY := 9.0
const HEADLIGHT_RANGE := 24.0
const HEADLIGHT_ANGLE := 36.0
## Tipped down this much, radians, so they light the ground in front and not the horizon.
const HEADLIGHT_DIP := 0.16
## A small lamp under the canvas: from behind, the way in shows at night. It casts no shadow, so
## it ends short of the ground under the floor.
const BED_COLOUR := Color(1.0, 0.82, 0.55)
const BED_ENERGY := 1.1
const BED_RANGE := 2.3
## Where along it someone beside it looks: its middle, this high and this far from its ends.
const LOOKED_AT := 1.2
const OFF_ITS_ENDS := 0.6


func _ready() -> void:
	add_to_group(&"transport_cars")
	for box in VoxTruck.collision(LOOK):
		_add_box(self, box)
	# The canvas hides whoever sits behind it, but stops no bullet.
	var canvas := StaticBody3D.new()
	canvas.name = "Canvas"
	canvas.collision_layer = PhysicsLayers.SIGHT
	canvas.collision_mask = 0
	for box in VoxTruck.cloth_boxes():
		_add_box(canvas, box)
	add_child(canvas)
	if DisplayServer.get_name() == "headless":
		return
	var looks := VoxTruck.new().looks(LOOK)
	looks.name = "Looks"
	add_child(looks)
	for side: int in [1, -1]:
		_add_headlight(side)
	var bed := OmniLight3D.new()
	bed.name = "BedLamp"
	bed.light_color = BED_COLOUR
	bed.light_energy = BED_ENERGY
	bed.omni_range = BED_RANGE
	bed.position = Vector3(0.0, TruckParts.CANVAS_TOP - 0.35, (TruckParts.BED_BACK + TruckParts.BED_FRONT) / 2.0)
	_count_light(bed)


## How squarely someone with their `eye` here, looking `forward`, faces it: 1 straight at it, -1
## when it is more than `reach` metres from its side. Up in its bed they are as good as facing it.
func faced_by(eye: Vector3, forward: Vector3, reach: float) -> float:
	var here := to_local(eye)
	if absf(here.x) < TruckParts.HALF_WIDE and here.y > TruckParts.BED and here.z > TruckParts.BED_BACK and here.z < TruckParts.BED_FRONT:
		return 1.0
	var beside := clampf(here.z, TruckParts.TAIL + OFF_ITS_ENDS, TruckParts.NOSE - OFF_ITS_ENDS)
	var to := to_global(Vector3(0.0, LOOKED_AT, beside)) - eye
	return forward.dot(to.normalized()) if to.length() < reach + TruckParts.HALF_WIDE else -1.0


func _add_headlight(side: int) -> void:
	var lamp := SpotLight3D.new()
	lamp.name = "HeadlightLeft" if side > 0 else "HeadlightRight"
	lamp.light_color = HEADLIGHT_COLOUR
	lamp.light_energy = HEADLIGHT_ENERGY
	lamp.spot_range = HEADLIGHT_RANGE
	lamp.spot_angle = HEADLIGHT_ANGLE
	# In front of the lens, so its own cage and bumper throw no shadow over the road.
	lamp.position = TruckParts.headlight_at(side) + Vector3(0.0, 0.0, 0.2)
	# A light shines along its -z, and the nose is +z.
	lamp.rotation = Vector3(-HEADLIGHT_DIP, PI, 0.0)
	_count_light(lamp)


## Counted against the light budget (lights module) when it is there.
func _count_light(lamp: Light3D) -> void:
	lamp.add_to_group(&"light_points")
	add_child(lamp)


static func _add_box(body: StaticBody3D, box: AABB) -> void:
	var shape := CollisionShape3D.new()
	var solid := BoxShape3D.new()
	solid.size = box.size
	shape.shape = solid
	shape.position = box.get_center()
	body.add_child(shape)
