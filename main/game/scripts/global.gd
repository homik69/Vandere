extends Node

var is_hosting: bool = false
var target_room_id: String = ""
## When true, the game runs locally without connecting to the relay server.
var is_offline: bool = false

## Shared by everyone in the same room (the room code; random when offline).
## Player outfits are derived from it, so every peer picks the same outfits
## without sending anything.
var session_seed: String = ""

const SPAWN_SPREAD := 6.0
const SPAWN_HEIGHT_FALLBACK := 50.0


## Finds the Terrain3D node under [param root] (by name, then by class).
func find_terrain(root: Node) -> Node:
	var terrain := root.find_child("Terrain3D", true, false)
	if terrain:
		return terrain
	for child in root.get_children():
		if child.get_class() == "Terrain3D":
			return child
	return null


## Where a new player appears: a random "spawn_points" marker in the map (spread
## out a little so players don't stack), or the map centre if there are none,
## standing on the terrain.
func get_spawn_position() -> Vector3:
	var scene_root := get_tree().current_scene if get_tree().current_scene else get_tree().root
	var markers := get_tree().get_nodes_in_group("spawn_points")
	var pos := Vector3(randf_range(-SPAWN_SPREAD, SPAWN_SPREAD), SPAWN_HEIGHT_FALLBACK, randf_range(-SPAWN_SPREAD, SPAWN_SPREAD))
	if not markers.is_empty():
		var m: Node3D = markers[randi() % markers.size()]
		var spread: float = m.get_meta("spread", 1.5)
		pos = m.global_position + Vector3(randf_range(-spread, spread), 0, randf_range(-spread, spread))
		pos.y = m.global_position.y + 1.0
	var terrain := find_terrain(scene_root)

	# Terrain3D 1.x exposes heights through `data` (it was `storage` in 0.9).
	var data = terrain.get("data") if terrain else null
	if data and data.has_method("get_height"):
		var height: float = data.get_height(pos)
		if not is_nan(height) and height > -9999.0:
			pos.y = height + 1.0
	return pos


## Facing (Y rotation) of the spawn marker nearest to `pos`, so players start
## looking where the map wants them to (e.g. at the school gate).
func get_spawn_yaw(pos: Vector3) -> float:
	var best: Node3D = null
	for m in get_tree().get_nodes_in_group("spawn_points"):
		if not best or (m as Node3D).global_position.distance_to(pos) < best.global_position.distance_to(pos):
			best = m
	return best.global_rotation.y if best else 0.0


## Outfit seed for a player node (named after its peer id).
func outfit_seed_for(player_name: String) -> int:
	if session_seed.is_empty():
		session_seed = str(randi())
	# md5 rather than String.hash(): similar names (peer 1000 / 1001) would give
	# neighbouring seeds with hash().
	return ("%s:%s" % [session_seed, player_name]).md5_text().substr(0, 15).hex_to_int()
