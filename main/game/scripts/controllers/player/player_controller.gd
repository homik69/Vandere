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

@export_group("Camera")
@export var mouse_sensitivity := 0.25
@export var keyboard_cam_sensitivity := 120.0
@export var min_pitch := -50.0
@export var max_pitch := 50.0
@export var min_zoom := 1.5
@export var max_zoom := 5.0
@export var zoom_sensitivity := 0.25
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

@export_group("Nodes")
@export var yaw_pivot: Node3D
@export var pitch_pivot: Node3D
@export var visual_model: Node3D
@export var spring_arm: SpringArm3D
@export var camera: Camera3D
@export var weapon_barrel: Node3D
@export var animation_tree: AnimationTree

@export_group("Animations")
@export var anim_blend_speed := 8.0
@export var aim_blend_speed := 12.0

var emote_manager: EmoteManager
var last_target_rotation: float = 0.0
@export var current_blend_amount: float = 0.0
@export var current_aim_blend: float = 0.0
@export var current_air_blend: float = 0.0

@export var emote_blend_position: float = 0.0
@export var emote_layer_weight: float = 0.0

@export_group("IK Nodes")
@export var player_skeleton: Skeleton3D
@export var right_arm_bone_name: String = "RightArm"

@export_group("Heart Rate")
@export var heart_rate: float = 60.0
@export var max_heart_rate: float = 180.0
@export var frenzy_threshold: float = 150.0
@export var heart_rate_decay := 15.0

var target_zoom: float = 3.5
var fire_cooldown_timer: float = 0.0
var sprinting := false

var jump_count := 0
var is_spinning := false
var spin_time := 0.0

var jump_triggered := false
var double_jump_triggered := false

var keyboard_camera_active := false
var heart_phase: float = 0.0
var heart_rate_ui: Label
var stats_ui: Label
var health_ui: Label

@onready var crosshair: CanvasItem = get_node_or_null("Control/Crosshair") as CanvasItem


func _enter_tree():
	var peer_id = name.to_int()
	set_multiplayer_authority(peer_id)
	if has_node("MultiplayerSynchronizer"):
		$MultiplayerSynchronizer.set_multiplayer_authority(peer_id)


func _ready():
	if animation_tree:
		animation_tree.active = true

	if health_component:
		health_component.died.connect(_on_died)

	if not is_multiplayer_authority():
		if camera:
			camera.queue_free()

		if spring_arm:
			spring_arm.queue_free()

		var control_node = get_node_or_null("Control")
		if control_node:
			control_node.queue_free()

		return

	var terrain = get_tree().root.find_child("Terrain3D", true, false)
	if terrain and "storage" in terrain and terrain.storage:
		var storage = terrain.storage
		if storage.has_method("get_height"):
			var height = storage.get_height(global_position)
			if height > -9999:
				global_position.y = height + 2.5
	else:
		if global_position.y < 5.0:
			global_position.y = 50.0

	if camera:
		camera.make_current()

	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

	emote_manager = EmoteManager.new(self)
	add_child(emote_manager)

	if visual_model:
		last_target_rotation = visual_model.rotation.y

	if spring_arm:
		target_zoom = spring_arm.spring_length

	var control = get_node_or_null("Control")
	if control:
		heart_rate_ui = control.get_node_or_null("HeartRate") as Label
		if not heart_rate_ui:
			heart_rate_ui = Label.new()
			heart_rate_ui.name = "HeartRate"
			control.add_child(heart_rate_ui)
			
			heart_rate_ui.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_KEEP_SIZE, 30)
			heart_rate_ui.position += Vector2(20, -50)
			heart_rate_ui.add_theme_font_size_override("font_size", 24)
			heart_rate_ui.pivot_offset = Vector2(0, 12)

		stats_ui = control.get_node_or_null("Stats") as Label
		if not stats_ui:
			stats_ui = Label.new()
			stats_ui.name = "Stats"
			control.add_child(stats_ui)
			stats_ui.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT, Control.PRESET_MODE_KEEP_SIZE, 30)
			stats_ui.position += Vector2(20, 20)
			stats_ui.add_theme_font_size_override("font_size", 18)

		health_ui = control.get_node_or_null("Health") as Label
		if not health_ui:
			health_ui = Label.new()
			health_ui.name = "Health"
			control.add_child(health_ui)
			health_ui.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_KEEP_SIZE, 30)
			health_ui.position += Vector2(-180, -50)
			health_ui.add_theme_font_size_override("font_size", 24)


func _unhandled_input(event):
	if not is_multiplayer_authority():
		return

	if health_component and health_component.current_health <= 0:
		return

	if event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		if yaw_pivot:
			yaw_pivot.rotate_y(deg_to_rad(-event.relative.x * mouse_sensitivity))

		if pitch_pivot:
			pitch_pivot.rotate_x(deg_to_rad(-event.relative.y * mouse_sensitivity))
			pitch_pivot.rotation.x = clamp(pitch_pivot.rotation.x, deg_to_rad(min_pitch), deg_to_rad(max_pitch))

	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			target_zoom = clamp(target_zoom - zoom_sensitivity, min_zoom, max_zoom)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			target_zoom = clamp(target_zoom + zoom_sensitivity, min_zoom, max_zoom)

	if event.is_action_pressed("toggle_camera_mode"):
		keyboard_camera_active = not keyboard_camera_active

	if event.is_action_pressed("ui_cancel"):
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED)


func _physics_process(delta):
	if not is_multiplayer_authority():
		return

	if health_component and health_component.current_health <= 0:
		velocity = Vector3.ZERO
		move_and_slide()
		return

	handle_gravity(delta)
	handle_cooldowns(delta)

	var aiming := Input.is_action_pressed("aim")

	if aiming and emote_manager and emote_manager.current_emote != "none":
		emote_manager.force_reset()

	handle_jumping()
	handle_movement(aiming, delta)
	handle_keyboard_camera(delta)
	handle_camera_and_rotation(aiming, delta)
	handle_spin_mechanic(delta)

	var heart_rate_target = 60.0

	if sprinting:
		heart_rate_target += 60.0

	if aiming:
		heart_rate_target += 40.0

	var detection_radius = 15.0

	for node in get_parent().get_children():
		if node is PlayerController and node != self:
			var distance = global_position.distance_to(node.global_position)

			if distance < detection_radius:
				heart_rate_target += lerp(50.0, 0.0, distance / detection_radius)

	var rate_speed = 10.0 if heart_rate_target > heart_rate else heart_rate_decay
	heart_rate = move_toward(heart_rate, clamp(heart_rate_target, 60.0, max_heart_rate), rate_speed * delta)

	if crosshair:
		crosshair.visible = aiming

	move_and_slide()
	handle_animations(aiming, delta)


func _process(delta):
	if animation_tree:
		animation_tree.set("parameters/Movement/blend_position", current_blend_amount)
		animation_tree.set("parameters/AimFilter/blend_amount", current_aim_blend)
		animation_tree.set("parameters/AirBlend/blend_amount", current_air_blend)
		animation_tree.set("parameters/EmoteBlendSpace/blend_position", emote_blend_position)
		animation_tree.set("parameters/UpperBodyLayer/blend_amount", emote_layer_weight)

	if not is_multiplayer_authority():
		return

	var beats_per_second = heart_rate / 60.0
	heart_phase += beats_per_second * PI * 2 * delta
	if heart_phase > PI * 2:
		heart_phase -= PI * 2

	if crosshair and crosshair.visible:
		var scale_pulse = 1.0 + (sin(heart_phase) * 0.1)
		crosshair.scale = Vector2.ONE * scale_pulse
		
		if heart_rate >= frenzy_threshold:
			crosshair.modulate = Color(1.0, 0.4, 0.7)
		else:
			crosshair.modulate = Color.WHITE

	if heart_rate_ui:
		heart_rate_ui.text = "HEART RATE: %d BPM" % int(heart_rate)
		if heart_rate >= frenzy_threshold:
			heart_rate_ui.modulate = Color(1.0, 0.2, 0.5)
			var text_pulse = 1.0 + (sin(heart_phase) * 0.08)
			heart_rate_ui.scale = Vector2(text_pulse, text_pulse)
		else:
			heart_rate_ui.modulate = Color.WHITE
			heart_rate_ui.scale = Vector2.ONE

	if stats_ui:
		var fps = Engine.get_frames_per_second()
		var node_count = Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
		stats_ui.text = "FPS: %d | Nodes: %d" % [fps, node_count]

	if health_ui and health_component:
		health_ui.text = "HP: %d / %d" % [health_component.current_health, health_component.max_health]


func handle_gravity(delta: float):
	if not is_on_floor():
		velocity.y += get_gravity().y * delta
	else:
		jump_count = 0

		if is_spinning:
			is_spinning = false

			if visual_model:
				visual_model.rotation.y = last_target_rotation


func handle_cooldowns(delta: float):
	fire_cooldown_timer = maxf(fire_cooldown_timer - delta, 0.0)


func handle_jumping():
	if Input.is_action_just_pressed("jump"):
		if is_on_floor():
			velocity.y = jump_velocity
			jump_count = 1
			jump_triggered = true
		elif jump_count < 2:
			velocity.y = double_jump_velocity
			jump_count = 2
			is_spinning = true
			spin_time = 0.0
			double_jump_triggered = true


func handle_movement(aiming: bool, delta: float):
	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	sprinting = Input.is_action_pressed("sprint") and not aiming and input_dir != Vector2.ZERO
	var speed := sprint_speed if sprinting else walk_speed

	var direction := Vector3.ZERO

	if yaw_pivot:
		var forward := yaw_pivot.global_transform.basis.z
		var right := yaw_pivot.global_transform.basis.x
		forward.y = 0.0
		right.y = 0.0
		direction = (right * input_dir.x + forward * input_dir.y).normalized()

	var accel := acceleration if direction != Vector3.ZERO else deceleration
	var current_horizontal_velocity := Vector3(velocity.x, 0.0, velocity.z)
	var target_horizontal_velocity := direction * speed

	current_horizontal_velocity = current_horizontal_velocity.move_toward(target_horizontal_velocity, accel * delta)
	velocity.x = current_horizontal_velocity.x
	velocity.z = current_horizontal_velocity.z

	if direction != Vector3.ZERO and not aiming and not is_spinning:
		last_target_rotation = atan2(direction.x, direction.z) + PI


func handle_keyboard_camera(delta: float):
	if not keyboard_camera_active:
		return

	var look_input := Vector2.ZERO

	if Input.is_action_pressed("cam_left"): look_input.x -= 1.0
	if Input.is_action_pressed("cam_right"): look_input.x += 1.0
	if Input.is_action_pressed("cam_up"): look_input.y -= 1.0
	if Input.is_action_pressed("cam_down"): look_input.y += 1.0

	if look_input != Vector2.ZERO:
		if yaw_pivot:
			yaw_pivot.rotate_y(deg_to_rad(-look_input.x * keyboard_cam_sensitivity * delta))

		if pitch_pivot:
			pitch_pivot.rotate_x(deg_to_rad(-look_input.y * keyboard_cam_sensitivity * delta))
			pitch_pivot.rotation.x = clamp(pitch_pivot.rotation.x, deg_to_rad(min_pitch), deg_to_rad(max_pitch))


func handle_camera_and_rotation(aiming: bool, delta: float):
	var target_pitch := 0.0

	if aiming:
		var target_3d = get_aim_target_3d()
		update_hand_aiming(target_3d)
		
		if yaw_pivot:
			last_target_rotation = yaw_pivot.rotation.y

		if pitch_pivot:
			target_pitch = pitch_pivot.rotation.x

		var active_cooldown = shoot_cooldown
		if heart_rate >= frenzy_threshold:
			active_cooldown = shoot_cooldown * 0.6

		if Input.is_action_pressed("shoot") and fire_cooldown_timer <= 0.0:
			fire_weapon()
			fire_cooldown_timer = active_cooldown

	if visual_model and not is_spinning:
		visual_model.rotation.y = lerp_angle(visual_model.rotation.y, last_target_rotation, rotation_speed * delta)

	if spring_arm:
		var actual_target_zoom := aim_zoom if aiming else target_zoom
		var actual_target_offset := aim_offset_x if aiming else 0.0
		spring_arm.spring_length = lerp(spring_arm.spring_length, actual_target_zoom, camera_lerp_speed * delta)
		spring_arm.position.x = lerp(spring_arm.position.x, actual_target_offset, camera_lerp_speed * delta)


func handle_spin_mechanic(delta: float):
	if not is_spinning:
		return

	spin_time += delta
	var progress = clamp(spin_time / spin_duration, 0.0, 1.0)

	if visual_model:
		visual_model.rotation.y = last_target_rotation - (progress * TAU)

	if progress >= 1.0:
		is_spinning = false

		if visual_model:
			visual_model.rotation.y = last_target_rotation


func get_aim_target_3d() -> Vector3:
	if not camera:
		return global_position + global_transform.basis.z * -max_shoot_distance

	var space_state := get_world_3d().direct_space_state
	var screen_center := get_viewport().get_visible_rect().size * 0.5
	var ray_origin := camera.project_ray_origin(screen_center)
	var ray_end := ray_origin + camera.project_ray_normal(screen_center) * max_shoot_distance

	var query := PhysicsRayQueryParameters3D.create(ray_origin, ray_end)
	query.exclude = [get_rid()]

	var result := space_state.intersect_ray(query)
	if not result.is_empty():
		return result["position"]
	return ray_end


func fire_weapon():
	if not camera or not weapon_barrel:
		return

	fire_cooldown_timer = shoot_cooldown

	var space_state := get_world_3d().direct_space_state
	var screen_center := get_viewport().get_visible_rect().size * 0.5
	var ray_origin := camera.project_ray_origin(screen_center)
	var ray_end := ray_origin + camera.project_ray_normal(screen_center) * max_shoot_distance

	var query := PhysicsRayQueryParameters3D.create(ray_origin, ray_end)
	query.exclude = [get_rid()]

	var result := space_state.intersect_ray(query)
	var target_3d_point := ray_end
	var hit_node_path := NodePath()
	var hit_normal := Vector3.UP

	if not result.is_empty():
		target_3d_point = result["position"]
		hit_normal = result["normal"]
		var hit_object = result["collider"]

		if hit_object is Node:
			hit_node_path = hit_object.get_path()

	server_register_shot.rpc(target_3d_point, hit_node_path, hit_normal)


@rpc("any_peer", "call_local", "reliable")
func server_register_shot(target_point: Vector3, hit_path: NodePath, hit_normal: Vector3):
	if not multiplayer.is_server():
		return

	var sender_id = multiplayer.get_remote_sender_id()

	if sender_id == 0:
		sender_id = multiplayer.get_unique_id()

	if sender_id != get_multiplayer_authority():
		return

	if weapon_barrel and weapon_barrel.global_position.distance_to(target_point) > max_shoot_distance + 5.0:
		return

	if weapon_mode == WeaponMode.HITSCAN and not hit_path.is_empty():
		var hit_node = get_node_or_null(hit_path)

		if hit_node and hit_node.has_method("take_damage"):
			hit_node.take_damage(weapon_damage)

	multicast_shoot_effects.rpc(target_point, hit_path, hit_normal)


func take_damage(amount: int):
	if not multiplayer.is_server():
		return

	if health_component:
		health_component.damage(amount)


@rpc("any_peer", "call_local", "unreliable")
func multicast_shoot_effects(target_point: Vector3, hit_path: NodePath, hit_normal: Vector3):
	if weapon_mode == WeaponMode.HITSCAN:
		if not hit_path.is_empty():
			spawn_impact_visual(target_point, hit_normal)
	elif weapon_mode == WeaponMode.PROJECTILE and bullet_scene:
		var bullet_instance := bullet_scene.instantiate()
		var spawn_parent := get_tree().current_scene if get_tree().current_scene else get_tree().root
		spawn_parent.add_child(bullet_instance)

		var bullet_node := bullet_instance as Node3D

		if bullet_node:
			bullet_node.global_position = weapon_barrel.global_position
			bullet_node.look_at(target_point, Vector3.UP)
			if bullet_node.has_method("set_shooter"):
				bullet_node.set_shooter(self)


func spawn_impact_visual(hit_position: Vector3, hit_normal: Vector3):
	if not blood_scene:
		return

	var blood_instance := blood_scene.instantiate()
	var spawn_parent := get_tree().current_scene if get_tree().current_scene else get_tree().root
	spawn_parent.add_child(blood_instance)

	var blood_node := blood_instance as Node3D

	if blood_node:
		blood_node.global_position = hit_position

		if hit_normal.cross(Vector3.UP).length() > 0.001:
			blood_node.look_at(hit_position + hit_normal, Vector3.UP)


func handle_animations(is_aiming: bool, delta: float):
	if not animation_tree:
		return

	var horizontal_speed := Vector3(velocity.x, 0.0, velocity.z).length()
	var target_blend := 0.0

	if horizontal_speed > 0.1:
		target_blend = 1.0 if sprinting else 0.5

	current_blend_amount = move_toward(current_blend_amount, target_blend, anim_blend_speed * delta)
	var target_aim := 1.0 if is_aiming else 0.0
	current_aim_blend = move_toward(current_aim_blend, target_aim, aim_blend_speed * delta)
	var target_air := 0.0 if is_on_floor() else 1.0
	current_air_blend = move_toward(current_air_blend, target_air, anim_blend_speed * delta)


func update_hand_aiming(target_point: Vector3):
	if not player_skeleton or right_arm_bone_name.is_empty():
		return

	var bone_idx = player_skeleton.find_bone(right_arm_bone_name)

	if bone_idx == -1:
		return

	var bone_global_pose = player_skeleton.get_bone_global_pose(bone_idx)
	var bone_global_pos = player_skeleton.global_transform * bone_global_pose.origin
	var direction = (target_point - bone_global_pos).normalized()

	var local_direction = player_skeleton.global_transform.basis.inverse() * direction
	var target_transform = Transform3D().looking_at(local_direction, Vector3.UP)

	var current_pose = player_skeleton.get_bone_pose(bone_idx)
	var target_rotation = target_transform.basis.get_rotation_quaternion()

	player_skeleton.set_bone_pose_rotation(bone_idx, current_pose.basis.get_rotation_quaternion().slerp(target_rotation, 0.2))


func _on_died():
	multicast_death_client.rpc()
	if is_multiplayer_authority():
		server_respawn.rpc_id(1)


@rpc("call_local", "reliable")
func multicast_death_client():
	visible = false


@rpc("any_peer", "call_local", "reliable")
func server_respawn():
	if not multiplayer.is_server():
		return
	
	var spawn_pos = Vector3(0, 50, 0)
	var terrain = get_tree().root.find_child("Terrain3D", true, false)
	if terrain and "storage" in terrain and terrain.storage:
		var storage = terrain.storage
		if storage.has_method("get_height"):
			var height = storage.get_height(spawn_pos)
			if height > -9999:
				spawn_pos.y = height + 2.5
	
	global_position = spawn_pos
	velocity = Vector3.ZERO
	
	if health_component:
		health_component.current_health = health_component.max_health
		health_component.health_changed.emit(health_component.current_health, health_component.max_health)
	
	multicast_respawn_client.rpc()


@rpc("call_local", "reliable")
func multicast_respawn_client():
	visible = true
