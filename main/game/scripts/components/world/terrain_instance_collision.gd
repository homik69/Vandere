class_name TerrainInstanceCollision
extends Node
## Gives Terrain3D instancer meshes (trees, rocks, ...) collision. Terrain3D 1.0
## only draws them, so this reads every region's instance transforms and adds
## matching shapes to one static physics body per region.
##
## Runs on every peer at startup; the data comes from the terrain files, so all
## peers end up with the same colliders. Uses the terrain's collision layer/mask.

@export var terrain: Terrain3D
## One rule per mesh that should be solid. Meshes without a rule stay walk-through.
@export var rules: Array[InstanceCollisionRule] = []
## Instance scales are rounded to this step so shapes can be shared.
@export var scale_step := 0.05
@export var debug_print := false

var _bodies: Array[RID] = []
var _shapes := {} # "<mesh_id>:<scale>" -> Shape3D (kept referenced so the RIDs stay valid)
var _base := {} # mesh_id -> {"mode", "points" or "radius"/"bottom"/"height"}


func _ready():
	if Engine.is_editor_hint():
		return
	if not terrain:
		terrain = get_parent() as Terrain3D
	if not terrain or not terrain.data or not terrain.assets:
		push_warning("TerrainInstanceCollision: no terrain with data and assets.")
		return
	_fit_shapes()
	if _base.is_empty():
		return
	# Wait a frame so the terrain has loaded its regions.
	await get_tree().process_frame
	_build()


func _exit_tree():
	for b in _bodies:
		PhysicsServer3D.free_rid(b)
	_bodies.clear()
	_shapes.clear()


## Works out each rule's shape in mesh space once.
func _fit_shapes():
	for rule in rules:
		if not rule or rule.mode == InstanceCollisionRule.Mode.NONE:
			continue
		var asset := terrain.assets.get_mesh_asset(rule.mesh_id)
		var mesh: Mesh = asset.get_mesh(0) if asset else null
		if not mesh:
			push_warning("TerrainInstanceCollision: no mesh with id %d." % rule.mesh_id)
			continue
		var verts := PackedVector3Array()
		for s in mesh.get_surface_count():
			verts.append_array(mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX])
		if verts.is_empty():
			continue
		if rule.mode == InstanceCollisionRule.Mode.TRIMESH:
			_base[rule.mesh_id] = {"mode": rule.mode, "faces": mesh.get_faces()}
		elif rule.mode == InstanceCollisionRule.Mode.CONVEX:
			var hull := ConvexPolygonShape3D.new()
			hull.set_points(verts) # set_points simplifies to the hull
			_base[rule.mesh_id] = {"mode": rule.mode, "points": hull.points}
		else:
			var bottom := INF
			for v in verts:
				bottom = minf(bottom, v.y)
			# Centre and radius from the vertices near the ground.
			var centre := Vector2.ZERO
			var n := 0
			for v in verts:
				if v.y <= bottom + rule.trunk_sample_height:
					centre += Vector2(v.x, v.z)
					n += 1
			centre /= maxf(n, 1)
			var radius := 0.0
			for v in verts:
				if v.y <= bottom + rule.trunk_sample_height:
					radius = maxf(radius, Vector2(v.x, v.z).distance_to(centre))
			_base[rule.mesh_id] = {
				"mode": rule.mode,
				"centre": Vector3(centre.x, bottom + rule.trunk_height * 0.5, centre.y),
				"radius": radius * rule.trunk_radius_scale,
				"height": rule.trunk_height,
			}


func _build():
	var space := terrain.get_world_3d().space
	var region_world_size: float = terrain.region_size * terrain.vertex_spacing
	var count := 0
	for region: Terrain3DRegion in terrain.data.get_regions_active():
		var inst: Dictionary = region.instances
		var body := RID()
		var region_origin := Vector3(region.location.x * region_world_size, 0.0, region.location.y * region_world_size)
		for mesh_id in inst:
			if not _base.has(mesh_id):
				continue
			for cell in inst[mesh_id]:
				for xf: Transform3D in inst[mesh_id][cell][0]:
					if not body.is_valid():
						body = _new_body(space)
					var s := snappedf(xf.basis.get_scale().x, scale_step)
					var shape := _shape_for(mesh_id, maxf(s, scale_step))
					var shape_xf := Transform3D(xf.basis.orthonormalized(), region_origin + xf.origin)
					if _base[mesh_id].mode == InstanceCollisionRule.Mode.TRUNK:
						shape_xf = shape_xf * Transform3D(Basis(), _base[mesh_id].centre * s)
					PhysicsServer3D.body_add_shape(body, shape.get_rid(), shape_xf)
					count += 1
	if debug_print:
		print("TerrainInstanceCollision: %d colliders in %d bodies, %d shapes" % [count, _bodies.size(), _shapes.size()])


func _new_body(space: RID) -> RID:
	var body := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_space(body, space)
	PhysicsServer3D.body_set_collision_layer(body, terrain.collision_layer)
	PhysicsServer3D.body_set_collision_mask(body, terrain.collision_mask)
	PhysicsServer3D.body_attach_object_instance_id(body, terrain.get_instance_id())
	_bodies.append(body)
	return body


## Shapes are shared per mesh and (rounded) scale.
func _shape_for(mesh_id: int, s: float) -> Shape3D:
	var key := "%d:%.3f" % [mesh_id, s]
	if _shapes.has(key):
		return _shapes[key]
	var base: Dictionary = _base[mesh_id]
	var shape: Shape3D
	if base.mode == InstanceCollisionRule.Mode.TRIMESH:
		var faces := PackedVector3Array()
		for p in base.faces:
			faces.append(p * s)
		shape = ConcavePolygonShape3D.new()
		shape.set_faces(faces)
	elif base.mode == InstanceCollisionRule.Mode.CONVEX:
		var pts := PackedVector3Array()
		for p in base.points:
			pts.append(p * s)
		shape = ConvexPolygonShape3D.new()
		shape.points = pts
	else:
		shape = CylinderShape3D.new()
		shape.radius = base.radius * s
		shape.height = base.height * s
	_shapes[key] = shape
	return shape
