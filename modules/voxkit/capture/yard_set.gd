extends "res://modules/voxkit/capture/street_set.gd"
## Capture setup (#724): what an armed camp puts in its yard, as the game draws it, on paving in
## the sun. One view every 60 frames: barrier and hut; wire on a wall; generator and
## floodlight; the tents; the sandbags; the boards; a pair of
## gate leaves, one swung open. `--frames 480 --sheet 8`.

const LOOKS: Array[Array] = [
	[Vector3(5.5, 2.4, -9.5), Vector3(0.0, 1.0, 0.0)],
	[Vector3(2.0, 2.7, 15.6), Vector3(-0.2, 2.6, 20.0)],
	[Vector3(3.0, 1.9, 35.2), Vector3(0.0, 1.0, 40.0)],
	[Vector3(6.0, 2.6, 49.0), Vector3(0.0, 1.0, 60.0)],
	[Vector3(-7.5, 4.6, 70.5), Vector3(1.0, 0.8, 62.0)],
	[Vector3(3.4, 2.0, 75.2), Vector3(0.0, 0.4, 80.0)],
	[Vector3(0.6, 1.7, 95.2), Vector3(0.0, 1.6, 100.0)],
	[Vector3(2.4, 2.1, 111.6), Vector3(0.0, 1.1, 120.0)],
]


func _views() -> Array[Array]:
	return LOOKS


func _show() -> void:
	_stand("VoxYardProp", {"kind": 1.0}, Vector3(1.4, 0.0, 0.0), 0.0)
	_stand("VoxYardProp", {"kind": 1.0, "open": 1.0}, Vector3(3.2, 0.0, 6.0), 0.0)
	_stand("VoxYardProp", {"kind": 2.0}, Vector3(-3.6, 0.0, -2.6), -0.35)
	for i in 2:
		_stand("VoxWall", {"kind": 1.0, "width": 6.4, "height": 2.6, "thickness": 0.2, "voxel": 0.1}, Vector3(-3.2 + i * 6.4, 0.0, 20.0), 0.0)
		_stand("VoxYardProp", {"kind": 3.0, "seed": float(i), "length": 6.4}, Vector3(-3.2 + i * 6.4, 2.6, 20.0), 0.0)
	_stand("VoxYardProp", {"kind": 4.0}, Vector3(-0.6, 0.0, 40.0), 0.2)
	_stand("VoxYardProp", {"kind": 7.0}, Vector3(1.9, 0.0, 41.4), 0.4)
	_stand("VoxYardProp", {"kind": 5.0}, Vector3(-1.4, 0.0, 61.0), 0.15)
	_stand("VoxYardProp", {"kind": 6.0}, Vector3(4.0, 0.0, 59.0), -0.3)
	_stand("VoxYardProp", {"kind": 8.0}, Vector3(1.4, 0.0, 80.0), 0.0)
	_stand("VoxBarricade", {"kind": 0.0}, Vector3(-1.9, 0.0, 79.6), 0.2)
	_stand("VoxBarricade", {"kind": 1.0}, Vector3(0.9, 0.0, 83.6), 0.4)
	_stand("VoxWall", {"kind": 1.0, "width": 7.0, "height": 2.8, "thickness": 0.2, "voxel": 0.1}, Vector3(0.0, 0.0, 100.2), 0.0)
	for i in 3:
		_stand("VoxYardProp", {"kind": 9.0, "mark": float(i), "paint": float([0, 2, 1][i])}, Vector3((i - 1) * 2.0, 0.9, 100.06), 0.0)
	_stand("VoxYardProp", {"kind": 0.0}, Vector3(-2.25, 0.0, 120.0), 0.0)
	_stand("VoxYardProp", {"kind": 0.0}, Vector3(4.0, 0.0, 121.8), -1.0)
