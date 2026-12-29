extends Node3D
## Capture setup (#710): every vest and everything for the head on people, close up from the
## front, the back and the side, then crouching and lying on the ground as loot.
##   node tools/capture.ts --setup res://modules/armour/capture/armour_set.gd
##     --out screenshots/armour-set.png --frames 300 --sheet 5
## `-- --far` looks at them from 30 m, as large as on a full HD screen; `-- --close` at two at a time; `-- --moving` has them walk, aim
## down and up, and crawl instead.

const ARMOUR := preload("res://modules/armour/armour_module.gd")
const PLAYER := "res://modules/player/scenes/player.tscn"
const APART := 0.78
const EACH := 60
const VIEWS: Array[Dictionary] = [
	{"turn": 0.0}, {"turn": PI}, {"turn": 1.2}, {"turn": 0.5, "crouch": true}, {"loot": true},
]
const HEADS: Array[String] = ["cap_soft", "", "helmet_light", "helmet_light", "helmet_light", "helmet_heavy"]

const MOVING: Array[Dictionary] = [
	{"turn": 0.6, "walk": 1.0}, {"turn": 1.6, "walk": 1.0}, {"turn": 0.4, "look": -0.9}, {"turn": 2.6, "look": 0.8}, {"turn": 0.9, "walk": 0.5, "crawl": true},
]
const CLOSE: Array[Dictionary] = [
	{"turn": 0.35, "pair": 0}, {"turn": 0.35, "pair": 1}, {"turn": 0.35, "pair": 2}, {"turn": 2.5, "pair": 1}, {"turn": 2.5, "pair": 2}, {"turn": 1.5, "pair": 2},
]
const FAR := 30.0
## 70 degrees over 1080 lines, seen through the 360 of a picture on the sheet.
const FAR_FOV := 26.3
const WALK := 3.0

var _views := VIEWS
var _far := OS.get_cmdline_user_args().has("--far")
var _camera := Camera3D.new()
var _people: Array[PlayerController] = []
var _loot := Node3D.new()
var _ticks := 0


func _ready() -> void:
	_light()
	add_child(_camera)
	_camera.current = true
	_camera.fov = 25.0
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * 40.0
	ground.mesh = plane
	var look := StandardMaterial3D.new()
	look.albedo_color = Color(0.45, 0.45, 0.43)
	ground.material_override = look
	add_child(ground)
	var armour := ARMOUR.new()
	add_child(armour)
	add_child(_loot)
	for i in ArmourShape.VESTS.size():
		var body: PlayerController = (load(PLAYER) as PackedScene).instantiate()
		body.set_meta(&"peer_id", -100 - i)
		body.set_meta(&"team", "enemies")
		body.set_meta(&"faction", "militia")
		PlayerController.hold_still(body)
		add_child(body)
		body.global_position = Vector3((i - 2.5) * APART, 0.0, 0.0)
		var animator := PlayerBodyAnimator.new()
		animator.name = "BodyAnimator"
		animator.player = body
		body.add_child(animator)
		var worn := {"armour": ArmourShape.VESTS[i]}
		if not HEADS[i].is_empty():
			worn["helmet"] = HEADS[i]
		WornArmour.show_on(body, worn)
		_people.append(body)
		_lay(armour, ArmourShape.VESTS[i], Vector3((i - 2.5) * APART, 0.0, 0.2))
	for i in ArmourShape.HEADGEAR.size():
		_lay(armour, ArmourShape.HEADGEAR[i], Vector3((i - 1) * APART, 0.0 if ArmourShape.HEADGEAR[i] == "cap_soft" else 0.12, 0.8))
	if OS.get_cmdline_user_args().has("--moving"):
		_views = MOVING
	elif OS.get_cmdline_user_args().has("--close"):
		_views = CLOSE
	_see(_views[0])


func _lay(armour: Node, item: String, at: Vector3) -> void:
	var model: Node3D = armour.call(&"lying", item) if item != "cap_soft" else WornArmour.model_of(item)
	model.position += at
	_loot.add_child(model)


func _process(_delta: float) -> void:
	_ticks += 1
	# Halfway between two pictures, so a pose has settled by the next.
	var view := (_ticks - EACH / 2) / EACH
	if (_ticks - EACH / 2) % EACH == 0 and view > 0 and view < _views.size():
		_see(_views[view])


func _see(view: Dictionary) -> void:
	var loot := view.has("loot")
	_loot.visible = loot
	for body in _people:
		body.visible = not loot
		body.rotation.y = PI + float(view.get("turn", 0.0))
		body.intent().crouch = view.has("crouch")
		body.limits.crawling = view.has("crawl")
		body.velocity = -body.global_basis.z * WALK * float(view.get("walk", 0.0))
		(body.get_node(^"Head") as Node3D).rotation.x = float(view.get("look", 0.0))
	_camera.global_position = Vector3(0.0, 2.1, 2.9) if loot else Vector3(0.0, 1.55, 5.9)
	_camera.fov = 48.0 if loot else 27.0
	if _far and not loot:
		_camera.fov = FAR_FOV
		_camera.global_position = Vector3(0.0, 1.7, FAR)
	_camera.look_at(Vector3(0.0, 0.05, 0.4) if loot else Vector3(0.0, 1.0 if view.has("crouch") else 1.3, 0.0))
	if view.has("pair"):
		var middle := Vector3((float(view["pair"]) * 2.0 - 2.0) * APART, 1.45, 0.0)
		_camera.fov = 24.0
		_camera.global_position = middle + Vector3(0.0, 0.1, 2.6)
		_camera.look_at(middle)


func _light() -> void:
	var world := WorldEnvironment.new()
	var air := Environment.new()
	air.background_mode = Environment.BG_COLOR
	air.background_color = Color(0.62, 0.7, 0.78)
	air.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	air.ambient_light_color = Color(0.7, 0.72, 0.75)
	air.ambient_light_energy = 0.6
	world.environment = air
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45.0, -30.0, 0.0)
	sun.shadow_enabled = true
	add_child(sun)
