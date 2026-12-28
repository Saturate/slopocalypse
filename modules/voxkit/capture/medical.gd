extends Node3D
## Capture setup (#572): medical supplies, severed limbs, and what the inventory and HUD draw of
## them, one view every 30 frames (`--frames 90 --sheet 3`):
## 1. the seven supplies on the ground
## 2. arms and legs, in a player's cloth and in a soldier's
## 3. on a dark panel: every item's icon at its tile size, the body figure sound, hurt and badly
##    hurt, and the condition signs at 48, 32 and 24 pixels
## `-- --view=N` holds view N (from 1) for a full-size picture.

const STEP := 30
## The inventory draws the icons; without it that row is left out.
const ICONS := "res://modules/inventory/scripts/item_icons.gd"
const CELL := 64

var _camera := Camera3D.new()
var _views: Array[Array] = []
var _panel := CanvasLayer.new()
var _ticks := 0
var _held := -1


class Signs extends Control:
	func _draw() -> void:
		for row in 3:
			var pixels: float = [48.0, 32.0, 24.0][row]
			for i in ConditionIcons.ALL.size():
				ConditionIcons.draw(self, ConditionIcons.ALL[i], Vector2(30.0 + i * 62.0, 30.0 + row * 56.0), pixels)


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--view="):
			_held = int(arg.trim_prefix("--view=")) - 1
	_light()
	add_child(_camera)
	_camera.fov = 30.0
	_camera.current = true
	for kind in VoxMedical.KINDS.size():
		_place(VoxMedical.new().build({"kind": kind}), Vector3((kind - 3) * 0.27, 0.0, 0.0))
	_views.append([Vector3(0.0, 0.75, 2.0), Vector3(0.0, 0.09, 0.0)])
	var limbs := Vector3(6.0, 0.0, 0.0)
	for i in 4:
		var limb := _place(VoxLimb.new().build({"kind": i % 2, "cloth": i / 2}), limbs + Vector3((i - 1.5) * 0.5 - 0.1, 0.06, -0.15))
		limb.basis = Basis(Vector3.UP, -0.5) * Basis(Vector3.RIGHT, PI / 2.0) * Basis(Vector3.UP, PI / 2.0)
	_views.append([limbs + Vector3(0.0, 1.9, 1.9), limbs + Vector3(0.0, 0.0, 0.0)])
	_views.append(_views[1])
	add_child(_panel)
	_draw_panel()
	_show(maxi(_held, 0))


func _process(_delta: float) -> void:
	_ticks += 1
	if _held < 0:
		_show(clampi(floori(float(_ticks - 1) / STEP), 0, _views.size() - 1))


func _show(view: int) -> void:
	_camera.global_position = _views[view][0]
	_camera.look_at(_views[view][1])
	_panel.visible = view == 2


func _draw_panel() -> void:
	var back := ColorRect.new()
	back.color = UiPalette.STEEL_SUNK
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.add_child(back)
	if ResourceLoader.exists(ICONS):
		_draw_icons()
	var states: Array[Dictionary] = [
		{},
		{&"left_arm": {"left": 0.6, "conditions": [ConditionIcons.LIGHT_BLEEDING]}, &"chest": {"left": 0.8}, &"right_leg": {"left": 0.3, "conditions": [ConditionIcons.FRACTURE, ConditionIcons.PAIN]}},
		{&"head": {"left": 0.5, "conditions": [ConditionIcons.PAIN]}, &"right_arm": {"left": 0.0, "conditions": [ConditionIcons.HEAVY_BLEEDING, ConditionIcons.FRACTURE]}, &"stomach": {"left": 0.0, "conditions": [ConditionIcons.LIGHT_BLEEDING]}, &"left_leg": {"gone": true, "conditions": [ConditionIcons.HEAVY_BLEEDING]}, &"chest": {"left": 0.35}},
	]
	for i in states.size():
		var figure := BodyFigure.new()
		figure.position = Vector2(40.0 + i * 260.0, 210.0)
		figure.size = Vector2(240.0, 380.0)
		figure.state = states[i]
		if i == 1:
			figure.lit = BodyFigure.RIGHT_LEG
		_panel.add_child(figure)
	var signs := Signs.new()
	signs.position = Vector2(840.0, 260.0)
	_panel.add_child(signs)


func _draw_icons() -> void:
	var icons := (load(ICONS) as GDScript).new() as Node
	add_child(icons)
	var cells: Dictionary[String, Vector2i] = {"splint": Vector2i(1, 2), "surgery_kit": Vector2i(2, 2), "first_aid": Vector2i(2, 2), "limb_arm": Vector2i(1, 2), "limb_leg": Vector2i(2, 2)}
	icons.set(&"model_for", func(item: String) -> Node3D:
		var mesh := MeshInstance3D.new()
		var limb := VoxLimb.kind_of(item)
		mesh.mesh = VoxGenerator.to_mesh(VoxLimb.new().build({"kind": limb}) if limb >= 0 else VoxMedical.new().build({"kind": VoxMedical.kind_of(item)}))
		return mesh)
	icons.set(&"cells_for", func(item: String) -> Vector2i: return cells.get(item, Vector2i.ONE))
	var x := 40.0
	for item: String in VoxMedical.MODELS + VoxLimb.MODELS:
		var size := Vector2(cells.get(item, Vector2i.ONE)) * CELL
		var tile := ColorRect.new()
		tile.color = UiPalette.STEEL
		tile.position = Vector2(x, 40.0)
		tile.size = size
		_panel.add_child(tile)
		var picture := TextureRect.new()
		picture.position = tile.position
		_panel.add_child(picture)
		icons.connect(&"icon_ready", func(ready_item: String) -> void:
			if ready_item == item:
				picture.texture = icons.call(&"icon", item))
		icons.call(&"icon", item)
		x += size.x + 16.0


## A model standing at `at`, its front turned to the camera with one side showing.
func _place(model: VoxelModel, at: Vector3) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.mesh = VoxGenerator.to_mesh(model)
	mesh.material_override = VoxGenerator.material()
	add_child(mesh)
	mesh.global_position = at
	mesh.rotation.y = PI + deg_to_rad(-22.0)
	return mesh


func _light() -> void:
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(40.0, 40.0)
	ground.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.42, 0.42, 0.4)
	ground.material_override = mat
	add_child(ground)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.62, 0.7, 0.78)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.7, 0.72, 0.75)
	e.ambient_light_energy = 0.6
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50.0, -30.0, 0.0)
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	add_child(sun)
