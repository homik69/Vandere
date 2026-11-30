extends Node3D

const RELAY_HOST := "192.168.100.102"
const RELAY_PORT := 9998

@export var player_scene: PackedScene = preload("res://main/game/scenes/player/player.tscn")
## Puts a TestNPC near the spawn to try emotes / shooting on your own.
@export var spawn_test_npc := true

var peer: NodeTunnelPeer
var terrain: Node


func _ready():
	terrain = Global.find_terrain(self)
	if spawn_test_npc:
		_spawn_test_npc.call_deferred()

	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)

	# Clients get their own player through the spawner, not add_player().
	var spawner := get_node_or_null("MultiplayerSpawner") as MultiplayerSpawner
	if spawner:
		spawner.spawned.connect(func(node: Node):
			if node.name == str(multiplayer.get_unique_id()):
				_setup_terrain_camera(node)
		)

	# Offline: no relay. Also used when the map is run directly from the editor (F6)
	# without going through the menu.
	if Global.is_offline or (not Global.is_hosting and Global.target_room_id.is_empty()):
		print("Starting offline (no server).")
		Global.session_seed = str(randi())
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
		add_player(multiplayer.get_unique_id())
		await get_tree().process_frame # can't add the fader while the scene is still setting up
		Fade.fade_in()
		return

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
		Global.session_seed = str(peer.online_id)
		add_player(1)
	else:
		print("Joining room: ", Global.target_room_id)
		Global.session_seed = Global.target_room_id
		peer.join(Global.target_room_id)
		while multiplayer.get_unique_id() <= 1:
			await get_tree().process_frame
		print("Connected to host! Local Client ID: ", multiplayer.get_unique_id())

	Fade.fade_in()


func _on_peer_connected(id: int):
	if multiplayer.is_server():
		add_player(id)


func _on_peer_disconnected(id: int):
	# The spawner removes the node on clients when the server frees it.
	if multiplayer.is_server() and has_node(str(id)):
		get_node(str(id)).queue_free()


func add_player(id: int):
	if id == 0 or has_node(str(id)):
		return

	var player := player_scene.instantiate()
	player.name = str(id)
	add_child(player, true)
	player.global_position = Global.get_spawn_position()
	if player.has_method("face_yaw"):
		player.face_yaw(Global.get_spawn_yaw(player.global_position))
	print("Spawned ID: ", id, " at ", player.global_position)

	if id == multiplayer.get_unique_id():
		_setup_terrain_camera(player)


func _setup_terrain_camera(local_player: Node) -> void:
	await get_tree().process_frame
	var cam := local_player.get("camera") as Camera3D
	if not cam:
		cam = local_player.find_child("Camera3D", true, false) as Camera3D

	if cam and terrain:
		cam.current = true
		terrain.set_camera(cam)
		print("Terrain3D camera assigned successfully.")
	else:
		printerr("Terrain camera setup failed (terrain: %s, camera: %s)" % [terrain, cam])


## Local to this computer, under its own node so the MultiplayerSpawner (which
## watches this node's children for player scenes) leaves it alone.
func _spawn_test_npc():
	var holder := Node3D.new()
	holder.name = "NPCs"
	add_child(holder)
	var pos := Global.get_spawn_position()
	var markers := get_tree().get_nodes_in_group("spawn_points")
	if not markers.is_empty():
		var m: Node3D = markers[0]
		pos = m.global_position - m.global_basis.z * 4.0 + m.global_basis.x * 2.0
		var data = terrain.get("data") if terrain else null
		if data and data.has_method("get_height"):
			var h: float = data.get_height(pos)
			if not is_nan(h) and h > -9999.0:
				pos.y = h
	TestNPC.spawn(holder, pos)
