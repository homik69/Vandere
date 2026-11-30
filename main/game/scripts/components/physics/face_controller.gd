class_name FaceController
extends SkeletonModifier3D
## Little face touches for Ayano: when the camera you are watching through is in
## front of her face, her eyes follow it, and after a moment she smiles. Runs on
## every peer for its own camera, so nothing needs to be synced.
##
## Child of the Skeleton3D. It moves itself to the end of the modifier list so it
## runs after the head look-at (the eyes aim from wherever the head ends up).

@export var enabled := true

@export_group("Eyes")
@export var eye_left := "head eyeball left"
@export var eye_right := "head eyeball right"
## Bone whose orientation is the face (the eyes' parent).
@export var head_bone := "unused trash 29"
## Most the eyes turn sideways / up and down (degrees).
@export var eye_max_yaw := 6.0
@export var eye_max_pitch := 3.5
## How quickly the eyes catch up with the camera (1/s).
@export var eye_speed := 10.0

@export_group("Noticing the camera")
## The camera counts as "looked at" inside this cone around the face (degrees)...
@export var notice_angle := 55.0
## ...and this close (metres).
@export var notice_distance := 6.0
## How quickly the eyes start / stop following (1/s).
@export var notice_speed := 4.0

@export_group("Smile")
## Seconds of being watched before she smiles.
@export var smile_delay := 1.2
## How quickly the smile comes and goes (1/s).
@export var smile_in_speed := 2.5
@export var smile_out_speed := 1.5
## Bone offsets at a full smile (skeleton units; x = her left, y = up, z = forward).
## Mirrored for the right side.
@export var mouth_corner_offset := Vector3(0.0025, 0.006, -0.002)
## The lip bones between the middle and the corners follow part of the way, so the
## mouth curves smoothly.
@export var lip_side_offset := Vector3(0.001, 0.003, -0.001)
@export var lip_inner_offset := Vector3(0.0, 0.001, 0.0)
@export var lower_lid_offset := Vector3(0.0, 0.004, 0.0)
@export var cheek_offset := Vector3(0.0, 0.004, 0.001)

## 0..1, for other scripts (e.g. a sound when she smiles).
var smile := 0.0
var _watch := 0.0
var _watched_for := 0.0
var _gaze := Vector2.ZERO # yaw, pitch (radians), eased
var _bones := {}
var _offsets: Array = [] # [bone, local offset at full smile]
var _player: Node = null


func _ready() -> void:
	# Run after the head look-at and the other modifiers added in the scene.
	get_parent().move_child.call_deferred(self, -1)
	_player = get_parent()
	while _player and not _player is PlayerController:
		_player = _player.get_parent()


## True while an emote that wants a smile (hug, high-five, head pat) is playing.
func _emote_smile() -> bool:
	if not _player or not _player.emote_manager:
		return false
	var def: EmoteDefinition = _player.emote_manager.current_definition()
	return def != null and def.smile


func _setup(skel: Skeleton3D) -> bool:
	for n in [eye_left, eye_right, head_bone]:
		var i := skel.find_bone(n)
		if i == -1:
			push_warning("FaceController: no bone '%s'" % n)
			return false
		_bones[n] = i
	_offsets.clear()
	for side in ["left", "right"]:
		var m := 1.0 if side == "left" else -1.0
		_add_offset(skel, "head mouth corner " + side, mouth_corner_offset, m)
		_add_offset(skel, "head cheek " + side, cheek_offset, m)
		_add_offset(skel, "head lip upper %s 2" % side, lip_side_offset, m)
		_add_offset(skel, "head lip lower %s 2" % side, lip_side_offset, m)
		_add_offset(skel, "head lip upper %s 1" % side, lip_inner_offset, m)
		_add_offset(skel, "head lip lower %s 1" % side, lip_inner_offset, m)
		for k in ["1", "2", "3"]:
			_add_offset(skel, "head eyelid lower %s %s" % [side, k], lower_lid_offset, m)
	return true


## Stores `offset` (skeleton rest space, mirrored by `mirror` on x) in the bone's
## parent space, which is what bone pose positions use.
func _add_offset(skel: Skeleton3D, bone: String, offset: Vector3, mirror: float) -> void:
	var i := skel.find_bone(bone)
	if i == -1:
		return
	var p := skel.get_bone_parent(i)
	var parent_basis := skel.get_bone_global_rest(p).basis if p != -1 else Basis()
	_offsets.append([i, parent_basis.inverse() * Vector3(offset.x * mirror, offset.y, offset.z)])


func _process_modification_with_delta(delta: float) -> void:
	if Engine.is_editor_hint() or not enabled:
		return
	var skel := get_skeleton()
	if not skel or (_bones.is_empty() and not _setup(skel)):
		return

	var head := skel.get_bone_global_pose(_bones[head_bone])
	var head_rest := skel.get_bone_global_rest(_bones[head_bone])
	# The head's turn away from its rest pose, in skeleton space.
	var head_turn := (head.basis.orthonormalized() * head_rest.basis.orthonormalized().inverse())
	var eye_centre := (skel.get_bone_global_pose(_bones[eye_left]).origin + skel.get_bone_global_pose(_bones[eye_right]).origin) * 0.5
	var face_fwd := head_turn * Vector3.BACK # skeleton +Z is her front

	# Where is the camera, seen from her eyes?
	var cam := get_viewport().get_camera_3d()
	var sees := false
	var yaw := 0.0
	var pitch := 0.0
	if cam:
		var cam_s := skel.global_transform.affine_inverse() * cam.global_position
		var to_cam := cam_s - eye_centre
		var dist := to_cam.length() * skel.global_basis.get_scale().x
		var local := head_turn.inverse() * to_cam.normalized() # in the head's rest frame
		if dist < notice_distance and to_cam.normalized().angle_to(face_fwd) < deg_to_rad(notice_angle):
			sees = true
			yaw = atan2(local.x, local.z)
			pitch = atan2(local.y, Vector2(local.x, local.z).length())

	_watch = move_toward(_watch, 1.0 if sees else 0.0, notice_speed * delta)
	_watched_for = _watched_for + delta if sees else 0.0
	if _watched_for > smile_delay or _emote_smile():
		smile = move_toward(smile, 1.0, smile_in_speed * delta)
	else:
		smile = move_toward(smile, 0.0, smile_out_speed * delta)

	var target := Vector2(
		clampf(yaw, -deg_to_rad(eye_max_yaw), deg_to_rad(eye_max_yaw)),
		clampf(pitch, -deg_to_rad(eye_max_pitch), deg_to_rad(eye_max_pitch))) * _watch
	_gaze = _gaze.lerp(target, 1.0 - exp(-eye_speed * delta))

	# Eyes: turn them (around the head's up and side axes) by the gaze.
	if _gaze.length() > 0.0001:
		var turn := head_turn * Basis(Vector3.UP, _gaze.x) * Basis(Vector3.LEFT, _gaze.y) * head_turn.inverse()
		for n in [eye_left, eye_right]:
			var i: int = _bones[n]
			var pose := skel.get_bone_global_pose(i)
			var p := skel.get_bone_parent(i)
			var parent_basis := skel.get_bone_global_pose(p).basis if p != -1 else Basis()
			var new_basis := turn * pose.basis
			skel.set_bone_pose_rotation(i, (parent_basis.orthonormalized().inverse() * new_basis.orthonormalized()).get_rotation_quaternion())

	# Smile: nudge the mouth corners, cheeks and lower lids up.
	if smile > 0.001:
		var s := smile * smile * (3.0 - 2.0 * smile)
		for o in _offsets:
			skel.set_bone_pose_position(o[0], skel.get_bone_pose_position(o[0]) + o[1] * s)
