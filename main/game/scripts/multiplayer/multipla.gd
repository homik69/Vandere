extends Node2D

@onready var vbox_container = $Panel/VBoxContainer
@onready var ip_line = $Panel/VBoxContainer/IPLine
@onready var create_b = $Panel/VBoxContainer/CreateB
@onready var connect_b = $Panel/VBoxContainer/ConnectB
@onready var panel = $Panel

func _ready():
	create_b.pressed.connect(host_game)
	connect_b.pressed.connect(join_game)

func host_game():
	Global.is_hosting = true
	get_tree().change_scene_to_file("res://main/game/scenes/test/test.tscn")

func join_game():
	Global.is_hosting = false
	var ip = ip_line.text
	if not ip.is_empty():
		Global.target_ip = ip
	get_tree().change_scene_to_file("res://main/game/scenes/test/test.tscn")
