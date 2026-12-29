extends Node3D
## Capture setup (--frames 480 --sheet 12, or 1100 for the street once the dust is gone): charges along the foot of a house's street wall,
## the warning, and the front coming down. The last frame's numbers go to `user://fall.txt`.

const CITY := "res://modules/city/city_module.gd"
const FIRST_AT := 60
const EVERY := 6
const ENDS_AT := 470
## Down in the street, the dust gone.
const CLOSE_AT := 1000

var _city: Node = (load(CITY) as GDScript).new()
var _smoke: Node = (load("res://modules/smoke/smoke_module.gd") as GDScript).new()
var _site := CitySite.new()
var _camera := Camera3D.new()
var _frame := 0
var _worst := 0.0
var _last := 0
var _told := PackedStringArray()
var _charges := PackedVector3Array()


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
	add_child(_city)
	add_child(_smoke)
	_site.config = Data.load_json("res://modules/city/data/city.json")
	add_child(_site)
	_site.set_process(false)
	_site.lay_ground()
	_site.call(&"_put_up", _which(_site.plan["buildings"]))
	_city.set(&"site", _site)
	_city.call(&"start_collapsing")
	VoxelChunkedMesh.finish_all()
	add_child(_camera)
	_camera.fov = 62.0
	var house := _site.buildings[0]
	_watch(house)
	_camera.make_current()
	_charges = _charge_spots(house)
	EventBus.subscribe(&"city.building_strains", func(p: Dictionary) -> void: _told.append("%d strains %s" % [_frame, p["box"]]))
	EventBus.subscribe(&"city.building_fell", func(p: Dictionary) -> void:
		for part: Dictionary in p["parts"]:
			_told.append("%d falls %d kg drop %.2f size %s bytes %d" % [_frame, part["kilos"], part["drop"], (part["box"] as AABB).size, (part["edits"] as PackedByteArray).size()]))


func _which(buildings: Array) -> Dictionary:
	return buildings[0]


func _watch(house: CityBuilding) -> void:
	_camera.global_position = house.global_transform * Vector3(-7.0, 2.6, -21.0)
	_camera.look_at(house.global_transform * Vector3(1.0, 6.0, -4.0))


func _watch_close(house: CityBuilding) -> void:
	_camera.global_position = house.global_transform * Vector3(-9.0, 1.7, -16.5)
	_camera.look_at(house.global_transform * Vector3(-1.0, 1.4, -5.0))


## Where the charges go off, one after the other, in the house's space.
func _charge_spots(house: CityBuilding) -> PackedVector3Array:
	var out := PackedVector3Array()
	var half := house.bounds().size.x / 2.0
	var x := -half
	while x < half * 0.5:
		out.append(Vector3(x, 1.0, -float(house.plan()["depth"]) / 2.0))
		x += 2.2
	return out


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	if _frame > FIRST_AT:
		var took := (now - _last) / 1000.0
		if took > 18.0:
			_told.append("%d frame took %.1f ms" % [_frame, took])
			var zones := Prof.take()
			for zone: String in zones:
				if float(zones[zone]["max_ms"]) > 2.0:
					_told.append("    %s %.1f" % [zone, zones[zone]["max_ms"]])
		_worst = maxf(_worst, took)
	_last = now
	_frame += 1
	var house := _site.buildings[0]
	var n := (_frame - FIRST_AT) / EVERY
	if _frame >= FIRST_AT and (_frame - FIRST_AT) % EVERY == 0 and n < _charges.size():
		Net.server_broadcast(&"explosion", {"position": house.global_transform * _charges[n], "radius": 3.0})
	if _frame == CLOSE_AT:
		_watch_close(house)
	if _frame == ENDS_AT:
		var lying: BrokenPieces = _site.get(&"_pieces")
		_told.append("%d pieces, %d moving" % [lying.count(), lying.moving()])
		_told.append("worst frame %.1f ms" % _worst)
		FileAccess.open("user://fall.txt", FileAccess.WRITE).store_string("\n".join(_told))
