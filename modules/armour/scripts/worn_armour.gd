class_name WornArmour
extends RefCounted
## Client-only: vests and helmets drawn on bodies (ArmourShape), carried by the same bones, so
## they bend with the body and fall with its corpse.

const PREFIX := "Worn_"
const SLOTS: Array[String] = ["armour", "helmet"]
## Metres from the camera to which a visor is drawn: past it nobody can tell it is there.
const VISOR_SEEN := 30.0


## Draws `worn` ({slot: item}) on `player`, replacing what it wore.
static func show_on(player: Node, worn: Dictionary) -> void:
	var skeleton := player.get_node_or_null("Body/Skeleton") as Skeleton3D
	if skeleton != null:
		_dress(skeleton, worn, Net.has_local_player() and int(player.get_meta(&"peer_id", 0)) == Net.local_peer_id())


## A fallen body as everyone sees it. Copied from your own it holds only your armour's shadow.
static func show_on_corpse(skeleton: Skeleton3D) -> void:
	var worn := {}
	for slot in SLOTS:
		var old := skeleton.get_node_or_null(PREFIX + slot)
		if old != null:
			worn[slot] = old.get_meta(&"item")
			skeleton.remove_child(old)
			old.queue_free()
	_dress(skeleton, worn, false)


static func _dress(skeleton: Skeleton3D, worn: Dictionary, own: bool) -> void:
	for slot in SLOTS:
		var old := skeleton.get_node_or_null(PREFIX + slot)
		var item := str(worn.get(slot, ""))
		if old != null:
			if str(old.get_meta(&"item", "")) == item:
				continue
			skeleton.remove_child(old)
			old.queue_free()
		if item.is_empty():
			continue
		var piece := _part(ArmourShape.worn(item))
		piece.name = PREFIX + slot
		piece.set_meta(&"item", item)
		piece.skin = _skin_of(skeleton)
		skeleton.add_child(piece)
		piece.skeleton = NodePath("..")
		# You see your own arms, not your own vest: only its shadow.
		if own:
			piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			continue
		var visor := ArmourShape.visor(item, true)
		if visor != null:
			var pane := _part(visor)
			pane.name = "Visor"
			pane.skin = piece.skin
			pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			pane.visibility_range_end = VISOR_SEEN
			piece.add_child(pane)
			pane.skeleton = NodePath("../..")


static func _part(mesh: Mesh) -> MeshInstance3D:
	var out := MeshInstance3D.new()
	out.mesh = mesh
	# Like everything on a person, blood on the ground and walls never paints it.
	out.layers = RenderLayers.NO_DECALS
	return out


## The body's own skin when it has one: they are all the same.
static func _skin_of(skeleton: Skeleton3D) -> Skin:
	var body := skeleton.get_node_or_null(^"Mesh") as MeshInstance3D
	return body.skin if body != null and body.skin != null else skeleton.create_skin_from_rest_transforms()


## The item's model on its own (the ground, its icon).
static func model_of(item: String) -> MeshInstance3D:
	var out := _part(ArmourShape.alone(item))
	var visor := ArmourShape.visor(item, false)
	if visor != null:
		out.add_child(_part(visor))
	# A vest is hollow: seen from above or below its icon is an empty frame.
	if ArmourShape.is_vest(item):
		out.set_meta(&"icon_front", true)
	return out
