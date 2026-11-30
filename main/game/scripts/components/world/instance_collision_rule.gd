@tool
class_name InstanceCollisionRule
extends Resource
## How one Terrain3D instancer mesh gets collision (see TerrainInstanceCollision).

enum Mode {
	## Walk through it (bushes, flowers, pebbles).
	NONE,
	## Upright cylinder fitted around the base of the mesh: tree trunks.
	TRUNK,
	## Convex hull of the whole mesh: rocks, stumps, logs, lanterns.
	CONVEX,
	## The exact triangles, for shapes you can walk through or under (torii gates).
	TRIMESH,
}

## Mesh id in the Terrain3D assets (the number shown in the Terrain3D asset dock).
@export var mesh_id := 0
@export var mode := Mode.CONVEX
@export_group("Trunk")
## Cylinder height in mesh units, measured from the mesh's lowest point.
@export var trunk_height := 3.5
## Vertices up to this height above the lowest point are used to fit the radius.
@export var trunk_sample_height := 0.8
## Multiplier on the fitted radius (below 1 lets the player brush the bark).
@export var trunk_radius_scale := 0.9
