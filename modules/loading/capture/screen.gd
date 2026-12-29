extends Node3D
## Capture setup: the loading screen through a join (connecting, the map half built, the
## world loading, the ground nearly there), or with `-- --view=failed` a join that failed.

const MODULE := "res://modules/loading/loading_module.gd"
const FRAMES_EACH := 30
const STEPS: Array[Dictionary] = [
	{},
	{"stage": "map", "progress": 0.5},
	{"stage": "world", "progress": -1.0},
	{"stage": "ground", "progress": 0.8},
]

var _frames := 0


func _ready() -> void:
	Net.mode = Net.Mode.CLIENT
	Net.host = "play.example.net"
	var module: Node = (load(MODULE) as GDScript).new()
	add_child(module)
	module.call(&"open")
	if OS.get_cmdline_user_args().has("--view=failed"):
		Net.left.emit(Net.join_help(Net.host, Net.port))


func _process(_delta: float) -> void:
	if _frames % FRAMES_EACH == 0 and _frames > 0 and _frames / FRAMES_EACH < STEPS.size():
		var step := STEPS[_frames / FRAMES_EACH]
		EventBus.publish(&"session.loading", step.merged({"text": "Loading", "place": "Map grassland, seed 1"}))
	_frames += 1
