extends Node2D

@onready var vbox_container = $Panel/VBoxContainer
@onready var room_id_line = $Panel/VBoxContainer/IPLine
@onready var create_b = $Panel/VBoxContainer/CreateB
@onready var connect_b = $Panel/VBoxContainer/ConnectB
@onready var panel = $Panel


func _ready():
	create_b.pressed.connect(host_game)
	connect_b.pressed.connect(join_game)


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
