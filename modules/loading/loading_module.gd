extends Node
## Loading: covers the screen from the moment a player's session starts until they stand in
## the world, says what is going on and how far it is, and shows why when joining fails.
## Nothing on a server, a headless run or a bot (a playtest's client is one: `--loading-screen`
## brings it up there too). Which stage it is comes from
## `session.loading` ({stage, progress, place}, and an empty `text` once the world is loaded).

const CONFIG := "res://modules/loading/data/loading.json"
const TIPS := "res://modules/loading/data/tips.json"
const REQUIRED := {"stages": TYPE_ARRAY, "settle_frames": TYPE_FLOAT, "fade_seconds": TYPE_FLOAT, "body_wait_seconds": TYPE_FLOAT, "stripe_seconds": TYPE_FLOAT, "build_ms": TYPE_FLOAT, "build_wait_seconds": TYPE_FLOAT}

## Puts the screen up for a client nobody sits at.
const ASKED_FOR := "--loading-screen"

var screen: LoadingScreen
var _went_through: Array[String] = []


func _ready() -> void:
	var asked := OS.get_cmdline_user_args().has(ASKED_FOR) and DisplayServer.get_name() != "headless"
	if (Net.interactive or asked) and Net.has_local_player():
		open()


## Puts the screen up over the session.
func open() -> void:
	var config: Variant = Data.load_json(CONFIG)
	var tips: Variant = Data.load_json(TIPS)
	if not (config is Dictionary and Data.require(CONFIG, config, REQUIRED) and tips is Dictionary and Data.require(TIPS, tips, {"tips": TYPE_ARRAY})):
		return
	screen = LoadingScreen.new()
	screen.name = "LoadingScreen"
	screen.config = config
	screen.tips = tips["tips"]
	screen.stage_over.connect(func(id: StringName) -> void: _went_through.append(String(id)))
	add_child(screen)
	# The plain card says the same things; it is there for when this module is not.
	var overlay := get_tree().get_first_node_in_group(&"session_overlay") as SessionOverlay
	if overlay != null:
		overlay.shows_loading_card = false


## The stages the screen has been through, in order (for playtests).
func went_through() -> Array[String]:
	return _went_through
