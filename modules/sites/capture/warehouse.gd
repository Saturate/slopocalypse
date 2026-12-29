extends "res://modules/sites/capture/site_view.gd"
## Capture: a BLÅGUL warehouse. `--view=` road (walking in from its track), yard, inside,
## aisle, dock or above.

const VIEWS := {
	# View: [from, look at], metres in the site's frame (-z is the front).
	"yard": [Vector3(-17.0, 1.9, -24.0), Vector3(4.0, 3.2, -8.0)],
	"inside": [Vector3(0.0, 2.2, -5.6), Vector3(1.0, 1.6, 12.0)],
	"aisle": [Vector3(-18.5, 2.2, 10.4), Vector3(6.0, 1.6, 7.4)],
	"dock": [Vector3(-16.0, 2.0, 31.0), Vector3(2.0, 2.2, 23.0)],
	"above": [Vector3(-42.0, 34.0, -46.0), Vector3(0.0, 0.0, 0.0)],
}

var _view := "road"


func _ready() -> void:
	kind = "warehouse"
	from_distance = 85.0
	to_distance = 42.0
	look_up = 5.0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--view="):
			_view = arg.trim_prefix("--view=")
	for module: String in ["inventory", "food", "lights"]:
		add_child((load("res://modules/%s/%s_module.gd" % [module, module]) as GDScript).new())
	await super()


func _place(share: float) -> void:
	if not VIEWS.has(_view):
		super(share)
		return
	var centre: Vector3 = _site["centre"]
	var frame := Transform3D(Basis(Vector3.UP, SiteLayout.site_yaw(_site["toward"])), centre)
	_camera.global_position = frame * (VIEWS[_view][0] as Vector3)
	_camera.look_at(frame * (VIEWS[_view][1] as Vector3))
