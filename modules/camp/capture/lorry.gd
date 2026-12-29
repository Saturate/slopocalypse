extends "res://modules/camp/capture/camp_view.gd"
## Capture setup (#712): the lorry in the camp by day, then at night by its own lamps: from the
## players' car, from its tail and from in front of its headlights. `--frames 540 --sheet 6`.

## Metres in the lorry's own frame (nose +Z): where the camera stands and where it looks.
const VIEWS: Array[Array] = [
	[Vector3(7.0, 1.7, 6.5), Vector3(0.0, 1.2, 0.0)],
	[Vector3(-1.8, 1.7, -7.0), Vector3(0.0, 1.4, 0.0)],
	[Vector3(3.5, 1.7, 6.2), Vector3(-0.5, 1.0, 1.0)],
]
const TICKS := 90
const HOURS: Array[float] = [13.0, 23.0]

var _ticks := 0
var _lighting := DayLighting.new()
var _clock := DayClock.from_data()


func _ready() -> void:
	await super()
	var world := get_node("World")
	add_child((load("res://modules/lights/lights_module.gd") as GDScript).new())
	add_child(_lighting)
	_lighting.attach(world.get_node("Sun") as DirectionalLight3D, (world.get_node("Environment") as WorldEnvironment).environment)
	_lighting.use(LightLook.named("clean"))


func _process(_delta: float) -> void:
	if _camp == null or not _lighting.is_inside_tree():
		return
	var shot := mini(_ticks / TICKS, VIEWS.size() * HOURS.size() - 1)
	if _ticks % TICKS == 0:
		_clock.set_hour(HOURS[shot / VIEWS.size()])
		_lighting.apply(_clock)
		EventBus.publish(&"daytime.hour", {"hour": _clock.hour, "daylight": _clock.daylight()})
	var lorry := _camp.spot("transport")
	var view: Array = VIEWS[shot % VIEWS.size()]
	_camera.look_at_from_position(lorry * (view[0] as Vector3), lorry * (view[1] as Vector3))
	_ticks += 1
