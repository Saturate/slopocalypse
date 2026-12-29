class_name MissionBuilding
extends StaticBody3D
## A building in a mission zone: the voxel kit's shed (plank walls, a door, windows, a metal
## roof) with walk-in collision. Built the same on every instance from its layout entry (see
## `MissionLayout`). The door is on the local -Z side.
##
## Only the server changes its voxels, as integer edits in the model's own cells (see
## `voxkit_core::edits`): clients apply the edits it sends, and the entry keeps the log, so the
## server, every client and anyone joining late have exactly the same cells.
##
## It breaks: the walls and roof are cut into segments (about a metre each, two rows up the
## walls), each with its own collision and health. Blasts nearby (drones, mines, charges)
## wear segments down on the server; a broken one loses its collision and is carved out of
## the model with a burst of debris, leaving a hole you can walk or shoot through. The entry's
## `broken` list carries which are gone, so late joiners get the same collision.
##
## Weight counts: every piece weighs what its voxels do (each material's `density`) and can
## carry so many times its own weight (its main material's `strength`). After a break the
## server passes the weight of everything standing down to the ground, and a piece carrying
## more than it can gives way, so a house isn't held up by one corner piece.
##
## A piece that breaks falls apart into ragged fragments of its own voxels (see
## `LooseChunks`), tumbling to rest as solid rubble; every crack and fall comes from a seed, so
## the server, every client and anyone joining later (from the entry's `broken` and `fallen`)
## put each fragment in the same place without anything more being sent. Blasts knock the bricks of
## a brick wall out one by one within their reach, so brick walls go ragged.
##
## Pieces nothing holds up any more fall (see `BuildingSupport`): the server takes them
## away with the pieces that broke and hurts whoever is under them when they land; clients
## drop their voxels as one piece per connected group, then break it into debris.
##
## Materials decide what hits do (see `VoxMaterials`). The voxel a round strikes decides what
## it leaves: a hole in wood or sheet metal, a chip off brick or concrete, debris in that
## voxel's colour. How much a piece of wall suffers comes from that piece's main material,
## so a wooden window frame in a concrete wall doesn't make the concrete easy to break: wood
## breaks to rounds, brick and concrete only to blasts, charges or rounds heavy enough. Glass
## panes take no structural damage: they break on their own. Each pane (a connected patch of
## one glass material) counts its hits on the server and goes whole once it has taken its
## material's `hits_to_break` (window and tempered glass on the first, laminated after six,
## security glass after twelve), or at once in a blast; panes that crack get a lighter mark
## where each round struck. Broken panes travel in the entry's `panes_broken`.
##
## Bricks come out one at a time: a material with `pop_damage` (brick) is laid as blocks
## walled in by another (mortar), and once the rounds into one block add up to that much damage
## it pops out, leaving a brick-shaped hole. The server counts it per brick and names a point
## inside it; every instance finds the same brick from that point, and the entry's `knocked`
## carries them to late joiners. Mortar sticks bricks together: each brick touching one that
## comes out may come too (`stick_chance`, half as likely a step further), rolled on the server
## so everyone loses the same cluster, and mortar left touching no brick crumbles away. Rounds
## into a joint wear the bricks either side of it. A wall piece that has lost most of its
## bricks gives way.
##
## Every instance builds the voxel model, the server too (without a mesh), so a hit looks up
## the same voxels everywhere.

const DOOR_WIDTH := 1.0
const DOOR_HEIGHT := 2.0
const SLAB := 0.15
const ROOF_THICKNESS := 0.25
const WALL := 0.2
## Voxel size of the mesh: coarse enough to build quickly during a ride. Brick buildings
## use a finer one, so each brick and its mortar joint show (see `VoxShed`).
const VOXEL := 0.15
const BRICK_VOXEL := 0.075
## How far into a wall a hit looks for the voxel it struck, metres.
const STRIKE_DEPTH := 0.6
## Thinnest collision box worth keeping beside a window, metres.
const MIN_PIECE := 0.02
## A crack mark's radius on glass, metres.
const CRACK_RADIUS := 0.12
## The most cells one brick can have; a bigger patch of brick is a wall, not a brick.
const BRICK_CAP := 400
## How far past the building's outer faces an outside piece takes what sticks out of it,
## metres: more than any trim, frame or roof overhang the kit builds.
const REACH_OUT := 1.0
## A round into a joint wears each brick beside it by this share of its damage.
const JOINT_SHARE := 0.5
## A wall piece left with less than this share of its bricks gives way.
const BRICK_HOLD := 0.4

## The layout entry: `{position, yaw, width, depth, wall_height, windows, paint, seed,
## broken}`. `kind: "wall"` makes a single free-standing wall instead of a house (the test
## range's samples): `depth` is its thickness, `window` a glass name or "", `door` true for a
## door gap, `label` a name shown over it.
var spec: Dictionary = {}
## Segment size and health from the missions config (`buildings`).
var segment_size := 1.2
var segment_hp := 100.0
## Collapse: roof pieces further than this many pieces from a standing wall fall, and how long
## a falling piece takes to land (from the missions config's `buildings`).
var max_span := 2
var fall_seconds := 0.6
## The walls' entry in the voxkit materials file (`VoxMaterials`), set from `spec.material`
## when nothing sets it first: the rules for a piece with no voxels of its own.
var material_cfg: Dictionary = {}

var _visual := DisplayServer.get_name() != "headless"
## This building's voxel size (`BRICK_VOXEL` for brick, else `VOXEL`).
var voxel := VOXEL
var _model: VoxelModel
var _mesh: VoxelChunkedMesh
var _shapes: Dictionary[int, Array] = {}
## Intact panes' glass bodies, by pane index.
var _pane_bodies: Dictionary[int, PaneBody] = {}
## Server: segment id -> health left.
var _hp: Dictionary[int, float] = {}
var _segments: Array[AABB] = []
## Segment id -> its main material's index (0: none, use `material_cfg`).
var _segment_material := PackedByteArray()
## The panes, numbered alike everywhere: `{box: AABB (local), material: int}`.
var _panes: Array[Dictionary] = []
## Server: pane index -> hits taken.
var _pane_hits: Dictionary[int, int] = {}
var _panes_gone: Dictionary[int, bool] = {}
## Per segment: how many voxels it started with, so it can tell when it has lost too many.
var _cells_at_start: Dictionary[int, int] = {}
## Server: damage taken per brick, keyed by the brick's box.
var _brick_wear: Dictionary[String, float] = {}
## Server: the dice for which neighbours a knocked-out brick drags along.
var _stick_rng := RandomNumberGenerator.new()
## Fragments falling or lying as rubble.
var _fragments: Array[Node3D] = []
## Segment id -> how many brick cells it started with (only pieces that have bricks).
var _bricks_at_start: Dictionary[int, int] = {}
## Per segment: its weight (kg, from its voxels) and how much it can carry (kg).
var _mass := PackedFloat32Array()
var _strength := PackedFloat32Array()
## The support graph (built on first use): connected segment pairs, roof flags and the
## segments standing on the slab.
var _edges := PackedInt32Array()
var _roof := PackedByteArray()
var _anchors := PackedInt32Array()
## All the segments' boxes together (local), found on first use: a piece reaching its edge is
## on the outside.
var _outline := AABB()
## Client: holes were carved this frame; the changed chunks are rebuilt once, next process.
var _remesh := false
## Server: every voxel edit since `_edit_base` (a snapshot; the model as built when empty), in
## order, for anyone joining late, and the ones not sent to clients yet.
var _edit_base := PackedByteArray()
var _edit_log := PackedByteArray()
var _edit_count := 0
var _edits_unsent := PackedByteArray()
## Rebuilding from the layout entry: what broke is carved only to make its rubble the way it
## was made live (pieces sharing edge voxels split in order), then the voxels are put back
## and come from the entry's edit log instead.
var _replaying := false
## Past this many edits the server snapshots the voxels and starts a new log, so a late
## joiner never replays more than this.
var max_edits := 2000

## Server: edits are waiting to go out (`take_unsent_edits`).
signal edits_made


func _ready() -> void:
	add_to_group(&"mission_buildings")
	# Its hits and breaks send their own sounds (`missions.surface_*`); see `_sound`.
	set_meta(&"surface_sounds", true)
	if material_cfg.is_empty():
		material_cfg = VoxMaterials.named(material())
	voxel = BRICK_VOXEL if material() == "brick" else VOXEL
	collision_layer = PhysicsLayers.SOLID
	var w := float(spec.get("width", 5.0))
	var d := float(spec.get("depth", 4.0))
	var wh := float(spec.get("wall_height", 2.8))
	if is_wall():
		_add_shape(-1, AABB(Vector3(-w / 2.0 - 0.1, 0.0, -d / 2.0 - 0.1), Vector3(w + 0.2, SLAB, d + 0.2)))
		_segments = wall_segments(w, d, wh, segment_size, bool(spec.get("door", false)), str(spec.get("window", "")) != "")
	else:
		_add_shape(-1, AABB(Vector3(-w / 2.0, 0.0, -d / 2.0), Vector3(w, SLAB, d)))
		_segments = segments(w, d, wh, segment_size)
	_model = _build_model()
	if is_wall() and _visual and spec.has("label"):
		var label := Label3D.new()
		label.text = str(spec["label"])
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.font_size = 48
		label.pixel_size = 0.004
		label.outline_size = 12
		label.position.y = wh + 0.6
		add_child(label)
	for i in VoxMaterials.all().size():
		if bool(VoxMaterials.at(i).get("breaks_whole", false)):
			for box: AABB in _model.components(i):
				_panes.append({"box": box, "material": i})
	# Each piece's collision leaves its windows open; the panes get their own glass bodies.
	var holes: Array[AABB] = []
	for pane in _panes:
		holes.append(pane["box"])
	for i in _segments.size():
		for box in cut_out(_segments[i], holes):
			_add_shape(i, box)
		_hp[i] = segment_hp
	for i in _panes.size():
		_add_pane_body(i)
	_segment_material.resize(_segments.size())
	var brick := VoxMaterials.index_of("brick")
	for i in _segments.size():
		var box := _piece_box(i)
		_segment_material[i] = _model.dominant_material(box.position, box.end)
		var bricks := _model.count_material(box.position, box.end, brick)
		if bricks > 0:
			_bricks_at_start[i] = bricks
		var cells := 0
		for m in range(1, VoxMaterials.all().size()):
			cells += _model.count_material(box.position, box.end, m)
		_cells_at_start[i] = cells
	_weigh()
	if _visual:
		# Glass is drawn see-through.
		var glass := PackedInt32Array()
		for i in VoxMaterials.all().size():
			if bool(VoxMaterials.at(i).get("breaks_whole", false)):
				glass.append(i)
		_model.set_clear_materials(glass)
		_mesh = VoxelChunkedMesh.new()
		_mesh.layered = true
		# Shot at and broken: smaller sections keep each bullet hole's rebuild cheap.
		_mesh.editable = true
		_mesh.name = "Mesh"
		_mesh.model = _model
		add_child(_mesh)
	# Someone joining late: the rubble of what already broke, lying where it came to rest, made
	# from the voxels as built; then the voxels as they are now, from the entry's edit log.
	var pristine := PackedByteArray()
	if not (spec.get("broken", []) as Array).is_empty() or not (spec.get("panes_broken", []) as Array).is_empty():
		pristine = _model.snapshot()
	_replaying = true
	var fallen: Array = spec.get("fallen", [])
	var thrown: Array = (spec.get("broken", []) as Array).filter(func(v: Variant) -> bool: return not fallen.has(v))
	_shatter(thrown, fallen, false)
	_remove(spec.get("broken", []), false)
	break_panes(spec.get("panes_broken", []), true, false)
	_replaying = false
	if not pristine.is_empty():
		_model.load_snapshot(pristine)
	_load_edits(spec.get("edits_base", PackedByteArray()), spec.get("edits", PackedByteArray()))
	if _visual:
		_mesh.refresh_gradually()


## The voxels as the entry's edit history left them: a snapshot (if the log was ever cut
## short) and the edits since. The server carries on that history.
func _load_edits(base: PackedByteArray, edits: PackedByteArray) -> void:
	if not base.is_empty() and not _model.load_snapshot(base):
		Log.warn(&"missions", "%s: voxel snapshot doesn't fit the model; using the edits alone" % name)
	if not _model.apply_edits(edits):
		Log.warn(&"missions", "%s: unreadable voxel edits in the entry" % name)
	if multiplayer.is_server():
		_edit_base = base
		_edit_log = edits
		_edit_count = maxi(0, VoxelModel.edit_count(edits))


## Server: applies `bytes` (VoxelModel edits) and keeps them for clients and late joiners.
## Clients change voxels only through the edits the server sends (`apply_server_edits`), so
## every copy has the same cells whatever its floating point does.
func _edit(bytes: PackedByteArray) -> void:
	if bytes.is_empty():
		return
	if _replaying:
		_model.apply_edits(bytes)
		return
	if not multiplayer.is_server():
		return
	_model.apply_edits(bytes)
	_edit_log.append_array(bytes)
	_edit_count += VoxelModel.edit_count(bytes)
	_edits_unsent.append_array(bytes)
	if _edit_count > max_edits:
		_edit_base = _model.snapshot()
		_edit_log = PackedByteArray()
		_edit_count = 0
	_remesh = _visual
	edits_made.emit()


## Server: the edits not sent to clients yet; they count as sent.
func take_unsent_edits() -> PackedByteArray:
	var out := _edits_unsent
	_edits_unsent = PackedByteArray()
	return out


## Server: what someone joining late needs to rebuild the voxels, for the layout entry.
func edit_history() -> Dictionary:
	return {"edits_base": _edit_base, "edits": _edit_log}


## Client: voxel edits the server made.
func apply_server_edits(bytes: PackedByteArray) -> void:
	if multiplayer.is_server():
		return
	if not _model.apply_edits(bytes):
		Log.warn(&"missions", "%s: unreadable voxel edits from the server" % name)
	_remesh = _visual


## Hash of the voxels: equal on the server and every client once they have the same edits.
func grid_hash() -> int:
	return _model.grid_hash()


## Edit for the cells of material `m` whose centres are in `min..max` (local).
func _cut_material(min: Vector3, max: Vector3, m: int) -> PackedByteArray:
	var cells := _model.cells_in_box(min, max)
	return VoxelModel.edit_cut_material(cells[0], cells[1], m)


## A radius in metres as a squared radius in cells, for the sphere edits.
func _r2(radius: float) -> int:
	var r := radius / voxel
	return floori(r * r + 0.0001)


## The voxel model as built from the entry: a lone wall or a house.
func _build_model() -> VoxelModel:
	var w := float(spec.get("width", 5.0))
	var d := float(spec.get("depth", 4.0))
	var wh := float(spec.get("wall_height", 2.8))
	if is_wall():
		return VoxWall.new().build({
			"seed": int(spec.get("seed", 1)), "kind": maxi(0, VoxWall.KIND_MATERIALS.find(material())),
			"width": w, "height": wh, "thickness": d, "voxel": voxel,
			"window": maxi(0, VoxWall.WINDOW_MATERIALS.find(str(spec.get("window", "")))),
			"door": 1 if bool(spec.get("door", false)) else 0,
		})
	return VoxShed.new().build({
		"seed": int(spec.get("seed", 1)), "paint": int(spec.get("paint", 1)), "width": w,
		"depth": d, "wall_height": wh, "pitch": float(spec.get("pitch", 0.45)), "door": 1,
		"windows": float(spec.get("windows", 2)), "voxel": voxel,
		"material": maxi(0, VoxShed.WALL_MATERIALS.find(material())),
		"glass": maxi(0, VoxShed.GLASS_TYPES.find(str(spec.get("glass", "window_glass")))),
	})


func _add_shape(id: int, box: AABB) -> void:
	var shape := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = box.size
	shape.shape = b
	shape.position = box.get_center()
	add_child(shape)
	if id >= 0:
		if not _shapes.has(id):
			_shapes[id] = []
		_shapes[id].append(shape)


## `box` with every hole that reaches into it cut out right through its thinnest side (a wall
## piece's thickness): the boxes left above, below and beside each hole. Slivers thinner
## than `MIN_PIECE` are dropped.
static func cut_out(box: AABB, holes: Array[AABB]) -> Array[AABB]:
	var pieces: Array[AABB] = [box]
	var thin := box.get_shortest_axis_index()
	for hole in holes:
		var next: Array[AABB] = []
		for piece in pieces:
			var h := hole.intersection(piece)
			if h.size.x <= 0.0 or h.size.y <= 0.0 or h.size.z <= 0.0:
				next.append(piece)
				continue
			h.position[thin] = piece.position[thin]
			h.size[thin] = piece.size[thin]
			var rest := piece
			for a in 3:
				if h.position[a] - rest.position[a] >= MIN_PIECE:
					var low := rest
					low.size[a] = h.position[a] - rest.position[a]
					next.append(low)
				if rest.end[a] - h.end[a] >= MIN_PIECE:
					var high := rest
					high.position[a] = h.end[a]
					high.size[a] = rest.end[a] - h.end[a]
					next.append(high)
				rest.position[a] = h.position[a]
				rest.size[a] = h.size[a]
		pieces = next
	return pieces


## Pane `i`'s glass body: a box over the pane's own voxels.
func _add_pane_body(i: int) -> void:
	var body := PaneBody.new()
	body.name = "Pane%d" % i
	body.building = self
	body.pane = i
	var box: AABB = _panes[i]["box"]
	var shape := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = box.size
	shape.shape = b
	shape.position = box.get_center()
	body.add_child(shape)
	add_child(body)
	_pane_bodies[i] = body


## The building a hit `collider` belongs to: itself, or the building of a pane; else null.
static func of(collider: Variant) -> MissionBuilding:
	if collider is MissionBuilding:
		return collider
	if collider is PaneBody and is_instance_valid((collider as PaneBody).building):
		return (collider as PaneBody).building
	return null


## Server: the chance (0..1) pane `i` stops one look through it: each crack it has taken
## adds its material's `crack_opacity`.
func pane_sight_block(i: int) -> float:
	if i < 0 or i >= _panes.size() or _panes_gone.has(i):
		return 0.0
	var rules := VoxMaterials.at(int(_panes[i]["material"]))
	if not bool(rules.get("crack", false)):
		return 0.0
	return clampf(float(_pane_hits.get(i, 0)) * float(rules.get("crack_opacity", 0.0)), 0.0, 1.0)


## The breakable parts, local: each wall cut along its length into pieces of about `size`
## and into two rows up its height (the front leaves the doorway open, with a lintel over
## it), and the roof as a grid of tiles.
static func segments(w: float, d: float, wh: float, size: float) -> Array[AABB]:
	var out: Array[AABB] = []
	var top := minf(SLAB + DOOR_HEIGHT, wh - 0.2)
	var rows := [[0.0, wh / 2.0], [wh / 2.0, wh]]
	for row: Array in rows:
		var y0 := float(row[0])
		var y1 := float(row[1])
		# Back (+Z), left (-X) and right (+X) walls.
		for piece in _cuts(-w / 2.0, w / 2.0, size):
			out.append(AABB(Vector3(piece.x, y0, d / 2.0 - WALL), Vector3(piece.y - piece.x, y1 - y0, WALL)))
		for piece in _cuts(-d / 2.0, d / 2.0, size):
			out.append(AABB(Vector3(-w / 2.0, y0, piece.x), Vector3(WALL, y1 - y0, piece.y - piece.x)))
			out.append(AABB(Vector3(w / 2.0 - WALL, y0, piece.x), Vector3(WALL, y1 - y0, piece.y - piece.x)))
		# Front (-Z), either side of the door.
		for side: Vector2 in [Vector2(-w / 2.0, -DOOR_WIDTH / 2.0), Vector2(DOOR_WIDTH / 2.0, w / 2.0)]:
			for piece in _cuts(side.x, side.y, size):
				out.append(AABB(Vector3(piece.x, y0, -d / 2.0), Vector3(piece.y - piece.x, y1 - y0, WALL)))
	out.append(AABB(Vector3(-DOOR_WIDTH / 2.0, top, -d / 2.0), Vector3(DOOR_WIDTH, wh - top, WALL)))
	for px in _cuts(-w / 2.0, w / 2.0, size * 1.5):
		for pz in _cuts(-d / 2.0, d / 2.0, size * 1.5):
			out.append(AABB(Vector3(px.x, wh, pz.x), Vector3(px.y - px.x, ROOF_THICKNESS, pz.y - pz.x)))
	return out


## A single wall's pieces (`kind: "wall"`), local: along x in pieces of about `size`, two rows
## up, `d` thick round z = 0; a door gap (at the middle, or a quarter in with a window) leaves
## a lintel over it.
static func wall_segments(w: float, d: float, wh: float, size: float, door: bool, window: bool) -> Array[AABB]:
	var out: Array[AABB] = []
	var rows := [[SLAB, (SLAB + wh) / 2.0], [(SLAB + wh) / 2.0, wh]]
	var door_x := -w / 4.0 if window else 0.0
	var gap := Vector2(door_x - VoxWall.DOOR.x / 2.0, door_x + VoxWall.DOOR.x / 2.0)
	var top := SLAB + VoxWall.DOOR.y
	for row: Array in rows:
		var y0 := float(row[0])
		var y1 := float(row[1])
		var spans: Array[Vector2] = [Vector2(-w / 2.0, w / 2.0)]
		if door and y0 < top:
			spans = [Vector2(-w / 2.0, gap.x), Vector2(gap.y, w / 2.0)]
		for span in spans:
			if span.y - span.x < 0.05:
				continue
			for piece in _cuts(span.x, span.y, size):
				out.append(AABB(Vector3(piece.x, y0, -d / 2.0), Vector3(piece.y - piece.x, y1 - y0, d)))
	# The lintel over the door gap, from the door's top to the wall's.
	if door and wh - top > 0.05:
		out.append(AABB(Vector3(gap.x, top, -d / 2.0), Vector3(gap.y - gap.x, wh - top, d)))
	return out


func is_wall() -> bool:
	return str(spec.get("kind", "house")) == "wall"


## `from`..`to` cut into equal pieces of about `size`, as (start, end) pairs.
static func _cuts(from: float, to: float, size: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var n := maxi(1, int(round((to - from) / size)))
	var step := (to - from) / n
	for i in n:
		out.append(Vector2(from + i * step, from + (i + 1) * step))
	return out


func material() -> String:
	return str(spec.get("material", "wood"))


## The material of the voxel at a hit `point` (world) on a face with `normal`: half a voxel
## into the surface.
func material_at(point: Vector3, normal: Vector3) -> String:
	var local := global_transform.affine_inverse() * (point - normal.normalized() * voxel * 0.5)
	return str(VoxMaterials.at(_model.material_at(local))["name"])


## What a blast against the surface at `point` (world, facing `normal`) knocks off it: the
## colour of the voxel there, or see-through where there is none.
func debris_colour_at(point: Vector3, normal: Vector3) -> Color:
	var struck := struck_voxel(point, -normal)
	return _model.colour_at(struck) if struck != Vector3.INF else Color(0.0, 0.0, 0.0, 0.0)


func segment_count() -> int:
	return _segments.size()


## The voxels as they stand now, in local space (read only: edits go through the server
## functions so every instance makes the same ones).
func model() -> VoxelModel:
	return _model


func is_broken(id: int) -> bool:
	return not _shapes.has(id)


## Server: a blast at `centre` (world) with `radius`: segments within `radius * reach` lose
## health (`damage` at the centre, falling off to nothing at the edge of the reach). Returns
## the ids of segments it broke.
func server_blast(centre: Vector3, radius: float, damage: float, reach: float) -> Array[int]:
	var local := global_transform.affine_inverse() * centre
	var far := radius * reach
	var broke: Array[int] = []
	for id: int in _shapes.keys():
		var box := _segments[id]
		var nearest := Vector3(clampf(local.x, box.position.x, box.end.x), clampf(local.y, box.position.y, box.end.y), clampf(local.z, box.position.z, box.end.z))
		var dist := nearest.distance_to(local)
		if dist >= far:
			continue
		_hp[id] = float(_hp.get(id, segment_hp)) - damage * float(segment_rules(id).get("blast", 1.0)) * (1.0 - dist / far)
		if _hp[id] <= 0.0:
			broke.append(id)
	return broke


## The segment a point on the building (world) is on, or -1.
func segment_at(point: Vector3) -> int:
	var local := global_transform.affine_inverse() * point
	var best := -1
	var best_d := 0.35
	for id: int in _shapes.keys():
		var box := _segments[id]
		var nearest := Vector3(clampf(local.x, box.position.x, box.end.x), clampf(local.y, box.position.y, box.end.y), clampf(local.z, box.position.z, box.end.z))
		var dist := nearest.distance_to(local)
		if dist < best_d:
			best = id
			best_d = dist
	return best


## The rules of segment `id`'s main material.
func segment_rules(id: int) -> Dictionary:
	var m := int(_segment_material[id]) if id >= 0 and id < _segment_material.size() else 0
	return VoxMaterials.at(m) if m > 0 else material_cfg


## The voxel a round travelling along `direction` struck at `point` (world): the first filled
## one within `STRIKE_DEPTH` into the wall, as a local position, or `Vector3.INF` (it went
## into a hole). With no direction it looks in towards the middle of the building.
func struck_voxel(point: Vector3, direction: Vector3) -> Vector3:
	var to_local := global_transform.affine_inverse()
	var at := to_local * point
	var dir := (to_local.basis * direction).normalized() if direction.length_squared() > 0.0 else -Vector3(at.x, 0.0, at.z).normalized()
	var step := voxel * 0.5
	var p := at - dir * step
	var travelled := -step
	while travelled <= STRIKE_DEPTH:
		if _model.material_at(p) != 0:
			return p
		p += dir * step
		travelled += step
	return Vector3.INF


## The rules of the voxel struck at `point` along `direction` (the walls' when nothing is
## there to strike).
func struck_rules(point: Vector3, direction: Vector3) -> Dictionary:
	var v := struck_voxel(point, direction)
	return VoxMaterials.at(_model.material_at(v)) if v != Vector3.INF else material_cfg


func pane_count() -> int:
	return _panes.size()


func is_pane_broken(index: int) -> bool:
	return _panes_gone.has(index)


## The pane a round travelling along `direction` struck at `point`, or -1 (not glass that
## breaks whole).
func pane_at(point: Vector3, direction: Vector3) -> int:
	var v := struck_voxel(point, direction)
	if v == Vector3.INF:
		return -1
	var m := _model.material_at(v)
	for i in _panes.size():
		var pane: Dictionary = _panes[i]
		if int(pane["material"]) == m and not _panes_gone.has(i) and (pane["box"] as AABB).grow(voxel * 0.5).has_point(v):
			return i
	return -1


## Server: a round struck at `point` along `direction`. If it was a pane, it counts the hit
## (rounds too light to go through still wear it); returns the pane's index once it breaks,
## else -1.
func server_pane_hit(point: Vector3, direction: Vector3) -> int:
	var i := pane_at(point, direction)
	if i < 0:
		return -1
	_pane_hits[i] = int(_pane_hits.get(i, 0)) + 1
	var rules := VoxMaterials.at(int(_panes[i]["material"]))
	return i if _pane_hits[i] >= maxi(1, int(rules.get("hits_to_break", 1))) else -1


## Server: the panes a blast at `centre` (world) reaches: every one within `radius * reach`
## goes at once.
func server_blast_panes(centre: Vector3, radius: float, reach: float) -> Array[int]:
	var local := global_transform.affine_inverse() * centre
	var out: Array[int] = []
	for i in _panes.size():
		if _panes_gone.has(i):
			continue
		var box: AABB = _panes[i]["box"]
		var nearest := Vector3(clampf(local.x, box.position.x, box.end.x), clampf(local.y, box.position.y, box.end.y), clampf(local.z, box.position.z, box.end.z))
		if nearest.distance_to(local) < radius * reach:
			out.append(i)
	return out


## Everywhere: the panes go, leaving their frames; on clients with shards (big ones for
## window glass, a spray of small ones for tempered) and a break sound.
func break_panes(indices: Array, debris: bool, animate := true) -> void:
	for v: Variant in indices:
		var i := int(v)
		if i < 0 or i >= _panes.size() or _panes_gone.has(i):
			continue
		_panes_gone[i] = true
		if _pane_bodies.has(i):
			# Off its layer at once, so a second round this frame goes through the opening.
			_pane_bodies[i].collision_layer = 0
			_pane_bodies[i].queue_free()
			_pane_bodies.erase(i)
		var pane: Dictionary = _panes[i]
		var box: AABB = pane["box"]
		var rules := VoxMaterials.at(int(pane["material"]))
		if debris and is_inside_tree():
			# Shards of the pane itself, flying out and down; they land and stay.
			var centre := box.get_center()
			var out := Vector3(0.0, 0.0, 1.0 if i % 2 == 0 else -1.0) if is_wall() else Vector3(centre.x, 0.0, centre.z).normalized()
			_fragments.append_array(LooseChunks.break_up(self, _model, box, -1 - i, (out + Vector3.DOWN * 0.2) * 2.0, int(spec.get("seed", 1)), true, animate))
			if _visual and animate:
				_sound(&"missions.surface_broke", global_transform * centre, str(rules.get("name", "")), 1)
		_edit(_cut_material(box.position - Vector3.ONE * voxel * 0.1, box.end + Vector3.ONE * voxel * 0.1, int(pane["material"])))
	if _visual and not indices.is_empty():
		_remesh = true


## Server: a round with `damage` struck at `point` along `direction`. If it struck a block
## that pops out (a brick), it adds to that brick's wear, or, in a joint, to the bricks either
## side. Returns points inside the bricks to knock out (local): any that reached their
## material's `pop_damage`, and the neighbours they drag along; empty for none.
func server_brick_hit(point: Vector3, direction: Vector3, damage: float) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var v := struck_voxel(point, direction)
	if v == Vector3.INF:
		return out
	var m := _model.material_at(v)
	var targets: Array[Vector3] = []
	if float(VoxMaterials.at(m).get("pop_damage", 0.0)) > 0.0:
		targets.append(v)
	else:
		# A joint: the bricks touching this spot share the round.
		for p in _brick_points_near(v, voxel * 1.5):
			targets.append(p)
	for t in targets:
		var tm := _model.material_at(t)
		var pop := float(VoxMaterials.at(tm).get("pop_damage", 0.0))
		var box := _model.component_at(t, tm, BRICK_CAP)
		if pop <= 0.0 or box.size == Vector3.ZERO:
			continue
		var key := str(box.position)
		# Straight into a brick it takes the round; in a joint, each brick beside it half.
		var share := 1.0 if targets.size() == 1 and t == v else JOINT_SHARE
		_brick_wear[key] = float(_brick_wear.get(key, 0.0)) + damage * share
		if _brick_wear[key] >= pop:
			_brick_wear.erase(key)
			out.append(t)
	if not out.is_empty():
		out.append_array(_dragged_along(out))
	return out


## Points inside the bricks touching `at` (local) within `reach`, one per brick.
func _brick_points_near(at: Vector3, reach: float) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var seen: Dictionary[String, bool] = {}
	for d: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.UP, Vector3.DOWN, Vector3.FORWARD, Vector3.BACK]:
		var p := at + d * reach
		var m := _model.material_at(p)
		if m == 0 or float(VoxMaterials.at(m).get("pop_damage", 0.0)) <= 0.0:
			continue
		var box := _model.component_at(p, m, BRICK_CAP)
		if box.size == Vector3.ZERO or seen.has(str(box.position)):
			continue
		seen[str(box.position)] = true
		out.append(p)
	return out


## Server: the bricks the knocked-out ones drag along: each brick touching one across a joint
## comes with its material's `stick_chance`, and those with half that again, two steps at
## most. Points inside them (local).
func _dragged_along(knocked: Array[Vector3]) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var gone: Dictionary[String, bool] = {}
	var ring := knocked.duplicate()
	for p in knocked:
		gone[str(_model.component_at(p, _model.material_at(p), BRICK_CAP).position)] = true
	var share := 1.0
	for step in 2:
		var next: Array[Vector3] = []
		for p in ring:
			var m := _model.material_at(p)
			var box := _model.component_at(p, m, BRICK_CAP)
			if box.size == Vector3.ZERO:
				continue
			var chance := float(VoxMaterials.at(m).get("stick_chance", 0.0)) * share
			for q in _neighbour_bricks(box, m):
				var key := str(_model.component_at(q, m, BRICK_CAP).position)
				if gone.has(key):
					continue
				gone[key] = true
				if _stick_rng.randf() < chance:
					next.append(q)
		out.append_array(next)
		ring = next
		share *= 0.5
	return out


## A point inside each brick of material `m` across a joint from `box` (local).
func _neighbour_bricks(box: AABB, m: int) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var seen: Dictionary[String, bool] = {str(box.position): true}
	var reach := voxel * 1.5
	var c := box.get_center()
	var probes: Array[Vector3] = []
	for a in 3:
		for side: float in [-1.0, 1.0]:
			var face := c
			face[a] = (box.end[a] + reach) if side > 0.0 else (box.position[a] - reach)
			# A few points along the face, so a brick offset by half a length is found too.
			var b := (a + 1) % 3
			for k: float in [-0.35, 0.0, 0.35]:
				var p := face
				p[b] = c[b] + k * box.size[b]
				probes.append(p)
	for p in probes:
		if _model.material_at(p) != m:
			continue
		var other := _model.component_at(p, m, BRICK_CAP)
		if other.size == Vector3.ZERO or seen.has(str(other.position)):
			continue
		seen[str(other.position)] = true
		out.append(p)
	return out


## Everywhere: the bricks holding these points (local) come out, with a little debris and a
## crumble on clients.
func knock_out(points: Array, debris: bool) -> void:
	for p: Variant in points:
		var at: Vector3 = p
		var m := _model.material_at(at)
		if m == 0:
			continue
		var box := _model.component_at(at, m, BRICK_CAP)
		if box.size == Vector3.ZERO:
			continue
		var colour := _model.colour_at(at)
		_edit(_cut_material(box.position - Vector3.ONE * voxel * 0.1, box.end + Vector3.ONE * voxel * 0.1, m))
		_crumble_loose(box.grow(voxel), m)
		if debris and _visual and is_inside_tree():
			var world := global_transform * box.get_center()
			var out := (global_transform.basis * Vector3(box.get_center().x, 0.0, box.get_center().z)).normalized()
			VoxelDebris.burst(get_parent(), world, out, colour if colour.a > 0.0 else Color(0.55, 0.27, 0.2), &"brick")
			_sound(&"missions.surface_broke", world, str(VoxMaterials.at(m).get("name", "")), 1)
	if _visual and not points.is_empty():
		_remesh = true


## In `box` (local), mortar left touching no brick of material `m` (none on any face)
## crumbles away, so a hole opens clean instead of leaving a mortar grid.
func _crumble_loose(box: AABB, m: int) -> void:
	var mortar := VoxMaterials.index_of("mortar")
	if mortar <= 0:
		return
	var cells := _model.cells_in_box(box.position, box.end)
	_edit(VoxelModel.edit_cut_loose(cells[0], cells[1], mortar, m))


## Server: the bricks a blast at `centre` (world) knocks out of the walls within `radius`:
## points inside each (local), found by sampling the middle of each wall near it.
func server_blast_bricks(centre: Vector3, radius: float) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var local := global_transform.affine_inverse() * centre
	var w := float(spec.get("width", 5.0))
	var d := float(spec.get("depth", 4.0))
	var wh := float(spec.get("wall_height", 2.8))
	var mid := VoxShed.BRICK_WALL / 2.0
	var seen: Dictionary[String, bool] = {}
	var step := voxel * 2.0
	# Each wall as the axis it faces along and where its middle is (a lone wall: just one).
	var walls: Array = [[2, 0.0]] if is_wall() else [[0, w / 2.0 - mid], [0, -w / 2.0 + mid], [2, d / 2.0 - mid], [2, -d / 2.0 + mid]]
	for wall: Array in walls:
		var axis := int(wall[0])
		var plane := float(wall[1])
		var off := absf(local[axis] - plane)
		if off >= radius:
			continue
		var reach := sqrt(radius * radius - off * off)
		var along := 2 if axis == 0 else 0
		var a := local[along] - reach
		while a <= local[along] + reach:
			var y := maxf(SLAB, local.y - reach)
			while y <= minf(wh, local.y + reach):
				var p := Vector3.ZERO
				p[axis] = plane
				p[along] = a
				p.y = y
				if p.distance_to(local) <= radius:
					var m := _model.material_at(p)
					if m != 0 and float(VoxMaterials.at(m).get("pop_damage", 0.0)) > 0.0:
						var box := _model.component_at(p, m, BRICK_CAP)
						if box.size != Vector3.ZERO and not seen.has(str(box.position)):
							seen[str(box.position)] = true
							out.append(p)
				y += step
			a += step
	return out


## How piece `id` is thrown when it breaks (local): wall pieces out from the building (a lone
## wall to one side), roof pieces up; a piece that lost its support just drops.
func _push_for(id: int, fallen: bool) -> Vector3:
	if fallen:
		return Vector3.ZERO
	var centre := _segments[id].get_center()
	var wh := float(spec.get("wall_height", 2.8))
	var flat := Vector3(0.0, 0.0, 1.0 if (id * 7919) % 2 == 0 else -1.0) if is_wall() else Vector3(centre.x, 0.0, centre.z).normalized()
	var out := Vector3.UP if centre.y >= wh - 0.1 else (flat + Vector3.UP * 0.4).normalized()
	return out * float(LooseChunks.config().get("push", 3.5))


## Fragments lying at rest as rubble.
func rubble_count() -> int:
	var n := 0
	for f in _fragments:
		if is_instance_valid(f) and f.has_meta(&"landed"):
			n += 1
	return n


func _exit_tree() -> void:
	for f in _fragments:
		if is_instance_valid(f):
			f.queue_free()
	_fragments.clear()


## Server: the standing wall pieces that have lost too many bricks to stand.
func server_weakened() -> Array[int]:
	var brick := VoxMaterials.index_of("brick")
	var out: Array[int] = []
	for id: int in _bricks_at_start:
		if not _shapes.has(id):
			continue
		var box := _piece_box(id)
		if float(_model.count_material(box.position, box.end, brick)) < float(_bricks_at_start[id]) * BRICK_HOLD:
			out.append(id)
	return out


## Server, for the weapons' trace: whether a round travelling along `direction` that hit
## at `point` with `penetration` goes on through. `{exit, scale, resistance}` (the hardest layer it went through) lets it carry on from
## `exit` (world, just past the wall) with its damage times `scale`; `{}` stops it. Through
## a hole already made it carries on whole. Through the wall when its penetration beats the
## struck material's `resistance` and every layer along its path, and the wall is no thicker
## than the struck material allows (`thickness_max`); the `pass` share is the damage that
## carries through. `damage` no longer decides the pass (it only drives `server_shot`).
func bullet_exit(point: Vector3, direction: Vector3, _damage: float, penetration: float) -> Dictionary:
	var to_local := global_transform.affine_inverse()
	var dir := (to_local.basis * direction).normalized()
	var v := struck_voxel(point, direction)
	if v == Vector3.INF:
		return {"exit": point + direction.normalized() * (STRIKE_DEPTH + voxel), "scale": 1.0}
	var rules := VoxMaterials.at(_model.material_at(v))
	if penetration <= float(rules.get("resistance", 0.0)):
		return {}
	var pass_share := float(rules.get("pass", 0.0))
	var worst := float(rules.get("resistance", 0.0))
	var step := voxel * 0.25
	var thickness := 0.0
	var p := v
	var limit := float(rules.get("thickness_max", 0.0))
	while true:
		var m := _model.material_at(p)
		if m == 0:
			break
		worst = maxf(worst, float(VoxMaterials.at(m).get("resistance", 0.0)))
		if penetration <= worst:
			return {}
		thickness += step
		# Nothing is thinner than a voxel here, so a thin pane or sheet counts as one.
		if thickness > maxf(limit, voxel) + step:
			return {}
		p += dir * step
	return {"exit": global_transform * (p + dir * step), "scale": pass_share, "resistance": worst}


## Server: a bullet travelling along `direction` hit it at `point` with `damage`. The piece
## it hit takes it by the piece's main material: times its `bullet` factor, and not at all
## from rounds lighter than its `min_bullet_damage`. A glass pane takes no structural damage.
## Returns the segment it broke, or -1.
func server_shot(point: Vector3, damage: float, direction := Vector3.ZERO) -> int:
	var t := Prof.start()
	var broke := _shot(point, damage, direction)
	Prof.stop(&"missions/building:shot", t)
	return broke


## Rounds only take out what they strike (the hole `bullet_mark` carved, a brick); a piece
## gives way once it has lost most of its voxels that way, not after so many hits anywhere on
## it, so shooting one spot makes a hole there rather than knocking the whole piece out.
func _shot(point: Vector3, _damage: float, _direction: Vector3) -> int:
	var id := segment_at(point)
	if id < 0 or not _shapes.has(id):
		return -1
	return id if _riddled(id) else -1


## True once piece `id` has lost more than `BRICK_HOLD` of its voxels' worth of what it held.
func _riddled(id: int) -> bool:
	var start := int(_cells_at_start.get(id, 0))
	if start <= 0:
		return false
	var box := _piece_box(id)
	var left := 0
	for m in range(1, VoxMaterials.all().size()):
		left += _model.count_material(box.position, box.end, m)
	return float(left) < float(start) * BRICK_HOLD


## Everywhere: where a bullet travelling along `direction` hit, the voxel it struck takes it:
## a hole if its material takes holes, and on clients a puff of debris in that voxel's
## colour. Carved on the server too, so later hits find the same voxels. The mesh catches up
## on the next frame.
func bullet_mark(point: Vector3, direction := Vector3.ZERO) -> void:
	var t := Prof.start()
	_mark(point, direction)
	Prof.stop(&"missions/building:mark", t)


func _mark(point: Vector3, direction: Vector3) -> void:
	var v := struck_voxel(point, direction)
	if v == Vector3.INF:
		return
	var rules := VoxMaterials.at(_model.material_at(v))
	_sound(&"missions.surface_hit", point, str(rules.get("name", "")), 1)
	if _visual and is_inside_tree():
		# Something comes off (a hole): a few small chips; nothing does: a puff of dust.
		var colour := _model.colour_at(v)
		var out := -direction.normalized() if direction.length_squared() > 0.0 else (point - global_position).normalized()
		var source := &"building_chip" if float(rules.get("hole", 0.0)) > 0.0 else &"dust"
		VoxelDebris.burst(get_parent(), point, out, (colour if colour.a > 0.0 else Color(0.55, 0.5, 0.45)).lightened(0.15 if source == &"dust" else 0.0), source)
	var cell := _model.cell_of(v)
	if bool(rules.get("crack", false)):
		# A lighter star where it struck; only the glass, not its frame.
		var glass := _model.colour_at(v)
		_edit(VoxelModel.edit_recolour(cell, _r2(CRACK_RADIUS), glass.lerp(Color(0.92, 0.94, 0.95), 0.6), _model.material_at(v)))
	var hole := float(rules.get("hole", 0.0))
	if hole <= 0.0:
		return
	_edit(VoxelModel.edit_cut_sphere(cell, _r2(hole)))


func _process(_delta: float) -> void:
	if not _remesh:
		return
	_remesh = false
	_mesh.refresh()


## Everywhere: takes the segments away (collision, and on clients the voxels with debris).
## `fallen` ones lost their support: on clients they drop as whole pieces first.
func break_segments(ids: Array, fallen: Array = []) -> void:
	var t := Prof.start()
	_break(ids, fallen)
	Prof.stop(&"missions/building:break", t)


func _break(ids: Array, fallen: Array) -> void:
	_sound_breaks(ids)
	_shatter(ids, fallen, true)
	_remove(ids, true)
	_remove(fallen, false)
	_land_sound(fallen)
	if _visual and _model != null and not (ids.is_empty() and fallen.is_empty()):
		_mesh.refresh()


## Everywhere: the pieces `ids` and `fallen` fall apart into fragments (thrown out, or for
## `fallen` just dropping), each split and carved out in ascending order so pieces sharing
## edge voxels split the same way on every machine; `animate` false lays the fragments
## straight at rest (someone joining late).
func _shatter(ids: Array, fallen: Array, animate: bool) -> void:
	if _model == null or not is_inside_tree():
		return
	var all: Array[int] = []
	for v: Variant in ids + fallen:
		if not all.has(int(v)) and int(v) >= 0 and int(v) < _segments.size():
			all.append(int(v))
	all.sort()
	var seed := int(spec.get("seed", 1))
	for id in all:
		var box := _carve_box(id)
		_fragments.append_array(LooseChunks.break_up(self, _model, box, id, _push_for(id, fallen.has(id)), seed, false, animate))
		var cells := _model.cells_in_box(box.position, box.end)
		_edit(VoxelModel.edit_cut_box(cells[0], cells[1]))


## Server: once `newly` break, the standing segments nothing holds up any more.
func server_unsupported(newly: Array[int]) -> Array[int]:
	if _roof.is_empty():
		_build_graph()
	var broken := PackedInt32Array(newly)
	for id in _segments.size():
		if not _shapes.has(id) and not newly.has(id):
			broken.append(id)
	var out: Array[int] = []
	for id in BuildingSupport.unsupported(_roof, _edges, _anchors, broken, max_span):
		out.append(id)
	return out


## Server: once `newly` break, the standing segments carrying more than they can.
func server_overloaded(newly: Array[int]) -> Array[int]:
	if _roof.is_empty():
		_build_graph()
	var broken := PackedInt32Array(newly)
	for id in _segments.size():
		if not _shapes.has(id) and not newly.has(id):
			broken.append(id)
	var out: Array[int] = []
	for id in BuildingSupport.overloaded(_edges, _anchors, broken, _mass, _strength):
		out.append(id)
	return out


## Each segment's weight from its voxels (count of each material times its density), what it
## can carry (each material's weight there times its strength, added up), and its main
## material: the most common one that isn't a joint (mortar never is a brick wall's).
func _weigh() -> void:
	_mass.resize(_segments.size())
	_strength.resize(_segments.size())
	var cell := voxel * voxel * voxel
	var all := VoxMaterials.all()
	for i in _segments.size():
		var box := _piece_box(i)
		var kg := 0.0
		var carries := 0.0
		var main := 0
		var main_count := 0
		for m in range(1, all.size()):
			var n := _model.count_material(box.position, box.end, m)
			if n <= 0:
				continue
			var part := n * cell * float(all[m].get("density", 1000.0))
			kg += part
			carries += part * float(all[m].get("strength", 10.0))
			if not bool(all[m].get("joint", false)) and n > main_count:
				main = m
				main_count = n
		_mass[i] = kg
		_strength[i] = carries
		if main > 0:
			_segment_material[i] = main


func segment_mass(id: int) -> float:
	return _mass[id] if id >= 0 and id < _mass.size() else 0.0


## Server: fallen segments land: everyone under them takes `damage` once.
func server_crush(fallen: Array[int], damage: float) -> void:
	var to_local := global_transform.affine_inverse()
	for group: StringName in [&"players", &"enemies", &"vehicles"]:
		for node: Node in get_tree().get_nodes_in_group(group):
			var body := node as Node3D
			if body == null:
				continue
			var at := to_local * body.global_position
			for id in fallen:
				var box := _segments[id]
				if at.x >= box.position.x and at.x <= box.end.x and at.z >= box.position.z and at.z <= box.end.z and at.y < box.position.y:
					var health := HealthComponent.find_on(body)
					if health != null:
						health.server_apply_damage(damage, self)
					break


## Segments connect where their boxes touch (a shared face or edge); anchors stand on the slab.
func _build_graph() -> void:
	var wh := float(spec.get("wall_height", 2.8))
	_roof.resize(_segments.size())
	for i in _segments.size():
		var box := _segments[i]
		_roof[i] = 1 if box.position.y >= wh - 0.01 else 0
		# On the ground, or on a lone wall's footing.
		if _roof[i] == 0 and box.position.y <= SLAB + 0.01:
			_anchors.append(i)
		for j in range(i + 1, _segments.size()):
			if box.grow(0.01).intersects(_segments[j].grow(0.01)):
				_edges.append(i)
				_edges.append(j)



## Client: a rumble where the pieces that lost their support land.
func _land_sound(fallen: Array) -> void:
	if fallen.is_empty() or not is_inside_tree():
		return
	var id := int(fallen[0])
	var landed := global_transform * (_segments[id].get_center() + Vector3.DOWN * maxf(_segments[id].position.y - SLAB, 0.0))
	get_tree().create_timer(fall_seconds).timeout.connect(func() -> void:
		if is_inside_tree():
			_sound(&"missions.surface_landed", landed, "", fallen.size()))


func _remove(ids: Array, debris: bool) -> void:
	var wh := float(spec.get("wall_height", 2.8))
	for v: Variant in ids:
		var id := int(v)
		if not _shapes.has(id):
			continue
		for shape: CollisionShape3D in _shapes[id]:
			shape.queue_free()
		_shapes.erase(id)
		if _model == null:
			continue
		var box := _carve_box(id)
		if debris and _visual and is_inside_tree():
			# The voxels already fell apart (`_shatter`); a little dust where they were.
			var push := _push_for(id, false)
			VoxelDebris.burst(get_parent(), global_transform * _segments[id].get_center(), global_transform.basis * push.normalized(), Color(0.6, 0.57, 0.52), &"dust")
		var cells := _model.cells_in_box(box.position, box.end)
		_edit(VoxelModel.edit_cut_box(cells[0], cells[1]))


## Client: tells the audio what broke, one event per material at the middle of its pieces.
func _sound_breaks(ids: Array) -> void:
	var by_material: Dictionary[String, Array] = {}
	for v: Variant in ids:
		var id := int(v)
		if not _shapes.has(id):
			continue
		var m := str(segment_rules(id).get("name", material()))
		if not by_material.has(m):
			by_material[m] = []
		by_material[m].append(global_transform * _segments[id].get_center())
	for m: String in by_material:
		var points: Array = by_material[m]
		var mid := Vector3.ZERO
		for p: Vector3 in points:
			mid += p
		_sound(&"missions.surface_broke", mid / points.size(), m, points.size())


## Client only (sounds are for people): a surface sound event, `{position, material, count}`.
func _sound(topic: StringName, at: Vector3, material_name: String, count: int) -> void:
	if not _visual or not is_inside_tree():
		return
	EventBus.publish(topic, {"position": at, "material": material_name, "count": count})


## The voxels that make up segment `id`, for weighing it and counting what it has lost (a
## roof tile has the sloping roof above it too).
func _piece_box(id: int) -> AABB:
	var wh := float(spec.get("wall_height", 2.8))
	var d := float(spec.get("depth", 4.0))
	var box := _segments[id].grow(voxel * 0.5)
	if box.position.y >= wh - 0.1:
		box = AABB(box.position, Vector3(box.size.x, d * 0.6 + 0.6, box.size.z))
	return box


## The voxels segment `id` takes with it when it breaks: its own (`_piece_box`), and on the
## outside what sticks out past its outer face (`REACH_OUT`): trim, window frames, the roof's
## overhang, so none of it is left hanging once the wall behind it has gone. Never the floor
## slab or footing under it. Weight stays with `_piece_box`, so this changes what is carved
## and thrown, not what holds up what.
func _carve_box(id: int) -> AABB:
	var seg := _segments[id]
	var box := _piece_box(id)
	var lo := box.position
	var hi := box.end
	if _outline.size == Vector3.ZERO:
		_outline = _segments[0]
		for s in _segments:
			_outline = _outline.merge(s)
	for axis: int in [Vector3.AXIS_X, Vector3.AXIS_Z]:
		if seg.position[axis] <= _outline.position[axis] + 0.01:
			lo[axis] -= REACH_OUT
		if seg.end[axis] >= _outline.end[axis] - 0.01:
			hi[axis] += REACH_OUT
	lo.y = maxf(lo.y, SLAB)
	return AABB(lo, hi - lo)


## A spot on the floor inside, `along` (0..1 from the door to the back wall) and `side`
## (-1..1 across), in world space.
func inside(along: float, side: float) -> Vector3:
	var w := float(spec.get("width", 5.0))
	var d := float(spec.get("depth", 4.0))
	var local := Vector3(side * (w / 2.0 - WALL - 0.6), SLAB, lerpf(-d / 2.0 + WALL + 0.6, d / 2.0 - WALL - 0.6, along))
	return global_transform * local


## Where guards can stand, in world space, as `[{at, yaw}]` (yaw as a player's: facing
## -Z turned by it): a sentry outside the door looking out, and two inside at the back
## watching the door.
func posts() -> Array:
	var d := float(spec.get("depth", 4.0))
	var door_out := global_transform * Vector3(0.6, SLAB, -d / 2.0 - 1.4)
	# The door is on local -Z, so facing local -Z is both "watching the door" from inside and
	# "looking out" from in front of it.
	var facing := global_rotation.y
	return [
		{"at": door_out, "yaw": facing},
		{"at": inside(0.9, -0.6), "yaw": facing},
		{"at": inside(0.9, 0.6), "yaw": facing},
	]
