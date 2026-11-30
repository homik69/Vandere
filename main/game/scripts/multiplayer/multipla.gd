extends Control

const GAME_SCENE := "res://main/game/scenes/test/map.tscn"

@onready var main_buttons: VBoxContainer = $Margin/Column/MainButtons
@onready var offline_b: Button = $Margin/Column/MainButtons/OfflineB
@onready var host_b: Button = $Margin/Column/MainButtons/HostB
@onready var join_b: Button = $Margin/Column/MainButtons/JoinB
@onready var quit_b: Button = $Margin/Column/MainButtons/QuitB
@onready var join_panel: VBoxContainer = $Margin/Column/JoinPanel
@onready var code_line: LineEdit = $Margin/Column/JoinPanel/CodeLine
@onready var connect_b: Button = $Margin/Column/JoinPanel/ConnectB
@onready var back_b: Button = $Margin/Column/JoinPanel/BackB
@onready var status: Label = $Margin/Column/Status

var _starting := false


func _ready() -> void:
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	offline_b.pressed.connect(play_offline)
	host_b.pressed.connect(host_game)
	join_b.pressed.connect(_show_join)
	quit_b.pressed.connect(get_tree().quit)
	connect_b.pressed.connect(join_game)
	back_b.pressed.connect(_show_main)
	code_line.text_submitted.connect(func(_t): join_game())

	_show_main()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and join_panel.visible:
		_show_main()


func _show_main() -> void:
	join_panel.visible = false
	main_buttons.visible = true
	status.text = ""
	offline_b.grab_focus()


func _show_join() -> void:
	main_buttons.visible = false
	join_panel.visible = true
	status.text = ""
	code_line.grab_focus()


func play_offline() -> void:
	Global.is_offline = true
	Global.is_hosting = true
	Global.target_room_id = ""
	_start()


func host_game() -> void:
	Global.is_offline = false
	Global.is_hosting = true
	Global.target_room_id = ""
	_start()


func join_game() -> void:
	var room_id := code_line.text.strip_edges()
	if room_id.is_empty():
		status.text = "Enter a room code."
		code_line.grab_focus()
		return

	Global.is_offline = false
	Global.is_hosting = false
	Global.target_room_id = room_id
	_start()


func _start() -> void:
	if _starting:
		return
	_starting = true
	await Fade.fade_out(0.4).finished
	get_tree().change_scene_to_file(GAME_SCENE)
