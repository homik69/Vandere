extends Node3D

@export var player_scene: PackedScene
var peer: NodeTunnelPeer
const RELAY_HOST := "192.168.100.102"
const RELAY_PORT := 9998


func _ready():
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(remove_player)

	peer = NodeTunnelPeer.new()
	multiplayer.multiplayer_peer = peer
	peer.connect_to_relay(RELAY_HOST, RELAY_PORT)
	await peer.relay_connected

	if Global.is_hosting:
		print("Creating room...")
		peer.host()

		while multiplayer.get_unique_id() != 1:
			await get_tree().process_frame

		print("Room created successfully! Code: ", peer.online_id)
		add_player(multiplayer.get_unique_id())
		Fade.fade_in()

	else:
		if Global.target_room_id.is_empty():
			printerr("Error: target_room_id is empty!")
			return

		print("Joining room: ", Global.target_room_id)
		peer.join(Global.target_room_id)

		while multiplayer.get_unique_id() <= 1:
			await get_tree().process_frame

		print("Connected to host! Local Client ID: ", multiplayer.get_unique_id())
		Fade.fade_in()


func _on_peer_connected(id: int):
	if multiplayer.is_server():
		add_player(id)


func add_player(id: int):
	if id == 0: return
	if has_node(str(id)): return

	var player = player_scene.instantiate()
	player.name = str(id)

	print("Spawned ID: ", id, " | Local Client ID: ", multiplayer.get_unique_id())
	add_child(player, true)


func remove_player(id: int):
	if has_node(str(id)):
		get_node(str(id)).queue_free()
