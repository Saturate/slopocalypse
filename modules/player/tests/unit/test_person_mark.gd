extends GdUnitTestSuite
## Every part of a body marks itself as a person, so a lit window's glow never hides one.


func test_every_part_of_a_body_is_marked_as_a_person() -> void:
	var body: Node = auto_free((load("res://modules/player/scenes/player_body.tscn") as PackedScene).instantiate())
	for part: String in ["Skeleton/Mesh", "Skeleton/Arms"]:
		var mesh := (body.get_node(part) as MeshInstance3D).mesh
		_is_marked(mesh.surface_get_material(0) as BaseMaterial3D)
	_is_marked(Armband._material("civilians"))


func test_first_person_arms_keep_the_mark() -> void:
	var body: Node = auto_free((load("res://modules/player/scenes/player_body.tscn") as PackedScene).instantiate())
	PlayerBody.first_person(body)
	_is_marked((body.get_node("Skeleton/Arms") as MeshInstance3D).material_override as BaseMaterial3D)


func _is_marked(material: BaseMaterial3D) -> void:
	assert_int(material.stencil_mode).is_equal(BaseMaterial3D.STENCIL_MODE_CUSTOM)
	assert_int(material.stencil_flags).is_equal(BaseMaterial3D.STENCIL_FLAG_WRITE)
	assert_int(material.stencil_compare).is_equal(BaseMaterial3D.STENCIL_COMPARE_ALWAYS)
	assert_int(material.stencil_reference).is_equal(StencilMarks.PERSON)
