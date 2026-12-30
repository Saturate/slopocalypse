extends "res://modules/sites/capture/site_view.gd"
## Capture: a faction's main base (#343). `--view=` road (walking in from its track), gate,
## yard, back or above.

const VIEWS := {
	# View: [from, look at], metres in the site's frame (-z is the front).
	"gate": [Vector3(3.0, 1.7, -36.0), Vector3(-1.0, 1.8, -10.0)],
	"yard": [Vector3(6.0, 1.7, -14.0), Vector3(-8.0, 1.6, 12.0)],
	"back": [Vector3(20.0, 7.9, 19.0), Vector3(-6.0, 0.5, -6.0)],
	"above": [Vector3(-36.0, 32.0, -44.0), Vector3(0.0, 0.0, 0.0)],
}

var _view := "road"


func _ready() -> void:
	kind = "base"
	from_distance = 85.0
	to_distance = 42.0
	look_up = 4.0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--view="):
			_view = arg.trim_prefix("--view=")
	await super()


func _place(share: float) -> void:
	if not VIEWS.has(_view):
		super(share)
		return
	var frame := Transform3D(Basis(Vector3.UP, SiteLayout.site_yaw(_site["toward"])), _site["centre"] as Vector3)
	_camera.global_position = frame * (VIEWS[_view][0] as Vector3)
	_camera.look_at(frame * (VIEWS[_view][1] as Vector3))
