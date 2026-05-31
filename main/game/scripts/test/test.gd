extends Node3D

@export var player_scene: PackedScene

func _ready():
	multiplayer.peer_connected.connect(add_player)
	multiplayer.peer_disconnected.connect(remove_player)
	
	var peer = ENetMultiplayerPeer.new()
	if Global.is_hosting:
		var error = peer.create_server(Global.PORT)
		if error == OK:
			multiplayer.multiplayer_peer = peer
			add_player(1)
	else:
		var error = peer.create_client(Global.target_ip, Global.PORT)
		if error == OK:
			multiplayer.multiplayer_peer = peer

func add_player(id: int):
	if not multiplayer.is_server():
		return
	if has_node(str(id)):
		return
		
	var player = player_scene.instantiate()
	player.name = str(id)
	add_child(player)

func remove_player(id: int):
	if has_node(str(id)):
		get_node(str(id)).queue_free()
