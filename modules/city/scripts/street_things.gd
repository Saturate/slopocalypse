class_name StreetThings
extends RefCounted
## What stands in a city's streets (#334): cars and skips on the road side of the kerb and of
## the cycle track, bins, benches, bicycles and signs along the pavement, bicycles and wheeled
## bins against the walls, bus shelters, traffic lights where avenues cross, washing in the
## courtyards, and stalls and cycle racks on a bare square. Bicycles never stand in the road.
## Worked out from the city's plan and seed alone, so every machine puts up the same.
##
## Each has a footprint on the ground. None overlaps another, a lamp, a tree or a `keep`
## rectangle of the plan (doors, gateways, crossings), and nothing stands in the lane along
## the pavement that patrols walk (`CityGuards.ROUTE_INSET`, `LANE` to each side).

const REQUIRED := {
	"parked_share": TYPE_FLOAT, "stripped_share": TYPE_FLOAT, "burnt_share": TYPE_FLOAT, "skip_share": TYPE_FLOAT, "racks": TYPE_FLOAT,
	"kerb_step": TYPE_FLOAT, "kerb_share": TYPE_FLOAT, "wall_step": TYPE_FLOAT, "wall_share": TYPE_FLOAT, "bus_stops": TYPE_FLOAT,
	"stalls": TYPE_FLOAT, "seen": TYPE_FLOAT,
}
const CORNER := 5.5
## No car stands this near a corner, as the law has it.
const CAR_CORNER := 10.0
const LANE := 0.35
## Kept clear in the street: beside a crossing, and beside and out from a gateway.
const CROSSING_ROOM := 1.0
const GATE_ROOM := 0.4
const GATE_REACH := 2.2
## From the kerb to a parked car's side.
const KERB_GAP := 0.22
## Room between parked cars, at least and at most.
const BUMPER_ROOM := Vector2(0.7, 2.0)
const LAMP_ROOM := 0.35
const TREE_ROOM := 0.75
## Doors stay reachable over this many metres in front of a bus shelter, out into the street.
const STOP_BAY := 2.6
const NAME_SIGN_HEIGHT := 2.95
const RACK_HOOPS := 5
const RACK_STEP := 0.56
## How deep a rack is with bicycles in it.
const RACK_DEEP := 1.8
## How many looks each kind of car comes in: alike ones share their meshes.
const CAR_LOOKS := 2

var _plan: Dictionary
var _cfg: Dictionary
var _pave: float
var _rng := RandomNumberGenerator.new()
var _keep: Array[Rect2] = []
## The same for what stands in the street: less, as nobody walks out of a door into it.
var _keep_street: Array[Rect2] = []
var _walls: Array[Rect2] = []
var _taken: Array[Rect2] = []
var _out: Array[Dictionary] = []


## [{generator, params, at: Vector3 (y from the street's top), yaw, foot: Rect2}]; `kerb` is
## how high the pavement stands over the street.
static func make(plan: Dictionary, cfg: Dictionary, kerb: float) -> Array[Dictionary]:
	var things := StreetThings.new()
	things._plan = plan
	things._cfg = cfg["things"]
	things._pave = float(cfg["pavement"])
	things._rng.seed = hash([int(cfg.get("seed", 1)), "things"])
	things._place()
	for thing in things._out:
		var at: Vector3 = thing["at"]
		if not bool(thing.get("in_street", false)):
			at.y += kerb
		thing["at"] = at
	return things._out


func _place() -> void:
	_keep.assign(_plan["keep"])
	_keep_street = street_keep(_plan, _pave)
	for b: Dictionary in _plan["buildings"]:
		_walls.append(b["footprint"])
	for h: Dictionary in _plan["handmade"]:
		_walls.append(h["rect"])
	for lamp: Dictionary in _plan["lamps"]:
		_taken.append(Rect2(lamp["at"], Vector2.ZERO).grow(LAMP_ROOM))
	for tree: Vector2 in _plan["trees"]:
		_taken.append(Rect2(tree, Vector2.ZERO).grow(TREE_ROOM))
	_junctions()
	_bus_stops()
	for block: Rect2 in _plan["blocks"]:
		for out in CityLayout.SIDES:
			_parked(block, out)
			_along_kerb(block, out)
			# Hand-made houses don't tell where all their doors are.
			if not (_plan["squares"] as Array).has(block) and not _is_handmade(block):
				_along_wall(block, out)
			_name(block, out)
	for yard: Rect2 in _plan["yards"]:
		_yard(yard)
	_square()


func _is_handmade(block: Rect2) -> bool:
	return (_plan["handmade"] as Array).any(func(h: Dictionary) -> bool: return block.intersects(h["rect"]))


# --- Ground -----------------------------------------------------------------------------------


## The ground under something `size` (along the edge, away from it) at `t` along `block`'s
## edge facing `out`, its middle `inset` in from the kerb (negative: out in the street).
static func _foot(block: Rect2, out: Vector2, t: float, inset: float, size: Vector2) -> Rect2:
	var centre := _spot(block, out, t, inset)
	var across := size if out.x == 0.0 else Vector2(size.y, size.x)
	return Rect2(centre - across / 2.0, across)


static func _spot(block: Rect2, out: Vector2, t: float, inset: float) -> Vector2:
	if out.x == 0.0:
		return Vector2(block.position.x + t, block.position.y + inset if out.y < 0.0 else block.end.y - inset)
	return Vector2(block.position.x + inset if out.x < 0.0 else block.end.x - inset, block.position.y + t)


static func _edge_length(block: Rect2, out: Vector2) -> float:
	return block.size.x if out.x == 0.0 else block.size.y


## The turn that points a thing's front (+z) along `way`.
static func _yaw(way: Vector2) -> float:
	return atan2(way.x, way.y)


## Where nothing may stand in the street: the crossings, and the way out of each gateway.
static func street_keep(plan: Dictionary, pave: float) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for crossing: Rect2 in plan["crossings"]:
		out.append(crossing.grow(CROSSING_ROOM))
	var deep := pave + GATE_REACH
	for b: Dictionary in plan["buildings"]:
		if b.has("gateway"):
			var through: Vector2 = (b["facing"] as Vector2).abs()
			var room := through * deep + (Vector2.ONE - through) * GATE_ROOM
			out.append((b["gateway"] as Rect2).grow_individual(room.x, room.y, room.x, room.y))
	return out


func _is_free(foot: Rect2, in_street := false) -> bool:
	for rects: Array[Rect2] in [_keep_street if in_street else _keep, _taken, _walls]:
		for r in rects:
			if r.intersects(foot):
				return false
	return true


## Stands `generator` on `foot` if nothing is there. True if it did.
func _put(generator: String, params: Dictionary, foot: Rect2, yaw: float, in_street := false) -> bool:
	if not _is_free(foot, in_street):
		return false
	_taken.append(foot)
	var c := foot.get_center()
	_out.append({"generator": generator, "params": params, "at": Vector3(c.x, 0.0, c.y), "yaw": yaw, "foot": foot, "in_street": in_street})
	return true


func _prop(kind: int, state := 0.0) -> Dictionary:
	return {"kind": float(kind), "state": state, "colour": float(kind % VoxStreetProp.COLOURS.size()), "seed": float(kind)}


static func _prop_size(kind: int) -> Vector2:
	var s := VoxStreetProp.SIZES[kind]
	return Vector2(s.x, s.z)


func _left_behind(share: float) -> float:
	return 1.0 if _rng.randf() < share else 0.0


# --- Along an edge ----------------------------------------------------------------------------


## How wide the cycle track outside `block`'s edge facing `out` is; 0 for a street without.
func _track_width(block: Rect2, out: Vector2) -> float:
	var beside := _spot(block, out, _edge_length(block, out) / 2.0, -0.5)
	for track: Dictionary in _plan["cycle"]["tracks"]:
		var rect: Rect2 = track["rect"]
		if rect.has_point(beside):
			return minf(rect.size.x, rect.size.y)
	return 0.0


## Cars at the kerb, bumper to bumper with gaps, now and then a skip.
func _parked(block: Rect2, out: Vector2) -> void:
	var length := _edge_length(block, out)
	var along := Vector2(1.0, 0.0) if out.x == 0.0 else Vector2(0.0, 1.0)
	# On the right of the road, so most cars point the way traffic went on their side.
	var with_traffic := along if out.x * along.y - out.y * along.x > 0.0 else -along
	var from_kerb := KERB_GAP + _track_width(block, out)
	var t := CAR_CORNER + _rng.randf() * 2.0
	while t < length - CAR_CORNER:
		var body := _rng.randi_range(0, VoxParkedCar.BODIES.size() - 1)
		if body == VoxParkedCar.VAN and _rng.randf() < 0.5:
			body = VoxParkedCar.HATCHBACK
		var shape := ParkedCarParts.shape_of(body)
		var size := Vector2(float(shape["length"]) + 0.2, float(shape["width"]))
		var is_skip := _rng.randf() < float(_cfg["skip_share"])
		if is_skip:
			size = _prop_size(VoxStreetProp.SKIP)
		var room := size.x + _rng.randf_range(BUMPER_ROOM.x, BUMPER_ROOM.y)
		if t + size.x > length - CAR_CORNER:
			break
		if _rng.randf() < float(_cfg["parked_share"]) * room / size.x:
			var foot := _foot(block, out, t + size.x / 2.0, -from_kerb - size.y / 2.0, size)
			if is_skip:
				_put("VoxStreetProp", _prop(VoxStreetProp.SKIP, _left_behind(0.5)), foot, _yaw(out), true)
			else:
				_put("VoxParkedCar", _car(body), foot, _yaw(with_traffic if _rng.randf() < 0.85 else -with_traffic), true)
		t += room


func _car(body: int) -> Dictionary:
	var roll := _rng.randf()
	var state := VoxParkedCar.PARKED
	if roll < float(_cfg["burnt_share"]):
		state = VoxParkedCar.BURNT
	elif roll < float(_cfg["burnt_share"]) + float(_cfg["stripped_share"]):
		state = VoxParkedCar.STRIPPED
	var look := _rng.randi_range(0, CAR_LOOKS - 1)
	return {
		"body": float(body), "state": float(state), "paint": float((body * 2 + look * 3 + state) % VoxParkedCar.COLOURS.size()),
		"wear": 0.35 + 0.3 * look, "seed": float(body * 10 + look),
	}


func _along_kerb(block: Rect2, out: Vector2) -> void:
	var length := _edge_length(block, out)
	var step := float(_cfg["kerb_step"])
	var t := CORNER + _rng.randf() * step
	while t < length - CORNER:
		if _rng.randf() < float(_cfg["kerb_share"]):
			_kerb_thing(block, out, t)
		t += step * _rng.randf_range(0.8, 1.2)


func _kerb_thing(block: Rect2, out: Vector2, t: float) -> void:
	var length := _edge_length(block, out)
	match _rng.randi_range(0, 5):
		0, 1:
			_put("VoxStreetProp", _prop(VoxStreetProp.LITTER_BIN, _left_behind(0.4)), _foot(block, out, t, 0.55, _prop_size(VoxStreetProp.LITTER_BIN)), _yaw(-out))
		2:
			_put("VoxStreetProp", _prop(VoxStreetProp.PARKING_SIGN, _left_behind(0.25)), _foot(block, out, t, 0.4, _prop_size(VoxStreetProp.PARKING_SIGN)), _yaw(Vector2(out.y, -out.x)))
		3, 4:
			var along := Vector2(1.0, 0.0) if out.x == 0.0 else Vector2(0.0, 1.0)
			for i in _rng.randi_range(1, 4):
				if t + i * 1.95 > length - CORNER:
					break
				_put("VoxBicycle", _bicycle(0, 0), _foot(block, out, t + i * 1.95, 0.6, Vector2(1.8, 0.62)), _yaw(along if _rng.randf() < 0.5 else -along))
		_:
			_put("VoxStreetProp", _prop(VoxStreetProp.BENCH, _left_behind(0.3)), _foot(block, out, t, 0.7, _prop_size(VoxStreetProp.BENCH)), _yaw(-out))


## A cycle rack on `foot`, off the road, with some bicycles in it.
func _rack(foot: Rect2, out: Vector2) -> void:
	if not _put("VoxStreetProp", _prop(VoxStreetProp.CYCLE_RACK, _left_behind(0.3)), foot, _yaw(out)):
		return
	var along := Vector2(absf(out.y), absf(out.x))
	for i in RACK_HOOPS:
		if _rng.randf() < 0.6:
			var at := foot.get_center() + along * (i - (RACK_HOOPS - 1) / 2.0) * RACK_STEP + along * 0.09
			_out.append({"generator": "VoxBicycle", "params": _bicycle(0, 0), "at": Vector3(at.x, 0.0, at.y), "yaw": _yaw(out if _rng.randf() < 0.7 else -out), "foot": foot, "in_street": false})


func _bicycle(kind: int, stance: int) -> Dictionary:
	var paint := _rng.randi_range(0, VoxBicycle.COLOURS.size() - 1)
	return {"kind": float(kind), "stance": float(stance), "paint": float(paint), "seed": float(paint)}


## Bicycles and bins against the houses, along the wall.
func _along_wall(block: Rect2, out: Vector2) -> void:
	var length := _edge_length(block, out)
	var step := float(_cfg["wall_step"])
	var along := Vector2(1.0, 0.0) if out.x == 0.0 else Vector2(0.0, 1.0)
	var t := CORNER + _rng.randf() * step
	while t < length - CORNER:
		if _rng.randf() < float(_cfg["wall_share"]):
			if _rng.randf() < 0.7:
				var cargo := _rng.randf() < 0.2
				var size := Vector2(2.5 if cargo else 1.8, 0.62)
				_put("VoxBicycle", _bicycle(1 if cargo else 0, 0), _foot(block, out, t, _pave - 0.35, size), _yaw(along if _rng.randf() < 0.5 else -along))
			else:
				for i in _rng.randi_range(1, 3):
					var size := Vector2(0.62, 0.78)
					_put("VoxStreetProp", _prop(VoxStreetProp.WHEELED_BIN, _left_behind(0.35)), _foot(block, out, t + i * 0.7, _pave - 0.4, size), _yaw(out))
		t += step * _rng.randf_range(0.8, 1.2)


## The street's name on the house at one end of the edge.
func _name(block: Rect2, out: Vector2) -> void:
	for b: Dictionary in _plan["buildings"]:
		var foot: Rect2 = b["footprint"]
		if not block.encloses(foot):
			continue
		var at := _spot(block, out, _pave + 0.75, _pave - 0.04)
		if not foot.grow(0.1).has_point(at):
			continue
		# One name for the whole street, whichever block it is seen on.
		var beside := _spot(block, out, _edge_length(block, out) / 2.0, -0.5)
		var line := (_plan["streets"] as Array).find_custom(func(street: Rect2) -> bool: return street.has_point(beside))
		_out.append({
			"generator": "VoxTownLife", "params": {"kind": float(VoxTownLife.NAME_SIGN), "voxel": 0.01, "seed": float(line)},
			"at": Vector3(at.x, NAME_SIGN_HEIGHT, at.y), "yaw": _yaw(out), "foot": Rect2(at, Vector2.ZERO), "in_street": false, "overhead": true,
		})
		return


# --- Places -----------------------------------------------------------------------------------


## Dead traffic lights at two opposite corners where avenues cross.
func _junctions() -> void:
	var size := _prop_size(VoxStreetProp.TRAFFIC_LIGHT)
	var inner := _inner_corners()
	for corner: Dictionary in inner:
		var at: Vector2 = corner["at"]
		var into: Vector2 = corner["into"]
		if into.x * into.y < 0.0:
			continue
		var stand := at + into * 0.6
		var foot := Rect2(stand - size / 2.0, size)
		var facing := Vector2(0.0, -into.y)
		# A light belongs at the crossing it stands beside, so only what else stands counts.
		if _taken.all(func(r: Rect2) -> bool: return not r.intersects(foot)):
			_taken.append(foot)
			_out.append({"generator": "VoxStreetProp", "params": _prop(VoxStreetProp.TRAFFIC_LIGHT, _left_behind(0.4)), "at": Vector3(stand.x, 0.0, stand.y), "yaw": _yaw(facing), "foot": foot, "in_street": false, "overhead": true})


## Corners of blocks where two avenues meet: {at, into (toward the block's middle)}.
func _inner_corners() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var city := Rect2()
	for block: Rect2 in _plan["blocks"]:
		city = block if city.size == Vector2.ZERO else city.merge(block)
	for block: Rect2 in _plan["blocks"]:
		for x in 2:
			for z in 2:
				var at := Vector2(block.position.x if x == 0 else block.end.x, block.position.y if z == 0 else block.end.y)
				if city.grow(-1.0).has_point(at):
					out.append({"at": at, "into": Vector2(1.0 if x == 0 else -1.0, 1.0 if z == 0 else -1.0)})
	return out


func _bus_stops() -> void:
	var size := _prop_size(VoxStreetProp.BUS_SHELTER)
	var left := int(_cfg["bus_stops"])
	var edges: Array[Array] = []
	for block: Rect2 in _plan["blocks"]:
		for out in CityLayout.SIDES:
			edges.append([block, out])
	for tries in edges.size() * 3:
		if left == 0:
			return
		var edge: Array = edges[_rng.randi() % edges.size()]
		var block: Rect2 = edge[0]
		var out: Vector2 = edge[1]
		var length := _edge_length(block, out)
		var t := _rng.randf_range(CORNER + 2.0, length - CORNER - 2.0)
		var track := _track_width(block, out)
		var bay := _foot(block, out, t, -track - STOP_BAY / 2.0, Vector2(size.x + 5.0, STOP_BAY))
		if _is_free(bay, true) and _put("VoxStreetProp", _prop(VoxStreetProp.BUS_SHELTER, _left_behind(0.5)), _foot(block, out, t, 0.05 + size.y / 2.0, size), _yaw(out)):
			_taken.append(bay)
			if track > 0.0:
				_out.back()["boarding"] = _foot(block, out, t, -track / 2.0, Vector2(size.x, track))
			# Nothing against the wall behind it, or nobody gets past; patrols step round it here.
			_taken.append(_foot(block, out, t, _pave / 2.0, Vector2(size.x + CityGuards.STEP_ASIDE * 4.0 + LANE * 2.0, _pave)))
			left -= 1


## Washing across the courtyard, bins in a corner, a bench and bicycles.
func _yard(yard: Rect2) -> void:
	if yard.size.x < 5.0 or yard.size.y < 5.0:
		return
	var along_x := yard.size.x >= yard.size.y
	for i in 2:
		var off := (i - 0.5) * 2.4
		var size := Vector2(4.1, 0.4) if along_x else Vector2(0.4, 4.1)
		var spare := maxf(maxf(yard.size.x, yard.size.y) - 4.5, 0.0) / 2.0
		var slid := _rng.randf_range(-1.0, 1.0) * minf(spare, 1.5)
		var centre := yard.get_center() + (Vector2(slid, off) if along_x else Vector2(off, slid))
		_put("VoxTownLife", {"kind": float(VoxTownLife.WASHING), "seed": float(_rng.randi_range(1, 4))}, Rect2(centre - size / 2.0, size), 0.0 if along_x else PI / 2.0)
	for i in 3:
		var at := yard.position + Vector2(0.6 + i * 0.7, 0.55)
		_put("VoxStreetProp", _prop(VoxStreetProp.WHEELED_BIN, _left_behind(0.4)), Rect2(at - Vector2(0.31, 0.39), Vector2(0.62, 0.78)), 0.0)
	var bench := _prop_size(VoxStreetProp.BENCH)
	_put("VoxStreetProp", _prop(VoxStreetProp.BENCH), Rect2(Vector2(yard.end.x - bench.x - 0.5, yard.end.y - bench.y - 0.4), bench), PI)
	for i in 3:
		var size := Vector2(2.5 if i == 2 else 1.8, 0.7)
		var at := Vector2(yard.end.x - 0.15 - size.x, yard.position.y + 1.05 + i * 0.75)
		_put("VoxBicycle", _bicycle(1 if i == 2 else 0, 1 if _rng.randf() < 0.3 else 0), Rect2(at, size), PI / 2.0)
	var rack := Vector2(_prop_size(VoxStreetProp.CYCLE_RACK).x, RACK_DEEP)
	_rack(Rect2(Vector2(yard.position.x + 0.4, yard.end.y - rack.y - 0.3), rack), Vector2.UP)


## A square nothing stands on gets a market's stalls in two rows, cafe tables, and cycle racks
## along two of its edges.
func _square() -> void:
	for square: Rect2 in _plan["squares"]:
		for h: Dictionary in _plan["handmade"]:
			if square.intersects(h["rect"]):
				return
		var stall := _prop_size(VoxStreetProp.MARKET_STALL)
		var count := int(_cfg["stalls"])
		for i in count:
			var row := i % 2
			var at := square.get_center() + Vector2((i / 2 - (count - 1) / 4.0) * 4.0, -2.8 if row == 0 else 2.8)
			_put("VoxStreetProp", _prop(VoxStreetProp.MARKET_STALL, _left_behind(0.5)).merged({"colour": float(i % 4)}, true), Rect2(at - stall / 2.0, stall), 0.0 if row == 0 else PI)
		var rack := Vector2(_prop_size(VoxStreetProp.CYCLE_RACK).x, RACK_DEEP)
		for i in int(_cfg["racks"]):
			var out := Vector2.UP if i % 2 == 0 else Vector2.DOWN
			_rack(_foot(square, out, CORNER + 2.0 + i / 2 * (rack.x + 0.8), 3.4, rack), out)
		var table := _prop_size(VoxStreetProp.CAFE_TABLE)
		for i in 6:
			var at := Vector2(square.position.x + 6.0 + i % 3 * 2.7, square.position.y + 5.0 + i / 3 * 2.7)
			_put("VoxStreetProp", _prop(VoxStreetProp.CAFE_TABLE, _left_behind(0.4)).merged({"colour": 1.0}, true), Rect2(at - table / 2.0, table), _rng.randf_range(-0.3, 0.3))
