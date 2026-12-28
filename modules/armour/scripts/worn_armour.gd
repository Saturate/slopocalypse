class_name WornArmour
extends RefCounted
## Client-only: vests and helmets drawn on bodies, hung from the bone they sit on so they
## move with the body and fall with its corpse.

const PREFIX := "Worn_"
const BONES := {"armour": "Chest", "helmet": "Head"}
## The vest models stand on their bottom edge; this sets that edge at the waist, from the spine
## bone. They hang from the chest, so they turn with the ribs when a body bends.
const VEST_ON_SPINE := Vector3(0.0, -0.06, 0.0)

## Voxel sizes of the stand-in worn further off and in every shadow. A fine vest is about ten
## times the triangles of the person in it; this is about as many.
const COARSE_VEST := 0.03
const COARSE_HELMET := 0.02

## Metres from the camera to which the fine model is drawn.
static var fine_within := 15.0
## Item -> its mesh, built once: many soldiers wear the same piece.
static var _meshes: Dictionary[String, Mesh] = {}
static var _coarse: Dictionary[String, Mesh] = {}


## Draws `worn` ({slot: item}) on `player`, replacing what it wore.
static func show_on(player: Node, worn: Dictionary) -> void:
	var skeleton := player.get_node_or_null("Body/Skeleton") as Skeleton3D
	if skeleton != null:
		_dress(skeleton, worn, Net.has_local_player() and int(player.get_meta(&"peer_id", 0)) == Net.local_peer_id())


## A fallen body as everyone sees it. Copied from your own it holds only your armour's shadow.
static func show_on_corpse(skeleton: Skeleton3D) -> void:
	var worn := {}
	for slot: String in BONES:
		var holder := skeleton.get_node_or_null(PREFIX + slot)
		if holder != null:
			worn[slot] = holder.get_meta(&"item")
			skeleton.remove_child(holder)
			holder.queue_free()
	_dress(skeleton, worn, false)


static func _dress(skeleton: Skeleton3D, worn: Dictionary, own: bool) -> void:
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
		var at := _offset(skeleton, item)
		var shadow := _part(holder, _coarse_mesh(item), at)
		shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		# You see your own arms, not your own vest: only its shadow.
		if not own:
			shadow.visibility_range_end = fine_within
			var fine := _part(holder, _fine_mesh(item), at)
			fine.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			fine.visibility_range_end = fine_within
			_part(holder, _coarse_mesh(item), at).visibility_range_begin = fine_within
		skeleton.add_child(holder)


static func _part(holder: Node3D, mesh: Mesh, at: Vector3) -> MeshInstance3D:
	var out := MeshInstance3D.new()
	out.mesh = mesh
	out.position = at
	out.material_override = _person_material()
	# Like everything on a person, blood on the ground and walls never paints it.
	out.layers = RenderLayers.NO_DECALS
	holder.add_child(out)
	return out


static func _fine_mesh(item: String) -> Mesh:
	if not _meshes.has(item):
		_meshes[item] = _build(item, {})
	return _meshes[item]


static func _coarse_mesh(item: String) -> Mesh:
	if not _coarse.has(item):
		_coarse[item] = _build(item, {"voxel": COARSE_VEST if VoxArmour.kind_of(item) >= 0 else COARSE_HELMET})
	return _coarse[item]


static func _build(item: String, values: Dictionary) -> Mesh:
	var vest := VoxArmour.kind_of(item)
	if vest >= 0:
		return VoxGenerator.to_mesh(VoxArmour.new().build(values.merged({"kind": vest})))
	return VoxGenerator.to_mesh(VoxHelmet.new().build(values.merged({"kind": VoxHelmet.kind_of(item)})))


## The item's model on its own (the ground, its icon).
static func model_of(item: String) -> MeshInstance3D:
	var out := MeshInstance3D.new()
	out.mesh = _fine_mesh(item)
	# A vest is hollow: seen from above or below its icon is an empty frame.
	if VoxArmour.kind_of(item) >= 0:
		out.set_meta(&"icon_front", true)
	return out


static var _material: StandardMaterial3D


## The voxel material with the mark that keeps lit windows from glowing over a person.
static func _person_material() -> StandardMaterial3D:
	if _material == null:
		_material = VoxGenerator.material().duplicate()
		StencilMarks.mark(_material, StencilMarks.PERSON)
	return _material


static func _offset(skeleton: Skeleton3D, item: String) -> Vector3:
	var vest := VoxArmour.kind_of(item)
	if vest < 0:
		return Vector3.ZERO
	var at := VEST_ON_SPINE - Vector3.UP * (VoxArmour.FLAP if vest >= 4 else 0.0)
	var spine := skeleton.get_bone_global_rest(skeleton.find_bone("Spine"))
	return skeleton.get_bone_global_rest(skeleton.find_bone("Chest")).affine_inverse() * (spine * at)
