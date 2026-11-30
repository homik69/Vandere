class_name ArmAimModifier
extends SkeletonModifier3D
## Turns the upper arm so the whole arm (shoulder -> wrist) points at `target`.
## Uses the smallest rotation that does it, so the arm keeps the twist and elbow
## bend from the animation. Fade it in and out with `influence`.

@export var target: Node3D
@export var upper_arm_bone := "arm right shoulder 2"
@export var end_bone := "arm right wrist"

var _arm := -1
var _end := -1


func _process_modification_with_delta(_delta: float) -> void:
	var skeleton := get_skeleton()
	if not skeleton or not target:
		return
	if _arm == -1:
		_arm = skeleton.find_bone(upper_arm_bone)
		_end = skeleton.find_bone(end_bone)
		if _arm == -1 or _end == -1:
			return

	# Everything below is in skeleton space.
	var arm_pose := skeleton.get_bone_global_pose(_arm)
	var target_pos := skeleton.global_transform.affine_inverse() * target.global_position
	var current_dir := (skeleton.get_bone_global_pose(_end).origin - arm_pose.origin).normalized()
	var wanted_dir := (target_pos - arm_pose.origin).normalized()
	if current_dir.is_zero_approx() or wanted_dir.is_zero_approx() or current_dir.dot(wanted_dir) < -0.999:
		return

	var new_global := Quaternion(current_dir, wanted_dir) * arm_pose.basis.get_rotation_quaternion()
	var parent := skeleton.get_bone_parent(_arm)
	var parent_rot := skeleton.get_bone_global_pose(parent).basis.get_rotation_quaternion() if parent != -1 else Quaternion.IDENTITY
	skeleton.set_bone_pose_rotation(_arm, (parent_rot.inverse() * new_global).normalized())
