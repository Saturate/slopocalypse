extends SkeletonModifier3D
## Straightens the legs behind someone who crawls: the clips are made for standing, where a
## foot set back would stick up in the air once the body lies down. Off for everyone else.

const LEGS: Array[StringName] = [&"UpperLeg_L", &"LowerLeg_L", &"UpperLeg_R", &"LowerLeg_R"]
const FEET: Array[StringName] = [&"Foot_L", &"Foot_R"]
## The toes point back along the ground.
const POINTED := deg_to_rad(-62.0)

## 0 as the clip has them, 1 straight.
var amount := 0.0


func _process_modification_with_delta(_delta: float) -> void:
	var skeleton := get_skeleton()
	for bone in LEGS:
		var i := skeleton.find_bone(bone)
		if i >= 0:
			var straight := skeleton.get_bone_rest(i).basis.get_rotation_quaternion()
			skeleton.set_bone_pose_rotation(i, skeleton.get_bone_pose_rotation(i).slerp(straight, amount))
	for bone in FEET:
		var i := skeleton.find_bone(bone)
		if i >= 0:
			var pointed := skeleton.get_bone_rest(i).basis.get_rotation_quaternion() * Quaternion(Vector3.RIGHT, POINTED)
			skeleton.set_bone_pose_rotation(i, skeleton.get_bone_pose_rotation(i).slerp(pointed, amount))
