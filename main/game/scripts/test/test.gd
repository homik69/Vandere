extends Node3D

@export var player_scene: PackedScene
var peer: NodeTunnelPeer
const RELAY_HOST := "192.168.100.102"
const RELAY_PORT := 9998

var terrain: Node = null


func _ready():
	terrain = find_child("Terrain3D", true, false)
	if not terrain:
		for child in get_children():
			if child.get_class() == "Terrain3D":
				terrain = child
				break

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

	if not player_scene:
		player_scene = load("res://main/game/scenes/player/player.tscn")

	var player = player_scene.instantiate()
	player.name = str(id)

	var spawn_pos = Vector3(0, 50, 0)
	if terrain and "storage" in terrain and terrain.storage:
		var storage = terrain.storage
		if storage.has_method("get_height"):
			var height = storage.get_height(spawn_pos)
			if height > -9999:
				spawn_pos.y = height + 2.5

	print("Spawned ID: ", id, " | Local Client ID: ", multiplayer.get_unique_id())
	add_child(player, true)
	player.global_position = spawn_pos

	if id == multiplayer.get_unique_id():
		_setup_terrain_camera(player)


func remove_player(id: int):
	if has_node(str(id)):
		get_node(str(id)).queue_free()


func _setup_terrain_camera(local_player: Node3D) -> void:
	await get_tree().process_frame

	var local_camera: Camera3D = null
	if "camera" in local_player and local_player.camera:
		local_camera = local_player.camera
	else:
		local_camera = local_player.find_child("Camera3D", true, false) as Camera3D

	if local_camera and terrain:
		local_camera.current = true
		terrain.set_camera(local_camera)
		if terrain.has_method("set_physics_process"):
			terrain.set_physics_process(true)
		print("Terrain3D camera assigned successfully.")
	else:
		if not terrain:
			printerr("Terrain3D Node not found in scene.")
		if not local_camera:
			printerr("Camera3D not found on player.")
