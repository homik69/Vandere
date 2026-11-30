class_name HitReaction
extends SkeletonModifier3D
## Flinch when hit: the upper body and head get knocked away from the shot and
## spring back. Procedural, on top of whatever animation plays, on every peer.
## The player adds it to the skeleton; call hit() with the shot direction.

## Bones bent by the flinch, and how much of it each takes.
@export var bones := {"spine middle 2": 0.35, "spine upper": 0.35, "head neck upper": 0.55}
## Spring back (higher = snappier) and how bouncy (lower = more wobble).
@export var stiffness := 260.0
@export var damping := 14.0
## Largest bend (degrees).
@export var max_angle := 28.0

var _ids := {}
var _x := Vector3.ZERO # bend as an axis * angle (radians), skeleton space
var _v := Vector3.ZERO


## `dir`: world direction the shot was travelling. `strength`: ~1 for a normal hit.
func hit(dir: Vector3, strength := 1.0) -> void:
	var skel := get_skeleton()
	if not skel:
		return
	var d := skel.global_basis.inverse() * dir
	d.y = 0.0
	if d.length() < 0.001:
		return
	# Tip the top of the body along the shot: rotate around up x dir.
	var axis := Vector3.UP.cross(d.normalized())
	_v += axis * deg_to_rad(240.0) * strength


func _process_modification_with_delta(delta: float) -> void:
	var skel := get_skeleton()
	if not skel:
		return
	if _ids.is_empty():
		for n in bones:
			var i := skel.find_bone(n)
			if i != -1:
				_ids[i] = bones[n]
	delta = minf(delta, 0.05)
	_v += (-_x * stiffness - _v * damping) * delta
	_x += _v * delta
	var lim := deg_to_rad(max_angle)
	if _x.length() > lim:
		_x = _x.normalized() * lim
	if _x.length() < 0.0005 and _v.length() < 0.0005:
		return
	var axis := _x.normalized()
	for i: int in _ids:
		var rot := Basis(axis, _x.length() * float(_ids[i]))
		var pose := skel.get_bone_global_pose(i)
		var p := skel.get_bone_parent(i)
		var parent_basis := skel.get_bone_global_pose(p).basis if p != -1 else Basis()
		var new_basis := rot * pose.basis
		skel.set_bone_pose_rotation(i, (parent_basis.orthonormalized().inverse() * new_basis.orthonormalized()).get_rotation_quaternion())
