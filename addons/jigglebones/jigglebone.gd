@tool
class_name Jigglebone
extends SkeletonModifier3D
## A bone that jiggles and wobbles when it moves, and stays out of JiggleCollider
## shapes (legs, head, ...). Add it as a child of a Skeleton3D, one per bone; for a
## chain, add them root first (modifiers run in child order, so each bone starts
## from its parent's jiggled pose).
##
## Based on Jigglebone 2.0.1 by Bauxitedev, Yael Atletl and Cory Petkovsek; reworked
## for Godot 4.4+ (SkeletonModifier3D) with capsule colliders, real bone lengths,
## frame-rate independent springs and air drag.
##
## The bone's tip is a particle simulated in the character's frame (Verlet):
##   stiffness pulls it back toward where the animation puts it,
##   damping   calms wobble relative to the animated motion,
##   follow    is how much of the animated motion it copies (less = bouncier),
##   drag      is air resistance: a push against the character's movement, so the
##             tip trails behind (a skirt sways back while running),
##   inertia   swings it when the character speeds up, slows down or stops,
##   gravity   pulls it down (off by default, like the original).

enum Axis { X_Plus, Y_Plus, Z_Plus, X_Minus, Y_Minus, Z_Minus, Auto }

@export var enabled: bool = true:
	set(v):
		enabled = v
		active = v
@export var bone_name: String
## Pull back to the animated pose (1/s^2). Higher = snappier, less sway.
@export_range(0.0, 2000.0, 0.1) var stiffness: float = 80.0
## 0..1: how quickly wobble relative to the animation dies out (per 1/60 s).
@export_range(0.0, 1.0, 0.001) var damping: float = 0.1
## 0..1: how much of the animated motion the tip copies directly. 1 = it moves with
## the animation and only wobbles from the character's movement; lower values make
## it lag behind the animation and spring back (bouncy, jelly-like).
@export_range(0.0, 1.0, 0.01) var follow: float = 1.0
## Air drag: push against the skeleton's movement, in m/s² per m/s of speed. The tip
## settles about drag * speed / stiffness metres behind where the animation puts it.
@export_range(0.0, 50.0, 0.01) var drag: float = 0.5
## How quickly the movement used for drag follows the character (1/s); smooths out
## physics-tick steps and sudden stops.
@export_range(0.1, 60.0, 0.1) var drag_response: float = 8.0
## How much speeding up, slowing down and stopping swings the tip (0 = none, 1 = a
## free-hanging weight).
@export_range(0.0, 4.0, 0.01) var inertia: float = 1.0
@export var use_gravity: bool = false
@export var gravity := Vector3(0, -9.81, 0)
## Which local axis points from the bone to its tip. Auto uses the first child bone.
@export var forward_axis: Axis = Axis.Auto
## Tip distance from the bone (skeleton units) when there is no child bone.
@export var length: float = 0.1
## Most the bone may turn away from its animated direction, in degrees (0 = no limit).
@export_range(0.0, 180.0) var max_angle: float = 0.0

## Neighbouring Jigglebones (e.g. the same bone on the next skirt panels). The tip
## is pulled toward their average swing so panels move together instead of tearing.
@export var neighbors: Array[NodePath] = []
## 0..1: how strongly the swing is evened out with the neighbours each frame.
@export_range(0.0, 1.0, 0.01) var neighbor_stiffness: float = 0.3

@export_group("Collision")
## Thickness of the jiggling part (metres): how far it stays from colliders.
@export var collision_radius: float = 0.02
## Colliders to stay out of. Leave empty to use every JiggleCollider in `collider_group`.
@export var colliders: Array[NodePath] = []
## Group of JiggleCollider nodes used when `colliders` is empty.
@export var collider_group: StringName = &"jiggle_colliders"
## Legacy: a CollisionShape3D with a SphereShape3D (as in the original plugin).
@export_node_path("CollisionShape3D") var collision_shape: NodePath

## Degrees the bone was turned away from its animated direction last frame (debug).
var last_angle := 0.0
## Where the simulated tip sat relative to the animated tip last frame, world space (debug).
var last_offset := Vector3.ZERO
var _bone := -1
var _tip_local := Vector3.ZERO
var _pos := Vector3.ZERO
var _prev := Vector3.ZERO
var _prev_target := Vector3.ZERO
var _body_prev := Vector3.ZERO
var _body_vel := Vector3.ZERO
var _impulse := Vector3.ZERO
var _started := false
var _colliders: Array = []
var _neighbors: Array[Jigglebone] = []
## The tip's offset from the animated tip, in the character's frame.
var _offset := Vector3.ZERO
var _sphere: CollisionShape3D


func _ready() -> void:
	active = enabled
	if Engine.is_editor_hint():
		return
	_sphere = get_node_or_null(collision_shape) as CollisionShape3D
	if _sphere and not _sphere.shape is SphereShape3D:
		push_warning("%s: only SphereShape3D collision shapes are supported" % name)
		_sphere = null


## Forget the simulated state (after a teleport or respawn).
func reset() -> void:
	_started = false


## Kicks the tip with a velocity (world space, m/s), e.g. when the character is hit.
func add_impulse(velocity: Vector3) -> void:
	_impulse += velocity


func _setup() -> bool:
	var skel := get_skeleton()
	if not skel:
		return false
	_bone = skel.find_bone(bone_name)
	if _bone == -1:
		push_warning("%s: unknown bone '%s'" % [name, bone_name])
		return false
	var child := -1
	for c in skel.get_bone_children(_bone):
		child = c
		break
	if forward_axis == Axis.Auto and child != -1:
		_tip_local = skel.get_bone_rest(child).origin
	else:
		_tip_local = _axis_vector() * length
	if _tip_local.length() < 0.0001:
		_tip_local = Vector3.UP * length
	_neighbors.clear()
	for p in neighbors:
		var n := get_node_or_null(p)
		if n is Jigglebone and n != self:
			_neighbors.append(n)
	_colliders.clear()
	if colliders.is_empty():
		for n in get_tree().get_nodes_in_group(collider_group):
			if n is JiggleCollider and (n as JiggleCollider).get_skeleton() == skel:
				_colliders.append(n)
	else:
		for p in colliders:
			var n := get_node_or_null(p)
			if n is JiggleCollider:
				_colliders.append(n)
	return true


func _process_modification_with_delta(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	var skel := get_skeleton()
	if not skel:
		return
	if _bone == -1 and not _setup():
		active = false
		return
	delta = clampf(delta, 0.0001, 0.05)

	var to_world := skel.global_transform
	var pose := skel.get_bone_global_pose(_bone)
	var origin := to_world * pose.origin
	var target := to_world * (pose * _tip_local)
	var seg_len := (target - origin).length()

	# The particle lives in the character's frame (world metres, moving and turning
	# with the skeleton), so the character's own movement - which comes in uneven
	# physics-tick steps - never kicks it. The movement acts only through the
	# smoothed air drag and inertia forces below.
	var frame := Transform3D(to_world.basis.orthonormalized(), to_world.origin)
	var to_frame := frame.affine_inverse()
	var o := to_frame * origin
	var t := to_frame * target
	if not _started or _pos.distance_to(t) > seg_len * 4.0 + 0.5:
		_pos = t
		_prev = t
		_prev_target = t
		_body_prev = to_world.origin
		_body_vel = Vector3.ZERO
		_started = true

	# The character's velocity and acceleration (smoothed), world space.
	var body_vel := (to_world.origin - _body_prev) / delta
	_body_prev = to_world.origin
	var old_body_vel := _body_vel
	_body_vel = _body_vel.lerp(body_vel, 1.0 - exp(-drag_response * delta))
	var body_acc := (_body_vel - old_body_vel) / delta
	var outside := -_body_vel * drag - body_acc * inertia
	if use_gravity:
		outside += gravity

	# Verlet step. Velocity is split into the animated motion (follow it) and the
	# wobble on top (damped).
	var step := delta / (1.0 / 60.0)
	var vel := _pos - _prev
	if _impulse != Vector3.ZERO:
		vel += to_frame.basis * _impulse * delta
		_impulse = Vector3.ZERO
	var anim_vel := (t - _prev_target) * follow
	vel = anim_vel + (vel - anim_vel) * pow(1.0 - damping, step)
	var acc := (t - _pos) * stiffness + to_frame.basis * outside
	_prev = _pos
	_prev_target = t
	_pos += vel + acc * delta * delta

	# Even the swing out with the neighbours (their offsets from last frame).
	if not _neighbors.is_empty() and neighbor_stiffness > 0.0:
		var avg := Vector3.ZERO
		for n in _neighbors:
			avg += n._offset
		avg /= _neighbors.size()
		var off := _pos - t
		_pos = t + off.lerp(avg, 1.0 - pow(1.0 - neighbor_stiffness, step))

	# Limit the swing, then keep the bone's length and stay out of colliders. The
	# colliders go last so a raised leg can still lift the bone past max_angle.
	if max_angle > 0.0:
		var from := (t - o).normalized()
		var dir := (_pos - o).normalized()
		if from.angle_to(dir) > deg_to_rad(max_angle):
			var axis := from.cross(dir).normalized()
			if axis.length() > 0.5:
				_pos = o + from.rotated(axis, deg_to_rad(max_angle)) * seg_len
	var p := frame * _pos
	for i in 2:
		p = origin + (p - origin).normalized() * seg_len
		p = _collide(origin, p)
	p = origin + (p - origin).normalized() * seg_len
	_pos = to_frame * p
	_offset = _pos - t

	# Turn the bone so its tip points at the particle.
	var inv := to_world.basis.inverse()
	var from_s := (inv * (target - origin)).normalized()
	var to_s := (inv * (p - origin)).normalized()
	last_angle = rad_to_deg(from_s.angle_to(to_s))
	last_offset = p - target
	if from_s.dot(to_s) > 0.999999:
		return
	var new_basis := Basis(Quaternion(from_s, to_s)) * pose.basis
	var parent := skel.get_bone_parent(_bone)
	var parent_basis := skel.get_bone_global_pose(parent).basis if parent != -1 else Basis()
	skel.set_bone_pose_rotation(_bone, (parent_basis.orthonormalized().inverse() * new_basis.orthonormalized()).get_rotation_quaternion())


## Pushes the tip out of the colliders, and also the bone's middle (moving the tip
## the same distance), so a collider can't sit between the bone's ends.
func _collide(origin: Vector3, p: Vector3) -> Vector3:
	for c: JiggleCollider in _colliders:
		if is_instance_valid(c) and c.enabled:
			p = c.push_out(p, collision_radius)
			var mid := (origin + p) * 0.5
			var pushed := c.push_out(mid, collision_radius)
			if pushed != mid:
				p += pushed - mid
	if _sphere:
		var centre := _sphere.global_position
		var r: float = (_sphere.shape as SphereShape3D).radius + collision_radius
		var d := p - centre
		if d.length() < r:
			p = centre + d.normalized() * r
	return p


func _axis_vector() -> Vector3:
	match forward_axis:
		Axis.X_Plus: return Vector3(1, 0, 0)
		Axis.Y_Plus: return Vector3(0, 1, 0)
		Axis.Z_Plus: return Vector3(0, 0, 1)
		Axis.X_Minus: return Vector3(-1, 0, 0)
		Axis.Y_Minus: return Vector3(0, -1, 0)
		Axis.Z_Minus: return Vector3(0, 0, -1)
	return Vector3(0, 1, 0)
