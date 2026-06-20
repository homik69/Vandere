extends Node2D

@onready var vbox_container = $Panel/VBoxContainer
@onready var room_id_line = $Panel/VBoxContainer/IPLine
@onready var create_b = $Panel/VBoxContainer/CreateB
@onready var connect_b = $Panel/VBoxContainer/ConnectB
@onready var panel = $Panel

var title_label: Label
var bg_color_rect: ColorRect
var hearts: Array[Label] = []
var heart_speeds: Array[float] = []
var heart_sway_speeds: Array[float] = []
var heart_sway_offsets: Array[float] = []

const HEART_COUNT = 15


func _ready():
	create_b.pressed.connect(host_game)
	connect_b.pressed.connect(join_game)
	setup_theme_and_layout()


func _process(delta):
	var view_size = get_viewport_rect().size
	var time = Time.get_ticks_msec() * 0.001
	
	for i in range(hearts.size()):
		var heart = hearts[i]
		heart.position.y -= heart_speeds[i] * delta
		var sway = sin(time * heart_sway_speeds[i] + heart_sway_offsets[i]) * 1.5
		heart.position.x += sway
		
		if heart.position.y < -50:
			heart.position.y = view_size.y + 20
			heart.position.x = randf_range(20, view_size.x - 40)


func setup_theme_and_layout():
	var view_size = get_viewport_rect().size

	bg_color_rect = ColorRect.new()
	bg_color_rect.color = Color(0.12, 0.16, 0.14)
	bg_color_rect.size = view_size
	add_child(bg_color_rect)
	move_child(bg_color_rect, 0)

	var chalkboard_border = ReferenceRect.new()
	chalkboard_border.border_color = Color(0.8, 0.8, 0.8, 0.15)
	chalkboard_border.border_width = 4.0
	chalkboard_border.size = view_size - Vector2(40, 40)
	chalkboard_border.position = Vector2(20, 20)
	add_child(chalkboard_border)
	move_child(chalkboard_border, 1)

	for i in range(HEART_COUNT):
		var heart = Label.new()
		heart.text = "♥"
		var font_size = randi_range(24, 64)
		heart.add_theme_font_size_override("font_size", font_size)
		heart.modulate = Color(1.0, 0.4, 0.6, randf_range(0.08, 0.2))
		
		heart.position = Vector2(
			randf_range(20, view_size.x - 60),
			randf_range(20, view_size.y - 20)
		)
		
		add_child(heart)
		move_child(heart, 2)
		
		hearts.append(heart)
		heart_speeds.append(randf_range(30.0, 70.0))
		heart_sway_speeds.append(randf_range(1.5, 3.0))
		heart_sway_offsets.append(randf_range(0.0, PI * 2))

	title_label = Label.new()
	title_label.text = "Vandere"
	title_label.add_theme_font_size_override("font_size", 72)
	title_label.modulate = Color(1.0, 0.4, 0.6)
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.position = Vector2(0, view_size.y * 0.15)
	title_label.size = Vector2(view_size.x, 90)
	add_child(title_label)

	var sub_title = Label.new()
	sub_title.text = "— CLASSROOM SHOWDOWN —"
	sub_title.add_theme_font_size_override("font_size", 16)
	sub_title.modulate = Color(0.7, 0.75, 0.72)
	sub_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_title.position = Vector2(0, view_size.y * 0.15 + 85)
	sub_title.size = Vector2(view_size.x, 30)
	add_child(sub_title)

	panel.custom_minimum_size = Vector2(360, 240)
	panel.size = panel.custom_minimum_size
	panel.position = (view_size - panel.size) * 0.5 + Vector2(0, 50)

	var panel_style = StyleBoxFlat.new()
	panel_style.bg_color = Color(0.15, 0.2, 0.18, 0.95)
	panel_style.corner_radius_top_left = 6
	panel_style.corner_radius_top_right = 6
	panel_style.corner_radius_bottom_left = 6
	panel_style.corner_radius_bottom_right = 6
	panel_style.border_width_left = 2
	panel_style.border_width_top = 2
	panel_style.border_width_right = 2
	panel_style.border_width_bottom = 2
	panel_style.border_color = Color(0.8, 0.8, 0.8, 0.3)
	panel_style.shadow_color = Color(0, 0, 0, 0.15)
	panel_style.shadow_size = 12
	panel.add_theme_stylebox_override("panel", panel_style)

	vbox_container.anchors_preset = Control.PRESET_FULL_RECT
	vbox_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_KEEP_SIZE, 24)
	vbox_container.add_theme_constant_override("separation", 15)

	room_id_line.placeholder_text = "ENTER ROOM CODE"
	room_id_line.alignment = HORIZONTAL_ALIGNMENT_CENTER
	room_id_line.custom_minimum_size = Vector2(0, 45)
	
	var line_style = StyleBoxFlat.new()
	line_style.bg_color = Color(0.1, 0.14, 0.12, 0.9)
	line_style.border_width_bottom = 2
	line_style.border_color = Color(1.0, 0.4, 0.6)
	line_style.corner_radius_top_left = 4
	line_style.corner_radius_top_right = 4
	room_id_line.add_theme_stylebox_override("normal", line_style)
	room_id_line.add_theme_stylebox_override("focus", line_style)
	room_id_line.add_theme_color_override("font_color", Color.WHITE)
	room_id_line.add_theme_color_override("font_placeholder_color", Color(0.5, 0.6, 0.55))

	style_button(create_b, Color(0.8, 0.3, 0.45), "HOST MATCH")
	style_button(connect_b, Color(0.25, 0.5, 0.45), "JOIN MATCH")


func style_button(btn: Button, color: Color, text_label: String):
	btn.text = text_label
	btn.custom_minimum_size = Vector2(0, 48)

	var normal_style = StyleBoxFlat.new()
	normal_style.bg_color = color
	normal_style.corner_radius_top_left = 4
	normal_style.corner_radius_top_right = 4
	normal_style.corner_radius_bottom_left = 4
	normal_style.corner_radius_bottom_right = 4
	
	var hover_style = StyleBoxFlat.new()
	hover_style.bg_color = color.lightened(0.1)
	hover_style.corner_radius_top_left = 4
	hover_style.corner_radius_top_right = 4
	hover_style.corner_radius_bottom_left = 4
	hover_style.corner_radius_bottom_right = 4
	hover_style.shadow_color = Color(0, 0, 0, 0.08)
	hover_style.shadow_size = 4

	btn.add_theme_stylebox_override("normal", normal_style)
	btn.add_theme_stylebox_override("hover", hover_style)
	btn.add_theme_stylebox_override("pressed", normal_style)
	btn.add_theme_color_override("font_color", Color.WHITE)

	btn.pivot_offset = btn.size * 0.5
	btn.mouse_entered.connect(func():
		var tween = create_tween().set_parallel(true)
		tween.tween_property(btn, "scale", Vector2(1.02, 1.02), 0.15)
	)
	btn.mouse_exited.connect(func():
		var tween = create_tween().set_parallel(true)
		tween.tween_property(btn, "scale", Vector2(1.0, 1.0), 0.15)
	)


func host_game():
	Global.is_hosting = true
	Fade.fade_out()
	await Fade.fade_out().finished
	get_tree().change_scene_to_file("res://main/game/scenes/test/test.tscn")


func join_game():
	Global.is_hosting = false
	var room_id = room_id_line.text.strip_edges()

	if not room_id.is_empty():
		Global.target_room_id = room_id
		Fade.fade_out()
		await Fade.fade_out().finished
		get_tree().change_scene_to_file("res://main/game/scenes/test/test.tscn")
