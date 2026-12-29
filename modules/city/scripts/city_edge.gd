class_name CityEdge
extends RefCounted
## The footway round the outside of the city's ring street, so its asphalt ends at a kerb and
## not in the grass. It stands on the level ground the map leaves round the city, and is open
## where a road comes in. Clipped hedges stand along its outer side in stretches, with gaps to
## walk out through: like tree crowns they stop eyes, not bodies or bullets.

## How wide the footway is: what the map levels past the city's edge (earthworks `shoulder`).
const WIDE := 1.5
## A road's mouth is open this far past the road's own edge.
const MOUTH_ROOM := 0.8
const STEP := 0.5
## Shorter bits between two mouths are left out.
const SHORTEST := 2.0
## A hedge: its depth, how high it stands over the footway, and the range its lengths and the
## gaps between them are drawn from.
const HEDGE_DEEP := 0.55
const HEDGE_HIGH := 1.25
const HEDGE_LONG := Vector2(6.0, 13.0)
const HEDGE_GAP := Vector2(2.0, 4.5)
const HEDGE_VOXEL := 0.11
const HEDGE := Color(0.17, 0.25, 0.1)
const HEDGE_DRY := Color(0.33, 0.27, 0.13)
## Drawn in lengths of at most this.
const PIECE := 36.0


## The footway's stretches, [{rect, out (Vector2, away from the city)}], for a city `size` a
## side. `is_road` tells whether a road runs at a spot (Vector2, in city metres).
static func plan(size: float, is_road: Callable) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var half := size / 2.0
	for side in CityLayout.SIDES:
		var along := Vector2(absf(side.y), absf(side.x))
		# The stretches along x take the corners.
		var reach := half + (WIDE if side.x == 0.0 else 0.0)
		var from := -reach
		var steps := ceili(reach * 2.0 / STEP)
		for i in steps + 1:
			var t := minf(-reach + i * STEP, reach)
			var open: bool = is_road.call(side * (half + WIDE / 2.0) + along * t)
			var is_last := i == steps
			if open or is_last or t - from >= PIECE:
				var to := t - (STEP if open else 0.0)
				if to - from >= SHORTEST:
					var a := side * half + along * from
					var b := side * (half + WIDE) + along * to
					out.append({"rect": Rect2(a, Vector2.ZERO).expand(b), "out": side})
				from = t + STEP if open else t
	return out


## Where hedges stand on the footway's `stretches`: footprints, the same for the same seed.
static func hedges(stretches: Array[Dictionary], seed_value: int) -> Array[Rect2]:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var out: Array[Rect2] = []
	for stretch in stretches:
		var rect: Rect2 = stretch["rect"]
		var side: Vector2 = stretch["out"]
		var along := Vector2(absf(side.y), absf(side.x))
		var length := rect.size.dot(along)
		var t := rng.randf_range(HEDGE_GAP.x, HEDGE_GAP.y) / 2.0
		while t + HEDGE_LONG.x < length:
			var to := minf(t + rng.randf_range(HEDGE_LONG.x, HEDGE_LONG.y), length)
			var outer := rect.get_center() - along * length / 2.0 + side * WIDE / 2.0
			out.append(Rect2(outer + along * t, Vector2.ZERO).expand(outer + along * to - side * HEDGE_DEEP))
			t = to + rng.randf_range(HEDGE_GAP.x, HEDGE_GAP.y)
	return out


## A hedge of `size` on the ground in voxels, standing on y 0: clipped square some time ago,
## so its top and sides have grown ragged, with dry patches.
static func hedge(size: Vector2, seed_value: int) -> VoxelModel:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var m := VoxGenerator.new_model()
	m.setup(Vector3(size.x, HEDGE_HIGH + HEDGE_VOXEL * 2.0, size.y), HEDGE_VOXEL)
	var long := maxf(size.x, size.y)
	var along := Vector3.RIGHT if size.x > size.y else Vector3.BACK
	var deep := minf(size.x, size.y)
	var t := -long / 2.0
	while t < long / 2.0 - 0.001:
		var to := minf(t + rng.randf_range(0.3, 0.9), long / 2.0)
		var high := HEDGE_HIGH + HEDGE_VOXEL * rng.randi_range(-1, 1)
		var half := deep / 2.0 - HEDGE_VOXEL * rng.randf_range(0.0, 1.0)
		var across := Vector3(along.z, 0.0, along.x) * half
		var colour := HEDGE.lerp(HEDGE_DRY, rng.randf_range(0.0, 0.3) if rng.randf() < 0.8 else rng.randf_range(0.5, 0.9))
		m.fill_box(along * t - across, along * to + across + Vector3.UP * high, colour, 0.22, seed_value + roundi(t * 10.0))
		t = to
	return m


## One stretch in voxels, a kerb high: kerb stones on the street's side, slabs behind them.
static func build(stretch: Dictionary, high: float, paving: Color, stone: Color, kerb: float, tile: float, seed_value: int) -> VoxelModel:
	var rect: Rect2 = stretch["rect"]
	var side: Vector2 = stretch["out"]
	var along := Vector2(absf(side.y), absf(side.x))
	var length := rect.size.dot(along)
	var m := VoxGenerator.new_model()
	m.setup(Vector3(rect.size.x, high, rect.size.y), high)
	var box := func(from: float, to: float, inner: float, outer: float) -> Array[Vector3]:
		var a := along * (from - length / 2.0) + side * (inner - WIDE / 2.0)
		var b := along * (to - length / 2.0) + side * (outer - WIDE / 2.0)
		return [Vector3(minf(a.x, b.x), 0.0, minf(a.y, b.y)), Vector3(maxf(a.x, b.x), high, maxf(a.y, b.y))]
	var whole: Array[Vector3] = box.call(0.0, length, 0.0, WIDE)
	m.fill_box(whole[0], whole[1], paving, 0.05, seed_value)
	var k := 0
	var t := 0.0
	while t < length - 0.001:
		var joint: Array[Vector3] = box.call(t, t + high, kerb, WIDE)
		m.paint_box(joint[0], joint[1], paving.darkened(0.08), 0.0, 0)
		t += tile * 2.0
	t = 0.0
	while t < length - 0.001:
		var to := minf(t + CitySite.KERB_STONE_LENGTH, length)
		var one: Array[Vector3] = box.call(t, to, 0.0, kerb)
		m.paint_box(one[0], one[1], stone * (1.0 if k % 2 == 0 else 0.95), 0.03, seed_value + k)
		t = to
		k += 1
	return m
