class_name BlastMarks
extends Node3D
## Client-only: the soot a blast leaves on the ground and in its crater, a decal each. They fade
## after a while, and past `most` the oldest goes (explosions.json `scorch`).

const TEXTURE_SIZE := 64
## Pixels to a block of soot: it keeps to the game's voxel look instead of a smooth blot.
const CELL := 2
const SEED := 276
## Soot is solid out to this share of the mark, then breaks up toward its edge.
const SOLID := 0.6
## Metres it reaches over the surface: enough for rough ground, too little to blacken a
## ceiling, a car driving over it or more of a person than their boots.
const ABOVE := 0.4
## Metres it reaches into a floor: less than its thickness, so the storey below stays clean.
const INTO_FLOOR := 0.15
## Soot lies on what faces up, more or less: not down the side of a wall.
const NORMAL_FADE := 0.25

static var _soot: ImageTexture

var config: Dictionary = {}

var _marks: Array[Decal] = []


## Soot on a surface at `at` facing `normal`; `digs` where the blast leaves a crater, which the
## soot then reaches down into.
func add(at: Vector3, normal: Vector3, radius: float, digs: bool) -> Decal:
	var most := int(config["most"])
	if most <= 0:
		return null
	while _marks.size() >= most:
		var oldest: Decal = _marks.pop_front()
		if is_instance_valid(oldest):
			oldest.queue_free()
	var size := radius * float(config["size"])
	var mark := Decal.new()
	mark.texture_albedo = soot()
	mark.modulate = Color(1.0, 1.0, 1.0, float(config["darkness"]))
	var below := radius if digs else INTO_FLOOR
	mark.size = Vector3(size * 2.0, ABOVE + below, size * 2.0)
	mark.normal_fade = 0.0 if digs else NORMAL_FADE
	mark.upper_fade = 0.05
	mark.lower_fade = 0.05
	mark.cull_mask = 0xFFFFF & ~(RenderLayers.NO_DECALS | RenderLayers.FIRST_PERSON)
	add_child(mark)
	var up := normal.normalized()
	# Turned at random, so marks side by side don't look stamped.
	mark.global_basis = Basis(Quaternion(Vector3.UP, up)) * Basis(Vector3.UP, randf() * TAU)
	mark.global_position = at + up * (ABOVE - below) * 0.5
	_marks.append(mark)
	var fade := mark.create_tween()
	fade.tween_interval(float(config["seconds"]))
	fade.tween_property(mark, "modulate:a", 0.0, float(config["fade_seconds"]))
	fade.tween_callback(func() -> void:
		_marks.erase(mark)
		mark.queue_free())
	return mark


func count() -> int:
	return _marks.size()


## Blocks of near-black that thin out toward the edge.
static func soot() -> ImageTexture:
	if _soot != null:
		return _soot
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var image := Image.create_empty(TEXTURE_SIZE, TEXTURE_SIZE, false, Image.FORMAT_RGBA8)
	var cells := TEXTURE_SIZE / CELL
	for y in cells:
		for x in cells:
			var out := (Vector2(x + 0.5, y + 0.5) / cells - Vector2.ONE * 0.5).length() * 2.0
			var left := clampf(1.0 - (out - SOLID) / (1.0 - SOLID), 0.0, 1.0)
			var alpha := left if rng.randf() < left + 0.15 and out < 1.0 else 0.0
			var shade := rng.randf_range(0.02, 0.07)
			image.fill_rect(Rect2i(x * CELL, y * CELL, CELL, CELL), Color(shade, shade * 0.9, shade * 0.8, alpha))
	_soot = ImageTexture.create_from_image(image)
	return _soot
