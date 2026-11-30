@tool
class_name SafeZone
extends Node3D
## A box where nobody can be shot and nobody can shoot: hangout areas like the
## school inside and the shrine. Players inside can't aim, their heart rate calms
## down faster, and the HUD says so. Checked by position on every peer, so it
## needs no physics or syncing.

## Box size (local X, Y, Z), centred on this node.
@export var size := Vector3(10, 6, 10):
	set(v):
		size = v
		update_gizmos()
@export var display_name := "Safe zone"


func _ready() -> void:
	add_to_group(&"safe_zones")


func has_point(world_pos: Vector3) -> bool:
	var p := global_transform.affine_inverse() * world_pos
	var h := size * 0.5
	return absf(p.x) <= h.x and absf(p.y) <= h.y and absf(p.z) <= h.z


## The zone containing `world_pos`, or null.
static func at(tree: SceneTree, world_pos: Vector3) -> SafeZone:
	for z: SafeZone in tree.get_nodes_in_group(&"safe_zones"):
		if z.has_point(world_pos):
			return z
	return null
