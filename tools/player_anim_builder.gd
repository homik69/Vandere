class_name PlayerAnimBuilder
extends RefCounted
## Builds the player's idle / walk / run / jump / aim animations procedurally
## from the rig's rest pose, so they can be tweaked here and regenerated.
##
## Regenerate the .res files with:
##   Godot --headless --path . res://tools/generate_player_animations.tscn
##
## Poses are written in CHARACTER space, not bone space:
##   Vector3(pitch, yaw, roll) in degrees, applied roll -> yaw -> pitch.
##   pitch: around the character's right axis (+ swings a hanging limb forward,
##          tips an upright bone like the spine backward)
##   yaw:   around up
##   roll:  around forward
## Values are written for the LEFT side; `_lr()` mirrors them for the right.
## A bone's rotation is relative to its parent, like rotating it in pose mode.

# Character axes in skeleton space (the skeleton faces +Z, its +X is the character's left).
const RIGHT := Vector3(-1, 0, 0)
const UP := Vector3(0, 1, 0)
const FWD := Vector3(0, 0, 1)
const FPS := 30.0
const HIPS := "root hips"

var skeleton: Skeleton3D
var track_prefix: String
var bones: PackedStringArray = []

# Leg measurements, read from the rig.
var hip_height: float
var thigh_len: float
var shin_len: float
var ankle_height: float
var foot_len: float


func _init(p_skeleton: Skeleton3D, p_track_prefix: String):
	skeleton = p_skeleton
	track_prefix = p_track_prefix

	var names := [HIPS, "spine lower", "spine middle 1", "spine middle 2", "spine upper", "head neck lower", "head neck upper"]
	for side in ["left", "right"]:
		for part in ["shoulder 1", "shoulder 2", "elbow", "wrist"]:
			names.append("arm %s %s" % [side, part])
		for finger in range(1, 6):
			for seg in ["a", "b", "c"]:
				names.append("arm %s finger %d%s" % [side, finger, seg])
		for part in ["thigh", "knee", "ankle", "toes"]:
			names.append("leg %s %s" % [side, part])
	for n in names:
		if skeleton.find_bone(n) != -1:
			bones.append(n)
		else:
			push_warning("PlayerAnimBuilder: bone '%s' not found, skipping." % n)

	var thigh := _rest_pos("leg left thigh")
	var knee := _rest_pos("leg left knee")
	var ankle := _rest_pos("leg left ankle")
	hip_height = thigh.y
	thigh_len = thigh.distance_to(knee)
	shin_len = knee.distance_to(ankle)
	ankle_height = ankle.y
	foot_len = ankle.distance_to(_rest_pos("leg left toes"))


func build_movement_library() -> AnimationLibrary:
	var lib := AnimationLibrary.new()
	lib.add_animation(&"idle", bake(3.0, true, _idle))
	lib.add_animation(&"walk", bake(1.0, true, _walk))
	lib.add_animation(&"run", bake(0.72, true, _run))
	lib.add_animation(&"jump", bake(1.0, false, _jump))
	lib.add_animation(&"slide", bake(1.0, true, _slide))
	return lib


func build_combat_library() -> AnimationLibrary:
	var lib := AnimationLibrary.new()
	lib.add_animation(&"aim", bake(1.0, true, _aim))
	return lib


## Emotes. Upper-body ones only drive the arms / chest / head (the AnimationTree
## filters the rest), so they can be played while walking. Full-body ones own the
## whole skeleton. Non-looping clips hold their last frame.
func build_emote_library() -> AnimationLibrary:
	var lib := AnimationLibrary.new()
	# Upper body
	lib.add_animation(&"wave", bake(1.2, true, _emote_wave))
	lib.add_animation(&"blush", bake(2.4, true, _emote_blush))
	lib.add_animation(&"cheer", bake(0.8, true, _emote_cheer))
	lib.add_animation(&"clap", bake(0.5, true, _emote_clap))
	lib.add_animation(&"think", bake(3.0, true, _emote_think))
	lib.add_animation(&"shrug", bake(1.6, false, _emote_shrug))
	lib.add_animation(&"point", bake(2.0, true, _emote_point))
	lib.add_animation(&"salute", bake(2.0, true, _emote_salute))
	lib.add_animation(&"heart", bake(2.0, true, _emote_heart))
	# Full body
	lib.add_animation(&"bow", bake(1.8, false, _emote_bow))
	lib.add_animation(&"dance", bake(1.6, true, _emote_dance))
	lib.add_animation(&"sit", bake(3.0, true, _emote_sit))
	# Seats (played by Seat nodes, not from the menu)
	lib.add_animation(&"sit_chair", bake(4.0, true, _sit_chair))
	lib.add_animation(&"sit_seiza", bake(4.0, true, _sit_seiza))
	# Paired: the two players stand PAIR_DISTANCE apart, facing each other
	lib.add_animation(&"hug", bake(2.6, false, _emote_hug.bind(false)))
	lib.add_animation(&"hug_receive", bake(2.6, false, _emote_hug.bind(true)))
	lib.add_animation(&"highfive", bake(1.4, false, _emote_highfive))
	lib.add_animation(&"headpat", bake(2.4, false, _emote_headpat))
	lib.add_animation(&"headpat_receive", bake(2.4, false, _emote_headpat_receive))
	return lib


# --- Poses (phase goes 0 -> 1 over the clip) ---------------------------------------

func _idle(phase: float) -> Dictionary:
	var pose := {}
	var sway := sin(TAU * phase)          # slow weight shift, once per loop
	var breath := sin(TAU * phase * 2.0)  # two breaths per loop

	pose["@hips"] = Vector3(0.012 * sway, -0.012, 0.0)
	pose[HIPS] = Vector3(0, 2.0 * sway, 2.5 * sway)
	pose["spine lower"] = Vector3(1.0, -1.0 * sway, -2.0 * sway)
	pose["spine middle 2"] = Vector3(1.2 * breath, 0, 0)
	pose["spine upper"] = Vector3(0.8 * breath, 0, -0.8 * sway)
	pose["head neck lower"] = Vector3(-2.0, -1.0 * sway, 0)
	pose["head neck upper"] = Vector3(-1.0 - 0.6 * breath, 3.0 * sin(TAU * phase + 1.0), 1.5 * sway)

	_relaxed_arm(pose, "left", 4.0 + 1.5 * breath, 3.0, 14.0, 16.0)
	_relaxed_arm(pose, "right", 4.0 - 1.5 * breath, 3.0, 16.0, 18.0)

	# Legs stay planted while the hips sway over them.
	var hips_offset: Vector3 = pose["@hips"]
	for side in ["left", "right"]:
		var x := 0.075 if side == "left" else -0.075
		_leg_ik(pose, side, Vector3(x, ankle_height, 0.01), hips_offset, 0.0, 2.5 * sway)
	return pose


func _walk(phase: float) -> Dictionary:
	return _gait(phase, {
		duty = 0.6,         # share of the cycle a foot is on the ground
		stride = 0.34,      # how far the planted foot travels forward/back of the hip
		lift = 0.11,        # swing foot height
		lift_bias = 1.0,    # >1 lifts the heel earlier in the swing
		hips_y = -0.035,
		bob = 0.014,
		hips_yaw = 5.0,
		shoulder_yaw = 7.0,
		lean = -3.0,
		arm_swing = 20.0,
		arm_raise = 3.0,
		elbow = 16.0,
		elbow_swing = 14.0,
		curl = 18.0,
		strike_pitch = 14.0,
		pushoff_pitch = -32.0,
	})


func _run(phase: float) -> Dictionary:
	return _gait(phase, {
		duty = 0.34,
		stride = 0.3,
		lift = 0.3,
		lift_bias = 0.6,
		hips_y = -0.07,
		bob = -0.022,       # negative: lowest at mid-stance (compression), highest in flight
		hips_yaw = 8.0,
		shoulder_yaw = 10.0,
		lean = -9.0,
		arm_swing = 34.0,
		arm_raise = 8.0,
		elbow = 82.0,
		elbow_swing = 12.0,
		curl = 55.0,
		strike_pitch = 6.0,
		pushoff_pitch = -45.0,
	})


## Shared walk/run cycle: feet follow ground trajectories, legs are solved with IK,
## the upper body counter-rotates and the arms swing opposite to the legs.
func _gait(phase: float, g: Dictionary) -> Dictionary:
	var pose := {}
	var duty: float = g.duty
	var stride: float = g.stride

	var mid_stance := duty * 0.5
	var bob := cos(2.0 * TAU * (phase - mid_stance)) # +1 at each foot's mid-stance
	var hips_offset := Vector3(0, g.hips_y + g.bob * bob, 0)
	pose["@hips"] = hips_offset

	var left_fwd := 0.0
	for side in ["left", "right"]:
		var u := fposmod(phase + (0.0 if side == "left" else 0.5), 1.0)
		var foot_z: float
		var foot_y := 0.0
		var foot_pitch: float
		if u < duty:
			# Planted: the foot slides back under the body at a constant rate.
			var v := u / duty
			foot_z = stride * (1.0 - 2.0 * v)
			foot_pitch = lerpf(g.strike_pitch, 0.0, smoothstep(0.0, 0.25, v)) + lerpf(0.0, g.pushoff_pitch, smoothstep(0.55, 1.0, v))
		else:
			# Swinging: arc forward to the next heel strike.
			var v := (u - duty) / (1.0 - duty)
			foot_z = stride * (-1.0 + 2.0 * smoothstep(0.0, 1.0, v))
			foot_y = g.lift * sin(PI * pow(v, g.lift_bias))
			foot_pitch = lerpf(g.pushoff_pitch, g.strike_pitch, smoothstep(0.1, 0.9, v))

		# Heel lifts when the foot rolls onto its toes.
		var heel_lift := foot_len * sin(deg_to_rad(maxf(0.0, -foot_pitch)))
		var x := 0.075 if side == "left" else -0.075
		var toes := maxf(0.0, -foot_pitch) * 0.7 if u < duty else 0.0
		_leg_ik(pose, side, Vector3(x, ankle_height + foot_y + heel_lift, foot_z), hips_offset, foot_pitch, 0.0, toes)

		var fwd := foot_z / stride # +1 = this foot is fully forward
		if side == "left":
			left_fwd = fwd
		var arm := -fwd # arms swing opposite to the leg on the same side
		_relaxed_arm(pose, side, 5.0 + g.arm_swing * arm, g.arm_raise, g.elbow + g.elbow_swing * maxf(0.0, arm), g.curl)

	# Pelvis turns with the forward leg, shoulders turn the other way, head stays forward.
	var hips_yaw: float = -g.hips_yaw * left_fwd
	var shoulder_yaw: float = g.shoulder_yaw * left_fwd
	pose[HIPS] = Vector3(0, hips_yaw, 0)
	pose["spine lower"] = Vector3(g.lean, -hips_yaw, 0)
	pose["spine middle 1"] = Vector3(g.lean * 0.5, 0, 0)
	pose["spine middle 2"] = Vector3(0, shoulder_yaw * 0.5, 0)
	pose["spine upper"] = Vector3(0, shoulder_yaw * 0.5, 0)
	pose["head neck lower"] = Vector3(-g.lean * 0.45, -shoulder_yaw * 0.5, 0)
	pose["head neck upper"] = Vector3(-2.0 - 1.0 * bob, -shoulder_yaw * 0.5, 0)
	return pose


func _jump(_phase: float) -> Dictionary:
	var pose := {}
	pose["@hips"] = Vector3(0, 0.0, 0)
	pose[HIPS] = Vector3(-4, 0, 0)
	pose["spine lower"] = Vector3(2, 0, 0)
	pose["spine middle 2"] = Vector3(4, 0, 0)
	pose["head neck lower"] = Vector3(-3, 0, 0)
	pose["head neck upper"] = Vector3(-4, 0, 0)
	# One knee tucked, the other trailing.
	_leg_fk(pose, "left", 50.0, 85.0, -15.0)
	_leg_fk(pose, "right", 12.0, 40.0, -25.0)
	_relaxed_arm(pose, "left", 30.0, 24.0, 40.0, 25.0)
	_relaxed_arm(pose, "right", -18.0, 30.0, 28.0, 25.0)
	return pose


func _aim(phase: float) -> Dictionary:
	var pose := _idle(phase * 0.0) # rest of the body comes from locomotion (the tree filters to the arm)
	# Right arm straight out in front at shoulder height, palm facing in, thumb up.
	pose["arm right shoulder 1"] = Vector3(0, 12, 0)
	pose["arm right shoulder 2"] = Quaternion(FWD, deg_to_rad(90.0)) * Quaternion(UP, deg_to_rad(78.0))
	pose["arm right elbow"] = Vector3(0, 4, 0)
	pose["arm right wrist"] = Vector3(0, 0, 0)
	# Finger gun: index straight, other fingers curled.
	_hand(pose, "right", 85.0, 0.0)
	_lr(pose, "arm %s finger 1a", "right", 0, -10, 0)
	return pose


# --- Emotes --------------------------------------------------------------------------
# Hand targets are WRIST positions in character space (metres, skeleton units),
# written for the LEFT side: +x = away from the body. Useful landmarks:
#   shoulder (0.115, 1.215, -0.03)   cheek (0.041, 1.332, 0.07)
#   chin (0, 1.29, 0.075)            forehead (0.03, 1.40, 0.07)
#   chest front (0.05, 1.12, 0.11)   hip (0.15, 0.90, 0)

## 0 -> 1 -> 0 envelope for one-shot emotes: ease in until `a`, hold, ease out after `b`.
func _env(phase: float, a: float, b: float) -> float:
	if phase < a:
		return smoothstep(0.0, a, phase)
	if phase > b:
		return 1.0 - smoothstep(b, 1.0, phase)
	return 1.0


## Breathing / weight shift shared by the emotes so they never look frozen.
func _emote_base(phase: float, cycles := 1.0) -> Dictionary:
	var pose := {}
	var breath := sin(TAU * phase * cycles)
	pose["spine middle 2"] = Vector3(0.8 * breath, 0, 0)
	pose["spine upper"] = Vector3(0.6 * breath, 0, 0)
	pose["head neck lower"] = Vector3(-1.5, 0, 0)
	pose["head neck upper"] = Vector3(-1.0, 0, 0)
	_relaxed_arm(pose, "left", 4.0, 3.0, 14.0, 16.0)
	_relaxed_arm(pose, "right", 4.0, 3.0, 16.0, 18.0)
	return pose


func _emote_wave(phase: float) -> Dictionary:
	var pose := _emote_base(phase)
	var s := sin(TAU * phase * 2.0) # two waves per loop
	pose["spine upper"] = Vector3(0, -4, -3)
	pose["head neck upper"] = Vector3(1.0, 6.0, 7.0 + 2.0 * s)
	_lr(pose, "arm %s shoulder 1", "right", 0, 0, 10)
	_arm_ik(pose, "right", Vector3(0.27 + 0.05 * s, 1.47, 0.05), Vector3(1, -0.6, -0.5), Vector3(0, 0, 0), 6.0, 2.0, -70.0 - 6.0 * s)
	return pose


func _emote_blush(phase: float) -> Dictionary:
	var pose := _emote_base(phase, 2.0)
	var sway := sin(TAU * phase)
	pose["spine middle 2"] = Vector3(-4, 4 * sway, 0)
	pose["spine upper"] = Vector3(-3, 3 * sway, 3 * sway)
	pose["head neck lower"] = Vector3(-8, 4 * sway, 0)
	pose["head neck upper"] = Vector3(-10, 6 * sway, 8 * sway)
	_lr(pose, "arm %s shoulder 1", "left", 0, 6, 8)
	_lr(pose, "arm %s shoulder 1", "right", 0, 6, 8)
	_arm_ik(pose, "left", Vector3(0.07, 1.25, 0.1), Vector3(0.2, -1, 0.1), Vector3.ZERO, 22.0, 18.0, 60.0)
	_arm_ik(pose, "right", Vector3(0.07, 1.25, 0.1), Vector3(0.2, -1, 0.1), Vector3.ZERO, 22.0, 18.0, 60.0)
	return pose


func _emote_cheer(phase: float) -> Dictionary:
	var pose := _emote_base(phase)
	var pump := 0.5 + 0.5 * cos(TAU * phase) # 1 = arms fully up
	pose["spine middle 2"] = Vector3(4 * pump, 0, 0)
	pose["spine upper"] = Vector3(3 * pump, 0, 0)
	pose["head neck upper"] = Vector3(8 * pump, 0, 0)
	for side in ["left", "right"]:
		_lr(pose, "arm %s shoulder 1", side, 0, 0, 14 * pump)
		_arm_ik(pose, side, Vector3(0.17, 1.5 + 0.1 * pump, 0.04), Vector3(1, -0.3, -0.3), Vector3.ZERO, 85.0, 85.0, -90.0)
	return pose


func _emote_clap(phase: float) -> Dictionary:
	var pose := _emote_base(phase)
	var open := 0.5 - 0.5 * cos(TAU * phase) # 0 = hands together
	pose["spine middle 2"] = Vector3(-2, 0, 0)
	pose["head neck upper"] = Vector3(-4 + 2 * open, 0, 0)
	for side in ["left", "right"]:
		_arm_ik(pose, side, Vector3(0.035 + 0.07 * open, 1.14, 0.23), Vector3(1, -1, -0.4), Vector3.ZERO, 8.0, 6.0, 80.0)
	return pose


func _emote_think(phase: float) -> Dictionary:
	var pose := _emote_base(phase)
	var tap := maxf(0.0, sin(TAU * phase * 3.0)) # finger tapping the chin
	pose["spine upper"] = Vector3(-2, -4, 3)
	pose["head neck lower"] = Vector3(-3, 3, 4)
	pose["head neck upper"] = Vector3(4, 8, 8 + 2 * sin(TAU * phase))
	# Right hand under the chin, left arm folded under the right elbow.
	_arm_ik(pose, "right", Vector3(0.03, 1.23, 0.15), Vector3(0.6, -1, 0), Vector3.ZERO, 70.0, 10.0 + 25.0 * tap, 30.0)
	_arm_ik(pose, "left", Vector3(-0.07, 1.06, 0.14), Vector3(1, -0.6, -0.3), Vector3.ZERO, 35.0, 30.0, 80.0)
	return pose


func _emote_shrug(phase: float) -> Dictionary:
	var pose := _emote_base(phase)
	var e := _env(phase, 0.25, 0.75)
	pose["spine upper"] = Vector3(0, 0, 0)
	pose["head neck lower"] = Vector3(-2, 0, 0)
	pose["head neck upper"] = Vector3(-2 * e, 4 * e, 12 * e)
	for side in ["left", "right"]:
		_lr(pose, "arm %s shoulder 1", side, 0, 0, 14 * e)
		var target := Vector3(0.17, 0.92, 0.05).lerp(Vector3(0.3, 1.05, 0.13), e)
		_arm_ik(pose, side, target, Vector3(0.3, -1, -0.6), Vector3.ZERO, lerpf(16.0, 5.0, e), lerpf(14.0, 3.0, e), lerpf(10.0, 175.0, e))
	return pose


func _emote_point(phase: float) -> Dictionary:
	var pose := _emote_base(phase)
	var bob := sin(TAU * phase)
	pose["spine upper"] = Vector3(0, 6, 0)
	pose["head neck upper"] = Vector3(0, -4, 0)
	_lr(pose, "arm %s shoulder 1", "right", 0, 6, 4)
	_arm_ik(pose, "right", Vector3(0.12, 1.32 + 0.01 * bob, 0.43), Vector3(1, -0.4, 0), Vector3.ZERO, 85.0, 0.0, -10.0)
	_lr(pose, "arm %s finger 1a", "right", 0, -10, 0)
	# Other hand on the hip, elbow out.
	_arm_ik(pose, "left", Vector3(0.16, 0.92, 0.04), Vector3(1, 0, -0.6), Vector3.ZERO, 30.0, 30.0, 70.0)
	return pose


func _emote_salute(phase: float) -> Dictionary:
	var pose := _emote_base(phase)
	pose["spine middle 2"] = Vector3(2, 0, 0)
	pose["spine upper"] = Vector3(2, 0, 0)
	pose["head neck upper"] = Vector3(3, 0, 0)
	_lr(pose, "arm %s shoulder 1", "right", 0, 0, 10)
	_arm_ik(pose, "right", Vector3(0.1, 1.38, 0.12), Vector3(1, 0.1, -0.1), Vector3.ZERO, 0.0, 0.0, -80.0)
	return pose


func _emote_heart(phase: float) -> Dictionary:
	var pose := _emote_base(phase)
	var sway := sin(TAU * phase)
	pose["spine upper"] = Vector3(0, 0, 3 * sway)
	pose["head neck upper"] = Vector3(-4, 0, 10 * sway)
	for side in ["left", "right"]:
		_lr(pose, "arm %s shoulder 1", side, 0, 4, 6)
		_arm_ik(pose, side, Vector3(0.045, 1.2, 0.2), Vector3(1, -0.8, -0.3), Vector3.ZERO, 45.0, 30.0, 90.0)
	return pose


func _emote_bow(phase: float) -> Dictionary:
	var pose := _emote_base(phase)
	var e := _env(phase, 0.3, 0.65)
	# Bend from the waist (the hips bone stays level so the legs stay straight),
	# pushing the hips back a little to keep the balance.
	pose["@hips"] = Vector3(0, 0, -0.035 * e)
	pose["spine lower"] = Vector3(-24 * e, 0, 0)
	pose["spine middle 1"] = Vector3(-12 * e, 0, 0)
	pose["spine middle 2"] = Vector3(-8 * e, 0, 0)
	pose["spine upper"] = Vector3(-2 * e, 0, 0)
	pose["head neck lower"] = Vector3(-4 * e, 0, 0)
	pose["head neck upper"] = Vector3(-6 * e, 0, 0)
	# Hands folded in front of the skirt.
	for side in ["left", "right"]:
		_lr(pose, "arm %s shoulder 1", side, 0, 6 * e, 0)
		_arm_ik(pose, side, Vector3(0.17, 0.9, 0.0).lerp(Vector3(0.035, 0.84, 0.17), e), Vector3(1, -0.2, -0.6), Vector3.ZERO, 12.0, 10.0, 60.0 * e)
	var hips_offset: Vector3 = pose["@hips"]
	for side in ["left", "right"]:
		var x := 0.075 if side == "left" else -0.075
		_leg_ik(pose, side, Vector3(x, ankle_height, 0.0), hips_offset, 0.0)
	return pose


func _emote_dance(phase: float) -> Dictionary:
	var pose := {}
	var beat := sin(TAU * phase * 2.0)      # two beats per loop
	var side_sway := sin(TAU * phase)       # hips swing left/right once per loop
	var bounce := absf(sin(TAU * phase * 2.0))
	var hips_offset := Vector3(0.035 * side_sway, -0.05 + 0.025 * bounce, 0)
	pose["@hips"] = hips_offset
	pose[HIPS] = Vector3(0, 10 * side_sway, 6 * side_sway)
	pose["spine lower"] = Vector3(2, -6 * side_sway, -8 * side_sway)
	pose["spine middle 2"] = Vector3(3 * bounce, -4 * side_sway, -3 * side_sway)
	pose["spine upper"] = Vector3(0, 0, -2 * side_sway)
	pose["head neck lower"] = Vector3(-2, 0, 0)
	pose["head neck upper"] = Vector3(-2 + 3 * bounce, 4 * side_sway, 10 * side_sway)
	# Arms take turns going up.
	var l_up := 0.5 + 0.5 * side_sway
	var r_up := 1.0 - l_up
	_arm_ik(pose, "left", Vector3(0.2, 1.05, 0.12).lerp(Vector3(0.16, 1.55, 0.06), l_up), Vector3(1, -0.5, -0.4), Vector3.ZERO, 30.0, 0.0 if l_up > 0.5 else 25.0, -60.0 * l_up)
	_arm_ik(pose, "right", Vector3(0.2, 1.05, 0.12).lerp(Vector3(0.16, 1.55, 0.06), r_up), Vector3(1, -0.5, -0.4), Vector3.ZERO, 30.0, 0.0 if r_up > 0.5 else 25.0, -60.0 * r_up)
	# Feet stay planted, a little wider than normal, heels pop on the beat.
	for side in ["left", "right"]:
		var x := 0.1 if side == "left" else -0.1
		var heel := maxf(0.0, beat if side == "left" else -beat)
		_leg_ik(pose, side, Vector3(x, ankle_height + 0.03 * heel, 0.02), hips_offset, -18.0 * heel, 0.0, 12.0 * heel)
	return pose


func _emote_sit(phase: float) -> Dictionary:
	var pose := {}
	var breath := sin(TAU * phase)
	# Sitting on the ground, legs out in front, leaning back on the hands.
	var hips_offset := Vector3(0, -(hip_height - 0.11), -0.05)
	pose["@hips"] = hips_offset
	pose[HIPS] = Vector3(8, 0, 0)
	pose["spine lower"] = Vector3(-6, 0, 0)
	pose["spine middle 1"] = Vector3(-4, 0, 0)
	pose["spine middle 2"] = Vector3(1.2 * breath, 0, 0)
	pose["spine upper"] = Vector3(0.6 * breath, 0, 0)
	pose["head neck lower"] = Vector3(-2, 0, 0)
	pose["head neck upper"] = Vector3(4, 6 * sin(TAU * phase + 1.0), 3)
	_leg_fk(pose, "left", 80.0, 14.0, -30.0, 4.0)
	_leg_fk(pose, "right", 74.0, 26.0, -26.0, 6.0)
	for side in ["left", "right"]:
		_arm_ik(pose, side, Vector3(0.19, 0.06, -0.2), Vector3(0.6, 0.2, 1), Vector3.ZERO, 12.0, 10.0, 0.0)
	return pose


# --- Seats ---------------------------------------------------------------------------
# Seat poses put the bottom on a seat SEAT_HEIGHT above the player's origin (the
# floor); the Seat node lines the player up so the seat is under the hips.

## Chair / bench: seat 0.45 m above the floor (skeleton units here).
const CHAIR_HIP_Y := 0.49

func _sit_chair(phase: float) -> Dictionary:
	var pose := {}
	var breath := sin(TAU * phase)
	var hips_offset := Vector3(0, CHAIR_HIP_Y - hip_height, 0.0)
	pose["@hips"] = hips_offset
	pose["spine lower"] = Vector3(-4, 0, 0)
	pose["spine middle 1"] = Vector3(-2, 0, 0)
	pose["spine middle 2"] = Vector3(1.0 * breath, 0, 0)
	pose["spine upper"] = Vector3(0.6 * breath, 0, 0)
	pose["head neck lower"] = Vector3(-3, 0, 0)
	pose["head neck upper"] = Vector3(-2, 5 * sin(TAU * phase + 0.7), 2)
	# Knees together, feet flat just in front of the knees.
	_leg_ik(pose, "left", Vector3(0.075, ankle_height, 0.33), hips_offset, 0.0)
	_leg_ik(pose, "right", Vector3(-0.075, ankle_height, 0.33), hips_offset, 0.0)
	# Hands resting on the lap.
	for side in ["left", "right"]:
		_lr(pose, "arm %s shoulder 1", side, 0, 0, -4)
		_arm_ik(pose, side, Vector3(0.07, 0.6, 0.24), Vector3(1, -0.2, -0.6), Vector3.ZERO, 22.0, 18.0, 20.0)
	return pose


## Kneeling on a floor cushion (seiza): bottom on the heels, hands on the thighs.
func _sit_seiza(phase: float) -> Dictionary:
	var pose := {}
	var breath := sin(TAU * phase)
	var hips_offset := Vector3(0, 0.32 - hip_height, -0.02)
	pose["@hips"] = hips_offset
	pose["spine lower"] = Vector3(-2, 0, 0)
	pose["spine middle 2"] = Vector3(1.0 * breath, 0, 0)
	pose["spine upper"] = Vector3(0.6 * breath, 0, 0)
	pose["head neck lower"] = Vector3(-3, 0, 0)
	pose["head neck upper"] = Vector3(-4, 5 * sin(TAU * phase + 0.7), 0)
	for side in ["left", "right"]:
		var x := 0.07 if side == "left" else -0.07
		_leg_ik(pose, side, Vector3(x, 0.15, -0.04), hips_offset, 0.0)
		_lr(pose, "leg %s ankle", side, -45, 0, 0) # feet stretched back under the bottom
		_lr(pose, "arm %s shoulder 1", side, 0, 0, -4)
		_arm_ik(pose, side, Vector3(0.08, 0.39, 0.22), Vector3(1, -0.2, -0.6), Vector3(20, 0, 0), 22.0, 18.0, 20.0)
	return pose


# --- Paired emotes -------------------------------------------------------------------
# Written for two characters facing each other; the distance between them is the
# emote's partner_distance (metres) / 1.186 in skeleton units.

func _stand_legs(pose: Dictionary, hips_offset: Vector3, width := 0.08):
	for side in ["left", "right"]:
		var x := width if side == "left" else -width
		_leg_ik(pose, side, Vector3(x, ankle_height, hips_offset.z * 0.3), hips_offset, 0.0)


## Hug (partner_distance in hug.tres must match HUG_DISTANCE). The one who asked
## puts her arms over the partner's shoulders, hands resting behind the neck; the
## other wraps hers around the waist, elbows out around the flanks, palms on the
## back. Both lean in and turn their heads to their own left, cheek past cheek.
const HUG_DISTANCE := 0.3 # metres, origin to origin

func _emote_hug(phase: float, receiver: bool) -> Dictionary:
	var pose := _emote_base(phase, 2.0)
	var e := _env(phase, 0.22, 0.82)
	var rock := sin(TAU * phase * 1.5) * e
	var d := HUG_DISTANCE / 1.186 # in skeleton units
	var hips_offset := Vector3(0, -0.01 * e, 0.015 * e)
	pose["@hips"] = hips_offset
	pose["spine lower"] = Vector3(-2 * e, 0, 2 * rock)
	pose["spine middle 2"] = Vector3(-3 * e, 0, 0)
	pose["spine upper"] = Vector3(-3 * e, 0, 3 * e)
	pose["head neck lower"] = Vector3(-2 * e, 14 * e, 6 * e)
	pose["head neck upper"] = Vector3(-4 * e, 26 * e, 10 * e)
	_stand_legs(pose, hips_offset)
	var rest := Vector3(0.17, 0.9, 0.02)
	if receiver:
		# Around the waist: elbows out past the partner's sides, hands on her back.
		for side in ["left", "right"]:
			var low := 0.0 if side == "left" else -0.04
			_lr(pose, "arm %s shoulder 1", side, 0, 8 * e, 0)
			_arm_ik(pose, side, rest.lerp(Vector3(0.1, 1.05 + low, d + 0.02), e), Vector3(1, -0.2, -0.4), Vector3.ZERO, 22.0, 18.0, 0.0)
			# Fingers toward her spine, palm flat on her back.
			_aim_hand(pose, side, Vector3(-1, 0.1, 0.35), Vector3(0, 0, 1), e)
	else:
		# Over the shoulders: forearms on top of them, hands crossed behind the neck.
		for side in ["left", "right"]:
			var high := 0.025 if side == "left" else 0.0
			_lr(pose, "arm %s shoulder 1", side, 0, 8 * e, 12 * e)
			_arm_ik(pose, side, rest.lerp(Vector3(0.03, 1.31 + high, d + 0.04), e), Vector3(1, 0.5, -0.2), Vector3.ZERO, 30.0, 26.0, 0.0)
			# Hands draped over her upper back, fingers down.
			_aim_hand(pose, side, Vector3(-0.5, -0.8, 0.25), Vector3(0, 0, 1), e)
	return pose


## Double high-five: hands come up, clap together in the middle, drop.
## partner_distance in highfive.tres must match HIGHFIVE_DISTANCE.
const HIGHFIVE_DISTANCE := 0.62 # metres, origin to origin

func _emote_highfive(phase: float) -> Dictionary:
	var pose := _emote_base(phase, 1.0)
	var up := smoothstep(0.0, 0.32, phase) * (1.0 - smoothstep(0.62, 1.0, phase))
	var reach := smoothstep(0.3, 0.42, phase) * (1.0 - smoothstep(0.5, 0.62, phase))
	var bounce := sin(clampf((phase - 0.4) / 0.2, 0.0, 1.0) * PI) # little hop on the clap
	var hips_offset := Vector3(0, 0.012 * bounce, 0.02 * reach)
	pose["@hips"] = hips_offset
	pose["spine middle 2"] = Vector3(-2 * reach, 0, 0)
	pose["spine upper"] = Vector3(-3 * reach, 0, 0)
	pose["head neck upper"] = Vector3(4 * up, 0, 0)
	_stand_legs(pose, hips_offset)
	var down := Vector3(0.17, 0.9, 0.02)
	var raised := Vector3(0.17, 1.42, 0.14)
	# Palms meet halfway; the wrist stops a hand's thickness short of that.
	var contact := Vector3(0.13, 1.42, HIGHFIVE_DISTANCE / 1.186 * 0.5 - 0.035)
	for side in ["left", "right"]:
		_lr(pose, "arm %s shoulder 1", side, 0, 6 * up, 14 * up)
		var target := down.lerp(raised, up).lerp(contact, reach)
		_arm_ik(pose, side, target, Vector3(1, -0.6, -0.4), Vector3.ZERO, 4.0, 2.0, 0.0)
		# Fingers up, palm facing the partner.
		_aim_hand(pose, side, Vector3(0.1, 1, 0.15), Vector3(0, 0, 1), up)
	return pose


## Patting the partner's head (right hand, little pats). partner_distance in
## headpat.tres must match HEADPAT_DISTANCE.
const HEADPAT_DISTANCE := 0.36 # metres, origin to origin

func _emote_headpat(phase: float) -> Dictionary:
	var d := HEADPAT_DISTANCE / 1.186
	var pose := _emote_base(phase, 1.0)
	var e := _env(phase, 0.2, 0.82)
	var pat := absf(sin(TAU * phase * 3.0)) * e
	var hips_offset := Vector3(0, 0, 0.01 * e)
	pose["@hips"] = hips_offset
	pose["spine lower"] = Vector3(-1 * e, 0, 0)
	pose["spine middle 2"] = Vector3(-1 * e, 0, 0)
	pose["spine upper"] = Vector3(-1 * e, -10 * e, 0)
	pose["head neck lower"] = Vector3(-4 * e, 4 * e, 0)
	pose["head neck upper"] = Vector3(-8 * e, 8 * e, 8 * e)
	_stand_legs(pose, hips_offset)
	_lr(pose, "arm %s shoulder 1", "right", 0, 6 * e, 12 * e)
	# Hand flat on top of the partner's (bowed) head, fingers forward.
	_arm_ik(pose, "right", Vector3(0.17, 0.9, 0.02).lerp(Vector3(0.04, 1.46 + 0.03 * pat, d - 0.04), e), Vector3(1, -1.0, 0.0), Vector3.ZERO, 14.0, 10.0, 0.0)
	_aim_hand(pose, "right", Vector3(-0.3, -0.25 - 0.25 * pat, 1), Vector3(0, -1, 0.15), e)
	return pose


## Getting your head patted: head bowed, hands clasped in front, a little sway.
func _emote_headpat_receive(phase: float) -> Dictionary:
	var pose := _emote_base(phase, 2.0)
	var e := _env(phase, 0.2, 0.82)
	var sway := sin(TAU * phase * 1.5) * e
	var hips_offset := Vector3(0, -0.01 * e, -0.01 * e)
	pose["@hips"] = hips_offset
	pose["spine middle 2"] = Vector3(-3 * e, 0, 0)
	pose["spine upper"] = Vector3(-8 * e, 0, 2 * sway)
	pose["head neck lower"] = Vector3(-18 * e, 0, 0)
	pose["head neck upper"] = Vector3(-24 * e, 0, 6 * sway)
	_stand_legs(pose, hips_offset)
	for side in ["left", "right"]:
		_lr(pose, "arm %s shoulder 1", side, 0, 6 * e, 0)
		_arm_ik(pose, side, Vector3(0.17, 0.9, 0.02).lerp(Vector3(0.03, 0.86, 0.17), e), Vector3(1, -0.2, -0.6), Vector3.ZERO, 14.0, 12.0, 60.0 * e)
	return pose


# --- Slide ---------------------------------------------------------------------------

## Baseball-style slide: low, leaning back, left leg out in front, right knee up,
## right hand trailing on the ground, left arm out for balance.
func _slide(phase: float) -> Dictionary:
	var pose := {}
	var w := sin(TAU * phase) # slight wobble
	var hips_offset := Vector3(0, 0.3 - hip_height, -0.06)
	pose["@hips"] = hips_offset
	pose["spine lower"] = Vector3(18, 0, 3)
	pose["spine middle 1"] = Vector3(8, 0, 0)
	pose["spine middle 2"] = Vector3(4 + 1.0 * w, 0, 0)
	pose["spine upper"] = Vector3(-4, 0, 0)
	pose["head neck lower"] = Vector3(-14, 0, 0)
	pose["head neck upper"] = Vector3(-10, 0, 0)
	_leg_ik(pose, "left", Vector3(0.08, 0.09, 0.58), hips_offset, 30.0)
	_leg_ik(pose, "right", Vector3(-0.13, 0.08, 0.22), hips_offset, 0.0)
	_lr(pose, "arm %s shoulder 1", "right", 0, 0, -6)
	_arm_ik(pose, "right", Vector3(0.3, 0.26, -0.18), Vector3(0.4, 0.2, -1), Vector3(20, 0, 0), 10.0, 8.0, 0.0)
	_lr(pose, "arm %s shoulder 1", "left", 0, 0, 8)
	_arm_ik(pose, "left", Vector3(0.26, 0.92 + 0.02 * w, 0.4), Vector3(1, -0.5, -0.3), Vector3.ZERO, 20.0, 10.0, -30.0)
	return pose


# --- Pose helpers --------------------------------------------------------------------

## Writes a left-side rotation, mirroring yaw and roll for the right side.
func _lr(pose: Dictionary, fmt: String, side: String, pitch: float, yaw: float, roll: float):
	var m := 1.0 if side == "left" else -1.0
	pose[fmt % side] = Vector3(pitch, yaw * m, roll * m)


## A hanging arm. swing: + forward. raise: + away from the body. elbow: bend in degrees.
func _relaxed_arm(pose: Dictionary, side: String, swing: float, raise: float, elbow: float, curl: float):
	_lr(pose, "arm %s shoulder 1", side, 0, 0, -4)
	_lr(pose, "arm %s shoulder 2", side, swing, 0, -74 + raise)
	_lr(pose, "arm %s elbow", side, 0, -elbow, 0)
	_lr(pose, "arm %s wrist", side, 0, -4, -6)
	_hand(pose, side, curl, curl * 0.8)


## Curls fingers 2-5 toward the palm (the palm faces down in the rest pose).
func _hand(pose: Dictionary, side: String, curl: float, index_curl: float):
	for finger in range(2, 6):
		var c := index_curl if finger == 2 else curl
		_lr(pose, "arm %s finger " + str(finger) + "a", side, 0, 0, -c * 0.9)
		_lr(pose, "arm %s finger " + str(finger) + "b", side, 0, 0, -c * 1.1)
		_lr(pose, "arm %s finger " + str(finger) + "c", side, 0, 0, -c * 0.7)
	_lr(pose, "arm %s finger 1b", side, 0, 0, -curl * 0.3)


## Two-bone arm IK: puts the wrist at `target` (character space, left-side coordinates,
## mirrored for the right) with the elbow bending toward `pole`. The upper arm is
## twisted so the elbow always flexes like a real hinge. `wrist` is an extra
## character-space rotation of the hand, `twist` rolls the hand around the forearm
## (+ turns the palm up for both sides).
## Call it after the spine / shoulder 1 rotations are in the pose.
func _arm_ik(pose: Dictionary, side: String, target: Vector3, pole: Vector3, wrist: Vector3, curl: float, index_curl: float, twist := 0.0):
	var m := 1.0 if side == "left" else -1.0
	target.x *= m
	pole.x *= m
	var sh := "arm %s shoulder 2" % side
	var el := "arm %s elbow" % side
	var wr := "arm %s wrist" % side

	var s := _fk(pose, skeleton.find_bone(sh)).origin
	var l1 := _rest_pos(sh).distance_to(_rest_pos(el))
	var l2 := _rest_pos(el).distance_to(_rest_pos(wr))

	var to_target := target - s
	var dist := clampf(to_target.length(), 0.05, (l1 + l2) * 0.999)
	var dir := to_target.normalized()
	var bend := pole - dir * dir.dot(pole)
	bend = bend.normalized() if bend.length() > 0.001 else Vector3.DOWN
	var cos_a := clampf((l1 * l1 + dist * dist - l2 * l2) / (2.0 * l1 * dist), -1.0, 1.0)
	var elbow_pos := s + dir * cos_a * l1 + bend * sqrt(1.0 - cos_a * cos_a) * l1
	var d1 := (elbow_pos - s).normalized()
	var d2 := (s + dir * dist - elbow_pos).normalized()

	# Upper arm: aim at the elbow, twisted so the elbow hinge lines up with the bend.
	var c1 := _accum(pose, sh)
	var r1 := (_rest_pos(el) - _rest_pos(sh)).normalized()
	var aim1 := Quaternion(r1, c1.inverse() * d1)
	var o1 := aim1
	var n := d1.cross(d2)
	if n.length() > 0.001:
		var hinge_rest := r1.cross(FWD).normalized() # rest-pose flexion axis (forearm swings forward)
		var hinge_want := ((c1 * aim1).inverse() * n.normalized())
		o1 = aim1 * Quaternion(r1, hinge_rest.signed_angle_to(hinge_want, r1))
	pose[sh] = o1

	# Forearm: aim at the wrist.
	var c2 := _accum(pose, el)
	var r2 := (_rest_pos(wr) - _rest_pos(el)).normalized()
	pose[el] = Quaternion(r2, c2.inverse() * d2)

	# Hand: roll around the forearm, then the extra rotation.
	var c3 := _accum(pose, wr)
	var axis := (c3.inverse() * d2).normalized()
	pose[wr] = Quaternion(axis, deg_to_rad(twist * m)) * _o(Vector3(wrist.x, wrist.y * m, wrist.z * m))
	_hand(pose, side, curl, index_curl)


## Turns the hand so its fingers point along `fingers` and the palm faces `palm`
## (character space, left-side coordinates, mirrored for the right). Call after
## _arm_ik. `amount` blends from the pose _arm_ik gave it.
func _aim_hand(pose: Dictionary, side: String, fingers: Vector3, palm: Vector3, amount := 1.0):
	var m := 1.0 if side == "left" else -1.0
	var f := Vector3(fingers.x * m, fingers.y, fingers.z).normalized()
	var pl := Vector3(palm.x * m, palm.y, palm.z)
	pl = (pl - f * f.dot(pl)).normalized()
	# In the rest pose the fingers point out along the arm and the palm faces down.
	var f0 := Vector3(m, 0, 0)
	var p0 := Vector3.DOWN
	var want := Basis(f, pl, f.cross(pl))
	var rest := Basis(f0, p0, f0.cross(p0))
	var r := Quaternion(want * rest.inverse())
	var wr := "arm %s wrist" % side
	var q := _accum(pose, wr).inverse() * r
	pose[wr] = _o(pose[wr]).slerp(q, amount)


## Character-space rotation of a pose value (Vector3 euler degrees or Quaternion).
func _o(value) -> Quaternion:
	if value is Quaternion:
		return value
	var e: Vector3 = value
	return Quaternion(RIGHT, deg_to_rad(e.x)) * Quaternion(UP, deg_to_rad(e.y)) * Quaternion(FWD, deg_to_rad(e.z))


## Skeleton-space pose transform of a bone for the given pose (forward kinematics).
func _fk(pose: Dictionary, idx: int) -> Transform3D:
	if idx < 0:
		return Transform3D()
	var name := skeleton.get_bone_name(idx)
	var local := skeleton.get_bone_rest(idx)
	if pose.has(name):
		local.basis = Basis(_to_local_rotation(name, pose[name])).scaled(local.basis.get_scale())
	if name == HIPS:
		local.origin = _hips_local_position(pose.get("@hips", Vector3.ZERO))
	return _fk(pose, skeleton.get_bone_parent(idx)) * local


## Accumulated character-space rotation of all of a bone's ancestors, i.e. the
## rotation that a value written for this bone gets carried along by.
func _accum(pose: Dictionary, bone: String) -> Quaternion:
	var parent := skeleton.get_bone_parent(skeleton.find_bone(bone))
	if parent < 0:
		return Quaternion.IDENTITY
	var g := skeleton.get_bone_global_rest(parent).basis.get_rotation_quaternion()
	return (_fk(pose, parent).basis.get_rotation_quaternion() * g.inverse()).normalized()


## Leg by angles: thigh forward swing, knee bend, ankle pitch (+ toes up).
func _leg_fk(pose: Dictionary, side: String, thigh: float, knee: float, ankle: float, spread := 0.0, toes := 0.0):
	_lr(pose, "leg %s thigh", side, thigh, 0, spread)
	_lr(pose, "leg %s knee", side, -knee, 0, 0)
	_lr(pose, "leg %s ankle", side, ankle, 0, 0)
	_lr(pose, "leg %s toes", side, toes, 0, 0)


## Two-bone IK in the leg's forward/up plane: puts the ankle at `ankle_pos`
## (character space, metres) and keeps the foot at `foot_pitch` degrees (+ toes up).
## `hips_roll` cancels a sideways hip tilt so the legs stay vertical.
func _leg_ik(pose: Dictionary, side: String, ankle_pos: Vector3, hips_offset: Vector3, foot_pitch: float, hips_roll := 0.0, toes := 0.0):
	var hip_y := hip_height + hips_offset.y
	var dz := ankle_pos.z - hips_offset.z
	var dy := ankle_pos.y - hip_y
	var reach := thigh_len + shin_len
	var d := clampf(Vector2(dz, dy).length(), 0.05, reach * 0.999)

	var aim := atan2(dz, -dy) # angle of hip->ankle forward of straight down
	var thigh_offset := acos(clampf((thigh_len * thigh_len + d * d - shin_len * shin_len) / (2.0 * thigh_len * d), -1.0, 1.0))
	var knee_inner := acos(clampf((thigh_len * thigh_len + shin_len * shin_len - d * d) / (2.0 * thigh_len * shin_len), -1.0, 1.0))

	var thigh := rad_to_deg(aim + thigh_offset)
	var knee := rad_to_deg(PI - knee_inner)
	var ankle := foot_pitch - thigh + knee
	pose["leg %s thigh" % side] = Vector3(thigh, 0, -hips_roll)
	pose["leg %s knee" % side] = Vector3(-knee, 0, 0)
	_lr(pose, "leg %s ankle", side, ankle, 0, 0)
	_lr(pose, "leg %s toes", side, toes, 0, 0)


# --- Baking --------------------------------------------------------------------------

## Samples `pose_fn(phase)` into an Animation with a rotation track per bone
## and a position track for the hips.
func bake(length: float, loop: bool, pose_fn: Callable) -> Animation:
	var anim := Animation.new()
	anim.length = length
	anim.loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE

	var tracks := {}
	for bone in bones:
		var t := anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(t, NodePath("%s:%s" % [track_prefix, bone]))
		tracks[bone] = t
	var hips_track := anim.add_track(Animation.TYPE_POSITION_3D)
	anim.track_set_path(hips_track, NodePath("%s:%s" % [track_prefix, HIPS]))

	var frames := maxi(1, roundi(length * FPS))
	for i in frames + 1:
		var time := length * i / frames
		var pose: Dictionary = pose_fn.call(float(i) / frames)
		for bone in bones:
			anim.rotation_track_insert_key(tracks[bone], time, _to_local_rotation(bone, pose.get(bone, Vector3.ZERO)))
		anim.position_track_insert_key(hips_track, time, _hips_local_position(pose.get("@hips", Vector3.ZERO)))
	return anim


## Converts a character-space rotation into the bone's local pose rotation:
## local = rest_local * (rest_global^-1 * O * rest_global).
func _to_local_rotation(bone: String, value) -> Quaternion:
	var o: Quaternion
	if value is Quaternion:
		o = value
	else:
		var e: Vector3 = value
		o = Quaternion(RIGHT, deg_to_rad(e.x)) * Quaternion(UP, deg_to_rad(e.y)) * Quaternion(FWD, deg_to_rad(e.z))
	var idx := skeleton.find_bone(bone)
	var g := skeleton.get_bone_global_rest(idx).basis.get_rotation_quaternion()
	var l := skeleton.get_bone_rest(idx).basis.get_rotation_quaternion()
	return (l * g.inverse() * o * g).normalized()


func _hips_local_position(offset: Vector3) -> Vector3:
	var idx := skeleton.find_bone(HIPS)
	var parent_basis := skeleton.get_bone_global_rest(skeleton.get_bone_parent(idx)).basis
	var char_offset := RIGHT * offset.x + UP * offset.y + FWD * offset.z
	return skeleton.get_bone_rest(idx).origin + parent_basis.inverse() * char_offset


func _rest_pos(bone: String) -> Vector3:
	return skeleton.get_bone_global_rest(skeleton.find_bone(bone)).origin
