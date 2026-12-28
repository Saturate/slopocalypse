extends GdUnitTestSuite
## A soldier's uniform is a copy of the body's material, person mark included, so a lit
## window's glow never hides one.


func test_a_tinted_soldier_is_still_marked_as_a_person() -> void:
	var module: Node = auto_free((load("res://modules/enemies/enemies_module.gd") as GDScript).new())
	auto_free(module.get(&"_spawner"))
	var enemy: Node = auto_free((load("res://modules/player/scenes/player.tscn") as PackedScene).instantiate())
	module.call(&"_tint", enemy, [0.2, 0.3, 0.4])
	for part: String in ["Body/Skeleton/Mesh", "Body/Skeleton/Arms"]:
		var material := (enemy.get_node(part) as MeshInstance3D).material_override as BaseMaterial3D
		assert_float(material.albedo_color.b).is_equal_approx(0.4, 0.01)
		assert_int(material.stencil_mode).is_equal(BaseMaterial3D.STENCIL_MODE_CUSTOM)
		assert_int(material.stencil_reference).is_equal(StencilMarks.PERSON)
