extends Node3D
## Capture setup: a charge's worth of blast on an apartment block's street wall, at the ground
## and two floors up, seen from across the street, then close up into the rooms.

const CITY := "res://modules/city/city_module.gd"
const BLAST_AT := 58
const CLOSE_AT := 80

var _site := CitySite.new()
var _camera := Camera3D.new()
var _frame := 0
var _worst_ms := 0.0


func _ready() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.55, 0.68, 0.85)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.76, 0.72, 0.69)
	env.environment.ambient_light_energy = 0.6
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, 150, 0)
	sun.shadow_enabled = true
	add_child(sun)
	_site.config = (Data.load_json("res://modules/city/data/city.json") as Dictionary)
	add_child(_site)
	_site.set_process(false)
	_site.lay_ground()
	_site.call(&"_put_up", (_site.plan["buildings"] as Array)[0])
	VoxelChunkedMesh.finish_all()
	add_child(_camera)
	_camera.fov = 60.0
	_look(Vector3(-4.0, 4.5, -17.0), Vector3(2.5, 4.5, 0.0))


## `from` and `to` in the building's space.
func _look(from: Vector3, to: Vector3) -> void:
	var at := _site.buildings[0].global_transform
	_camera.global_position = at * from
	_camera.look_at(at * to)
	_camera.make_current()


func _process(_delta: float) -> void:
	_frame += 1
	var depth := float(_site.buildings[0].plan()["depth"])
	if _frame == BLAST_AT:
		var rng := RandomNumberGenerator.new()
		rng.seed = 3
		var blast: Dictionary = _site.config["blast"]
		for local: Vector3 in [Vector3(2.0, 1.2, -depth / 2.0), Vector3(5.5, 7.0, -depth / 2.0)]:
			var t := Time.get_ticks_usec()
			for cut: Dictionary in _site.blast_cuts(_site.buildings[0].global_transform * local, 3.0, blast, rng):
				_site.cut(int(cut["index"]), cut["edits"], cut["around"])
			_worst_ms = maxf(_worst_ms, (Time.get_ticks_usec() - t) / 1000.0)
		var out := FileAccess.open("user://holes.txt", FileAccess.WRITE)
		out.store_line("worst cut, drawing left for later, %.1f ms" % _worst_ms)
	elif _frame == CLOSE_AT:
		_look(Vector3(0.0, 2.2, -depth / 2.0 - 6.0), Vector3(2.8, 2.6, 0.0))
