extends GdUnitTestSuite
## A fallen part comes down in chunks that are all of it, land where it lands, and go.

const SIZE := Vector3(9.0, 6.0, 0.45)


func _chunks(holder: Node3D) -> Array[FallingPart]:
	var model := VoxelModel.new()
	model.setup(SIZE, 0.15)
	model.fill_box(-Vector3(SIZE.x, 0.0, SIZE.z) / 2.0, Vector3(SIZE.x / 2.0, SIZE.y, SIZE.z / 2.0), Color.RED, 0.0, 0)
	var rest := Vector3(1.0, 3.0, -4.0)
	var box := AABB(rest - Vector3(SIZE.x, 0.0, SIZE.z) / 2.0, SIZE)
	var out := FallingPart.chunks_of({"box": box, "drop": 3.0, "kilos": 5000.0}, {"model": model, "offset": rest}, null, (Data.load_json("res://modules/city/data/city.json") as Dictionary)["collapse"])
	for chunk in out:
		holder.add_child(chunk)
	return out


func test_the_chunks_are_the_whole_part_and_land_at_its_foot() -> void:
	var chunks := _chunks(auto_free(Node3D.new()))
	assert_int(chunks.size()).is_between(3, FallingPart.MOST_CHUNKS)
	var voxels := 0
	for chunk in chunks:
		voxels += chunk.model.voxel_count()
		assert_float(chunk.box.position.y - chunk.drop).is_equal_approx(0.0, 0.01)
	assert_int(voxels).is_equal(roundi(SIZE.x / 0.15) * roundi(SIZE.y / 0.15) * roundi(SIZE.z / 0.15))


func test_they_fall_land_and_are_gone() -> void:
	var holder: Node3D = auto_free(Node3D.new())
	add_child(holder)
	var landed: Array[Dictionary] = []
	var hear := func(p: Dictionary) -> void: landed.append(p)
	EventBus.subscribe(&"city.part_landed", hear)
	var chunks := _chunks(holder)
	for i in 600:
		for chunk in chunks:
			if is_instance_valid(chunk) and not chunk.is_queued_for_deletion():
				chunk._process(1.0 / 60.0)
	EventBus.unsubscribe(&"city.part_landed", hear)
	await get_tree().process_frame
	assert_int(landed.size()).is_between(1, chunks.size() - 1)
	assert_float((landed[0]["position"] as Vector3).y).is_equal_approx(0.0, 0.01)
	assert_int(holder.get_child_count()).is_equal(0)
