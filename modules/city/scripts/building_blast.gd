class_name BuildingBlast
extends RefCounted
## What a blast takes out of an apartment block (#161): a ragged hole through whatever stands
## there, walls, floors and furniture alike, and the windows further round it. Worked out by the
## server alone, as integer edits every instance applies.

const REQUIRED := {"hole_share": TYPE_FLOAT, "bites": TYPE_FLOAT, "bite_share": TYPE_FLOAT, "glass_share": TYPE_FLOAT, "soot_share": TYPE_FLOAT}
## How much further than its radius a torn edge can go (`Edit::Tear`).
const TEAR_OVER := 1.2
## Round a hole, metres looked through for pieces it left hanging.
const ADRIFT_MARGIN := 0.75
## How far a window's frame and sill reach past its opening, metres.
const FRAME_ROUND := 0.35


## How far from a blast of `radius` anything can break, metres.
static func reach(radius: float, config: Dictionary) -> float:
	return maxf(solid_reach(radius, config), radius * maxf(float(config["glass_share"]), float(config["soot_share"])))


## How far from a blast of `radius` it can take out anything that is in the way of a body:
## glass isn't, so the panes further out don't count.
static func solid_reach(radius: float, config: Dictionary) -> float:
	return _torn(radius * float(config["hole_share"]), config) + ADRIFT_MARGIN


## The furthest a hole of radius `hole` can reach with its bites.
static func _torn(hole: float, config: Dictionary) -> float:
	return hole * maxf(TEAR_OVER, 1.0 + float(config["bite_share"]) * TEAR_OVER)


## The edits for a blast of `radius` at `at` (the building's own space): one torn hole, and
## `bites` smaller ones round its edge so it doesn't look drilled; the windows it reaches with
## their frames, the panes further out, soot, and whatever is left hanging. Empty when it
## touches nothing.
static func edits(building: CityBuilding, at: Vector3, radius: float, config: Dictionary, rng: RandomNumberGenerator) -> PackedByteArray:
	var hole := radius * float(config["hole_share"])
	var bite := hole * float(config["bite_share"])
	var out := PackedByteArray()
	out.append_array(tear(building, at, hole, rng))
	for i in int(config["bites"]):
		var way := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
		out.append_array(tear(building, at + way * hole, bite * rng.randf_range(0.6, 1.0), rng))
	if out.is_empty():
		return _windows(building, at, 0.0, radius * float(config["glass_share"]))
	out.append_array(_windows(building, at, _torn(hole, config), radius * float(config["glass_share"])))
	var model := building.model
	var cells := radius * float(config["soot_share"]) / model.voxel_size()
	out.append_array(VoxelModel.edit_scorch(model.cell_of(at), floori(cells * cells), rng.randi() % 256))
	var most := Vector3.ONE * (_torn(hole, config) + ADRIFT_MARGIN)
	out.append_array(VoxelModel.edit_cut_adrift(model.cell_of(at - most), model.cell_of(at + most)))
	return out


## One torn hole of `radius` at `at` (the building's own space); empty when that is outside it.
static func tear(building: CityBuilding, at: Vector3, radius: float, rng: RandomNumberGenerator) -> PackedByteArray:
	if not building.bounds().grow(radius).has_point(at):
		return PackedByteArray()
	var cells := radius / building.model.voxel_size()
	return VoxelModel.edit_tear(building.model.cell_of(at), floori(cells * cells), rng.randi() % 256)


## Whole panes within `radius`, never half of one, and the whole frame too of a window
## with its middle within `torn`, unless that reaches past where collision is made again.
static func _windows(building: CityBuilding, at: Vector3, torn: float, radius: float) -> PackedByteArray:
	var glass := VoxMaterials.index_of("window_glass")
	var frame := VoxMaterials.index_of("painted_wood")
	var out := PackedByteArray()
	for window: Dictionary in building.windows():
		var box := WindowLights.box_of(window)
		if box.get_center().distance_to(at) > radius:
			continue
		var cells := building.model.cells_in_box(box.position, box.end)
		if building.model.count_material(box.position, box.end, glass) > 0:
			out.append_array(VoxelModel.edit_cut_material(cells[0], cells[1], glass))
		var around := box.grow(FRAME_ROUND)
		if box.get_center().distance_to(at) < torn and AABB(at, Vector3.ZERO).grow(torn + ADRIFT_MARGIN).encloses(around):
			cells = building.model.cells_in_box(around.position, around.end)
			if building.model.count_material(around.position, around.end, frame) > 0:
				out.append_array(VoxelModel.edit_cut_material(cells[0], cells[1], frame))
	return out
