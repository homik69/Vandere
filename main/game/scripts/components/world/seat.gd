class_name Seat
extends Node3D
## A place to sit. Buildings turn their "Seat_<kind>_*" markers (blender/buildings.py)
## into these; you can also drop one in a scene by hand. The node's origin is the
## middle of the seat surface and its -Z the direction the sitter faces.
##
## The player walks up, presses interact, and is lined up so the seat is under the
## hips; moving or jumping stands back up (see PlayerController).

enum Kind { CHAIR, FLOOR }

@export var kind: Kind = Kind.CHAIR
## How close (m) the player has to be to sit down.
@export var reach := 1.4

## Emote each kind plays, and how far below the seat surface the player's origin
## (the floor) goes for that pose.
const POSES := {
	Kind.CHAIR: [&"sit_chair", 0.45],
	Kind.FLOOR: [&"sit_seiza", 0.08],
}
## A seat counts as taken while another player is this close to it.
const TAKEN_RADIUS := 0.35


func _ready() -> void:
	add_to_group(&"seats")


func emote() -> StringName:
	return POSES[kind][0]


## Where the player's origin goes, and which way she faces (world yaw).
func sit_transform() -> Transform3D:
	var fwd := -global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	var origin := global_position - Vector3.UP * float(POSES[kind][1])
	return Transform3D(Basis(Vector3.UP, atan2(-fwd.x, -fwd.z)), origin)


func is_free(for_player: Node3D) -> bool:
	var spot := sit_transform().origin
	for p in get_tree().get_nodes_in_group(&"players"):
		if p != for_player and (p as Node3D).global_position.distance_to(spot) < TAKEN_RADIUS:
			return false
	return true


## Nearest free seat within reach of `player`, or null.
static func find_near(player: Node3D) -> Seat:
	var best: Seat = null
	var best_d := INF
	for s: Seat in player.get_tree().get_nodes_in_group(&"seats"):
		var d := s.global_position.distance_to(player.global_position + Vector3.UP * 0.5)
		if d < s.reach and d < best_d and s.is_free(player):
			best = s
			best_d = d
	return best
