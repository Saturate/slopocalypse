extends GdUnitTestSuite
## A soldier's uniform is dyed cloth on the usual body: skin and hair keep their own colour,
## everyone in a faction shares one mesh, and the person mark stays, so a lit window's glow
## never hides one.

const TINT := [0.2, 0.3, 0.4]


func test_only_the_cloth_takes_the_tint() -> void:
	var plain := _worn(null)
	var dyed := _worn(TINT)
	for part in plain.size():
		var before: PackedColorArray = plain[part].surface_get_arrays(0)[Mesh.ARRAY_COLOR]
		var after: PackedColorArray = dyed[part].surface_get_arrays(0)[Mesh.ARRAY_COLOR]
		var cloth := 0
		var skin := 0
		for v in before.size():
			var wanted := before[v]
			if before[v].a > 0.5:
				cloth += 1
				wanted = Color(wanted.r * TINT[0], wanted.g * TINT[1], wanted.b * TINT[2])
			else:
				skin += 1
			if Vector3(after[v].r - wanted.r, after[v].g - wanted.g, after[v].b - wanted.b).length() > 0.02:
				fail("vertex %d of part %d is %s, not %s" % [v, part, after[v], wanted])
				return
		assert_int(cloth).is_greater(100)
		assert_int(skin).is_greater(100)


func test_a_faction_shares_its_meshes() -> void:
	assert_object(_worn(TINT)[0]).is_same(_worn(TINT)[0])


func test_a_tinted_soldier_is_still_marked_as_a_person() -> void:
	for mesh in _worn(TINT):
		var material := mesh.surface_get_material(0) as BaseMaterial3D
		assert_int(material.stencil_mode).is_equal(BaseMaterial3D.STENCIL_MODE_CUSTOM)
		assert_int(material.stencil_reference).is_equal(StencilMarks.PERSON)


func _worn(tint: Variant) -> Array[Mesh]:
	var module: Node = auto_free((load("res://modules/enemies/enemies_module.gd") as GDScript).new())
	auto_free(module.get(&"_spawner"))
	var enemy: Node = auto_free((load("res://modules/player/scenes/player.tscn") as PackedScene).instantiate())
	if tint != null:
		module.call(&"_tint", enemy, tint)
	var out: Array[Mesh] = []
	for part: String in ["Body/Skeleton/Mesh", "Body/Skeleton/Arms"]:
		out.append((enemy.get_node(part) as MeshInstance3D).mesh)
	return out
