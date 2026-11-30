extends SceneTree
## Sets up the map's Terrain3D:
##  1. builds res://main/resources/world/terrain_assets.tres (ground textures + the
##     Blender props from blender/environment_models.py),
##  2. paints a dirt plaza around the spawn point and a few dirt paths,
##  3. scatters the Japanese-garden props (sakura, momiji, black pine, bamboo,
##     azalea, rocks, fallen petals) with the Terrain3D instancer, and puts torii
##     gates and stone lanterns along the paths,
##  4. levels and paints the ground under every Building in the map's scene
##     (school, shrine, houses), keeps scatter out of them and places the props
##     marked by their "Decor" markers,
##  5. saves the terrain data.
##
## Safe to re-run: generated instances are cleared first. Instances that were
## already painted by hand before the first run are backed up to
## HANDPLACED_BACKUP and put back every time. (Anything painted by hand AFTER the
## first run is cleared by a re-run - paint with mesh ids you don't scatter, or
## re-run with SCATTER = false.)
##
## Run:  Godot --headless --path . -s res://tools/setup_environment.gd

const DATA_DIR := "res://main/resources/terrain"
const ASSETS_PATH := "res://main/resources/world/terrain_assets.tres"
const HANDPLACED_BACKUP := "res://main/resources/world/handplaced_instances.bin"
const GROUND := "res://main/resources/world/ground/"
const MODELS := "res://main/resources/models/environment/"
const MAP_SCENE := "res://main/game/scenes/test/map.tscn"
## Original terrain heights under the building sites, so re-runs (or moving a
## building) always level from the untouched terrain.
const HEIGHT_BACKUP := "res://main/resources/world/terrain_height_backup.bin"
const SCATTER := true
const PAINT_PATHS := true
const SEED := 1337

## The map centre and every spawn marker are kept clear by this radius.
const SPAWN_CLEAR_RADIUS := 16.0
const PLAZA_RADIUS := 9.0
## Dirt plaza painted around each spawn marker.
const SPAWN_PLAZA_RADIUS := 5.0

# Texture ids. Same layout as the Terrain3D demo, which the grass particle shader
# (extras/particle_example/particles.gdshader) assumes: hand-painted texture 0 never
# grows grass, the autoshader areas always do.
enum Tex {DIRT, GRASS, ROCK}

enum Mesh_ {SAKURA, SAKURA_B, MOMIJI, PINE, BAMBOO, AZALEA, ROCK_LARGE, ROCKS_SMALL, STUMP, LOG, PETALS, LANTERN, TORII,
		JIZO, PAGODA, TSUKUBAI, BENCH, STELE}

## The instances painted by hand before this tool existed used the (missing) demo
## assets' mesh ids 0 and 1. They're kept, mapped onto these props.
const HANDPLACED_REMAP := {0: Mesh_.AZALEA, 1: Mesh_.ROCK_LARGE}

const MESHES := [
	# name, file, visible range (m), cast shadows
	["Sakura", "sakura_tree", 360.0, true],
	["Sakura (wide)", "sakura_tree_b", 360.0, true],
	["Momiji (maple)", "momiji_tree", 320.0, true],
	["Black pine", "black_pine", 320.0, true],
	["Bamboo grove", "bamboo_grove", 260.0, true],
	["Azalea bush", "azalea_bush", 120.0, true],
	["Rock (large)", "rock_large", 220.0, true],
	["Rocks (small)", "rocks_small", 90.0, false],
	["Tree stump", "tree_stump", 90.0, true],
	["Fallen log", "fallen_log", 120.0, true],
	["Fallen petals", "fallen_petals", 50.0, false],
	["Stone lantern", "stone_lantern", 160.0, true],
	["Torii", "torii", 420.0, true],
	["Jizo statue", "jizo", 90.0, true],
	["Stone pagoda", "stone_pagoda", 160.0, true],
	["Tsukubai basin", "tsukubai", 80.0, true],
	["Stone bench", "stone_bench", 90.0, true],
	["Stone stele", "stone_stele", 140.0, true],
]

var terrain: Node3D
var data
var rng := RandomNumberGenerator.new()
var forest := FastNoiseLite.new()
var meadow := FastNoiseLite.new()
var jitter_noise := FastNoiseLite.new()
var bamboo_noise := FastNoiseLite.new()
var paths: Array[PackedVector2Array] = []
## Building sites read from the map: {xf, inv, y, size, offset, margin, depth, clear, decor}
var sites: Array[Dictionary] = []
var spawn_points: PackedVector2Array = [Vector2.ZERO]


func _init():
	rng.seed = SEED
	forest.seed = SEED
	forest.frequency = 1.0 / 140.0
	forest.fractal_octaves = 3
	meadow.seed = SEED + 1
	meadow.frequency = 1.0 / 60.0
	jitter_noise.seed = SEED + 2
	jitter_noise.frequency = 1.0 / 10.0
	bamboo_noise.seed = SEED + 3
	bamboo_noise.frequency = 1.0 / 45.0

	var assets: Terrain3DAssets = _build_assets()
	ResourceSaver.save(assets, ASSETS_PATH)
	print("Saved ", ASSETS_PATH)

	terrain = ClassDB.instantiate("Terrain3D")
	terrain.region_size = 64
	terrain.vertex_spacing = 1.25
	terrain.data_directory = DATA_DIR
	root.add_child(terrain)
	await process_frame
	terrain.assets = assets
	await process_frame
	print("Terrain assets: %d meshes" % terrain.assets.get_mesh_count())
	data = terrain.data
	print("Regions: ", data.get_regions_active().size())

	_make_paths()
	_load_sites()
	if PAINT_PATHS:
		_paint_ground()
	_level_sites()
	if SCATTER:
		_backup_handplaced()
		for id in MESHES.size():
			terrain.instancer.clear_by_mesh(id)
		_restore_handplaced()
		_scatter()
		_place_decor()
	terrain.instancer.update_mmis(true)

	for region in data.get_regions_active():
		region.set("modified", true)
	data.save_directory(DATA_DIR)
	print("Saved terrain data.")
	quit()


# --- Building sites --------------------------------------------------------------------

func _load_sites():
	var map: Node = (load(MAP_SCENE) as PackedScene).instantiate()
	for node in map.find_children("*", "", true, false):
		if node is Building:
			var b: Building = node
			var xf := _global_xf(b, map)
			var decor: Array = []
			for m in b.find_children("*", "Marker3D", true, false):
				if m.has_meta("mesh"):
					decor.append([str(m.get_meta("mesh")), xf * _global_xf(m, b)])
			sites.append({"name": b.name, "xf": xf, "inv": xf.affine_inverse(), "y": xf.origin.y,
				"size": b.flat_size, "offset": b.flat_offset, "margin": b.flat_margin,
				"depth": b.ground_depth, "clear": b.clear_margin, "decor": decor})
		elif node is Marker3D and node.is_in_group("spawn_points"):
			var o := _global_xf(node, map).origin
			spawn_points.append(Vector2(o.x, o.z))
	map.free()
	for site in sites:
		print("  site %-8s at %s, %d decor" % [site.name, site.xf.origin, site.decor.size()])


## Transform of `node` relative to `top` (the nodes aren't in the tree here).
func _global_xf(node: Node, top: Node) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n := node
	while n and n != top:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf


## Distance outside a site's levelled rectangle (0 inside).
func _site_dist(site: Dictionary, p: Vector3) -> float:
	var l: Vector3 = site.inv * Vector3(p.x, site.y, p.z)
	var d := Vector2(absf(l.x - site.offset.x) - site.size.x * 0.5, absf(l.z - site.offset.y) - site.size.y * 0.5)
	return Vector2(maxf(d.x, 0.0), maxf(d.y, 0.0)).length()


func _in_site(p: Vector2, extra := 0.0) -> bool:
	for site in sites:
		if _site_dist(site, Vector3(p.x, 0, p.y)) <= site.clear + extra:
			return true
	return false


## Levels the ground under each site (blending out over its margin) and paints it
## as dirt, so the grass particles don't grow through floors.
func _level_sites():
	var backup := {}
	if FileAccess.file_exists(HEIGHT_BACKUP):
		backup = FileAccess.open(HEIGHT_BACKUP, FileAccess.READ).get_var(false)
	var vs: float = terrain.vertex_spacing
	var keys := {}
	for k in backup:
		keys[k] = true
	for site in sites:
		var r: float = (site.size as Vector2).length() * 0.5 + site.margin + 2.0
		var c: Vector3 = site.xf * Vector3(site.offset.x, 0, site.offset.y)
		for ix in range(floori((c.x - r) / vs), ceili((c.x + r) / vs) + 1):
			for iz in range(floori((c.z - r) / vs), ceili((c.z + r) / vs) + 1):
				keys[Vector2i(ix, iz)] = true
	var levelled := 0
	for k: Vector2i in keys:
		var pos := Vector3(k.x * vs, 0, k.y * vs)
		var h0: float
		if backup.has(k):
			h0 = backup[k]
		else:
			h0 = data.get_height(pos)
			if is_nan(h0):
				continue
			backup[k] = h0
		var h := h0
		var paint := 0.0
		for site in sites:
			var dist := _site_dist(site, pos)
			if dist < site.margin:
				h = lerpf(h, site.y - site.depth, 1.0 - smoothstep(0.0, site.margin, dist))
				paint = maxf(paint, 1.0 - smoothstep(0.0, 1.5, dist))
		data.set_height(pos, h)
		if paint > 0.02 and PAINT_PATHS:
			paint = maxf(paint, _dirt_amount(Vector2(pos.x, pos.z))) # keep plazas/paths
		if paint > 0.02:
			data.set_control_auto(pos, false)
			data.set_control_base_id(pos, Tex.GRASS)
			data.set_control_overlay_id(pos, Tex.DIRT)
			data.set_control_blend(pos, paint)
		levelled += 1
	FileAccess.open(HEIGHT_BACKUP, FileAccess.WRITE).store_var(backup, false)
	if data.has_method("update_maps"):
		data.update_maps()
	if data.has_method("calc_height_range"):
		data.calc_height_range(true)
	print("Levelled ", levelled, " vertices under ", sites.size(), " buildings")


## Props placed by the buildings' Decor markers (metadata "mesh" = model file name).
func _place_decor():
	var by_file := {}
	for i in MESHES.size():
		by_file[MESHES[i][1]] = i
	var out := {}
	for site in sites:
		for d in site.decor:
			if not by_file.has(d[0]):
				push_warning("Unknown decor mesh: " + d[0])
				continue
			var id: int = by_file[d[0]]
			var xf: Transform3D = d[1]
			var h: float = data.get_height(xf.origin)
			if is_nan(h):
				continue
			xf.origin.y = h - 0.05
			if not out.has(id):
				out[id] = {"xforms": [] as Array[Transform3D], "colors": PackedColorArray()}
			out[id].xforms.append(xf)
			out[id].colors.append(Color.WHITE)
	var total := 0
	for id in out:
		terrain.instancer.add_transforms(id, out[id].xforms, out[id].colors, false)
		total += out[id].xforms.size()
	print("Placed ", total, " decor props")


# --- Assets ---------------------------------------------------------------------------

func _build_assets() -> Terrain3DAssets:
	var assets := Terrain3DAssets.new()
	var textures: Array[Terrain3DTextureAsset] = []
	for spec in [
		# id, name, file, uv scale, detiling rotation, normal depth
		[Tex.DIRT, "Dirt", "dirt", 0.16, 0.4, 1.0],
		[Tex.GRASS, "Grass ground", "grass", 0.12, 0.6, 1.0],
		[Tex.ROCK, "Rock", "rock", 0.08, 0.3, 1.2],
	]:
		var t := Terrain3DTextureAsset.new()
		t.name = spec[1]
		t.id = spec[0]
		t.albedo_texture = load(GROUND + spec[2] + "_albedo_height.png")
		t.normal_texture = load(GROUND + spec[2] + "_normal_rough.png")
		t.uv_scale = spec[3]
		t.detiling_rotation = spec[4]
		t.normal_depth = spec[5]
		textures.append(t)
	assets.texture_list = textures

	var meshes: Array[Terrain3DMeshAsset] = []
	for i in MESHES.size():
		var spec: Array = MESHES[i]
		var m := Terrain3DMeshAsset.new()
		m.name = spec[0]
		m.id = i
		m.scene_file = load(MODELS + spec[1] + ".glb")
		m.height_offset = 0.0
		m.lod0_range = spec[2]
		m.fade_margin = spec[2] * 0.1
		m.cast_shadows = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if spec[3] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		meshes.append(m)
	assets.mesh_list = meshes
	print("Assets: %d textures, %d meshes" % [assets.get_texture_count(), assets.get_mesh_count()])
	return assets


# --- Ground painting ------------------------------------------------------------------------

## Dirt plaza around the spawn and a few winding paths out of it. Painted as an
## overlay (grass base, dirt overlay, blend = amount) with soft noisy edges, and the
## autoshader switched off under them so the paint shows. Grass particles skip it.
func _make_paths():
	paths.clear()
	var angles := [0.3, 2.4, 4.3]
	for a0 in angles:
		var pts := PackedVector2Array()
		var p := Vector2.ZERO
		var a: float = a0
		for step in 60:
			pts.append(p)
			a += jitter_noise.get_noise_1d(step * 3.0 + a0 * 50.0) * 0.35
			p += Vector2(cos(a), sin(a)) * 4.0
		paths.append(pts)


func _paint_ground():
	var spacing: float = terrain.vertex_spacing
	var painted := 0
	var reach := 4.0 * 60.0 + 10.0
	var x := -reach
	while x <= reach:
		var z := -reach
		while z <= reach:
			var pos := Vector3(x, 0, z)
			var h: float = data.get_height(pos)
			if not is_nan(h):
				var amount := _dirt_amount(Vector2(x, z))
				if amount > 0.02:
					data.set_control_auto(pos, false)
					data.set_control_base_id(pos, Tex.GRASS)
					data.set_control_overlay_id(pos, Tex.DIRT)
					data.set_control_blend(pos, amount)
					painted += 1
			z += spacing
		x += spacing
	print("Painted dirt on ", painted, " vertices")


func _dirt_amount(p: Vector2) -> float:
	var edge := jitter_noise.get_noise_2dv(p * 3.0) * 0.8
	var amount := 1.0 - smoothstep(PLAZA_RADIUS - 2.5, PLAZA_RADIUS + 1.0, p.length() + edge * 2.0)
	for pts in paths:
		var d := INF
		for i in pts.size() - 1:
			d = minf(d, _segment_distance(p, pts[i], pts[i + 1]))
		var along := clampf(p.length() / 230.0, 0.0, 1.0)
		var width := lerpf(2.4, 1.4, along) # paths narrow as they leave the plaza
		amount = maxf(amount, 1.0 - smoothstep(width * 0.45, width, d + edge * 0.5))
	# A small plaza at every spawn marker, joined to the central plaza by a path.
	for s in spawn_points:
		if s == Vector2.ZERO:
			continue
		amount = maxf(amount, 1.0 - smoothstep(SPAWN_PLAZA_RADIUS - 2.0, SPAWN_PLAZA_RADIUS + 1.0, p.distance_to(s) + edge * 2.0))
		var d := _segment_distance(p, s, Vector2.ZERO)
		amount = maxf(amount, 1.0 - smoothstep(1.0, 2.2, d + edge * 0.5))
	return clampf(amount, 0.0, 1.0)


func _segment_distance(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	return p.distance_to(a + ab * t)


# --- Hand-placed instances ------------------------------------------------------------------

func _backup_handplaced():
	if FileAccess.file_exists(HANDPLACED_BACKUP):
		return
	var backup := {}
	var count := 0
	for region in data.get_regions_active():
		var inst: Dictionary = region.instances
		if inst.is_empty():
			continue
		backup[region.location] = inst.duplicate(true)
		for mesh_id in inst:
			for cell in inst[mesh_id]:
				count += (inst[mesh_id][cell][0] as Array).size()
	var f := FileAccess.open(HANDPLACED_BACKUP, FileAccess.WRITE)
	f.store_var(backup, false)
	print("Backed up ", count, " hand-placed instances")


func _restore_handplaced():
	if not FileAccess.file_exists(HANDPLACED_BACKUP):
		return
	var backup: Dictionary = FileAccess.open(HANDPLACED_BACKUP, FileAccess.READ).get_var(false)
	var rs: float = terrain.region_size * terrain.vertex_spacing
	var count := 0
	for loc in backup:
		var region_origin := Vector3(loc.x * rs, 0.0, loc.y * rs)
		for mesh_id in backup[loc]:
			var target: int = HANDPLACED_REMAP.get(mesh_id, mesh_id)
			if target >= MESHES.size():
				continue
			for cell in backup[loc][mesh_id]:
				var entry: Array = backup[loc][mesh_id][cell]
				var xforms: Array[Transform3D] = []
				var colors := PackedColorArray()
				for i in (entry[0] as Array).size():
					var xf: Transform3D = entry[0][i]
					# Stored region-local; keep the spawn plaza clear.
					var g := region_origin + xf.origin
					if Vector2(g.x, g.z).length() < PLAZA_RADIUS + 3.0 or _in_site(Vector2(g.x, g.z)):
						continue
					xforms.append(xf)
					colors.append(entry[1][i] if i < (entry[1] as PackedColorArray).size() else Color.WHITE)
				if xforms.is_empty():
					continue
				terrain.instancer.append_location(loc, target, xforms, colors, false)
				count += xforms.size()
	print("Restored ", count, " hand-placed instances")


# --- Scatter ---------------------------------------------------------------------------------

func _scatter():
	var rs: float = terrain.region_size * terrain.vertex_spacing
	var out := {}
	for id in MESHES.size():
		out[id] = {"xforms": [] as Array[Transform3D], "colors": PackedColorArray()}

	for region in data.get_regions_active():
		var origin := Vector2(region.location) * rs
		_scatter_layer(out, origin, rs, 7.0, _tree_rule)
		_scatter_layer(out, origin, rs, 6.0, _bamboo_rule)
		_scatter_layer(out, origin, rs, 5.0, _bush_rule)
		_scatter_layer(out, origin, rs, 11.0, _rock_rule)
		_scatter_layer(out, origin, rs, 22.0, _deadwood_rule)
		_scatter_layer(out, origin, rs, 26.0, _stone_rule)
	_petals_under_sakura(out)
	_shrine_props(out)

	var total := 0
	for id in out:
		var xf: Array[Transform3D] = out[id].xforms
		if xf.is_empty():
			continue
		terrain.instancer.add_transforms(id, xf, out[id].colors, false)
		print("  %-14s %d" % [MESHES[id][0], xf.size()])
		total += xf.size()
	print("Scattered ", total, " instances")


## Jittered grid over one region; `rule` returns [mesh_id, Transform3D, Color] or [].
func _scatter_layer(out: Dictionary, origin: Vector2, size: float, spacing: float, rule: Callable):
	var steps := int(size / spacing)
	for ix in steps:
		for iz in steps:
			var p := origin + Vector2(ix + rng.randf(), iz + rng.randf()) * spacing
			var pos := Vector3(p.x, 0.0, p.y)
			var h: float = data.get_height(pos)
			if is_nan(h) or h < -1000.0:
				continue
			pos.y = h
			var n: Vector3 = data.get_normal(pos)
			if not n.is_finite() or n == Vector3.ZERO:
				n = Vector3.UP
			if _dirt_cover(p) > 0.3 or _in_site(p):
				continue
			var res: Array = rule.call(pos, n, _clear_dist(p))
			if res.is_empty():
				continue
			out[res[0]].xforms.append(res[1])
			out[res[0]].colors.append(res[2])


## Distance to the map centre or the nearest spawn marker.
func _clear_dist(p: Vector2) -> float:
	var d := INF
	for s in spawn_points:
		d = minf(d, p.distance_to(s))
	return d


func _dirt_cover(p: Vector2) -> float:
	var c: int = data.get_control(Vector3(p.x, 0, p.y))
	var auto := c & 1
	if auto:
		return 0.0
	return ((c >> 14) & 0xFF) / 255.0 if ((c >> 22) & 0x1F) == Tex.DIRT else 0.0


func _forest(pos: Vector3) -> float:
	return forest.get_noise_2d(pos.x, pos.z) * 0.5 + 0.5


func _xform(pos: Vector3, up: Vector3, scale: float, sink := 0.0) -> Transform3D:
	var b := Basis(Vector3.UP, rng.randf() * TAU)
	if up != Vector3.UP:
		var axis := Vector3.UP.cross(up)
		if axis.length() > 0.001:
			b = Basis(axis.normalized(), Vector3.UP.angle_to(up)) * b
	return Transform3D(b.scaled(Vector3.ONE * scale), pos - up * sink)


func _tint(v: float, hue := 0.0) -> Color:
	var c := Color.from_hsv(0.0, 0.0, 1.0 - rng.randf() * v)
	if hue != 0.0:
		c = c.lerp(Color(1.0, 1.0 - hue, 1.0 - hue * 0.5), rng.randf())
	return c


func _tree_rule(pos: Vector3, n: Vector3, dist: float) -> Array:
	if dist < SPAWN_CLEAR_RADIUS or n.y < 0.82 or _bamboo(pos) > 0.68:
		return []
	var f := _forest(pos)
	var chance := smoothstep(0.5, 0.78, f) * 0.8 + 0.035
	if rng.randf() > chance:
		return []
	var id := Mesh_.SAKURA
	var r := rng.randf()
	if pos.y > 4.0 or f > 0.78:
		# hills and deep forest: mostly black pine with some maples
		id = Mesh_.PINE if r < 0.65 else (Mesh_.MOMIJI if r < 0.85 else Mesh_.SAKURA)
	elif r < 0.42:
		id = Mesh_.SAKURA
	elif r < 0.62:
		id = Mesh_.SAKURA_B
	elif r < 0.82:
		id = Mesh_.MOMIJI
	else:
		id = Mesh_.PINE
	var s := rng.randf_range(0.85, 1.25)
	return [id, _xform(pos, Vector3.UP, s, 0.05), _tint(0.15)]


func _bamboo(pos: Vector3) -> float:
	return bamboo_noise.get_noise_2d(pos.x, pos.z) * 0.5 + 0.5


func _bamboo_rule(pos: Vector3, n: Vector3, dist: float) -> Array:
	if dist < SPAWN_CLEAR_RADIUS * 1.5 or n.y < 0.8:
		return []
	var b := _bamboo(pos)
	if rng.randf() > smoothstep(0.68, 0.78, b) * 0.6:
		return []
	return [Mesh_.BAMBOO, _xform(pos, Vector3.UP, rng.randf_range(0.8, 1.2), 0.05), _tint(0.15)]


## A few drifts of fallen petals around every sakura.
func _petals_under_sakura(out: Dictionary):
	for id in [Mesh_.SAKURA, Mesh_.SAKURA_B]:
		for xf: Transform3D in out[id].xforms.duplicate():
			var s := xf.basis.get_scale().x
			for k in rng.randi_range(1, 3):
				var a := rng.randf() * TAU
				var p := xf.origin + Vector3(cos(a), 0, sin(a)) * rng.randf_range(0.5, 3.5) * s
				var h: float = data.get_height(p)
				if is_nan(h):
					continue
				p.y = h
				var nrm: Vector3 = data.get_normal(p)
				if not nrm.is_finite() or nrm == Vector3.ZERO:
					nrm = Vector3.UP
				out[Mesh_.PETALS].xforms.append(_xform(p, nrm, rng.randf_range(0.8, 1.4), 0.0))
				out[Mesh_.PETALS].colors.append(_tint(0.1))


## Torii gates where the paths leave the plaza and stone lanterns along them.
func _shrine_props(out: Dictionary):
	for pts in paths:
		var travelled := 0.0
		var next_lantern := PLAZA_RADIUS + 9.0
		var side := 1.0
		var torii_done := false
		var next_jizo := 24.0
		var next_bench := 34.0
		for i in pts.size() - 1:
			var a := pts[i]
			var b := pts[i + 1]
			var seg := a.distance_to(b)
			var dir := (b - a).normalized()
			var t := 0.0
			while t < seg:
				var d := travelled + t
				var p := a + dir * t
				var yaw := atan2(dir.x, dir.y)
				var perp_dir := Vector2(-dir.y, dir.x)
				if not torii_done and d >= PLAZA_RADIUS + 4.0:
					if not _in_site(p):
						_place_upright(out, Mesh_.TORII, p, yaw, 1.0, 0.15)
					torii_done = true
				if d >= next_lantern and d < 140.0:
					var lp := p + perp_dir * side * 2.8
					if not _in_site(lp):
						_place_upright(out, Mesh_.LANTERN, lp, yaw, rng.randf_range(0.95, 1.05), 0.1)
					side = -side
					next_lantern += 13.0
				if d >= next_jizo:
					# a little group of jizo facing the path
					var count := rng.randi_range(1, 3)
					var js := -side
					for k in count:
						var jp := p + perp_dir * js * 4.2 + dir * (k - (count - 1) * 0.5) * 0.55
						if not _in_site(jp):
							_place_upright(out, Mesh_.JIZO, jp, atan2(-perp_dir.x * js, -perp_dir.y * js), rng.randf_range(0.9, 1.1), 0.05)
					next_jizo += rng.randf_range(32.0, 48.0)
				if d >= next_bench:
					var bp := p + perp_dir * side * 3.8
					if not _in_site(bp):
						_place_upright(out, Mesh_.BENCH, bp, yaw + PI * 0.5, 1.0, 0.05)
					next_bench += rng.randf_range(40.0, 60.0)
				t += 0.5
			travelled += seg
	# a ring of lanterns around the plaza, between the paths
	for k in 6:
		var a := k * TAU / 6.0 + 0.85
		var p := Vector2(cos(a), sin(a)) * (PLAZA_RADIUS + 1.8)
		if _near_path(p, 3.0):
			continue
		_place_upright(out, Mesh_.LANTERN, p, -a, 1.0, 0.1)


func _near_path(p: Vector2, r: float) -> bool:
	for pts in paths:
		for i in mini(pts.size() - 1, 6):
			if _segment_distance(p, pts[i], pts[i + 1]) < r:
				return true
	return false


func _place_upright(out: Dictionary, id: int, p: Vector2, yaw: float, scale: float, sink: float):
	var pos := Vector3(p.x, 0, p.y)
	var h: float = data.get_height(pos)
	if is_nan(h):
		return
	pos.y = h - sink
	out[id].xforms.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * scale), pos))
	out[id].colors.append(Color.WHITE)


func _bush_rule(pos: Vector3, n: Vector3, dist: float) -> Array:
	if dist < SPAWN_CLEAR_RADIUS * 0.6 or n.y < 0.75:
		return []
	var chance := 0.02 + _forest(pos) * 0.17
	if rng.randf() > chance:
		return []
	return [Mesh_.AZALEA, _xform(pos, n.lerp(Vector3.UP, 0.5).normalized(), rng.randf_range(0.7, 1.5), 0.05), _tint(0.2)]


func _rock_rule(pos: Vector3, n: Vector3, dist: float) -> Array:
	if dist < SPAWN_CLEAR_RADIUS:
		return []
	var slope := 1.0 - n.y
	var chance := 0.05 + slope * 1.5
	if rng.randf() > chance:
		return []
	if rng.randf() < 0.45:
		return [Mesh_.ROCK_LARGE, _xform(pos, n, rng.randf_range(0.6, 1.8), 0.1), _tint(0.15)]
	return [Mesh_.ROCKS_SMALL, _xform(pos, n, rng.randf_range(0.7, 1.3), 0.02), _tint(0.15)]


func _deadwood_rule(pos: Vector3, n: Vector3, dist: float) -> Array:
	if dist < SPAWN_CLEAR_RADIUS or n.y < 0.9:
		return []
	var f := _forest(pos)
	if rng.randf() > f * 0.35:
		return []
	var id := Mesh_.STUMP if rng.randf() < 0.5 else Mesh_.LOG
	return [id, _xform(pos, n, rng.randf_range(0.8, 1.2), 0.0), _tint(0.15)]


## Old stone pagodas in the woods and the odd memorial stone in the meadows.
func _stone_rule(pos: Vector3, n: Vector3, dist: float) -> Array:
	if dist < SPAWN_CLEAR_RADIUS or n.y < 0.9:
		return []
	var f := _forest(pos)
	if f > 0.62 and rng.randf() < 0.09:
		return [Mesh_.PAGODA, _xform(pos, Vector3.UP, rng.randf_range(0.85, 1.2), 0.1), _tint(0.15)]
	if f < 0.4 and rng.randf() < 0.025:
		return [Mesh_.STELE, _xform(pos, Vector3.UP, rng.randf_range(0.9, 1.1), 0.1), _tint(0.1)]
	return []
