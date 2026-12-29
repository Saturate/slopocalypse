extends GdUnitTestSuite
## People are drawn as smooth skins over the skeleton (#705): joints shared by neighbouring
## bones, the same size as the boxes the hits and the gear are made for, and fewer triangles
## the further off they are.

const BODY := "res://modules/player/scenes/player_body.tscn"
const PARTS: Array[String] = ["Mesh", "Arms"]
## The body this one replaced stood in this box, metres.
const STOOD := AABB(Vector3(-0.33, 0.0, -0.57), Vector3(0.66, 1.82, 0.74))
const MOST_TRIANGLES := 22000

var _skeleton: Skeleton3D
var _body: Node


func before() -> void:
	_body = (load(BODY) as PackedScene).instantiate()
	_skeleton = _body.get_node("Skeleton")


func after() -> void:
	_body.free()


func test_every_point_rides_on_neighbouring_bones_that_share_it_fully() -> void:
	for part in PARTS:
		var arrays := _mesh(part).surface_get_arrays(0)
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		for v in range(0, weights.size(), 4):
			var sum := weights[v] + weights[v + 1] + weights[v + 2] + weights[v + 3]
			if absf(sum - 1.0) > 0.01:
				fail("%s: weights at %d sum to %.3f" % [part, v / 4, sum])
				return
			if weights[v + 1] > 0.01 and not _neighbours(bones[v], bones[v + 1]):
				fail("%s: %s and %s share a point" % [part, _skeleton.get_bone_name(bones[v]), _skeleton.get_bone_name(bones[v + 1])])
				return


func test_a_body_is_as_tall_as_its_hitbox_and_stands_on_the_ground() -> void:
	var box := _mesh("Mesh").get_aabb()
	assert_float(box.position.y).is_equal_approx(STOOD.position.y, 0.03)
	assert_float(box.end.y).is_equal_approx(STOOD.end.y, 0.05)
	assert_float(box.size.x).is_less(STOOD.size.x)


func test_nobody_can_look_into_a_head_from_above() -> void:
	var parts := BodyParts.on(_skeleton)
	parts.head(Color.WHITE, Color.BLACK, 1)
	assert_int(_open_edges(parts.shape.mesh(null).get_surface_arrays(0), 1.6)).is_equal(0)
	parts.shape.clear()
	parts.shell(Color.BLACK, 0.01, 0.0)
	assert_int(_open_edges(parts.shape.mesh(null).get_surface_arrays(0), 1.8)).is_equal(0)


func test_a_far_body_has_a_fraction_of_the_triangles() -> void:
	var all := 0
	for part in PARTS:
		var surface := RenderingServer.mesh_get_surface(_mesh(part).get_rid(), 0)
		var full := int(surface["index_count"]) / 3
		all += full
		var steps: Array = surface.get("lods", [])
		assert_array(steps).is_not_empty()
		var bytes_each := 2 if int(surface["vertex_count"]) <= 65536 else 4
		var fewest := (steps[-1]["index_data"] as PackedByteArray).size() / bytes_each / 3
		print("%s: %d triangles, %d points, steps %s" % [part, full, surface["vertex_count"], steps.map(func(s: Dictionary) -> int: return (s["index_data"] as PackedByteArray).size() / bytes_each / 3)])
		assert_int(fewest).override_failure_message("%s: %d of %d left far off" % [part, fewest, full]).is_less(full / 3)
	assert_int(all).is_less(MOST_TRIANGLES)


## Edges with a face on one side only, both ends higher than `above`; points in the same place
## count as one.
func _open_edges(arrays: Array, above: float) -> int:
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var faces := {}
	for t in range(0, indices.size(), 3):
		for k in 3:
			var a := verts[indices[t + k]].snappedf(0.0001)
			var b := verts[indices[t + (k + 1) % 3]].snappedf(0.0001)
			if a.y > above and b.y > above and a != b:
				var edge := [a, b] if a < b else [b, a]
				faces[edge] = int(faces.get(edge, 0)) + 1
	return faces.values().count(1)


func _mesh(part: String) -> Mesh:
	return (_skeleton.get_node(part) as MeshInstance3D).mesh


## A parent and child, or two that hang from the same bone.
func _neighbours(a: int, b: int) -> bool:
	return _skeleton.get_bone_parent(a) == b or _skeleton.get_bone_parent(b) == a or _skeleton.get_bone_parent(a) == _skeleton.get_bone_parent(b)
