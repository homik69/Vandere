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

const HEART_COUNT = 70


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
		var sway = sin(time * heart_sway_speeds[i] + heart_sway_offsets[i]) * 1.2
		heart.position.x += sway

		if heart.position.y < -50:
			heart.position.y = view_size.y + 20
			heart.position.x = randf_range(20, view_size.x - 40)


func setup_theme_and_layout():
	var view_size = get_viewport_rect().size

	bg_color_rect = ColorRect.new()
	bg_color_rect.color = Color(0.12, 0.12, 0.14)
	bg_color_rect.size = view_size
	add_child(bg_color_rect)
	move_child(bg_color_rect, 0)

	for i in range(HEART_COUNT):
		var heart = Label.new()
		heart.text = "♥"
		var font_size = randi_range(20, 48)
		heart.add_theme_font_size_override("font_size", font_size)
		heart.modulate = Color(0.65, 0.55, 0.7, randf_range(0.05, 0.12))

		heart.position = Vector2(
			randf_range(20, view_size.x - 60),
			randf_range(20, view_size.y - 20)
		)

		add_child(heart)
		move_child(heart, 1)

		hearts.append(heart)
		heart_speeds.append(randf_range(25.0, 50.0))
		heart_sway_speeds.append(randf_range(1.0, 2.5))
		heart_sway_offsets.append(randf_range(0.0, PI * 2))

	title_label = Label.new()
	title_label.text = "Vandere"
	title_label.add_theme_font_size_override("font_size", 72)
	title_label.modulate = Color(0.75, 0.6, 0.8)
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.position = Vector2(0, view_size.y * 0.18)
	title_label.size = Vector2(view_size.x, 90)
	title_label.pivot_offset = Vector2(view_size.x * 0.5, 45)
	title_label.scale = Vector2.ZERO
	add_child(title_label)

	var sub_title = Label.new()
	sub_title.text = "— kutas —"
	sub_title.add_theme_font_size_override("font_size", 14)
	sub_title.modulate = Color(0.6, 0.6, 0.65)
	sub_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_title.position = Vector2(0, view_size.y * 0.18 + 85)
	sub_title.size = Vector2(view_size.x, 30)
	add_child(sub_title)

	panel.custom_minimum_size = Vector2(340, 220)
	panel.size = panel.custom_minimum_size
	panel.position = (view_size - panel.size) * 0.5 + Vector2(0, 60)
	panel.pivot_offset = panel.size * 0.5
	panel.scale = Vector2.ZERO

	var panel_style = StyleBoxFlat.new()
	panel_style.bg_color = Color(0.16, 0.16, 0.18, 0.95)
	panel_style.corner_radius_top_left = 4
	panel_style.corner_radius_top_right = 4
	panel_style.corner_radius_bottom_left = 4
	panel_style.corner_radius_bottom_right = 4
	panel_style.border_width_left = 1
	panel_style.border_width_top = 1
	panel_style.border_width_right = 1
	panel_style.border_width_bottom = 1
	panel_style.border_color = Color(0.5, 0.45, 0.55, 0.4)
	panel_style.shadow_color = Color(0, 0, 0, 0.1)
	panel_style.shadow_size = 8
	panel.add_theme_stylebox_override("panel", panel_style)

	vbox_container.anchors_preset = Control.PRESET_FULL_RECT
	vbox_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_KEEP_SIZE, 20)
	vbox_container.add_theme_constant_override("separation", 12)

	room_id_line.placeholder_text = "ENTER ROOM CODE"
	room_id_line.alignment = HORIZONTAL_ALIGNMENT_CENTER
	room_id_line.custom_minimum_size = Vector2(0, 40)

	var line_style = StyleBoxFlat.new()
	line_style.bg_color = Color(0.12, 0.12, 0.14, 0.9)
	line_style.border_width_bottom = 2
	line_style.border_color = Color(0.65, 0.55, 0.7)
	line_style.corner_radius_top_left = 2
	line_style.corner_radius_top_right = 2
	room_id_line.add_theme_stylebox_override("normal", line_style)
	room_id_line.add_theme_stylebox_override("focus", line_style)
	room_id_line.add_theme_color_override("font_color", Color.WHITE)
	room_id_line.add_theme_color_override("font_placeholder_color", Color(0.5, 0.5, 0.55))

	style_button(create_b, Color(0.55, 0.45, 0.6), "HOST MATCH")
	style_button(connect_b, Color(0.4, 0.45, 0.5), "JOIN MATCH")

	var tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(panel, "scale", Vector2.ONE, 0.5)
	tween.tween_property(title_label, "scale", Vector2.ONE, 0.5).set_delay(0.08)


func style_button(btn: Button, color: Color, text_label: String):
	btn.text = text_label
	btn.custom_minimum_size = Vector2(0, 44)

	var normal_style = StyleBoxFlat.new()
	normal_style.bg_color = color
	normal_style.corner_radius_top_left = 2
	normal_style.corner_radius_top_right = 2
	normal_style.corner_radius_bottom_left = 2
	normal_style.corner_radius_bottom_right = 2

	var hover_style = StyleBoxFlat.new()
	hover_style.bg_color = color.lightened(0.08)
	hover_style.corner_radius_top_left = 2
	hover_style.corner_radius_top_right = 2
	hover_style.corner_radius_bottom_left = 2
	hover_style.corner_radius_bottom_right = 2
	hover_style.shadow_color = Color(0, 0, 0, 0.05)
	hover_style.shadow_size = 2

	btn.add_theme_stylebox_override("normal", normal_style)
	btn.add_theme_stylebox_override("hover", hover_style)
	btn.add_theme_stylebox_override("pressed", normal_style)
	btn.add_theme_color_override("font_color", Color.WHITE)

	btn.pivot_offset = btn.size * 0.5
	btn.mouse_entered.connect(func():
		var tween = create_tween().set_parallel(true)
		tween.tween_property(btn, "scale", Vector2(1.02, 1.02), 0.12)
	)
	btn.mouse_exited.connect(func():
		var tween = create_tween().set_parallel(true)
		tween.tween_property(btn, "scale", Vector2(1.0, 1.0), 0.12)
	)


func host_game():
	Global.is_hosting = true
	Fade.fade_out()
	await Fade.fade_out().finished
	get_tree().change_scene_to_file("res://main/game/scenes/test/map.tscn")


func join_game():
	Global.is_hosting = false
	var room_id = room_id_line.text.strip_edges()

	if not room_id.is_empty():
		Global.target_room_id = room_id
		Fade.fade_out()
		await Fade.fade_out().finished
		get_tree().change_scene_to_file("res://main/game/scenes/test/map.tscn")
