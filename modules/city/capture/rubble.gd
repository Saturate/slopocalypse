extends Node3D
## Capture setup (--frames 320 --sheet 8): a charge on a house's street wall, then what it tore
## out flying, landing and lying in the street, and close up. The last frame's numbers go to
## `user://rubble.txt`.

const BLAST_AT := 150
const CLOSE_AT := 250
const SETTLED_AT := 510

var _site := CitySite.new()
var _camera := Camera3D.new()
var _frame := 0


func _ready() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.55, 0.68, 0.85)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.76, 0.72, 0.69)
	env.environment.ambient_light_energy = 0.6
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment.ssao_enabled = true
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38.0, 148.0, 0.0)
	sun.light_energy = 1.5
	sun.shadow_enabled = true
	add_child(sun)
	_site.config = Data.load_json("res://modules/city/data/city.json")
	add_child(_site)
	_site.set_process(false)
	_site.lay_ground()
	_site.call(&"_put_up", (_site.plan["buildings"] as Array)[0])
	VoxelChunkedMesh.finish_all()
	add_child(_camera)
	_camera.fov = 60.0
	_look(Vector3(-9.0, 2.6, -16.0), Vector3(-4.0, 2.0, -4.0))


## `from` and `to` in the building's space.
func _look(from: Vector3, to: Vector3) -> void:
	var at := _site.buildings[0].global_transform
	_camera.global_position = at * from
	_camera.look_at(at * to)
	_camera.make_current()


func _process(_delta: float) -> void:
	_frame += 1
	var house := _site.buildings[0]
	var depth := float(house.plan()["depth"])
	if _frame == BLAST_AT:
		Prof.take()
		var rng := RandomNumberGenerator.new()
		rng.seed = 3
		for cut in _site.blast_cuts(house.global_transform * Vector3(-4.5, 1.6, -depth / 2.0), 3.0, _site.config["blast"], rng):
			_site.cut(cut["house"], cut["edits"], cut["around"])
	elif _frame == CLOSE_AT:
		_look(Vector3(-7.0, 1.6, -depth / 2.0 - 5.5), Vector3(-4.3, 0.4, -depth / 2.0 - 0.5))
	elif _frame == SETTLED_AT:
		var pieces: BrokenPieces = _site.get(&"_pieces")
		FileAccess.open("user://rubble.txt", FileAccess.WRITE).store_line("%d pieces, %d moving, since the blast: %s" % [pieces.count(), pieces.moving(), Prof.take()])
