extends CharacterBody3D
class_name PlayerController

enum WeaponMode {HITSCAN, PROJECTILE}

@export_group("Movement")
@export var walk_speed := 3.5
@export var sprint_speed := 6.5
@export var acceleration := 60.0
@export var deceleration := 70.0
@export var rotation_speed := 10.0
@export var jump_velocity := 5.0
@export var double_jump_velocity := 5.5
@export var spin_duration := 0.45
## Highest ledge (m) the player walks up without jumping: stairs, doorsteps, kerbs.
@export var max_step_height := 0.4
## How fast the camera and model catch up after a step-up (higher = snappier).
@export var step_smoothing := 14.0

@export_group("Slide")
## Sprint, then press slide (C / Ctrl) to slide along the ground.
@export var slide_speed := 9.0
@export var slide_duration := 0.85
## Speed the slide slows down to at the end.
@export var slide_end_speed := 2.5
@export var slide_cooldown := 0.35
## How fast (rad/s) you can steer during a slide.
@export var slide_steer := 1.5
## Capsule height while sliding (so you fit under things).
@export var slide_height := 0.95

@export_group("Camera")
@export var mouse_sensitivity := 0.25
@export var keyboard_cam_sensitivity := 120.0
@export var min_pitch := -50.0
@export var max_pitch := 50.0
@export var min_zoom := 0.5
@export var max_zoom := 5.0
@export var zoom_sensitivity := 0.25
## Trackpad two-finger scroll speed, relative to one wheel step.
@export var trackpad_zoom_scale := 0.5
@export var aim_zoom := 1.5
@export var aim_offset_x := 0.6
@export var camera_lerp_speed := 10.0

@export_group("Combat")
@export var weapon_mode: WeaponMode = WeaponMode.HITSCAN
@export var shoot_cooldown := 0.2
@export var weapon_damage := 25
@export var bullet_scene: PackedScene
@export var blood_scene: PackedScene
@export var health_component: HealthComponent
@export var max_shoot_distance := 200.0
@export var respawn_delay := 2.0

@export_group("Nodes")
@export var yaw_pivot: Node3D
@export var pitch_pivot: Node3D
@export var visual_model: Node3D
@export var spring_arm: SpringArm3D
@export var camera: Camera3D
@export var weapon_barrel: Node3D
@export var animation_tree: AnimationTree
@export var emote_manager: EmoteManager

@export_group("Animations")
## How fast the idle/walk/run blend follows the actual speed.
@export var anim_blend_speed := 10.0
@export var aim_blend_speed := 12.0
@export var air_blend_speed := 12.0
## Seconds off the ground before the air pose kicks in (stops flicker on bumpy terrain).
@export var air_grace_time := 0.1
## Forward lean at full sprint, in radians.
@export var max_lean := 0.08
## Sideways lean into turns, in radians.
@export var max_bank := 0.1
@export var lean_speed := 5.0

@export_group("IK Nodes")
@export var player_skeleton: Skeleton3D
## Upper-arm bone that points at the crosshair while aiming.
@export var right_arm_bone_name := "arm right shoulder 2"

@export_group("Heart Rate")
@export var heart_rate: float = 60.0
@export var max_heart_rate: float = 180.0
@export var frenzy_threshold: float = 150.0
@export var heart_rate_decay := 15.0
## How fast the heart rate climbs (bpm per second).
@export var heart_rate_rise := 25.0
## Extra bpm from getting shot / shot at; it fades over a few seconds.
@export var hit_stress := 35.0
@export var near_miss_stress := 12.0
@export var stress_decay := 7.0
## Most the aim drifts at a racing heart (degrees).
@export var max_aim_sway := 1.6
## Speed bonus at a racing heart (fraction).
@export var frenzy_speed_bonus := 0.15

@export_group("Hit reactions")
## Knock-back (m/s) when hit.
@export var hit_knockback := 2.5
@export var hit_camera_shake := 0.12

# Replicated to other peers by the MultiplayerSynchronizer — written by the owner only.
@export_group("Synced (don't edit)")
@export var current_blend_amount: float = 0.0
@export var current_aim_blend: float = 0.0
@export var current_air_blend: float = 0.0
## Index into the EmoteManager's emote list, -1 = none.
@export var emote_index: int = -1
## Bumped every time an emote is (re)started so other peers restart it too.
@export var emote_play_id: int = 0
@export var current_slide_blend: float = 0.0

const HEART_RATE_REST := 60.0
const DETECTION_RADIUS := 15.0

## AnimationTree weights that are smoothed on remote peers (values arrive ~30x/s).
const SMOOTHED_ANIM_PARAMS := {
	"parameters/Movement/blend_position": "current_blend_amount",
	"parameters/AimFilter/blend_amount": "current_aim_blend",
	"parameters/AirBlend/blend_amount": "current_air_blend",
	"parameters/SlideBlend/blend_amount": "current_slide_blend",
}
## Paired-emote requests run out after this many seconds.
const PAIR_TIMEOUT := 8.0
## How far (m) and how much in front of you someone can be to pair up.
const PAIR_RANGE := 2.5
## Authority given to NPCs: no peer has it, so nobody's input or camera drives them.
const NPC_AUTHORITY := 2147480000

var last_target_rotation := 0.0
var target_zoom := 3.5
var fire_cooldown_timer := 0.0
var sprinting := false
var keyboard_camera_active := false

var jump_count := 0
var is_spinning := false
var spin_time := 0.0
var air_time := 0.0

var heart_phase := 0.0
var heart_rate_ui: Label
var stats_ui: Label
var health_ui: Label

var _arm_aim: ArmAimModifier
var _prev_visual_yaw := 0.0
var _collision_layer := 1
var _step_offset := 0.0 # height of the last step-ups still being eased out visually
var _visual_base_y := 0.0
var _pivot_base_y := 0.0

# Seats
var _seat: Seat = null
var _seat_emote := &""
var _collision_shape: CollisionShape3D
var _capsule: CapsuleShape3D
var _stand_height := 0.0
var _stand_shape_y := 0.0

# Paired emotes: a request someone sent us ({from, idx, time}), and ours.
## Set before adding to the tree to make this an NPC (see TestNPC). NPCs are local
## to each peer and are moved by their brain node, not by input or sync.
var is_npc := false
var npc_name := "NPC"
var npc_brain: Node = null

var _pair_incoming := {} # {asker: PlayerController, idx: int, time: float}
var _pair_outgoing_time := -100.0

# Slide
var _slide_time := -1.0 # >= 0 while sliding
var _slide_dir := Vector3.ZERO
var _slide_cool := 0.0

# Safe zone / heart rate / hits
var safe_zone: SafeZone = null
var _stress := 0.0
var _shake := 0.0
var _sway_time := 0.0
var _hit_reaction: HitReaction
var _heart_fx: HeartRateFX
var _prompt_ui: Label
var _zone_ui: Label
var _toast_ui: Label
var _toast_time := 0.0

@onready var crosshair := get_node_or_null("Control/Crosshair") as CanvasItem


func _enter_tree():
	if is_npc:
		set_multiplayer_authority(NPC_AUTHORITY)
		return
	var peer_id := name.to_int()
	set_multiplayer_authority(peer_id)
	if has_node("MultiplayerSynchronizer"):
		$MultiplayerSynchronizer.set_multiplayer_authority(peer_id)


func _ready():
	_collision_layer = collision_layer
	add_to_group(&"players")
	_collision_shape = get_node_or_null("CollisionShape3D") as CollisionShape3D
	if _collision_shape and _collision_shape.shape is CapsuleShape3D:
		# Own copy: the slide changes its height.
		_capsule = _collision_shape.shape.duplicate()
		_collision_shape.shape = _capsule
		_stand_height = _capsule.height
		_stand_shape_y = _collision_shape.position.y
	_setup_slide_animation()
	_setup_hit_reaction()

	if animation_tree:
		animation_tree.active = true

	if health_component:
		health_component.died.connect(_on_died)
		health_component.health_changed.connect(_on_health_changed)

	_setup_arm_aim()

	if visual_model:
		last_target_rotation = visual_model.rotation.y
		_prev_visual_yaw = visual_model.rotation.y
		_visual_base_y = visual_model.position.y

	if yaw_pivot:
		_pivot_base_y = yaw_pivot.position.y

	# Stick to the floor when walking down stairs instead of hopping off each step.
	floor_snap_length = maxf(floor_snap_length, max_step_height)

	if not is_multiplayer_authority():
		for node in [camera, spring_arm, get_node_or_null("Control")]:
			if node:
				node.queue_free()

		return

	if camera:
		camera.make_current()

	if spring_arm:
		target_zoom = spring_arm.spring_length

	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

	_setup_hud()

# --- Setup ---------------------------------------------------------------------


func _setup_hud():
	var control := get_node_or_null("Control")

	if not control:
		return

	heart_rate_ui = _hud_label(control, "HeartRate", Control.PRESET_BOTTOM_LEFT, Vector2(20, -50), 24)
	heart_rate_ui.pivot_offset = Vector2(0, 12)
	stats_ui = _hud_label(control, "Stats", Control.PRESET_TOP_LEFT, Vector2(20, 20), 18)
	health_ui = _hud_label(control, "Health", Control.PRESET_BOTTOM_RIGHT, Vector2(-180, -50), 24)
	_prompt_ui = _hud_center_label(control, "Prompt", 0.72, 22)
	_toast_ui = _hud_center_label(control, "Toast", 0.64, 20)
	_zone_ui = _hud_center_label(control, "Zone", 0.06, 20)
	_zone_ui.modulate = Color(0.75, 1.0, 0.8)
	_heart_fx = HeartRateFX.new()
	_heart_fx.name = "HeartRateFX"
	control.add_child(_heart_fx)
	control.move_child(_heart_fx, 0) # behind the rest of the HUD


## A centred line of text at `y` (0..1 of the screen height).
func _hud_center_label(parent: Node, node_name: String, y: float, font_size: int) -> Label:
	var label := Label.new()
	label.name = node_name
	parent.add_child(label)
	label.anchor_left = 0.0
	label.anchor_right = 1.0
	label.anchor_top = y
	label.anchor_bottom = y
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_constant_override("outline_size", 6)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	return label


func _toast(text: String, seconds := 2.5):
	if _toast_ui:
		_toast_ui.text = text
		_toast_time = seconds


func _hud_label(parent: Node, node_name: String, preset: Control.LayoutPreset, offset: Vector2, font_size: int) -> Label:
	var label := parent.get_node_or_null(node_name) as Label

	if label:
		return label

	label = Label.new()
	label.name = node_name
	parent.add_child(label)
	label.set_anchors_and_offsets_preset(preset, Control.PRESET_MODE_KEEP_SIZE, 30)
	label.position += offset
	label.add_theme_font_size_override("font_size", font_size)
	return label


## Points the right arm at the crosshair while aiming. Runs after the AnimationTree
## every frame, so it layers on top of the aim pose instead of fighting it.
func _setup_arm_aim():
	if not player_skeleton or not pitch_pivot:
		return

	var target := Node3D.new()
	target.name = "ArmAimTarget"
	pitch_pivot.add_child(target)
	target.position = Vector3(0, 0, -max_shoot_distance)

	_arm_aim = ArmAimModifier.new()
	_arm_aim.name = "ArmAim"
	_arm_aim.upper_arm_bone = right_arm_bone_name.strip_edges()
	_arm_aim.target = target
	_arm_aim.influence = 0.0
	player_skeleton.add_child(_arm_aim)

# --- Input ---------------------------------------------------------------------


## Camera zoom: mouse wheel, trackpad two-finger scroll or pinch. Handled in
## _input so UI controls can't swallow the wheel.
func _input(event):
	if not is_multiplayer_authority() or _is_dead():
		return

	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom_by(-zoom_sensitivity * maxf(event.factor, 1.0))
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_by(zoom_sensitivity * maxf(event.factor, 1.0))
	elif event is InputEventPanGesture:
		_zoom_by(event.delta.y * zoom_sensitivity * trackpad_zoom_scale)
	elif event is InputEventMagnifyGesture:
		_zoom_by((1.0 - event.factor) * target_zoom)


func _zoom_by(amount: float):
	target_zoom = clampf(target_zoom + amount, min_zoom, max_zoom)


func _unhandled_input(event):
	if not is_multiplayer_authority() or _is_dead():
		return

	if event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		_rotate_camera(-event.relative.x * mouse_sensitivity, -event.relative.y * mouse_sensitivity)

	if event.is_action_pressed("interact"):
		_interact()

	if event.is_action_pressed("toggle_camera_mode"):
		keyboard_camera_active = not keyboard_camera_active

	if event.is_action_pressed("ui_cancel"):
		var captured := Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE if captured else Input.MOUSE_MODE_CAPTURED)


func _rotate_camera(yaw_degrees: float, pitch_degrees: float):
	if yaw_pivot:
		yaw_pivot.rotate_y(deg_to_rad(yaw_degrees))

	if pitch_pivot:
		pitch_pivot.rotation.x = clamp(pitch_pivot.rotation.x + deg_to_rad(pitch_degrees), deg_to_rad(min_pitch), deg_to_rad(max_pitch))

# --- Frame loop ----------------------------------------------------------------


func _physics_process(delta):
	if not is_multiplayer_authority():
		return

	if _is_dead():
		velocity = Vector3.ZERO
		move_and_slide()
		return

	fire_cooldown_timer = maxf(fire_cooldown_timer - delta, 0.0)
	safe_zone = SafeZone.at(get_tree(), global_position + Vector3.UP * 0.5)

	# No aiming in a safe zone.
	var aiming := Input.is_action_pressed("aim") and safe_zone == null

	if aiming and emote_manager and emote_manager.is_playing():
		emote_manager.force_reset()

	_handle_keyboard_camera(delta)
	_update_camera(aiming, delta)

	if _seat:
		_update_seated()
	else:
		_apply_gravity(delta)
		_handle_jumping()
		if _slide_time >= 0.0:
			_update_slide(delta)
		else:
			_handle_movement(aiming, delta)
			_try_start_slide(aiming)
		_handle_aim_and_shoot(aiming)
		_try_step_up(delta)
		move_and_slide()

	_slide_cool = maxf(_slide_cool - delta, 0.0)
	_update_heart_rate(aiming, delta)
	_update_animation_blends(aiming, delta)

	if crosshair:
		crosshair.visible = aiming


func _process(delta):
	_apply_animation_tree(delta)

	if not is_multiplayer_authority():
		return

	# Turning and lean run every rendered frame (not on the physics tick), so the
	# body and the hair/skirt springs reacting to it move smoothly at any frame rate.
	if not _is_dead():
		_update_visual_rotation(Input.is_action_pressed("aim"), delta)

	_ease_step_offset(delta)

	heart_phase = fmod(heart_phase + heart_rate / 60.0 * TAU * delta, TAU)
	var frenzy := heart_rate >= frenzy_threshold

	if crosshair and crosshair.visible:
		crosshair.scale = Vector2.ONE * (1.0 + sin(heart_phase) * 0.1)
		crosshair.modulate = Color(1.0, 0.4, 0.7) if frenzy else Color.WHITE

	if heart_rate_ui:
		heart_rate_ui.text = "HEART RATE: %d BPM" % int(heart_rate)
		heart_rate_ui.modulate = Color(1.0, 0.2, 0.5) if frenzy else Color.WHITE
		heart_rate_ui.scale = Vector2.ONE * (1.0 + sin(heart_phase) * 0.08 if frenzy else 1.0)

	if stats_ui:
		stats_ui.text = "FPS: %d | Nodes: %d" % [Engine.get_frames_per_second(), Performance.get_monitor(Performance.OBJECT_NODE_COUNT)]

	if health_ui and health_component:
		health_ui.text = "HP: %d / %d" % [health_component.current_health, health_component.max_health]

	if _heart_fx:
		_heart_fx.update(heart_rate, delta)
	_update_camera_effects(delta)
	_update_prompts(delta)

# --- Movement ------------------------------------------------------------------


func _apply_gravity(delta: float):
	if is_on_floor():
		jump_count = 0
		air_time = 0.0
		is_spinning = false
	else:
		velocity += get_gravity() * delta
		air_time += delta


func _handle_jumping():
	if not Input.is_action_just_pressed("jump"):
		return

	if is_on_floor():
		velocity.y = jump_velocity
		jump_count = 1
		air_time = air_grace_time # show the air pose right away on a real jump
	elif jump_count < 2:
		velocity.y = double_jump_velocity
		jump_count = 2
		is_spinning = true
		spin_time = 0.0


func _handle_movement(aiming: bool, delta: float):
	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	sprinting = Input.is_action_pressed("sprint") and not aiming and input_dir != Vector2.ZERO
	var speed := (sprint_speed if sprinting else walk_speed) * (1.0 + frenzy_speed_bonus * frenzy_amount())

	var direction := Vector3.ZERO

	if yaw_pivot:
		var cam_basis := yaw_pivot.global_transform.basis
		var forward := Vector3(cam_basis.z.x, 0.0, cam_basis.z.z)
		var right := Vector3(cam_basis.x.x, 0.0, cam_basis.x.z)
		direction = (right * input_dir.x + forward * input_dir.y).normalized()

	var accel := acceleration if direction != Vector3.ZERO else deceleration
	var horizontal := Vector3(velocity.x, 0.0, velocity.z).move_toward(direction * speed, accel * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z

	if direction != Vector3.ZERO and not aiming and not is_spinning:
		last_target_rotation = atan2(direction.x, direction.z) + PI


## CharacterBody3D can't walk up a ledge: the capsule's round bottom meets the edge
## at a wall-like angle. When the move ahead is blocked low down, this checks that
## there is head room, that the way is clear one step higher and that there is
## walkable floor on top, then lifts the body onto it. move_and_slide() carries on
## from there.
func _try_step_up(delta: float):
	if not is_on_floor() or velocity.y > 0.01:
		return

	var horizontal := Vector3(velocity.x, 0.0, velocity.z)

	if horizontal.length_squared() < 0.0001:
		return

	var dir := horizontal.normalized()
	var motion := horizontal * delta
	var xf := global_transform
	# Only when something actually blocks the way and it is wall-like.
	var hit := _test_motion(xf, motion)

	if not hit or hit.get_collision_normal().y > cos(floor_max_angle):
		return

	# Head room: how far up can we go?
	var up_hit := _test_motion(xf, Vector3.UP * max_step_height)
	var rise := max_step_height

	if up_hit:
		rise = up_hit.get_travel().y

	if rise < 0.05:
		return

	var raised := xf.translated(Vector3.UP * rise)
	# Way ahead clear at the raised height? Look a bit further than this frame's move
	# so the floor probe lands on the step rather than its edge.
	var reach := dir * maxf(motion.length(), 0.12)

	if _test_motion(raised, reach):
		return

	var ahead := raised.translated(reach)
	var down_hit := _test_motion(ahead, Vector3.DOWN * rise)

	if not down_hit:
		return # nothing to stand on (a gap, or a slope handled by the floor anyway)

	var step := rise - down_hit.get_travel().length()

	if step < 0.01 or step > max_step_height:
		return

	if down_hit.get_collision_normal().y < cos(floor_max_angle):
		return # the top isn't walkable

	global_position.y += step + safe_margin
	velocity.y = 0.0
	_step_offset += step + safe_margin


func _test_motion(from: Transform3D, motion: Vector3) -> PhysicsTestMotionResult3D:
	var params := PhysicsTestMotionParameters3D.new()
	params.from = from
	params.motion = motion
	params.margin = safe_margin
	var result := PhysicsTestMotionResult3D.new()

	if PhysicsServer3D.body_test_motion(get_rid(), params, result):
		return result

	return null


## Lowers the model and camera by the height just stepped up and eases them back,
## so a step-up reads as a smooth climb instead of a pop.
func _ease_step_offset(delta: float):
	_step_offset = lerpf(_step_offset, 0.0, _blend(step_smoothing, delta))

	if _step_offset < 0.002:
		_step_offset = 0.0

	if visual_model:
		visual_model.position.y = _visual_base_y - _step_offset

	if yaw_pivot:
		yaw_pivot.position.y = _pivot_base_y - _step_offset


func _handle_keyboard_camera(delta: float):
	if not keyboard_camera_active:
		return

	var look := Input.get_vector("cam_left", "cam_right", "cam_up", "cam_down")

	if look != Vector2.ZERO:
		_rotate_camera(-look.x * keyboard_cam_sensitivity * delta, -look.y * keyboard_cam_sensitivity * delta)


func _update_camera(aiming: bool, delta: float):
	if not spring_arm:
		return

	var t := minf(camera_lerp_speed * delta, 1.0)
	spring_arm.spring_length = lerpf(spring_arm.spring_length, aim_zoom if aiming else target_zoom, t)
	spring_arm.position.x = lerpf(spring_arm.position.x, aim_offset_x if aiming else 0.0, t)


## Heart rate: rest 60, up when sprinting, sliding, aiming, near other players and
## (most of all) when getting shot or shot at; down when sitting, emoting or in a
## safe zone. A racing heart shakes the aim, speeds you up and fires faster.
func _update_heart_rate(aiming: bool, delta: float):
	var target := HEART_RATE_REST

	if sprinting:
		target += 40.0

	if _slide_time >= 0.0:
		target += 30.0

	if aiming:
		target += 25.0

	if not safe_zone:
		for node in get_tree().get_nodes_in_group(&"players"):
			if node != self and node.visible:
				var distance := global_position.distance_to(node.global_position)

				if distance < DETECTION_RADIUS:
					target += lerpf(20.0, 0.0, distance / DETECTION_RADIUS)

	target += _stress

	var calm := 1.0

	if _seat:
		target -= 8.0
		calm = 2.0
	elif emote_manager and emote_manager.is_playing():
		target -= 4.0

	if safe_zone:
		target -= 5.0
		calm = 2.5

	_stress = move_toward(_stress, 0.0, stress_decay * calm * delta)
	var rate := heart_rate_rise if target > heart_rate else heart_rate_decay * calm
	heart_rate = move_toward(heart_rate, clampf(target, HEART_RATE_REST - 8.0, max_heart_rate), rate * delta)


## 0 when calm, 1 at a racing heart.
func frenzy_amount() -> float:
	return clampf((heart_rate - 120.0) / 60.0, 0.0, 1.0)


## Aim sway from the heart rate and camera shake from hits, on the camera only
## (so shots go where the shaking crosshair points).
func _update_camera_effects(delta: float):
	if not camera:
		return

	_sway_time += delta
	var sway := 0.0

	if crosshair and crosshair.visible:
		sway = deg_to_rad(max_aim_sway) * clampf((heart_rate - 90.0) / 90.0, 0.0, 1.0)

	var beat := sin(heart_phase) * 0.35
	camera.rotation.x = sway * (sin(_sway_time * 1.3) * 0.65 + beat)
	camera.rotation.y = sway * cos(_sway_time * 0.9) * 0.8

	_shake = move_toward(_shake, 0.0, delta * 0.6)
	var s := _shake * _shake
	camera.h_offset = randf_range(-s, s)
	camera.v_offset = randf_range(-s, s)


# --- Animation -----------------------------------------------------------------


## Body yaw (incl. the double-jump spin) plus a procedural lean into speed and turns.
func _update_visual_rotation(aiming: bool, delta: float):
	if not visual_model:
		return

	if is_spinning:
		spin_time += delta
		var t := clampf(spin_time / spin_duration, 0.0, 1.0)
		var eased := 1.0 - pow(1.0 - t, 3.0) # fast start, soft finish
		visual_model.rotation.y = last_target_rotation - eased * TAU

		if t >= 1.0:
			is_spinning = false
	else:
		visual_model.rotation.y = lerp_angle(visual_model.rotation.y, last_target_rotation, _blend(rotation_speed, delta))

	var turn_rate := angle_difference(_prev_visual_yaw, visual_model.rotation.y) / delta
	_prev_visual_yaw = visual_model.rotation.y

	var target_lean := 0.0
	var target_bank := 0.0

	if is_on_floor() and not aiming and not is_spinning and _slide_time < 0.0 and not _seat:
		var speed_ratio := clampf(Vector3(velocity.x, 0.0, velocity.z).length() / sprint_speed, 0.0, 1.0)
		target_lean = -max_lean * speed_ratio # the model faces -Z, so negative X tips it forward
		target_bank = clampf(turn_rate * 0.02, -max_bank, max_bank) * speed_ratio

	var t := _blend(lean_speed, delta)
	visual_model.rotation.x = lerpf(visual_model.rotation.x, target_lean, t)
	visual_model.rotation.z = lerpf(visual_model.rotation.z, target_bank, t)


## Computes the blend values the owner replicates. Movement follows the real speed
## (after collisions), so pushing into a wall no longer plays a full run.
func _update_animation_blends(aiming: bool, delta: float):
	var speed := Vector3(velocity.x, 0.0, velocity.z).length()
	var move_target: float
	if speed <= walk_speed:
		move_target = 0.5 * speed / walk_speed
	else:
		move_target = 0.5 + 0.5 * clampf((speed - walk_speed) / maxf(sprint_speed - walk_speed, 0.01), 0.0, 1.0)

	current_blend_amount = lerpf(current_blend_amount, move_target, _blend(anim_blend_speed, delta))
	current_aim_blend = lerpf(current_aim_blend, 1.0 if aiming else 0.0, _blend(aim_blend_speed, delta))
	current_air_blend = lerpf(current_air_blend, 1.0 if air_time > air_grace_time and _slide_time < 0.0 else 0.0, _blend(air_blend_speed, delta))
	current_slide_blend = lerpf(current_slide_blend, 1.0 if _slide_time >= 0.0 else 0.0, _blend(16.0, delta))


## Pushes the blend values into the AnimationTree on every peer.
func _apply_animation_tree(delta: float):
	if not animation_tree:
		return

	var t := 1.0 if is_multiplayer_authority() else _blend(20.0, delta)

	for path in SMOOTHED_ANIM_PARAMS:
		var target: float = get(SMOOTHED_ANIM_PARAMS[path])
		animation_tree.set(path, lerpf(animation_tree.get(path), target, t))

	if _arm_aim:
		_arm_aim.influence = clampf(animation_tree.get("parameters/AimFilter/blend_amount"), 0.0, 1.0)


## Frame-rate independent smoothing factor.
func _blend(speed: float, delta: float) -> float:
	return 1.0 - exp(-speed * delta)


## Turns the body and the camera to face `yaw` (radians, world Y), e.g. at spawn.
func face_yaw(yaw: float):
	if yaw_pivot:
		yaw_pivot.rotation.y = yaw

	last_target_rotation = yaw

	if visual_model:
		visual_model.rotation.y = yaw
		_prev_visual_yaw = yaw

# --- Combat --------------------------------------------------------------------


func _handle_aim_and_shoot(aiming: bool):
	if not aiming:
		return

	if yaw_pivot:
		last_target_rotation = yaw_pivot.rotation.y

	if Input.is_action_pressed("shoot") and fire_cooldown_timer <= 0.0:
		fire_weapon()
		fire_cooldown_timer = shoot_cooldown * (0.6 if heart_rate >= frenzy_threshold else 1.0)


func fire_weapon():
	if not camera or not weapon_barrel:
		return

	var screen_center := get_viewport().get_visible_rect().size * 0.5
	var ray_origin := camera.project_ray_origin(screen_center)
	var ray_end := ray_origin + camera.project_ray_normal(screen_center) * max_shoot_distance
	var query := PhysicsRayQueryParameters3D.create(ray_origin, ray_end)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)

	var target_point: Vector3 = hit.get("position", ray_end)
	var hit_normal: Vector3 = hit.get("normal", Vector3.UP)
	var collider = hit.get("collider")
	var hit_path: NodePath = collider.get_path() if collider is Node else NodePath()

	server_register_shot.rpc_id(1, target_point, hit_path, hit_normal)

@rpc("any_peer", "call_local", "reliable")


func server_register_shot(target_point: Vector3, hit_path: NodePath, hit_normal: Vector3):
	if not multiplayer.is_server():
		return

	var sender_id := multiplayer.get_remote_sender_id()

	if sender_id == 0:
		sender_id = multiplayer.get_unique_id()

	if sender_id != get_multiplayer_authority() or _is_dead():
		return

	if SafeZone.at(get_tree(), global_position + Vector3.UP * 0.5):
		return # no shooting from a safe zone

	if weapon_barrel and weapon_barrel.global_position.distance_to(target_point) > max_shoot_distance + 5.0:
		return

	if weapon_mode == WeaponMode.HITSCAN and not hit_path.is_empty():
		var hit_node := get_node_or_null(hit_path)

		if hit_node and hit_node.has_method("take_damage"):
			hit_node.take_damage(weapon_damage, self)

	_shoot_effects.rpc(target_point, hit_path, hit_normal)

@rpc("any_peer", "call_local", "unreliable")


func _shoot_effects(target_point: Vector3, hit_path: NodePath, hit_normal: Vector3):
	if not _from_server():
		return

	_check_near_miss(target_point)

	if weapon_mode == WeaponMode.HITSCAN:
		if not hit_path.is_empty():
			_spawn_effect(blood_scene, target_point, hit_normal)
	elif bullet_scene and weapon_barrel:
		var bullet := bullet_scene.instantiate() as Node3D

		if "damage" in bullet:
			bullet.set("damage", weapon_damage)

		_spawn_parent().add_child(bullet)
		bullet.global_position = weapon_barrel.global_position
		bullet.look_at(target_point, Vector3.UP)
		if bullet.has_method("set_shooter"):
			bullet.set_shooter(self)


func _spawn_effect(scene: PackedScene, pos: Vector3, normal: Vector3):
	if not scene:
		return

	var fx := scene.instantiate() as Node3D
	_spawn_parent().add_child(fx)
	fx.global_position = pos

	if normal.cross(Vector3.UP).length() > 0.001:
		fx.look_at(pos + normal, Vector3.UP)


func _spawn_parent() -> Node:
	return get_tree().current_scene if get_tree().current_scene else get_tree().root

# --- Health / death --------------------------------------------------------------
# Health only changes on the server; it is pushed to every peer with _sync_health.


## Server only. `source` is whoever fired (for the hit direction), if known.
func take_damage(amount: int, source: Node = null):
	if not multiplayer.is_server() or not health_component or _is_dead():
		return

	if SafeZone.at(get_tree(), global_position + Vector3.UP * 0.5):
		return # nobody gets hurt in a safe zone

	health_component.damage(amount)
	var dir := Vector3.ZERO

	if source is Node3D:
		dir = global_position - (source as Node3D).global_position

	dir.y = 0.0
	_on_hit.rpc(dir.normalized() if dir.length() > 0.01 else -visual_model.global_basis.z, amount)


func _is_dead() -> bool:
	return health_component != null and health_component.current_health <= 0


## True when the current RPC came from the server (or was called locally on it).
func _from_server() -> bool:
	var sender := multiplayer.get_remote_sender_id()
	return sender == 0 or sender == 1


func _on_health_changed(current: int, _max_health: int):
	if multiplayer.is_server():
		_sync_health.rpc(current)

@rpc("any_peer", "call_local", "reliable")


func _sync_health(value: int):
	if _from_server() and health_component:
		health_component.current_health = value


func _on_died():
	if not multiplayer.is_server():
		return

	_set_dead.rpc(true)
	await get_tree().create_timer(respawn_delay).timeout
	health_component.reset()
	_respawn.rpc(Global.get_spawn_position())

@rpc("any_peer", "call_local", "reliable")


func _set_dead(dead: bool):
	if not _from_server():
		return

	visible = not dead
	collision_layer = 0 if dead else _collision_layer # dead bodies don't catch bullets

@rpc("any_peer", "call_local", "reliable")


func _respawn(spawn_pos: Vector3):
	if not _from_server():
		return

	# Position is replicated from the owner, so the owner has to do the teleport.
	if is_npc and npc_brain:
		global_position = npc_brain.home
	elif is_multiplayer_authority():
		global_position = spawn_pos
		velocity = Vector3.ZERO

	visible = true
	collision_layer = _collision_layer
	_stress = 0.0
	if is_multiplayer_authority():
		_stand_up()
		_end_slide(true)
	# Hair/skirt springs would whip across the map after a teleport; snap them once
	# the new position has arrived (it's replicated a moment later on other peers).
	if player_skeleton:
		for node in player_skeleton.get_children():
			if node is SpringBoneSimulator3D or node is Jigglebone:
				get_tree().create_timer(0.1).timeout.connect(node.reset)


## The local player's own controller (the one this computer controls), if any.
func _local_player() -> PlayerController:
	for p in get_tree().get_nodes_in_group(&"players"):
		if p.is_multiplayer_authority():
			return p
	return null


func display_name() -> String:
	return npc_name if is_npc else "Player %s" % name


## The (non-NPC) player controlled by `peer`.
func _player_by_peer(peer: int) -> PlayerController:
	for p in get_tree().get_nodes_in_group(&"players"):
		if not p.is_npc and p.get_multiplayer_authority() == peer:
			return p
	return null

# --- Hits ----------------------------------------------------------------------------


func _setup_hit_reaction():
	if not player_skeleton:
		return

	_hit_reaction = HitReaction.new()
	_hit_reaction.name = "HitReaction"
	player_skeleton.add_child(_hit_reaction)


## Every peer: flinch, hair / skirt kick. The victim also gets knocked back, a
## camera shake, a red flash and a jump in heart rate.
@rpc("any_peer", "call_local", "reliable")
func _on_hit(dir: Vector3, amount: int):
	if not _from_server():
		return

	var strength := clampf(amount / 15.0, 0.5, 1.6)

	if _hit_reaction:
		_hit_reaction.hit(dir, strength)

	if player_skeleton:
		for node in player_skeleton.get_children():
			if node is Jigglebone:
				(node as Jigglebone).add_impulse(dir * 1.6 * strength)

	if is_multiplayer_authority():
		_stress = minf(_stress + hit_stress, 90.0)
		_shake = maxf(_shake, sqrt(hit_camera_shake) * strength)

		if _heart_fx:
			_heart_fx.flash(0.35 + 0.2 * strength)

		if not _seat:
			velocity += dir * hit_knockback * strength

		if emote_manager and emote_manager.is_playing():
			emote_manager.force_reset_smooth()


## A shot that lands close to the local player (but not on her) still scares her.
func _check_near_miss(target_point: Vector3):
	var me := _local_player()

	if not me or me == self or not weapon_barrel:
		return

	var a := weapon_barrel.global_position
	var chest := me.global_position + Vector3.UP * 1.2
	var ab := target_point - a
	var t := clampf((chest - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)

	if (a + ab * t).distance_to(chest) < 2.2:
		me._stress = minf(me._stress + me.near_miss_stress, 90.0)

# --- Seats ---------------------------------------------------------------------------


func is_seated() -> bool:
	return _seat != null


## Interact key: accept a paired emote, stand up, or sit on the nearest seat.
func _interact():
	if not _pair_incoming.is_empty():
		_accept_pair()
	elif _seat:
		if emote_manager:
			emote_manager.force_reset_smooth()
		_stand_up()
	elif _slide_time < 0.0 and is_on_floor():
		var seat := Seat.find_near(self)

		if seat:
			_sit(seat)


func _sit(seat: Seat):
	_seat = seat
	_seat_emote = seat.emote()
	velocity = Vector3.ZERO

	if _collision_shape:
		_collision_shape.disabled = true # the seat is inside the furniture's collision

	var xf := seat.sit_transform()
	global_position = xf.origin
	_face_direction(-xf.basis.z)

	if emote_manager:
		emote_manager.play(_seat_emote)


## Stays put on the seat; moving / jumping cancels the sitting emote, which stands
## her up.
func _update_seated():
	velocity = Vector3.ZERO
	global_position = _seat.sit_transform().origin
	var def := emote_manager.current_definition() if emote_manager else null

	if not def or def.id != _seat_emote:
		_stand_up()


## Gets off the seat onto the nearest clear spot beside, behind or in front of it.
func _stand_up():
	if not _seat:
		return

	var xf := _seat.sit_transform()
	_seat = null
	var right := xf.basis.x
	var back := xf.basis.z
	var base := xf.origin # the floor under the seat

	if _collision_shape:
		_collision_shape.disabled = false

	for offset in [right * 0.75, -right * 0.75, back * 0.8, -back * 0.9, right * 1.2, -right * 1.2, back * 1.3]:
		var spot: Vector3 = base + offset + Vector3.UP * 0.05

		if not _overlaps_at(spot, _stand_height):
			global_position = spot
			return

	global_position = base + back * 0.8 + Vector3.UP * 0.3


## True when the standing capsule would hit something at `pos` (player origin).
func _overlaps_at(pos: Vector3, height: float) -> bool:
	if not _capsule:
		return false

	var shape := CapsuleShape3D.new()
	shape.radius = _capsule.radius
	shape.height = height
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.transform = Transform3D(Basis(), pos + Vector3.UP * (height * 0.5 + 0.02))
	q.collision_mask = collision_mask
	q.exclude = [get_rid()]
	return not get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()


## Turns the body (not the camera) to face a world direction.
func _face_direction(dir: Vector3):
	dir.y = 0.0

	if dir.length() < 0.001:
		return

	last_target_rotation = atan2(dir.x, dir.z) + PI

	if visual_model:
		visual_model.rotation.y = last_target_rotation
		_prev_visual_yaw = last_target_rotation

# --- Paired emotes -------------------------------------------------------------------
# A asks B: A's client sends _pair_request to B's client. B accepts (interact):
# B walks into place facing A, plays the partner emote, and tells A's client
# (_pair_accepted), which plays A's side. Positions are owned by each client, so
# each one moves only itself.


## Owner: ask the nearest player in front of us to do `def` together.
func request_pair(def: EmoteDefinition):
	var target := _find_partner()

	if not target:
		_toast("Nobody close enough in front of you")
		return

	if _seat:
		_stand_up()

	_pair_outgoing_time = Time.get_ticks_msec() / 1000.0
	var idx := emote_manager.emotes.find(def)
	if target.is_npc:
		if target.npc_brain:
			target.npc_brain.on_pair_request(self, idx)
	else:
		target._pair_request.rpc_id(target.get_multiplayer_authority(), idx)
	_toast("Asked %s: %s" % [target.display_name(), def.get_display_name()])


func _find_partner() -> PlayerController:
	var fwd := -visual_model.global_basis.z if visual_model else -global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var cam_fwd := -yaw_pivot.global_basis.z if yaw_pivot else fwd
	var best: PlayerController = null
	var best_d := PAIR_RANGE

	for p in get_tree().get_nodes_in_group(&"players"):
		if p == self or not p.visible:
			continue

		var to: Vector3 = p.global_position - global_position
		to.y = 0.0
		var d := to.length()

		if d < best_d and d > 0.05 and (to.normalized().dot(fwd) > 0.2 or to.normalized().dot(cam_fwd) > 0.2):
			best = p
			best_d = d

	return best


## Runs on the asked player's own client.
@rpc("any_peer", "call_local", "reliable")
func _pair_request(idx: int):
	if not is_multiplayer_authority() or not emote_manager or idx < 0 or idx >= emote_manager.emotes.size():
		return

	var sender := multiplayer.get_remote_sender_id()
	receive_pair_request(_player_by_peer(sender if sender != 0 else multiplayer.get_unique_id()), idx)


## `asker` wants to play emote `idx` with us; shows the accept prompt.
func receive_pair_request(asker: PlayerController, idx: int):
	if asker:
		_pair_incoming = {"asker": asker, "idx": idx, "time": Time.get_ticks_msec() / 1000.0}


func _accept_pair():
	var req := _pair_incoming
	_pair_incoming = {}
	var asker := req.asker as PlayerController if is_instance_valid(req.asker) else null

	if not asker or not asker.visible or asker.global_position.distance_to(global_position) > PAIR_RANGE + 1.0:
		_toast("Too far away")
		return

	accept_pair_from(asker, req.idx)


## Walks into place in front of `asker`, plays our side of emote `idx` and starts
## theirs.
func accept_pair_from(asker: PlayerController, idx: int):
	var def: EmoteDefinition = emote_manager.emotes[idx]
	var partner_def := emote_manager.get_definition(def.partner_emote)
	if not partner_def:
		return

	if _seat:
		_stand_up()

	_end_slide(true)
	# Stand in front of the asker, facing her.
	var fwd := -asker.visual_model.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var spot := asker.global_position + fwd * def.partner_distance
	spot.y = global_position.y
	global_position = spot
	velocity = Vector3.ZERO
	_face_direction(-fwd)
	emote_manager.play(partner_def.id)

	if asker.is_npc or asker.is_multiplayer_authority() or is_npc:
		asker.start_pair_emote(idx, self) # same computer
	else:
		asker._pair_accepted.rpc_id(asker.get_multiplayer_authority(), idx, get_multiplayer_authority())


## Runs on the asker's own client once the other player accepted.
@rpc("any_peer", "call_local", "reliable")
func _pair_accepted(idx: int, partner_peer: int):
	if not is_multiplayer_authority():
		return
	start_pair_emote(idx, _player_by_peer(partner_peer))


## Our side of a paired emote, facing `partner`.
func start_pair_emote(idx: int, partner: PlayerController):
	if not emote_manager:
		return

	if partner:
		_face_direction(partner.global_position - global_position)

	velocity = Vector3.ZERO
	emote_manager.play(emote_manager.emotes[idx].id)


## Prompt line (sit / stand / accept), safe-zone banner and toasts.
func _update_prompts(delta: float):
	if not _prompt_ui:
		return

	var now := Time.get_ticks_msec() / 1000.0

	if not _pair_incoming.is_empty() and now - float(_pair_incoming.time) > PAIR_TIMEOUT:
		_pair_incoming = {}

	var text := ""

	if not _pair_incoming.is_empty():
		var def: EmoteDefinition = emote_manager.emotes[_pair_incoming.idx]
		var asker_name: String = _pair_incoming.asker.display_name() if is_instance_valid(_pair_incoming.asker) else "Someone"
		text = "%s wants a %s  —  [F] accept" % [asker_name, def.get_display_name().to_lower()]
	elif _seat:
		text = "[F] or move to stand up"
	elif _slide_time < 0.0 and Seat.find_near(self):
		text = "[F] Sit"

	_prompt_ui.text = text
	_zone_ui.text = "%s  —  no fighting here" % safe_zone.display_name if safe_zone else ""
	_toast_time = maxf(_toast_time - delta, 0.0)
	_toast_ui.modulate.a = clampf(_toast_time / 0.4, 0.0, 1.0)

# --- Slide ---------------------------------------------------------------------------


## Adds a "SlideBlend" on top of everything in the AnimationTree (once per tree).
func _setup_slide_animation():
	var root := animation_tree.tree_root as AnimationNodeBlendTree if animation_tree else null

	if not root or root.has_node(&"SlideBlend"):
		return

	var anim := AnimationNodeAnimation.new()
	anim.animation = &"Movement/slide"
	root.add_node(&"Slide", anim)
	root.add_node(&"SlideBlend", AnimationNodeBlend2.new())
	root.disconnect_node(&"output", 0)
	root.connect_node(&"SlideBlend", 0, &"FullBodyLayer")
	root.connect_node(&"SlideBlend", 1, &"Slide")
	root.connect_node(&"output", 0, &"SlideBlend")


func _try_start_slide(aiming: bool):
	if not Input.is_action_just_pressed("slide") or aiming or not is_on_floor() or _slide_cool > 0.0:
		return

	var horizontal := Vector3(velocity.x, 0.0, velocity.z)

	if horizontal.length() < walk_speed + 0.5:
		return # only out of a sprint

	_slide_time = 0.0
	_slide_dir = horizontal.normalized()

	if emote_manager and emote_manager.is_playing():
		emote_manager.force_reset()

	if _capsule:
		_capsule.height = slide_height
		_collision_shape.position.y = slide_height * 0.5


func _update_slide(delta: float):
	_slide_time += delta
	var t := clampf(_slide_time / slide_duration, 0.0, 1.0)
	var speed := lerpf(slide_speed, slide_end_speed, t * t * (3.0 - 2.0 * t))

	# A little steering toward the stick / keys.
	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_back")

	if input_dir != Vector2.ZERO and yaw_pivot:
		var cam_basis := yaw_pivot.global_transform.basis
		var want := (Vector3(cam_basis.x.x, 0, cam_basis.x.z) * input_dir.x + Vector3(cam_basis.z.x, 0, cam_basis.z.z) * input_dir.y).normalized()
		var ang := _slide_dir.signed_angle_to(want, Vector3.UP)
		_slide_dir = _slide_dir.rotated(Vector3.UP, clampf(ang, -slide_steer * delta, slide_steer * delta))

	velocity.x = _slide_dir.x * speed
	velocity.z = _slide_dir.z * speed
	last_target_rotation = atan2(_slide_dir.x, _slide_dir.z) + PI

	if velocity.y > 0.1 or not is_on_floor():
		_end_slide(false) # jumped out of it (keeps the speed)
	elif t >= 1.0:
		_end_slide(false)


## Back on her feet. Unless forced, waits (still low) while something is overhead.
func _end_slide(force: bool):
	if _slide_time < 0.0:
		return

	if not force and _overlaps_at(global_position, _stand_height):
		_slide_time = slide_duration * 0.95 # crawl on under it
		return

	_slide_time = -1.0
	_slide_cool = slide_cooldown

	if _capsule:
		_capsule.height = _stand_height
		_collision_shape.position.y = _stand_shape_y
