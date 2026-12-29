class_name BuildingBlast
extends RefCounted
## What a blast takes out of an apartment block (#161): a ragged hole through whatever stands
## there, walls, floors and furniture alike, and the windows further round it. Worked out by the
## server alone, as integer edits every instance applies.

const REQUIRED := {"hole_share": TYPE_FLOAT, "bites": TYPE_FLOAT, "bite_share": TYPE_FLOAT, "glass_share": TYPE_FLOAT}


## How far from a blast of `radius` anything can break, metres.
static func reach(radius: float, config: Dictionary) -> float:
	var hole := float(config["hole_share"])
	return radius * maxf(hole * (1.0 + float(config["bite_share"])), float(config["glass_share"]))


## The edits for a blast of `radius` at `at` (the building's own space): one sphere, and
## `bites` smaller ones round its edge so it doesn't look drilled. Empty when it touches nothing.
static func edits(building: CityBuilding, at: Vector3, radius: float, config: Dictionary, rng: RandomNumberGenerator) -> PackedByteArray:
	var hole := radius * float(config["hole_share"])
	var bite := hole * float(config["bite_share"])
	var out := PackedByteArray()
	out.append_array(_sphere(building, at, hole))
	for i in int(config["bites"]):
		var way := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
		out.append_array(_sphere(building, at + way * hole, bite * rng.randf_range(0.6, 1.0)))
	out.append_array(_panes(building, at, radius * float(config["glass_share"])))
	return out


static func _sphere(building: CityBuilding, at: Vector3, radius: float) -> PackedByteArray:
	if not building.bounds().grow(radius).has_point(at):
		return PackedByteArray()
	var cells := radius / building.model.voxel_size()
	return VoxelModel.edit_cut_sphere(building.model.cell_of(at), floori(cells * cells))


## Whole windows, never half a pane.
static func _panes(building: CityBuilding, at: Vector3, radius: float) -> PackedByteArray:
	var glass := VoxMaterials.index_of("window_glass")
	var out := PackedByteArray()
	for window: Dictionary in building.windows():
		var box := WindowLights.box_of(window)
		if box.get_center().distance_to(at) > radius:
			continue
		var cells := building.model.cells_in_box(box.position, box.end)
		if building.model.count_material(box.position, box.end, glass) > 0:
			out.append_array(VoxelModel.edit_cut_material(cells[0], cells[1], glass))
	return out
