class_name GrassPress
extends RefCounted
## Where the grass round the camera has been pressed down, for the grass shader: a texture
## that wraps round as the camera moves, each texel holding which way and how hard it was
## pushed, when, and how long it takes to stand again. The shader lets it rise by itself, so
## only what moves costs anything here. Blasts reach too many texels for that and go to the
## shader as a short list instead.

const REQUIRED := {"groups": TYPE_DICTIONARY, "blast_reach": TYPE_FLOAT, "blast_seconds": TYPE_FLOAT}
const GROUP := {"seconds": TYPE_FLOAT, "lean": TYPE_FLOAT}
## Texels to a side, and metres between them.
const SIDE := 256
const STEP := 0.25
const SIZE := SIDE * STEP
## The texture follows the camera this many metres at a time.
const SHIFT := 1.0
## Times are kept as half floats, which are fine enough only while small. Past FORGET seconds
## the clock starts again and everything is forgotten, as soon as nothing that lasts (over
## LASTING seconds) is still down, and past FORGET_ANYWAY whatever is.
const FORGET := 500.0
const FORGET_ANYWAY := 1000.0
const LASTING := 5.0
const MOVED := 0.05
## Something standing still is pressed in again this often. Less than the shortest `seconds`
## times HELD, or the grass would rise and fall round it.
const AGAIN := 0.5
## Share of its time pressed grass lies still before it starts to rise.
const HELD := 0.35
## Higher over the ground than this, a thing touches no grass.
const CLEAR := 0.9
const MAX_BLASTS := 4
## A press this share as hard as what lies there, and gone sooner, leaves it alone.
const NEARLY := 0.6

var texture: ImageTexture
var now := 0.0
## The texture's low corner on the ground, metres.
var corner := Vector2.INF
## (x, z, reach, when).
var blasts := PackedVector4Array()

var _cfg: Dictionary
var _image: Image
var _dirty := false
## When the last lasting press will have risen.
var _down_until := 0.0
## Instance id -> (x, z, when it was last pressed in).
var _last: Dictionary[int, Vector3] = {}


## Null when `cfg` (world.json `grass.press`) lacks something.
static func create(cfg: Dictionary, where: String) -> GrassPress:
	if not Data.require(where, cfg, REQUIRED):
		return null
	var groups: Dictionary = cfg["groups"]
	for group: String in groups:
		if not groups[group] is Dictionary or not Data.require("%s groups.%s" % [where, group], groups[group], GROUP):
			return null
	var out := GrassPress.new()
	out._cfg = cfg
	out._image = Image.create_empty(SIDE, SIDE, false, Image.FORMAT_RGBAH)
	out.texture = ImageTexture.create_from_image(out._image)
	return out


func _forget() -> void:
	_image.fill(Color(0.0, 0.0, 0.0, 0.0))
	_last.clear()
	blasts.clear()
	_down_until = 0.0
	_dirty = true


## Moves time on and the texture along with `eye`.
func step(delta: float, eye: Vector3) -> void:
	now += delta
	if now > FORGET_ANYWAY or (now > FORGET and now > _down_until):
		now = 0.0
		_forget()
	while not blasts.is_empty() and now - blasts[0].w > float(_cfg["blast_seconds"]):
		blasts.remove_at(0)
	var to := ((Vector2(eye.x, eye.z) - Vector2.ONE * SIZE / 2.0) / SHIFT).floor() * SHIFT
	if to == corner:
		return
	if not corner.is_finite() or maxf(absf(to.x - corner.x), absf(to.y - corner.y)) >= SIZE:
		_forget()
	else:
		_clear_strips(to)
	corner = to


## What comes into reach held the ground on the far side of the texture until now.
func _clear_strips(to: Vector2) -> void:
	var moved := Vector2i(((to - corner) / STEP).round())
	var old := _texel(corner)
	for axis: int in 2:
		var count := absi(moved[axis])
		var first := old[axis] if moved[axis] > 0 else old[axis] - count
		for k in count:
			var line := posmod(first + k, SIDE)
			_image.fill_rect(Rect2i(line, 0, 1, SIDE) if axis == 0 else Rect2i(0, line, SIDE, 1), Color(0.0, 0.0, 0.0, 0.0))
	_dirty = _dirty or moved != Vector2i.ZERO


static func _texel(at: Vector2) -> Vector2i:
	return Vector2i((at / STEP).round())


## Sends what changed to the graphics card.
func upload() -> void:
	if _dirty:
		texture.update(_image)
		_dirty = false


## Presses the grass under every member of the data's groups that moved or has stood there a
## while. `ground` gives the ground's height at (x, z).
func press_groups(tree: SceneTree, ground: Callable) -> void:
	var groups: Dictionary = _cfg["groups"]
	for group: String in groups:
		for node in tree.get_nodes_in_group(group):
			if node is Node3D and _stands_there(node):
				_press_node(node, groups[group], ground)


## Someone in a car is hidden where they got in, and the dead are pressed in where their
## corpse lies.
static func _stands_there(node: Node3D) -> bool:
	return node.is_visible_in_tree() and not node.get_meta(&"dead", false)


func _press_node(node: Node3D, how: Dictionary, ground: Callable) -> void:
	var id := node.get_instance_id()
	var last: Vector3 = _last.get(id, Vector3.INF)
	# Each at its own pace, or everything lying about would be pressed in again in one frame.
	var again := AGAIN * (0.7 + 0.3 * float(id % 16) / 15.0)
	var at := node.global_position
	if node.has_method(&"lying_at") and covers(Vector2(at.x, at.z)):
		# A body rolls away from its node, and asking where it lies goes over all its bones.
		if last.is_finite() and now - last.z < again:
			return
		at = node.call(&"lying_at")
		_last[id] = Vector3(at.x, at.z, now)
	var flat := Vector2(at.x, at.z)
	if not covers(flat):
		return
	if last.is_finite() and flat.distance_to(Vector2(last.x, last.y)) < MOVED and now - last.z < again:
		return
	_last[id] = Vector3(flat.x, flat.y, now)
	if at.y - float(ground.call(at.x, at.z)) > CLEAR:
		return
	if how.has("wheels"):
		var nose := Vector2(node.global_basis.z.x, node.global_basis.z.z).normalized()
		var reversing := last.is_finite() and (flat - Vector2(last.x, last.y)).dot(nose) < 0.0
		roll(flat, -nose if reversing else nose, how)
	else:
		push(flat, float(how.get("radius", 0.5)), float(how["lean"]), float(how["seconds"]))


func covers(at: Vector2) -> bool:
	return corner.is_finite() and Rect2(corner, Vector2.ONE * SIZE).grow(-3.0).has_point(at)


## Pushes the grass away from `at`, hardest in the middle.
func push(at: Vector2, radius: float, lean: float, seconds: float) -> void:
	var low := _texel(at - Vector2.ONE * radius)
	var high := _texel(at + Vector2.ONE * radius)
	for j in range(low.y, high.y + 1):
		for i in range(low.x, high.x + 1):
			var out := Vector2(i, j) * STEP - at
			var share := out.length() / radius
			if share < 1.0:
				_press(i, j, out.normalized() if share > 0.01 else Vector2.RIGHT, lean * (1.0 - share * share), seconds)


## A car at `at` going `ahead`: flat under its wheels for a long while, bent under the rest.
func roll(at: Vector2, ahead: Vector2, how: Dictionary) -> void:
	var half := Vector2(float(how.get("width", 1.9)), float(how.get("length", 4.2))) / 2.0
	var wheels := float(how["wheels"])
	var tyre := float(how.get("tyre", 0.2))
	var reach := half.length()
	var low := _texel(at - Vector2.ONE * reach)
	var high := _texel(at + Vector2.ONE * reach)
	for j in range(low.y, high.y + 1):
		for i in range(low.x, high.x + 1):
			var out := Vector2(i, j) * STEP - at
			var across := absf(out.cross(ahead))
			if across > half.x or absf(out.dot(ahead)) > half.y:
				continue
			if absf(across - wheels) < tyre:
				_press(i, j, ahead, 1.0, float(how.get("track_seconds", how["seconds"])))
			else:
				_press(i, j, ahead, float(how["lean"]), float(how["seconds"]))


## Grass already pressed harder than this stays as it is, and so does what is nearly as flat
## and will lie longer: a step on a wheel track must not lift it.
func _press(i: int, j: int, way: Vector2, hard: float, seconds: float) -> void:
	var x := posmod(i, SIDE)
	var y := posmod(j, SIDE)
	var there := _image.get_pixel(x, y)
	var still := left(there)
	if still > hard + 0.01 or (still > hard * NEARLY and there.b + there.a > now + seconds + 0.5):
		return
	if seconds > LASTING:
		_down_until = maxf(_down_until, now + seconds)
	_image.set_pixel(x, y, Color(way.x * hard, way.y * hard, now, seconds))
	_dirty = true


## How hard a texel still presses, 0 to 1 (`pressed_at` in the shader).
func left(texel: Color) -> float:
	if texel.a <= 0.0:
		return 0.0
	return Vector2(texel.r, texel.g).length() * (1.0 - smoothstep(HELD, 1.0, (now - texel.b) / texel.a))


## How hard the grass at (x, z) is pressed now, blasts left out.
func pressed(x: float, z: float) -> float:
	if not covers(Vector2(x, z)):
		return 0.0
	var texel := _texel(Vector2(x, z))
	return left(_image.get_pixel(posmod(texel.x, SIDE), posmod(texel.y, SIDE)))


## A blast `above` metres over the ground reaches less of it, and none from high enough.
func blast(at: Vector3, radius: float, above := 0.0) -> void:
	var reach := radius * float(_cfg["blast_reach"])
	if above >= reach:
		return
	reach = sqrt(reach * reach - maxf(above, 0.0) * maxf(above, 0.0))
	_down_until = maxf(_down_until, now + float(_cfg["blast_seconds"]))
	if blasts.size() >= MAX_BLASTS:
		blasts.remove_at(0)
	blasts.append(Vector4(at.x, at.z, reach, now))
