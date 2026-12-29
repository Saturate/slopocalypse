extends "res://modules/voxkit/capture/harbour.gd"
## Capture setup (#693): every street prop in the asset library, first in use, then left behind.
## `--frames 600 --sheet 20`.


func _ready() -> void:
	_views.clear()
	for state in VoxStreetProp.STATES.size():
		for kind in VoxStreetProp.KINDS.size():
			_views.append(["Street prop", {"kind": float(kind), "state": float(state), "colour": float((kind + state) % VoxStreetProp.COLOURS.size()), "seed": float(kind + 1)}, 0.6, -0.3])
	super()
