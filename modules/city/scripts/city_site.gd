class_name CitySite
extends Node3D
## A city on the ground (CityLayout): levelled, cleared of trees and grass, its streets laid
## in pale city asphalt with zebra crossings by the junctions, pavements a kerb high round
## every block and over the square (paving slabs edged in kerb stones, setts in the
## courtyards, a grate round each street tree), street trees, and its apartment blocks
## (CityBuilding) put up a few a frame so loading it doesn't stall. Built the same on the
## server and every client from the layout's seed; the server gets the collision only.
##
## Street lamps belong to the lights module: `lamp_spots()` says where they go.
##
## Origin at the city's middle, on its level ground; -z toward the road it joins.

const KERB := 0.15
## A cycle track stands halfway between the road and the pavement.
const TRACK := KERB / 2.0
## Its own kerb stones are darker than the pavement's, so they aren't taken for a painted line.
const TRACK_KERB_DARK := 0.3
const PAVING := Color(0.62, 0.61, 0.58)
const SQUARE_PAVING := Color(0.64, 0.59, 0.51)
const KERB_STONE := Color(0.74, 0.73, 0.7)
const SETTS := Color(0.5, 0.47, 0.43)
const GRATE := Color(0.17, 0.17, 0.18)
const SOIL := Color(0.3, 0.23, 0.16)
## Paving voxels a kerb high, so a block's paving is one layer.
const PAVING_VOXEL := KERB
## Kerb stones are laid in lengths of a metre.
const KERB_STONE_LENGTH := 1.0
## A tree grate's side and the soil square in its middle.
const GRATE_SIZE := Vector2(1.2, 0.5)
## The share of paving slabs a shade off the rest.
const RELAID := 0.18
## Streets are drawn in lengths of about this many metres, near ones whole.
const STREET_PIECE := 10.0
## Columns under one face of a street far off, across and along it.
const STREET_FAR_ACROSS := 1
const STREET_FAR_ALONG := 5
const TREE_VARIANTS := 3
## The things in the streets: how fine, and how far off they are drawn twice as coarse.
const THING_VOXEL := 0.03
const THING_NEAR := 35.0
## Open ground for birds: this far round a spot, tried every so many metres.
const OPEN_REACH := 2.0
const OPEN_STEP := 5.0
const OPEN_SKY := 120.0
const LIFE_SETTLES := 0.7
## How long `lay_ground` sleeps between looks at the mesher threads.
const MESH_WAIT_USEC := 200
## Each tree turned by the golden angle from the last, so neighbours never look alike.
const TREE_TURN := 2.39996

signal house_stood(id: String)
## `life_spots` gives something else than before: the whole city stands, a house got its first
## hole, or rubble fell. Told once for everything within `LIFE_SETTLES` seconds.
signal life_spots_changed

## city.json.
var config: Dictionary = {}
var plan: Dictionary = {}
## The footway round the outside (CityEdge.plan), set before the city is put up.
var edge: Array[Dictionary] = []
var buildings: Array[CityBuilding] = []
## The hand-made blocks standing in the city (#339).
var blocks_placed: Array[CityBlockNode] = []
## Cars, bins, bicycles and the rest of what stands in the streets.
var things: Array[VoxPiece] = []

var _queue: Array[Dictionary] = []
## What stands in the streets (StreetThings), still to put up.
var _things: Array[Dictionary] = []
## Every apartment block that stands and can be cut, by an id alike on every instance: "b<n>"
## for the nth generated one, "h<block>.<piece>" for one in a hand-made block.
var houses: Dictionary[String, CityBuilding] = {}
## Client: what blasts tore out of the houses, flying and lying about.
var _pieces: BrokenPieces
## House id -> cuts that came before it was put up.
var _early_cuts: Dictionary[String, PackedByteArray] = {}
## House id -> the rubble round it, from before it was put up.
var _early_rubble: Dictionary[String, Dictionary] = {}
var _stands_whole := false
var _life_in := -1.0
## House id -> VoxApartment.roof_spots, worked out once.
var _roof_spots: Dictionary[String, Dictionary] = {}
var _body := RID()
## What stops eyes only (PhysicsLayers.SIGHT): the hedges.
var _leaves := RID()
var _hedges: Array[Rect2] = []
var _shapes: Array[RID] = []
var _visual := DisplayServer.get_name() != "headless"
## The ground only a screen sees (each block's paving, each piece of street, the trees), put in
## over the first frames, before the buildings: in one frame they took most of a second.
var _ground_steps: Array[Callable] = []
## Ground being meshed on voxkit's threads: {job, use (takes the ArrayMesh)}.
var _meshing: Array[Dictionary] = []


func _ready() -> void:
	if DisplayServer.get_name() != "headless":
		_pieces = BrokenPieces.new()
		_pieces.name = "BrokenPieces"
		add_child(_pieces)
	var t := Prof.start()
	plan = CityLayout.make(config, int(config.get("seed", 1)), CityBlock.catalogue())
	add_to_group(&"paved")
	_body = _static_body(PhysicsLayers.SOLID)
	_leaves = _static_body(PhysicsLayers.SIGHT)
	for block: Rect2 in plan["blocks"]:
		_box(Vector3(block.get_center().x, KERB / 2.0, block.get_center().y), Vector3(block.size.x, KERB, block.size.y))
	for track: Dictionary in plan["cycle"]["tracks"]:
		var strip: Rect2 = track["rect"]
		_box(Vector3(strip.get_center().x, TRACK / 2.0, strip.get_center().y), Vector3(strip.size.x, TRACK, strip.size.y))
	for stretch in edge:
		var strip: Rect2 = stretch["rect"]
		_box(Vector3(strip.get_center().x, KERB / 2.0, strip.get_center().y), Vector3(strip.size.x, KERB, strip.size.y))
	_hedges = CityEdge.hedges(edge, int(config.get("seed", 1)))
	for hedge in _hedges:
		var middle := hedge.get_center()
		_box(Vector3(middle.x, KERB + CityEdge.HEDGE_HIGH / 2.0, middle.y), Vector3(hedge.size.x, CityEdge.HEDGE_HIGH, hedge.size.y), _leaves)
	var spots: Array = plan["trees"]
	var trunks: Array = range(TREE_VARIANTS).map(func(i: int) -> AABB: return VoxTree.collision(_tree_values(i))[0])
	for i in spots.size():
		var trunk: AABB = trunks[i % TREE_VARIANTS]
		_box(Vector3(spots[i].x, KERB, spots[i].y) + trunk.get_center(), trunk.size)
	if config.has("things"):
		plan["things"] = StreetThings.make(plan, config, KERB)
		_things.assign(plan["things"])
	if _visual:
		for block: Rect2 in plan["blocks"]:
			_ground_steps.append(_paving.bind(block))
		_queue_streets()
		for track: Dictionary in plan["cycle"]["tracks"]:
			_ground_steps.append(_cycle_track.bind(track))
		for stretch in edge:
			_ground_steps.append(_footway.bind(stretch))
		for hedge in _hedges:
			_ground_steps.append(_hedge.bind(hedge))
		_ground_steps.append(_plant_trees)
	_queue.assign(plan["buildings"])
	for h: Dictionary in plan["handmade"]:
		var node := CityBlockNode.new()
		node.name = "Block_%s" % h["name"]
		node.block = CityBlock.load_named(str(h["name"]))
		node.variation_seed = int(h["variation"])
		node.builds_per_frame = maxi(int(config.get("builds_per_frame", 2)), 1)
		node.lit_windows = config.get("lit_windows", {})
		var centre: Vector2 = h["centre"]
		node.transform = Transform3D(Basis(Vector3.UP, float(h["yaw"])), Vector3(centre.x, KERB, centre.y))
		var number := blocks_placed.size()
		node.house_stands.connect(func(piece: int, house: CityBuilding) -> void: _stands("h%d.%d" % [number, piece], house))
		add_child(node)
		blocks_placed.append(node)
	Prof.stop(&"city/site_ready", t)


## Buildings still to put up.
func pending() -> int:
	var n := _queue.size() + _things.size() + _ground_steps.size() + _meshing.size()
	for b in blocks_placed:
		n += b.pending()
	return n


func _process(delta: float) -> void:
	if _life_in >= 0.0:
		_life_in -= delta
		if _life_in < 0.0 and _stands_whole:
			life_spots_changed.emit()
	if not _stands_whole and pending() == 0:
		_stands_whole = true
		life_spots_changed.emit()
	if _queue.is_empty() and _things.is_empty() and _ground_steps.is_empty() and _meshing.is_empty():
		return
	var t := Prof.start()
	var laying := not _ground_steps.is_empty()
	while not _ground_steps.is_empty() and FrameBudget.open(&"city"):
		var step: Callable = _ground_steps.pop_front()
		step.call()
	_take_meshed()
	Prof.stop(&"city/ground", t)
	if laying:
		return
	t = Prof.start()
	for i in FrameBudget.pieces(int(config.get("builds_per_frame", 2))):
		if _queue.is_empty() or not FrameBudget.open(&"city"):
			break
		_put_up(_queue.pop_front())
	Prof.stop(&"city/site", t)
	if not _queue.is_empty():
		return
	t = Prof.start()
	while not _things.is_empty() and FrameBudget.open(&"city"):
		_stand(_things.pop_front())
	Prof.stop(&"city/things", t)


## All of the ground now, for who shows the city straight away (the menu's backdrop).
func lay_ground() -> void:
	for step in _ground_steps:
		step.call()
	_ground_steps.clear()
	for entry in _meshing:
		while not VoxelModel.mesh_ready(int(entry["job"])):
			OS.delay_usec(MESH_WAIT_USEC)
		_use_meshed(entry)
	_meshing.clear()
	for tree: PartedModel in find_children("Tree*", "PartedModel", false, false):
		tree.show_now()


## Meshes `model` off the main thread and gives `use` the mesh once it is there. The model is
## empty afterwards.
func _mesh_later(model: VoxelModel, use: Callable) -> void:
	VoxShading.ensure()
	_meshing.append({"job": model.mesh_start(), "use": use})


func _take_meshed() -> void:
	for entry in _meshing.duplicate():
		if not VoxelModel.mesh_ready(int(entry["job"])):
			FrameBudget.expect()
			continue
		if not FrameBudget.open(&"city"):
			return
		_meshing.erase(entry)
		_use_meshed(entry)


func _use_meshed(entry: Dictionary) -> void:
	(entry["use"] as Callable).call(VoxGenerator.mesh_of(VoxelModel.mesh_take(int(entry["job"]))))


## Everything at once (tests and tools).
func build_all() -> void:
	lay_ground()
	while not _queue.is_empty():
		_put_up(_queue.pop_front())
	while not _things.is_empty():
		_stand(_things.pop_front())
	for b in blocks_placed:
		b.build_all()
	VoxelChunkedMesh.finish_all()


## Where the street lamps stand, in world space: on the pavement top, each turned so its arm
## (+x) reaches out over its street.
func lamp_spots() -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	for lamp: Dictionary in plan.get("lamps", []):
		var at: Vector2 = lamp["at"]
		var toward: Vector2 = lamp["out"]
		out.append(global_transform * Transform3D(Basis(Vector3.UP, atan2(-toward.y, toward.x)), Vector3(at.x, KERB, at.y)))
	return out


## Where small life has room, in world space: open ground under the sky with nothing standing
## on it ({at, reach}; the server's alone), the ridges of whole houses ({from, to}), their chimneys' tops, and the streets
## ({where, size}, x and z in `where`'s space).
func life_spots() -> Dictionary:
	var open: Array[Dictionary] = []
	for place: Rect2 in ((plan["squares"] as Array) + (plan["yards"] as Array)) if multiplayer.is_server() else []:
		var inner := place.grow(-OPEN_REACH - 1.0)
		var steps := Vector2i(maxi(0, floori(inner.size.x / OPEN_STEP)), maxi(0, floori(inner.size.y / OPEN_STEP)))
		if inner.size.x <= 0.0 or inner.size.y <= 0.0:
			continue
		for i in steps.x + 1:
			for k in steps.y + 1:
				var at := inner.position + Vector2(i, k) * OPEN_STEP
				if _is_open(at):
					open.append({"at": global_transform * Vector3(at.x, KERB, at.y), "reach": OPEN_REACH})
	var ridges: Array[Dictionary] = []
	var chimneys: Array[Vector3] = []
	for id in houses:
		var house := houses[id]
		if house.generator != "VoxApartment" or not house.edits().is_empty():
			continue
		if not _roof_spots.has(id):
			_roof_spots[id] = VoxApartment.roof_spots(house.params)
		var roof := _roof_spots[id]
		if roof.is_empty():
			continue
		ridges.append({"from": house.global_transform * (roof["ridge"][0] as Vector3), "to": house.global_transform * (roof["ridge"][1] as Vector3)})
		for top: Vector3 in roof["chimneys"]:
			chimneys.append(house.global_transform * top)
	var streets: Array[Dictionary] = []
	for street: Rect2 in plan["streets"]:
		streets.append({"where": global_transform * Transform3D(Basis.IDENTITY, Vector3(street.get_center().x, 0.0, street.get_center().y)), "size": street.size})
	return {"open": open, "ridges": ridges, "chimneys": chimneys, "streets": streets}


## Whether nothing solid stands within `OPEN_REACH` of `at` over the kerb, nor anything over
## it. People and cars come and go, so they don't count.
func _is_open(at: Vector2) -> bool:
	var room := CylinderShape3D.new()
	room.radius = OPEN_REACH
	room.height = 1.6
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = room
	query.collision_mask = PhysicsLayers.SOLID
	query.transform = global_transform * Transform3D(Basis.IDENTITY, Vector3(at.x, KERB + 1.1, at.y))
	var space := get_world_3d().direct_space_state
	for hit in space.intersect_shape(query, 8):
		if not hit["collider"] is CharacterBody3D and not hit["collider"] is RigidBody3D:
			return false
	var ground := global_transform * Vector3(at.x, KERB + 0.1, at.y)
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(ground + Vector3.UP * OPEN_SKY, ground, PhysicsLayers.SOLID, _passers_by())).is_empty()


func _passers_by() -> Array[RID]:
	var out: Array[RID] = []
	for group: StringName in [&"players", &"enemies", &"civilians", &"vehicles"]:
		for one: Node in get_tree().get_nodes_in_group(group):
			if one is CollisionObject3D:
				out.append((one as CollisionObject3D).get_rid())
	return out


func _put_up(b: Dictionary) -> void:
	var foot: Rect2 = b["footprint"]
	var building := CityBuilding.new()
	building.name = "Building%d" % buildings.size()
	building.generator = b.get("generator", building.generator)
	building.params = b["params"]
	building.lit_windows = config.get("lit_windows", {})
	# On the pavement's top, so the front steps meet it.
	building.transform = Transform3D(Basis(Vector3.UP, float(b["yaw"])), Vector3(foot.get_center().x, KERB, foot.get_center().y))
	add_child(building)
	buildings.append(building)
	_stands("b%d" % (buildings.size() - 1), building)


## Puts up one of the things in the streets. Many alike share a mesh; a bus shelter is drawn
## alone, so its panes are glass.
func _stand(thing: Dictionary) -> void:
	var piece := VoxPiece.new()
	piece.generator = thing["generator"]
	piece.params = thing["params"]
	var seen := float((config["things"] as Dictionary)["seen"])
	match piece.generator:
		"VoxBicycle":
			piece.looks_seen = seen / 2.0
		"VoxTownLife", "VoxStreetProp":
			var fine := float(piece.params.get("voxel", THING_VOXEL))
			piece.shared = piece.generator == "VoxTownLife" or int(piece.params["kind"]) != VoxStreetProp.BUS_SHELTER
			piece.lods = [[THING_NEAR, fine], [seen, fine * 2.0]]
			piece.near_shadow_only = true
	piece.transform = Transform3D(Basis(Vector3.UP, float(thing["yaw"])), thing["at"])
	add_child(piece)
	things.append(piece)


func _stands(id: String, house: CityBuilding) -> void:
	houses[id] = house
	house.pieces = _pieces
	house.collapse = config["collapse"]
	if _early_cuts.has(id):
		house.apply_edits(_early_cuts[id], house.bounds(), true)
		_early_cuts.erase(id)
	if _early_rubble.has(id):
		house.pile_up(_early_rubble[id], true)
		_early_rubble.erase(id)
	house_stood.emit(id)


## Cuts `bytes` out of house `id`, `around` (its own space) holding all of it that has collision, or anywhere in
## it when that is empty (old damage, like `long_ago`); kept for when the house stands if it doesn't yet.
func cut(id: String, bytes: PackedByteArray, around := AABB(), long_ago := false) -> void:
	if not houses.has(id):
		var early: PackedByteArray = _early_cuts.get(id, PackedByteArray())
		early.append_array(bytes)
		_early_cuts[id] = early
		return
	var house := houses[id]
	var known := around.has_volume()
	var was_whole := house.edits().is_empty()
	if not house.apply_edits(bytes, around if known else house.bounds(), long_ago or not known):
		Log.warn(&"city", "house %s: unreadable cuts from the server" % id)
	elif was_whole:
		_life_in = LIFE_SETTLES


## `parts` of house `id` come down, or are gone already when it doesn't stand yet or `long_ago`.
func fall(id: String, parts: Array, long_ago := false) -> void:
	if not houses.has(id):
		for part: Dictionary in parts:
			cut(id, part["edits"])
	elif not houses[id].fall(parts, long_ago):
		Log.warn(&"city", "house %s: unreadable fall from the server" % id)


## `rubble` (RubbleHeap's) lies round house `id`, now or once it stands.
func pile_up(id: String, rubble: Dictionary, long_ago := false) -> void:
	if houses.has(id):
		_life_in = LIFE_SETTLES
		houses[id].pile_up(rubble, long_ago)
	else:
		_early_rubble[id] = rubble


## The cuts a blast of `radius` at `at` (world) makes: {house, edits, around} per house it
## reaches.
func blast_cuts(at: Vector3, radius: float, blast: Dictionary, rng: RandomNumberGenerator) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var reach := BuildingBlast.reach(radius, blast)
	var solid := BuildingBlast.solid_reach(radius, blast)
	for id in houses:
		var building := houses[id]
		var local := building.global_transform.affine_inverse() * at
		if not building.bounds().grow(reach).has_point(local):
			continue
		var edits := BuildingBlast.edits(building, local, radius, blast, rng)
		if not edits.is_empty():
			out.append({"house": id, "edits": edits, "around": AABB(local, Vector3.ZERO).grow(solid)})
	return out


func _static_body(layer: int) -> RID:
	var body := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_collision_layer(body, layer)
	PhysicsServer3D.body_set_collision_mask(body, 0)
	PhysicsServer3D.body_attach_object_instance_id(body, get_instance_id())
	PhysicsServer3D.body_set_space(body, get_world_3d().space)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM, global_transform)
	return body


func _box(centre: Vector3, size: Vector3, body: RID = _body) -> void:
	var shape := PhysicsServer3D.box_shape_create()
	PhysicsServer3D.shape_set_data(shape, size / 2.0)
	PhysicsServer3D.body_add_shape(body, shape, Transform3D(Basis.IDENTITY, centre))
	_shapes.append(shape)


## A block's paving in voxels, one layer a kerb high: kerb stones round the edge, slabs on
## the pavement (some a shade off, as relaid slabs are), setts in the courtyard, larger
## slabs over the square, and a grate round each tree.
func _paving(block: Rect2) -> void:
	var square := (plan["squares"] as Array).has(block)
	var v := PAVING_VOXEL
	var tile := float(config.get("tile_size", 0.6)) * (2.0 if square else 1.0)
	var kerb := float(config.get("kerb_width", 0.3))
	var pave := float(config.get("pavement", 3.0))
	var seed := int(config.get("seed", 1)) + int(block.position.x * 13.0 + block.position.y * 7.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var base := SQUARE_PAVING if square else PAVING
	var joint := base.darkened(0.08)
	var m := VoxGenerator.new_model()
	m.setup(Vector3(block.size.x, KERB, block.size.y), v)
	var c := block.get_center()
	var local := func(r: Rect2) -> Rect2: return Rect2(r.position - c, r.size)
	var all := Rect2(-block.size / 2.0, block.size)
	m.fill_box(Vector3(all.position.x, 0.0, all.position.y), Vector3(all.end.x, KERB, all.end.y), base, 0.0, 0)
	# Relaid slabs only where paving shows: under the buildings it never does.
	var built := all.grow(-pave)
	var x := all.position.x + kerb
	while x < all.end.x - kerb:
		var y := all.position.y + kerb
		while y < all.end.y - kerb:
			var slab := Rect2(x, y, tile, tile)
			if (square or not built.grow(-tile).encloses(slab)) and rng.randf() < RELAID:
				m.paint_box(Vector3(x, 0.0, y), Vector3(minf(x + tile, all.end.x - kerb), KERB, minf(y + tile, all.end.y - kerb)), base * rng.randf_range(0.93, 1.05), 0.0, 0)
			y += tile
		x += tile
	# Joints between the slabs: a thin darker line every slab, both ways.
	x = all.position.x + kerb
	while x < all.end.x - kerb:
		m.paint_box(Vector3(x - v / 2.0, 0.0, all.position.y), Vector3(x + v / 2.0, KERB, all.end.y), joint, 0.0, 0)
		x += tile
	var z := all.position.y + kerb
	while z < all.end.y - kerb:
		m.paint_box(Vector3(all.position.x, 0.0, z - v / 2.0), Vector3(all.end.x, KERB, z + v / 2.0), joint, 0.0, 0)
		z += tile
	if not square:
		for yard: Rect2 in plan["yards"]:
			if block.encloses(yard):
				var r: Rect2 = local.call(yard)
				m.paint_box(Vector3(r.position.x, 0.0, r.position.y), Vector3(r.end.x, KERB, r.end.y), SETTS, 0.16, seed)
		# The gateways' floors in setts too, out to the pavement.
		for passage: Rect2 in plan["passages"]:
			if block.encloses(passage):
				var r: Rect2 = local.call(passage)
				m.paint_box(Vector3(r.position.x, 0.0, r.position.y), Vector3(r.end.x, KERB, r.end.y), SETTS, 0.16, seed + 1)
	# Kerb stones: a ring round the edge, each stone a metre long, every other a shade off.
	for side in 4:
		var along_x := side < 2
		var length := all.size.x if along_x else all.size.y
		var k := 0
		var at := 0.0
		while at < length - 0.001:
			var shade := KERB_STONE * (1.0 if k % 2 == 0 else 0.95)
			var to := minf(at + KERB_STONE_LENGTH, length)
			var lo: Vector3
			var hi: Vector3
			if along_x:
				var z0 := all.position.y if side == 0 else all.end.y - kerb
				lo = Vector3(all.position.x + at, 0.0, z0)
				hi = Vector3(all.position.x + to, KERB, z0 + kerb)
			else:
				var x0 := all.position.x if side == 2 else all.end.x - kerb
				lo = Vector3(x0, 0.0, all.position.y + at)
				hi = Vector3(x0 + kerb, KERB, all.position.y + to)
			m.paint_box(lo, hi, shade, 0.03, seed + k)
			at = to
			k += 1
	for tree: Vector2 in plan["trees"]:
		if block.has_point(tree):
			var p := tree - c
			m.paint_box(Vector3(p.x - GRATE_SIZE.x / 2.0, 0.0, p.y - GRATE_SIZE.x / 2.0), Vector3(p.x + GRATE_SIZE.x / 2.0, KERB, p.y + GRATE_SIZE.x / 2.0), GRATE, 0.05, seed)
			m.paint_box(Vector3(p.x - GRATE_SIZE.y / 2.0, 0.0, p.y - GRATE_SIZE.y / 2.0), Vector3(p.x + GRATE_SIZE.y / 2.0, KERB, p.y + GRATE_SIZE.y / 2.0), SOIL, 0.15, seed)
	var mesh := MeshInstance3D.new()
	mesh.name = "Paving"
	mesh.position = Vector3(c.x, 0.0, c.y)
	add_child(mesh)
	_mesh_later(m, func(made: ArrayMesh) -> void: mesh.mesh = WetGround.lay(made))


## Every street as stretches between junctions (a dashed line down the middle, zebra
## crossings near the ends) and plain squares of asphalt where they meet, sunk so the
## surface sits on the level ground.
func _queue_streets() -> void:
	var lines: Array = plan["lines"]
	var widths: Array = plan["widths"]
	var n := widths.size() - 1
	var piece := 0
	for axis in 2:
		for i in n + 1:
			var at := float(lines[axis][i])
			var w := float(widths[i])
			for k in n:
				var s0 := float(lines[1 - axis][k]) + float(widths[k])
				var s1 := float(lines[1 - axis][k + 1])
				var rect := Rect2(at, s0, w, s1 - s0) if axis == 0 else Rect2(s0, at, s1 - s0, w)
				_ground_steps.append(_road.bind(rect, axis == 1, true, piece))
				piece += 1
	for i in n + 1:
		for k in n + 1:
			_ground_steps.append(_road.bind(Rect2(float(lines[0][i]), float(lines[1][k]), float(widths[i]), float(widths[k])), false, false, piece))
			piece += 1


## Where a street piece over `rect` goes: its asphalt top at the city's level, where the
## levelled ground is, so nobody stands sunk into it.
static func street_transform(rect: Rect2, along_x: bool) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, PI / 2.0) if along_x else Basis.IDENTITY, Vector3(rect.get_center().x, -VoxRoad.BED - VoxRoad.SURFACE, rect.get_center().y))


func _asphalt() -> Color:
	var rgb: Array = config.get("asphalt", [0.43, 0.43, 0.42])
	return Color(float(rgb[0]), float(rgb[1]), float(rgb[2]))


## What a blast at `point` (world) throws up: paving on a block, asphalt between them,
## see-through outside the city.
func debris_colour_at(point: Vector3, _normal: Vector3) -> Color:
	var local := global_transform.affine_inverse() * point
	var at := Vector2(local.x, local.z)
	for block: Rect2 in plan["blocks"]:
		if block.has_point(at):
			return PAVING
	var lines: Array = plan["lines"]
	var last := float((plan["widths"] as Array).back())
	for axis in 2:
		if at[axis] < float(lines[axis][0]) or at[axis] > float((lines[axis] as Array).back()) + last:
			return Color(0.0, 0.0, 0.0, 0.0)
	return _asphalt()


func _road(rect: Rect2, along_x: bool, marked: bool, piece: int) -> void:
	var length := rect.size.x if along_x else rect.size.y
	var width := rect.size.y if along_x else rect.size.x
	var asphalt := _asphalt()
	var values := {
		"seed": piece + 7, "length": length, "lanes": 2.0, "lane_width": width / 2.0, "shoulder": 0.0,
		"wear": 0.2, "potholes": 0.0, "edges": 0.0, "asphalt": asphalt,
	}
	if not marked:
		values["centre"] = 0.0
	var model := VoxRoad.new().build(values)
	var where := street_transform(rect, along_x)
	for crossing: Rect2 in plan["crossings"]:
		if rect.grow(0.01).encloses(crossing):
			_zebra(model, where, crossing, asphalt)
	CycleTracks.paint_road(model, where, rect, plan)
	var street := Node3D.new()
	street.name = "Street%d" % piece
	street.transform = where
	add_child(street)
	var count := maxi(1, roundi(length / STREET_PIECE))
	var deep := length / count
	for i in count:
		var from := i * deep - length / 2.0
		_street_piece(street, model.copy_box(Vector3(-width, -1.0, from), Vector3(width, 1.0, from + deep)))


func _footway(stretch: Dictionary) -> void:
	var centre := (stretch["rect"] as Rect2).get_center()
	var mesh := MeshInstance3D.new()
	mesh.name = "Footway"
	mesh.position = Vector3(centre.x, 0.0, centre.y)
	add_child(mesh, true)
	var model := CityEdge.build(stretch, KERB, PAVING, KERB_STONE, float(config.get("kerb_width", 0.3)), float(config.get("tile_size", 0.6)), int(centre.x * 13.0 + centre.y * 7.0))
	_mesh_later(model, func(made: ArrayMesh) -> void: mesh.mesh = WetGround.lay(made))


func _hedge(foot: Rect2) -> void:
	var middle := foot.get_center()
	var mesh := MeshInstance3D.new()
	mesh.name = "Hedge"
	mesh.position = Vector3(middle.x, KERB, middle.y)
	add_child(mesh, true)
	_mesh_later(CityEdge.hedge(foot.size, int(middle.x * 13.0 + middle.y * 7.0)), func(made: ArrayMesh) -> void: mesh.mesh = made)


func _cycle_track(track: Dictionary) -> void:
	var boarding: Array[Rect2] = []
	for thing: Dictionary in plan.get("things", []):
		if thing.has("boarding") and (thing["boarding"] as Rect2).intersects(track["rect"]):
			boarding.append(thing["boarding"])
	var centre := (track["rect"] as Rect2).get_center()
	var mesh := MeshInstance3D.new()
	mesh.name = "CycleTrack"
	mesh.position = Vector3(centre.x, 0.0, centre.y)
	add_child(mesh, true)
	_mesh_later(CycleTracks.build(track, TRACK, _asphalt().darkened(0.22), KERB_STONE.darkened(TRACK_KERB_DARK), boarding), func(made: ArrayMesh) -> void: mesh.mesh = WetGround.lay(made))


## One length of a street (`VoxelModel.copy_box` of it): every cell of it close by, and past
## `street_detail_distance` its surface alone, which is flat enough to cast no shadow.
func _street_piece(street: Node3D, cut: Dictionary) -> void:
	var model: VoxelModel = cut["model"]
	var detail := float(config.get("street_detail_distance", 42.0))
	var near := MeshInstance3D.new()
	near.name = "Near"
	near.position = cut["offset"]
	street.add_child(near, true)
	var away := MeshInstance3D.new()
	away.name = "Far"
	away.position = cut["offset"]
	away.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	street.add_child(away, true)
	var top := ArrayMesh.new()
	top.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, model.mesh_tops(STREET_FAR_ACROSS, STREET_FAR_ALONG))
	away.mesh = WetGround.lay_step(top, true, detail)
	WetGround.cross_over(near, away, detail, top.get_aabb().size.length() / 2.0)
	_mesh_later(model, func(made: ArrayMesh) -> void:
		near.mesh = WetGround.lay_step(made, false, detail)
		# The change comes at the same distance for both, measured from the same middle.
		away.custom_aabb = made.get_aabb())


## White bars along the traffic, across the street kerb to kerb, painted over the asphalt
## (after clearing the centre line under them).
func _zebra(model: VoxelModel, where: Transform3D, crossing: Rect2, asphalt: Color) -> void:
	var inverse := where.affine_inverse()
	var a := inverse * Vector3(crossing.position.x, 0.0, crossing.position.y)
	var b := inverse * Vector3(crossing.end.x, 0.0, crossing.end.y)
	var lo := Vector2(minf(a.x, b.x), minf(a.z, b.z))
	var hi := Vector2(maxf(a.x, b.x), maxf(a.z, b.z))
	var v := model.voxel_size()
	var top := VoxRoad.BED + VoxRoad.SURFACE
	model.paint_box(Vector3(lo.x, top - v * 0.9, lo.y), Vector3(hi.x, top + v, hi.y), asphalt, 0.07, 0)
	var stripe := float(config.get("zebra_stripe", 0.5))
	var x := lo.x + stripe
	while x + stripe <= hi.x - stripe * 0.5:
		model.paint_box(Vector3(x, top - v * 0.9, lo.y), Vector3(x + stripe, top + v, hi.y), VoxRoad.WHITE, 0.04, 0)
		x += stripe * 2.0


## How tree `i` along the streets grows: a few are shared by all of them.
func _tree_values(i: int) -> Dictionary:
	var variant := i % TREE_VARIANTS
	return {"seed": float(int(config.get("seed", 1)) + 40 + variant), "kind": float(_tree_kind()), "tall": float(variant) / (TREE_VARIANTS - 1)}


func _tree_kind() -> int:
	return maxi(VoxTree.kinds().find(str(config.get("tree_kind", "linden"))), 0)


## The trees along the streets, each turned its own way.
func _plant_trees() -> void:
	if VoxTree.kinds().is_empty():
		return
	if not str(config.get("tree_kind", "linden")) in VoxTree.kinds():
		Log.error(&"city", "city.json tree_kind: there is no tree '%s' in trees.json" % config["tree_kind"])
	var spots: Array = plan["trees"]
	for i in spots.size():
		var at: Vector2 = spots[i]
		var tree := VoxTree.new().looks(_tree_values(i))
		tree.name = "Tree%d" % i
		tree.transform = Transform3D(Basis(Vector3.UP, float(i) * TREE_TURN), Vector3(at.x, KERB, at.y))
		add_child(tree)


func _exit_tree() -> void:
	VoxPiece.clear_shared()
	for entry in _meshing:
		VoxelModel.mesh_drop(int(entry["job"]))
	_meshing.clear()
	for body: RID in [_body, _leaves]:
		if body.is_valid():
			PhysicsServer3D.free_rid(body)
	_body = RID()
	_leaves = RID()
	for shape in _shapes:
		PhysicsServer3D.free_rid(shape)
	_shapes.clear()
