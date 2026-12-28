class_name WornArmour
extends RefCounted
## Client-only: vests and helmets drawn on bodies, hung from the bone they sit on so they
## move with the body and fall with its corpse.

const PREFIX := "Worn_"
const BONES := {"armour": "Spine", "helmet": "Head"}
## The vest models stand on their bottom edge; this sets that edge on the spine bone's waist.
const VEST_ON_SPINE := Vector3(0.0, -0.06, 0.0)

## Item -> its mesh, built once: many soldiers wear the same piece.
static var _meshes: Dictionary[String, Mesh] = {}


## Draws `worn` ({slot: item}) on `player`, replacing what it wore.
static func show_on(player: Node, worn: Dictionary) -> void:
	var skeleton := player.get_node_or_null("Body/Skeleton") as Skeleton3D
	if skeleton == null:
		return
	for slot: String in BONES:
		var old := skeleton.get_node_or_null(PREFIX + slot)
		var item := str(worn.get(slot, ""))
		if old != null:
			if str(old.get_meta(&"item", "")) == item:
				continue
			skeleton.remove_child(old)
			old.queue_free()
		if item.is_empty():
			continue
		var holder := BoneAttachment3D.new()
		holder.name = PREFIX + slot
		holder.bone_name = str(BONES[slot])
		holder.set_meta(&"item", item)
		var mesh := model_of(item)
		mesh.position = _offset(item)
		mesh.material_override = _person_material()
		# You see your own arms, not your own vest: only its shadow.
		if Net.has_local_player() and int(player.get_meta(&"peer_id", 0)) == Net.local_peer_id():
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		holder.add_child(mesh)
		skeleton.add_child(holder)


static func model_of(item: String) -> MeshInstance3D:
	if not _meshes.has(item):
		var vest := VoxArmour.kind_of(item)
		_meshes[item] = VoxGenerator.to_mesh(VoxArmour.new().build({"kind": vest}) if vest >= 0 else VoxHelmet.new().build({"kind": VoxHelmet.kind_of(item)}))
	var out := MeshInstance3D.new()
	out.mesh = _meshes[item]
	return out


static var _material: StandardMaterial3D


## The voxel material with the mark that keeps lit windows from glowing over a person.
static func _person_material() -> StandardMaterial3D:
	if _material == null:
		_material = VoxGenerator.material().duplicate()
		StencilMarks.mark(_material, StencilMarks.PERSON)
	return _material


static func _offset(item: String) -> Vector3:
	var vest := VoxArmour.kind_of(item)
	if vest < 0:
		return Vector3.ZERO
	return VEST_ON_SPINE - Vector3.UP * (VoxArmour.FLAP if vest >= 4 else 0.0)
