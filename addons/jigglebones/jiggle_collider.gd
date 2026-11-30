@tool
class_name JiggleCollider
extends Node3D
## A sphere or capsule that Jigglebones stay out of, riding on a skeleton bone.
## Capsule: from `bone_name` to `end_bone` (e.g. thigh -> knee), or along one bone
## between `start_offset` and `end_offset`. Sphere: no end bone and equal offsets.
## Put it under the Skeleton3D; it joins the "jiggle_colliders" group so jigglebones
## find it automatically. Sizes are in metres.

@export var enabled := true
@export var bone_name: String
## Leave empty for a sphere around `bone_name`.
@export var end_bone: String
@export var radius := 0.08
## Offsets of the two ends from their bones, in the bone's own space (skeleton units;
## the rig's bones point +Y toward their child).
@export var start_offset := Vector3.ZERO
@export var end_offset := Vector3.ZERO
@export var group: StringName = &"jiggle_colliders"

var _skel: Skeleton3D
var _a := -1
var _b := -1


func _enter_tree() -> void:
	add_to_group(group)


func get_skeleton() -> Skeleton3D:
	if not _skel:
		var n := get_parent()
		while n and not n is Skeleton3D:
			n = n.get_parent()
		_skel = n
		if _skel:
			_a = _skel.find_bone(bone_name)
			_b = _skel.find_bone(end_bone) if end_bone != "" else -1
	return _skel


## World-space segment of the capsule (both ends equal for a sphere).
func segment() -> PackedVector3Array:
	var skel := get_skeleton()
	if not skel or _a == -1:
		return PackedVector3Array([global_position, global_position])
	var xf := skel.global_transform
	var pa := skel.get_bone_global_pose(_a)
	var a := xf * (pa * start_offset)
	var b := xf * (skel.get_bone_global_pose(_b) * end_offset) if _b != -1 else xf * (pa * end_offset)
	return PackedVector3Array([a, b])


## Moves `p` to the surface if it is inside (inflated by `extra`).
func push_out(p: Vector3, extra: float) -> Vector3:
	var seg := segment()
	var a := seg[0]
	var ab := seg[1] - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-8), 0.0, 1.0)
	var closest := a + ab * t
	var d := p - closest
	var r := radius + extra
	var dist := d.length()
	if dist >= r:
		return p
	if dist < 1e-6:
		return closest + Vector3.UP * r
	return closest + d / dist * r
