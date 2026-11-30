class_name SkirtLegFollow
extends SkeletonModifier3D
## Swings the skirt chains with the thighs before the spring physics runs, so the
## cloth is already clear of the legs and the springs only add sway on top.
## (A 4-chain skirt can't be kept off the legs by collisions alone: the cloth
## between chains is a straight stretch the thigh pushes through.)

## How much of a thigh's forward/back swing the skirt follows (0..1).
@export var front_follow := 0.75
@export var back_follow := 0.6
@export var side_follow := 0.55

# Character axes in skeleton space (the skeleton faces +Z, its +X is the character's left).
const RIGHT := Vector3(-1, 0, 0)

var _ready_done := false
var _hips: int
var _thigh: Array[int] = [] # left, right
var _knee: Array[int] = []
var _skirt := {} # part -> bone index


func _setup(skeleton: Skeleton3D) -> bool:
	_hips = skeleton.find_bone("root hips")
	for side in ["left", "right"]:
		_thigh.append(skeleton.find_bone("leg %s thigh" % side))
		_knee.append(skeleton.find_bone("leg %s knee" % side))
	for part in ["front", "back", "left", "right"]:
		_skirt[part] = skeleton.find_bone("skirt %s 1" % part)
	return _hips != -1 and not (-1 in _thigh) and not (-1 in _knee) and not (-1 in _skirt.values())


func _process_modification_with_delta(_delta: float) -> void:
	var skeleton := get_skeleton()
	if not skeleton:
		return
	if not _ready_done:
		if not _setup(skeleton):
			active = false
			return
		_ready_done = true

	# Undo the hips' animated rotation so "forward" means the pelvis' forward.
	var hips_pose := skeleton.get_bone_global_pose(_hips)
	var hips_turn := hips_pose.basis.get_rotation_quaternion() * skeleton.get_bone_global_rest(_hips).basis.get_rotation_quaternion().inverse()
	var to_pelvis := hips_turn.inverse()

	var swing: Array[float] = [] # + forward, - back, radians, per leg
	for i in 2:
		var d := to_pelvis * (skeleton.get_bone_global_pose(_knee[i]).origin - skeleton.get_bone_global_pose(_thigh[i]).origin)
		var rest_d := skeleton.get_bone_global_rest(_knee[i]).origin - skeleton.get_bone_global_rest(_thigh[i]).origin
		swing.append(atan2(d.z, -d.y) - atan2(rest_d.z, -rest_d.y))

	var axis := (hips_turn * RIGHT).normalized()
	_swing_bone(skeleton, _skirt.front, axis, front_follow * maxf(0.0, maxf(swing[0], swing[1])))
	_swing_bone(skeleton, _skirt.back, axis, back_follow * minf(0.0, minf(swing[0], swing[1])))
	_swing_bone(skeleton, _skirt.left, axis, side_follow * swing[0])
	_swing_bone(skeleton, _skirt.right, axis, side_follow * swing[1])


## Rotates a bone about `axis` (skeleton space) around its own origin.
func _swing_bone(skeleton: Skeleton3D, bone: int, axis: Vector3, angle: float):
	if absf(angle) < 0.001:
		return
	var parent := skeleton.get_bone_parent(bone)
	var parent_rot := skeleton.get_bone_global_pose(parent).basis.get_rotation_quaternion()
	var global_rot := skeleton.get_bone_global_pose(bone).basis.get_rotation_quaternion()
	var new_global := Quaternion(axis, angle) * global_rot
	skeleton.set_bone_pose_rotation(bone, (parent_rot.inverse() * new_global).normalized())
