extends GdUnitTestSuite
## Vests and helmets drawn on bodies and on the dead (#565).

const PLAYER := "res://modules/player/scenes/player.tscn"
const WORN := {"armour": "armour_3", "helmet": "helmet_heavy"}
## The vest, the helmet and its visor.
const MESHES := 3

var _person: PlayerController


func before_test() -> void:
	_person = auto_free((load(PLAYER) as PackedScene).instantiate())
	_person.set_meta(&"peer_id", -9100)
	add_child(_person)
	_person.set_physics_process(false)


func _skeleton() -> Skeleton3D:
	return _person.get_node("Body/Skeleton") as Skeleton3D


func _meshes() -> Array[Node]:
	return _skeleton().find_children("*", "MeshInstance3D", true, false).filter(func(m: Node) -> bool: return str(m.name).begins_with(WornArmour.PREFIX) or str(m.get_parent().name).begins_with(WornArmour.PREFIX))


func test_blood_decals_never_paint_armour_on_the_living_or_the_dead() -> void:
	WornArmour.show_on(_person, WORN)
	assert_int(_meshes().size()).is_equal(MESHES)
	for mesh in _meshes():
		assert_int((mesh as MeshInstance3D).layers).is_equal(RenderLayers.NO_DECALS)
	WornArmour.show_on_corpse(_skeleton())
	assert_int(_meshes().size()).is_equal(MESHES)
	for mesh in _meshes():
		assert_int((mesh as MeshInstance3D).layers).is_equal(RenderLayers.NO_DECALS)


func test_taking_armour_off_takes_it_off_the_body() -> void:
	WornArmour.show_on(_person, WORN)
	WornArmour.show_on(_person, {"helmet": "helmet_light"})
	assert_object(_skeleton().get_node_or_null("Worn_armour")).is_null()
	assert_object(_skeleton().get_node_or_null("Worn_helmet")).is_not_null()


func test_helmets_on_the_ground_lie_on_their_side_and_not_upside_down() -> void:
	var armour: Node = auto_free((load("res://modules/armour/armour_module.gd") as GDScript).new())
	add_child(armour)
	for item: String in ["helmet_light", "helmet_heavy"]:
		var loot: LootItem = auto_free(LootItem.new())
		add_child(loot)
		var model: Node3D = armour.call(&"lying", item)
		loot.set_visual(model)
		assert_float(absf(model.global_basis.y.normalized().dot(Vector3.UP))).override_failure_message("%s is upright or upside down" % item).is_less(0.01)


func test_worn_armour_is_carried_by_the_bones_of_the_body() -> void:
	WornArmour.show_on(_person, WORN)
	assert_int(_meshes().size()).is_equal(MESHES)
	for mesh: MeshInstance3D in _meshes():
		assert_object(mesh.get_node_or_null(mesh.skeleton)).override_failure_message("%s hangs on no body" % mesh.name).is_same(_skeleton())
		assert_object(mesh.skin).is_not_null()
