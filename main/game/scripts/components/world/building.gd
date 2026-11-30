@tool
class_name Building
extends Node3D
## A walk-in building (see blender/buildings.py). Put one in the map's "Buildings"
## node and move it where you like; tools/setup_environment.gd then reads these
## nodes to level the terrain under them (flat_size), paint the ground there so
## no grass grows through the floor, and keep trees and props out.
##
## At runtime it turns the model's "Light_*" markers into lights and its
## "Seat_<kind>_*" markers into Seat nodes, and puts the generated collision on the
## same layers as the terrain.

## Size (local X, Z) of the levelled ground, including the yard in front.
@export var flat_size := Vector2(20, 20)
## Local XZ centre of the levelled area (the entrance faces local +Z).
@export var flat_offset := Vector2.ZERO
## Distance over which the levelled ground blends back into the terrain.
@export var flat_margin := 6.0
## How far below the node origin the terrain is put (floors sit at the origin).
@export var ground_depth := 0.03
## Extra space kept free of trees and props around the levelled area.
@export var clear_margin := 2.0

@export_group("Interior lights")
@export var lights_enabled := true
@export var light_color := Color(1.0, 0.95, 0.86)
@export var light_energy := 1.4
@export var light_range := 7.5
@export var light_shadows := false

@export_group("Collision")
@export_flags_3d_physics var collision_layer := 15
@export_flags_3d_physics var collision_mask := 9


func _ready():
	if lights_enabled:
		_add_lights()
	if not Engine.is_editor_hint():
		_add_seats()
		for body in find_children("*", "StaticBody3D", true, false):
			body.collision_layer = collision_layer
			body.collision_mask = collision_mask


func _add_lights():
	for marker in find_children("Light_*", "Node3D", true, false):
		if marker is Light3D or marker.get_child_count() > 0:
			continue
		var light := OmniLight3D.new()
		light.light_color = light_color
		light.light_energy = light_energy
		light.omni_range = light_range
		light.omni_attenuation = 1.2
		light.shadow_enabled = light_shadows
		marker.add_child(light)


func _add_seats():
	for marker in find_children("Seat_*", "Node3D", true, false):
		if marker is Seat or marker.get_child_count() > 0:
			continue
		var seat := Seat.new()
		seat.kind = Seat.Kind.FLOOR if String(marker.name).begins_with("Seat_floor") else Seat.Kind.CHAIR
		marker.add_child(seat)


## The levelled rectangle's corners in world space (used by the setup tool).
func get_flat_rect_world() -> PackedVector3Array:
	var h := flat_size * 0.5
	var pts := PackedVector3Array()
	for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var l := flat_offset + h * c
		pts.append(global_transform * Vector3(l.x, 0, l.y))
	return pts
