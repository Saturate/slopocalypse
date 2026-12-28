class_name RoofWatch
extends Node
## Client-only: keeps the SkyCover round the camera filled by looking down on the world with a
## few rays a tick, and hands it to the ground's shaders (core/shaders/wet_ground.gdshaderinc).
## Only runs while it is enabled: dry ground needs no roofs.

## `openness` looks this far each way, metres, for things this far over the eye.
const EARSHOT := 1.5
const HEADROOM := 0.2

var config: Dictionary = {}
var cover: SkyCover

var _texture: ImageTexture
var _since_upload := INF


func _ready() -> void:
	cover = SkyCover.new(float(config["size"]), float(config["cell"]))


func _exit_tree() -> void:
	RenderingServer.global_shader_parameter_set(&"roof_area", Vector4.ZERO)


func _physics_process(delta: float) -> void:
	var t := Prof.start()
	var camera := get_viewport().get_camera_3d()
	if camera != null:
		look(camera.global_position, int(config["rays_per_tick"]))
		_since_upload += delta
		if _since_upload >= 1.0 / float(config["uploads_per_second"]):
			_since_upload = 0.0
			upload()
	Prof.stop(&"weather/roofs", t)


## Looks over the next `rays` cells round `eye`.
func look(eye: Vector3, rays: int) -> void:
	cover.move_to(Vector2(eye.x, eye.z))
	var space := get_viewport().world_3d.direct_space_state
	var query := PhysicsRayQueryParameters3D.new()
	query.collision_mask = PhysicsLayers.SOLID
	for cell in cover.next(rays):
		var at := cover.cell_middle(cell)
		query.from = Vector3(at.x, eye.y + float(config["above"]), at.y)
		query.to = Vector3(at.x, eye.y - float(config["below"]), at.y)
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			cover.put(cell, SkyCover.OPEN)
		elif not _moves(hit["collider"]):
			cover.put(cell, (hit["position"] as Vector3).y)


## How much of the sky is open round `eye`, 0 (well inside) to 1: how loud rain is there.
func openness(eye: Vector3) -> float:
	var open := 0
	for x in range(-1, 2):
		for z in range(-1, 2):
			if cover.height_over(Vector2(eye.x + x * EARSHOT, eye.z + z * EARSHOT)) <= eye.y + HEADROOM:
				open += 1
	return open / 9.0


func upload() -> void:
	var image := Image.create_from_data(cover.side, cover.side, false, Image.FORMAT_RF, cover.heights.to_byte_array())
	if _texture == null:
		_texture = ImageTexture.create_from_image(image)
		RenderingServer.global_shader_parameter_set(&"roof_heights", _texture)
	else:
		_texture.update(image)
	var centre := cover.centre()
	RenderingServer.global_shader_parameter_set(&"roof_area", Vector4(centre.x, centre.y, cover.size(), 1.0))


## People and cars leave no dry patch behind where they stood.
static func _moves(collider: Object) -> bool:
	return collider is CharacterBody3D or collider is RigidBody3D
