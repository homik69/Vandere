class_name SecondaryMotion
extends SpringBoneSimulator3D
## Anime-style spring physics for hair, skirt and breasts (VRM / Genshin-style
## spring bones). Chains and colliders are set up here from the tuning below,
## so tweak the numbers in the inspector rather than the raw settings list.
##
## stiffness: pull back toward the animated pose (higher = snappier, less sway)
## drag:      0..1 resistance (higher = settles faster, but hair/skirt also
##            trail further behind when running, since it acts like wind)
## gravity:   how much the chain sags/falls when it moves
## tip_softness: 0..1, how much floppier the tip is than the root

## Off: the hair / skirt / chest motion comes from the animations, baked with
## Blender cloth (blender/bake_secondary.py), and nothing is simulated at runtime.
## On: live spring physics on top (reacts to turning and stopping, costs a little CPU).
@export var simulate := false

@export_group("Motion smoothing")
## Seconds. The hair and skirt react to a smoothed copy of the character's movement,
## so instant starts/stops and quick direction changes don't make them jitter.
## 0 = react to the raw movement.
@export var motion_smoothing := 0.15

@export_group("Ponytail")
@export var ponytail_stiffness := 1.2
@export var ponytail_drag := 0.1
@export var ponytail_gravity := 1.0
@export_range(0.0, 1.0) var ponytail_tip_softness := 0.5

@export_group("Side hair")
@export var side_hair_stiffness := 1.3
@export var side_hair_drag := 0.1
@export var side_hair_gravity := 0.8
@export_range(0.0, 1.0) var side_hair_tip_softness := 0.4

@export_group("Bangs")
@export var bangs_stiffness := 1.5
@export var bangs_drag := 0.3
@export var bangs_gravity := 0.1

@export_group("Skirt")
@export var skirt_stiffness := 3.5
@export var skirt_drag := 0.12
@export var skirt_gravity := 2.2
@export_range(0.0, 1.0) var skirt_tip_softness := 0.3

@export_group("Breasts")
## Simulated relative to the body, so they bounce with the body's motion
## but don't get blown back by running speed.
@export var breast_stiffness := 2.0
@export var breast_drag := 0.15
@export var breast_gravity := 0.05

# Character axes in skeleton space (the skeleton faces +Z, its +X is the character's left).
const UP := Vector3.UP

const SKIRT_LEG_FOLLOW := preload("res://main/game/scripts/components/physics/skirt_leg_follow.gd")

enum Hit {NONE, HEAD, BODY}

## Skeleton root bone: chains centred on it ignore where the character is in the world.
const BODY_CENTER := "root ground"


func _ready():
	if not simulate:
		active = false
		set_process(false)
		return
	var skeleton := get_skeleton()
	if not skeleton:
		push_warning("SecondaryMotion must be a child of a Skeleton3D.")
		return

	_body = _find_body()
	_center = Node3D.new()
	_center.name = "SmoothedCenter"
	_center.top_level = true
	add_child(_center)
	# Update the smoothed centre before the skeleton runs its modifiers each frame.
	process_priority = -100

	rebuild()

	# Swings the skirt with the legs first; the springs then add sway on top.
	var follow: SkeletonModifier3D = SKIRT_LEG_FOLLOW.new()
	follow.name = "SkirtLegFollow"
	skeleton.add_child.call_deferred(follow) # queued before the move below, so it ends up first

	# Run after the animation, the head look-at and the skirt follow, so hair and
	# skirt start from the final pose.
	skeleton.move_child.call_deferred(self, -1)
	# Start from the spawn pose instead of whipping in from wherever the node was created.
	await get_tree().process_frame
	await get_tree().process_frame
	reset()


# --- Motion smoothing ----------------------------------------------------------------
# The springs simulate in the space of `_center`. Placing it at (body - smoothed body)
# makes the body appear, to the springs, to move along the smoothed path.
# Runs at render rate; the animation and all skeleton modifiers do too.

var _body: Node3D
var _center: Node3D
var _smoothed := Vector3.ZERO
var _smoothed_vel := Vector3.ZERO
var _has_smoothed := false
var _prev_tick_pos := Vector3.ZERO
var _last_tick_pos := Vector3.ZERO


func _process(delta: float) -> void:
	if not _body or not _center:
		return
	# The body only moves on physics ticks; between ticks, follow where it is
	# heading (interpolated) so the springs see continuous motion every frame.
	var pos := _body.global_position
	if pos != _last_tick_pos:
		_prev_tick_pos = _last_tick_pos if _has_smoothed else pos
		_last_tick_pos = pos
	var target := _prev_tick_pos.lerp(_last_tick_pos, Engine.get_physics_interpolation_fraction())

	if not _has_smoothed or motion_smoothing <= 0.0 or _smoothed.distance_to(target) > 3.0:
		# First frame, smoothing off, or a teleport (respawn): snap.
		if _has_smoothed and _smoothed.distance_to(target) > 3.0:
			_prev_tick_pos = pos
			target = pos
			reset()
		_smoothed = target
		_smoothed_vel = Vector3.ZERO
		_has_smoothed = true
	else:
		_smoothed = _smooth_damp(_smoothed, target, delta)
	_center.global_position = pos - _smoothed


## Critically damped follow (like Unity's SmoothDamp): no overshoot, and the
## velocity stays continuous, so the springs never see a sudden kick.
func _smooth_damp(current: Vector3, target: Vector3, delta: float) -> Vector3:
	var omega := 2.0 / motion_smoothing
	var x := omega * delta
	var decay := 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
	var change := current - target
	var temp := (_smoothed_vel + omega * change) * delta
	_smoothed_vel = (_smoothed_vel - omega * temp) * decay
	return target + (change + temp) * decay


## The character body that moves through the world (falls back to the skeleton).
func _find_body() -> Node3D:
	var node := get_parent()
	while node:
		if node is CharacterBody3D:
			return node
		node = node.get_parent()
	return get_skeleton()


## Re-applies the tuning above. Call after changing the exported values at runtime.
func rebuild():
	clear_settings()
	clear_collisions_nodes()
	_build_colliders()

	_add_chain("head hair back 1", "head hair back 4_end", ponytail_stiffness, ponytail_drag, ponytail_gravity, ponytail_tip_softness, 0.015, [Hit.HEAD, Hit.BODY])
	for side in ["left", "right"]:
		_add_chain("head hair %s 1" % side, "head hair %s 3_end" % side, side_hair_stiffness, side_hair_drag, side_hair_gravity, side_hair_tip_softness, 0.012, [Hit.HEAD])
	_add_chain("head front", "head front_end", bangs_stiffness, bangs_drag, bangs_gravity, 0.0, 0.01, [])
	# The skirt is only 4 chains, and the cloth between them just follows them, so a
	# leg can poke through a gap even when every bone is clear. Front/back chains sit
	# between the legs and get a fat radius so they're pushed out before the thigh
	# reaches the cloth; the side chains sit right next to the thighs, so they get a
	# thin one (a fat one would shove them out all the time).
	for part in ["front", "back"]:
		_add_chain("skirt %s 1" % part, "skirt %s 3_end" % part, skirt_stiffness, skirt_drag, skirt_gravity, skirt_tip_softness, 0.03, [Hit.BODY])
	for part in ["left", "right"]:
		_add_chain("skirt %s 1" % part, "skirt %s 3_end" % part, skirt_stiffness, skirt_drag, skirt_gravity, skirt_tip_softness, 0.005, [Hit.BODY])
	_add_chain("boob left ", "boob left nipple_end", breast_stiffness, breast_drag, breast_gravity, 0.0, 0.01, [], BODY_CENTER)
	_add_chain("boob right", "boob right nipple_end", breast_stiffness, breast_drag, breast_gravity, 0.0, 0.01, [], BODY_CENTER)


# --- Setup -------------------------------------------------------------------------

var _head_colliders: Array[NodePath] = []
var _body_colliders: Array[NodePath] = []


func clear_collisions_nodes():
	for child in get_children():
		if child is SpringBoneCollision3D:
			child.free()
	_head_colliders.clear()
	_body_colliders.clear()


## Collision shapes ride on bones. Positions are written in skeleton rest space
## (metres) and converted to each bone's local space.
func _build_colliders():
	_head_colliders.append(_sphere("head neck upper", Vector3(0, 1.42, 0.0), 0.085))
	# Upper back and neck, for the ponytail.
	_body_colliders.append(_capsule("spine upper", Vector3(0, 1.08, -0.01), Vector3(0, 1.32, -0.03), 0.09))
	# Pelvis and thighs, for the skirt. The thighs are deliberately fatter than the
	# real legs (see the skirt chains below) and run all the way to the knee.
	_body_colliders.append(_capsule("root hips", Vector3(0.05, 0.86, 0.0), Vector3(-0.05, 0.86, 0.0), 0.08))
	for x in [0.07, -0.07]:
		var side := "left" if x > 0 else "right"
		_body_colliders.append(_capsule("leg %s thigh" % side, Vector3(x, 0.74, 0.0), Vector3(x, 0.42, 0.0), 0.095))


func _sphere(bone: String, center: Vector3, radius: float) -> NodePath:
	var c := SpringBoneCollisionSphere3D.new()
	c.radius = radius
	return _attach(c, bone, center, Quaternion.IDENTITY)


func _capsule(bone: String, from: Vector3, to: Vector3, radius: float) -> NodePath:
	var c := SpringBoneCollisionCapsule3D.new()
	c.radius = radius
	c.height = from.distance_to(to) + radius * 2.0
	return _attach(c, bone, (from + to) * 0.5, Quaternion(UP, (to - from).normalized()))


func _attach(collider: SpringBoneCollision3D, bone: String, center: Vector3, rotation_in_skeleton: Quaternion) -> NodePath:
	var skeleton := get_skeleton()
	var rest := skeleton.get_bone_global_rest(skeleton.find_bone(bone))
	var bone_rot := rest.basis.get_rotation_quaternion()
	collider.name = "Collider_%s" % bone.replace(" ", "_")
	collider.bone_name = bone
	collider.position_offset = bone_rot.inverse() * (center - rest.origin)
	collider.rotation_offset = bone_rot.inverse() * rotation_in_skeleton
	add_child(collider)
	return get_path_to(collider)


func _add_chain(root: String, end: String, stiffness: float, drag: float, gravity: float, tip_softness: float, radius: float, hits: Array, center_bone := ""):
	var skeleton := get_skeleton()
	if skeleton.find_bone(root) == -1 or skeleton.find_bone(end) == -1:
		push_warning("SecondaryMotion: chain %s -> %s not found." % [root, end])
		return

	var i := setting_count
	setting_count = i + 1
	set_root_bone_name(i, root)
	set_end_bone_name(i, end)
	if center_bone.is_empty():
		set_center_from(i, CENTER_FROM_NODE)
		set_center_node(i, get_path_to(_center))
	else:
		set_center_from(i, CENTER_FROM_BONE)
		set_center_bone_name(i, center_bone)
	set_rotation_axis(i, ROTATION_AXIS_ALL)
	set_stiffness(i, stiffness)
	set_drag(i, drag)
	set_gravity(i, gravity)
	set_gravity_direction(i, Vector3.DOWN)
	set_radius(i, radius)
	if tip_softness > 0.0:
		set_stiffness_damping_curve(i, _falloff(tip_softness))

	set_enable_all_child_collisions(i, false)
	var paths: Array[NodePath] = []
	if Hit.HEAD in hits:
		paths.append_array(_head_colliders)
	if Hit.BODY in hits:
		paths.append_array(_body_colliders)
	set_collision_count(i, paths.size())
	for c in paths.size():
		set_collision_path(i, c, paths[c])


## Curve from 1 at the root down to (1 - softness) at the tip.
func _falloff(softness: float) -> Curve:
	var curve := Curve.new()
	curve.add_point(Vector2(0, 1))
	curve.add_point(Vector2(1, 1.0 - softness))
	return curve
