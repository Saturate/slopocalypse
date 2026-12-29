extends "res://modules/voxkit/capture/medical.gd"
## Capture setup (#573): food and drink. `-- --view=N`:
## 1. to 3. the Danish, BLÅGUL, and Swedish and Norwegian items on the ground
## 4. every icon at its tile size, on dark tiles
## 5. what is left of the ones eaten in bites: whole, half, nearly gone

const SETS: Array[Vector2i] = [Vector2i(0, 14), Vector2i(14, 22), Vector2i(22, 35)]
const COLUMNS := 7
const CELLS: Dictionary[String, Vector2i] = {
	"rugbroed": Vector2i(1, 2), "akva": Vector2i(1, 2), "feltration": Vector2i(2, 1), "koettbollar": Vector2i(1, 2),
	"snabbmiddag": Vector2i(2, 2), "vatten": Vector2i(1, 2), "knaeckebroed": Vector2i(1, 2), "julmust": Vector2i(1, 2),
	"grandiozza": Vector2i(2, 2), "toerrfisk": Vector2i(1, 2),
}


func _ready() -> void:
	_held = 0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--view="):
			_held = int(arg.trim_prefix("--view=")) - 1
	_light()
	add_child(_camera)
	_camera.fov = 30.0
	_camera.current = true
	for i in SETS.size():
		var middle := Vector3(i * 8.0, 0.0, 0.0)
		for kind in range(SETS[i].x, SETS[i].y):
			var n := kind - SETS[i].x
			_place(VoxFood.new().build({"kind": kind}), middle + Vector3((n % COLUMNS - 3) * 0.29, 0.0, floori(float(n) / COLUMNS) * 0.55 - 0.25))
		_views.append([middle + Vector3(0.0, 1.45, 2.05), middle + Vector3(0.0, 0.05, 0.05)])
	_views.append(_views[0])
	var bites := Vector3(-9.0, 0.0, 0.0)
	for i in VoxFood.SHRINKS.size():
		for step in 3:
			_place(VoxFood.new().build({"kind": VoxFood.kind_of(VoxFood.SHRINKS[i]), "left": [1.0, 0.5, 0.2][step]}), bites + Vector3((i * 3 + step - 5.5) * 0.18, 0.0, 0.0))
	_views.append([bites + Vector3(0.0, 0.8, 2.3), bites + Vector3(0.0, 0.1, 0.0)])
	add_child(_panel)
	_draw_panel()
	_show(_held)


func _show(view: int) -> void:
	super._show(view)
	_panel.visible = view == 3


func _draw_panel() -> void:
	var back := ColorRect.new()
	back.color = UiPalette.STEEL_SUNK
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.add_child(back)
	if not ResourceLoader.exists(ICONS):
		return
	var icons := (load(ICONS) as GDScript).new() as Node
	add_child(icons)
	icons.set(&"model_for", func(item: String) -> Node3D:
		var mesh := MeshInstance3D.new()
		mesh.mesh = VoxGenerator.to_mesh(VoxFood.new().build({"kind": VoxFood.kind_of(item)}))
		mesh.set_meta(&"icon_front", true)
		return mesh)
	icons.set(&"cells_for", func(item: String) -> Vector2i: return CELLS.get(item, Vector2i.ONE))
	var at := Vector2(30.0, 30.0)
	for item in VoxFood.MODELS:
		var size := Vector2(CELLS.get(item, Vector2i.ONE)) * CELL
		if at.x + size.x > 1250.0:
			at = Vector2(30.0, at.y + CELL * 2 + 24.0)
		var tile := ColorRect.new()
		tile.color = UiPalette.STEEL
		tile.position = at
		tile.size = size
		_panel.add_child(tile)
		var picture := TextureRect.new()
		picture.position = at
		picture.size = size
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_panel.add_child(picture)
		icons.connect(&"icon_ready", func(ready_item: String) -> void:
			if ready_item == item:
				picture.texture = icons.call(&"icon", item))
		icons.call(&"icon", item)
		at.x += size.x + 18.0
