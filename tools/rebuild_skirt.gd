extends SceneTree
## Gives Ayano's skirt more geometry and more bones, so jiggle bones can keep it off
## the legs:
##   * 8 new bone chains between the original 4 (front / left / back / right), one
##     every 30 degrees around the hips, named "skirt a<deg> 1/2/3/3_end";
##   * the skirt triangles subdivided (each pass splits every skirt edge in two);
##   * the skirt re-skinned smoothly across the 12 chains and down each chain.
## The rest of the mesh, the materials and the scene are left as they are.
##
##   Godot --headless --path . -s res://tools/rebuild_skirt.gd
## Runs once: it refuses if the scene already has the extra chains. The original is
## kept next to the scene as ayano.tscn.orig (restore it to re-run with new settings).

const SCENE := "res://main/resources/models/ayano/ayano.tscn"
const BACKUP := "res://main/resources/models/ayano/ayano.tscn.orig"
const SUBDIVISIONS := 2
const CHAINS_BETWEEN := 2 # new chains between each pair of original ones
const ORIGINAL := ["front", "left", "back", "right"] # in order around the body (+Z, +X, -Z, -X)
const LEVELS := ["1", "2", "3", "3_end"]
const HIPS := "root hips"


func _init():
	var root: Node = (load(SCENE) as PackedScene).instantiate()
	var skel: Skeleton3D = root.find_child("Skeleton3D", true, false)
	var mi: MeshInstance3D = root.find_child("Ayano_mesh", true, false)
	if skel.find_bone("skirt a30 1") != -1:
		push_error("The skirt already has the extra chains (restore %s to rebuild)." % BACKUP)
		quit(1)
		return
	DirAccess.copy_absolute(ProjectSettings.globalize_path(SCENE), ProjectSettings.globalize_path(BACKUP))

	var chains := _add_chains(skel)
	var skin := _extend_skin(mi.skin, skel)
	mi.skin = skin
	mi.mesh = _rebuild_mesh(mi.mesh as ArrayMesh, skin, skel, chains)

	var packed := PackedScene.new()
	var err := packed.pack(root)
	if err == OK:
		err = ResourceSaver.save(packed, SCENE)
	print("Saved %s (%s): %d skirt chains" % [SCENE, error_string(err), chains.size()])
	root.free()
	quit()


# --- Bones -------------------------------------------------------------------------------

## Adds the in-between chains. Returns all chains in order around the body as
## {angle (rad), bones: [bone idx per level]}.
func _add_chains(skel: Skeleton3D) -> Array:
	var hips := skel.find_bone(HIPS)
	var orig := []
	for part in ORIGINAL:
		var ids := []
		for lv in LEVELS:
			ids.append(skel.find_bone("skirt %s %s" % [part, lv]))
		orig.append(ids)
	var zc := _centre_z(skel, orig)
	var out := []
	for c in ORIGINAL.size():
		var a: Array = orig[c]
		var b: Array = orig[(c + 1) % ORIGINAL.size()]
		var a0 := _angle(skel.get_bone_global_rest(a[0]).origin, zc)
		var a1 := _angle(skel.get_bone_global_rest(b[0]).origin, zc)
		var da := wrapf(a1 - a0, -PI, PI)
		out.append({"angle": a0, "bones": a})
		for k in range(1, CHAINS_BETWEEN + 1):
			var t := float(k) / (CHAINS_BETWEEN + 1)
			var ang := a0 + da * t
			var deg := posmod(roundi(rad_to_deg(ang)), 360)
			var joints: Array[Vector3] = []
			for lv in LEVELS.size():
				var pa := skel.get_bone_global_rest(a[lv]).origin
				var pb := skel.get_bone_global_rest(b[lv]).origin
				var ra := Vector2(pa.x, pa.z - zc).length()
				var rb := Vector2(pb.x, pb.z - zc).length()
				var r := lerpf(ra, rb, t)
				joints.append(Vector3(sin(ang) * r, lerpf(pa.y, pb.y, t), zc + cos(ang) * r))
			var ids := []
			var parent := hips
			var parent_global := skel.get_bone_global_rest(hips)
			for lv in LEVELS.size():
				var dir := (joints[mini(lv + 1, joints.size() - 1)] - joints[lv]) if lv < joints.size() - 1 else (joints[lv] - joints[lv - 1])
				var global := Transform3D(_basis_y_to(dir.normalized()), joints[lv])
				var idx := skel.add_bone("skirt a%d %s" % [deg, LEVELS[lv]])
				skel.set_bone_parent(idx, parent)
				skel.set_bone_rest(idx, parent_global.affine_inverse() * global)
				skel.reset_bone_pose(idx)
				ids.append(idx)
				parent = idx
				parent_global = global
			out.append({"angle": wrapf(ang, -PI, PI), "bones": ids})
	return out


## Basis whose +Y points along `dir` (the rig's bones point +Y at their child),
## keeping +Z roughly outward / forward.
static func _basis_y_to(dir: Vector3) -> Basis:
	var y := dir
	var ref := Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT
	var x := y.cross(ref).normalized()
	var z := x.cross(y).normalized()
	return Basis(x, y, z)


static func _centre_z(skel: Skeleton3D, orig: Array) -> float:
	var s := 0.0
	for ids in orig:
		s += skel.get_bone_global_rest(ids[0]).origin.z
	return s / orig.size()


static func _angle(p: Vector3, zc: float) -> float:
	return atan2(p.x, p.z - zc)


# --- Skin ----------------------------------------------------------------------------------

## Mesh space -> skeleton rest space. This model's mesh isn't in skeleton space
## (its binds carry a uniform scale), so new binds and all measurements go through it.
var mesh_to_skel := Transform3D()


func _extend_skin(old: Skin, skel: Skeleton3D) -> Skin:
	var skin := old.duplicate() as Skin
	var named := {}
	for i in skin.get_bind_count():
		named[skin.get_bind_name(i)] = true
		if skin.get_bind_name(i) == HIPS:
			mesh_to_skel = skel.get_bone_global_rest(skel.find_bone(HIPS)) * skin.get_bind_pose(i)
	for b in skel.get_bone_count():
		var n := skel.get_bone_name(b)
		if not named.has(n):
			skin.add_named_bind(n, skel.get_bone_global_rest(b).affine_inverse() * mesh_to_skel)
	return skin


# --- Mesh ------------------------------------------------------------------------------------

func _rebuild_mesh(mesh: ArrayMesh, skin: Skin, skel: Skeleton3D, chains: Array) -> ArrayMesh:
	var bind_of := {} # bone name -> bind index
	for i in skin.get_bind_count():
		bind_of[skin.get_bind_name(i)] = i
	var skirt_binds := {}
	for c in chains:
		for b in c.bones:
			skirt_binds[bind_of[skel.get_bone_name(b)]] = true

	var out := ArrayMesh.new()
	for s in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(s)
		var fmt := mesh.surface_get_format(s)
		if _count_skirt(arrays, skirt_binds) > 0:
			for pass_i in SUBDIVISIONS:
				arrays = _subdivide(arrays, skirt_binds)
			_reskin(arrays, skirt_binds, skel, chains, bind_of)
			print("surface %s: %d vertices, %d triangles after subdividing the skirt" % [mesh.surface_get_name(s), (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3])
		var flags := fmt & ~(Mesh.ARRAY_FORMAT_VERTEX | Mesh.ARRAY_FORMAT_NORMAL | Mesh.ARRAY_FORMAT_TANGENT | Mesh.ARRAY_FORMAT_COLOR | Mesh.ARRAY_FORMAT_TEX_UV | Mesh.ARRAY_FORMAT_TEX_UV2 | Mesh.ARRAY_FORMAT_BONES | Mesh.ARRAY_FORMAT_WEIGHTS | Mesh.ARRAY_FORMAT_INDEX)
		out.add_surface_from_arrays(mesh.surface_get_primitive_type(s), arrays, [], {}, flags & (Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS | Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE))
		out.surface_set_name(s, mesh.surface_get_name(s))
		out.surface_set_material(s, mesh.surface_get_material(s))
	out.resource_name = mesh.resource_name
	return out


static func _skirt_weight(arrays: Array, v: int, skirt_binds: Dictionary) -> float:
	var bo: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var w: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var per := bo.size() / (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var s := 0.0
	for k in per:
		if skirt_binds.has(bo[v * per + k]):
			s += w[v * per + k]
	return s


static func _count_skirt(arrays: Array, skirt_binds: Dictionary) -> int:
	var n := 0
	for v in (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size():
		if _skirt_weight(arrays, v, skirt_binds) > 0.001:
			n += 1
	return n


## One pass of edge splitting on the skirt: every edge whose two ends both move with
## the skirt gets a midpoint; triangles are re-cut by how many of their edges split
## (1 -> 2, 2 -> 3, 3 -> 4 triangles), so there are no cracks against the rest.
func _subdivide(arrays: Array, skirt_binds: Dictionary) -> Array:
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var n := verts.size()
	var is_skirt := PackedByteArray()
	is_skirt.resize(n)
	for v in n:
		is_skirt[v] = 1 if _skirt_weight(arrays, v, skirt_binds) > 0.001 else 0

	var cols := _columns(arrays)
	var mid := {} # Vector2i(min, max) -> new index
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var new_idx := PackedInt32Array()
	var get_mid := func(a: int, b: int) -> int:
		var key := Vector2i(mini(a, b), maxi(a, b))
		if mid.has(key):
			return mid[key]
		var m := _append_mid(cols, a, b)
		mid[key] = m
		return m
	for t in range(0, idx.size(), 3):
		var v := [idx[t], idx[t + 1], idx[t + 2]]
		var split := []
		for e in 3:
			split.append(is_skirt[v[e]] == 1 and is_skirt[v[(e + 1) % 3]] == 1)
		var count := split.count(true)
		if count == 0:
			new_idx.append_array(PackedInt32Array(v))
			continue
		var m := []
		for e in 3:
			m.append(get_mid.call(v[e], v[(e + 1) % 3]) if split[e] else -1)
		if count == 3:
			for tri in [[v[0], m[0], m[2]], [m[0], v[1], m[1]], [m[2], m[1], v[2]], [m[0], m[1], m[2]]]:
				new_idx.append_array(PackedInt32Array(tri))
		elif count == 1:
			var e: int = split.find(true)
			var a: int = v[e]
			var b: int = v[(e + 1) % 3]
			var c: int = v[(e + 2) % 3]
			new_idx.append_array(PackedInt32Array([a, m[e], c, m[e], b, c]))
		else: # two edges split: the unsplit edge is e
			var e: int = split.find(false)
			var a: int = v[e]
			var b: int = v[(e + 1) % 3]
			var c: int = v[(e + 2) % 3]
			var mbc: int = m[(e + 1) % 3]
			var mca: int = m[(e + 2) % 3]
			new_idx.append_array(PackedInt32Array([a, b, mbc, a, mbc, mca, mca, mbc, c]))
	return _rebuild_arrays(arrays, cols, new_idx)


## Per-vertex attribute columns as growable arrays.
func _columns(arrays: Array) -> Dictionary:
	var cols := {}
	for k in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS]:
		if arrays[k] != null:
			cols[k] = Array(arrays[k])
	cols["n"] = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	cols["per"] = (arrays[Mesh.ARRAY_BONES] as PackedInt32Array).size() / cols.n
	return cols


func _append_mid(cols: Dictionary, a: int, b: int) -> int:
	var per: int = cols.per
	for k in cols:
		if k is String:
			continue
		var col: Array = cols[k]
		match k:
			Mesh.ARRAY_VERTEX, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2:
				col.append((col[a] + col[b]) * 0.5)
			Mesh.ARRAY_NORMAL:
				col.append(((col[a] + col[b]) as Vector3).normalized())
			Mesh.ARRAY_COLOR:
				col.append((col[a] as Color).lerp(col[b], 0.5))
			Mesh.ARRAY_TANGENT:
				var t := Vector3(col[a * 4], col[a * 4 + 1], col[a * 4 + 2]) + Vector3(col[b * 4], col[b * 4 + 1], col[b * 4 + 2])
				t = t.normalized()
				col.append_array([t.x, t.y, t.z, col[a * 4 + 3]])
			Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS:
				pass # done together below
	# Bone weights: average both ends (re-skinned afterwards for skirt vertices).
	var sums := {}
	for src in [a, b]:
		for k in per:
			var bone: int = cols[Mesh.ARRAY_BONES][src * per + k]
			var w: float = cols[Mesh.ARRAY_WEIGHTS][src * per + k]
			sums[bone] = sums.get(bone, 0.0) + w * 0.5
	_write_weights(cols[Mesh.ARRAY_BONES], cols[Mesh.ARRAY_WEIGHTS], -1, per, sums)
	cols.n += 1
	return cols.n - 1


## Writes the strongest `per` influences of `sums` (bone -> weight), normalised.
## index -1 appends.
static func _write_weights(bones: Array, weights: Array, index: int, per: int, sums: Dictionary):
	var pairs := []
	for bone in sums:
		if sums[bone] > 0.0001:
			pairs.append([bone, sums[bone]])
	pairs.sort_custom(func(x, y): return x[1] > y[1])
	pairs = pairs.slice(0, per)
	var total := 0.0
	for p in pairs:
		total += p[1]
	for k in per:
		var bone: int = pairs[k][0] if k < pairs.size() else 0
		var w: float = pairs[k][1] / total if k < pairs.size() and total > 0.0 else 0.0
		if index < 0:
			bones.append(bone)
			weights.append(w)
		else:
			bones[index * per + k] = bone
			weights[index * per + k] = w


func _rebuild_arrays(arrays: Array, cols: Dictionary, idx: PackedInt32Array) -> Array:
	var out := arrays.duplicate()
	out[Mesh.ARRAY_VERTEX] = PackedVector3Array(cols[Mesh.ARRAY_VERTEX])
	if cols.has(Mesh.ARRAY_NORMAL): out[Mesh.ARRAY_NORMAL] = PackedVector3Array(cols[Mesh.ARRAY_NORMAL])
	if cols.has(Mesh.ARRAY_TANGENT): out[Mesh.ARRAY_TANGENT] = PackedFloat32Array(cols[Mesh.ARRAY_TANGENT])
	if cols.has(Mesh.ARRAY_COLOR): out[Mesh.ARRAY_COLOR] = PackedColorArray(cols[Mesh.ARRAY_COLOR])
	if cols.has(Mesh.ARRAY_TEX_UV): out[Mesh.ARRAY_TEX_UV] = PackedVector2Array(cols[Mesh.ARRAY_TEX_UV])
	if cols.has(Mesh.ARRAY_TEX_UV2): out[Mesh.ARRAY_TEX_UV2] = PackedVector2Array(cols[Mesh.ARRAY_TEX_UV2])
	out[Mesh.ARRAY_BONES] = PackedInt32Array(cols[Mesh.ARRAY_BONES])
	out[Mesh.ARRAY_WEIGHTS] = PackedFloat32Array(cols[Mesh.ARRAY_WEIGHTS])
	out[Mesh.ARRAY_INDEX] = idx
	return out


## Spreads each skirt vertex's skirt share over the two nearest chains (by angle)
## and, along each chain, over the bones either side of its height. Whatever the
## vertex had on non-skirt bones (the waistband on the hips) is kept.
func _reskin(arrays: Array, skirt_binds: Dictionary, skel: Skeleton3D, chains: Array, bind_of: Dictionary):
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var per := bones.size() / verts.size()
	var zc := 0.0
	for c in chains:
		zc += skel.get_bone_global_rest(c.bones[0]).origin.z
	zc /= chains.size()
	var sorted := chains.duplicate()
	sorted.sort_custom(func(x, y): return x.angle < y.angle)
	var bone_arr := Array(bones)
	var weight_arr := Array(weights)
	for v in verts.size():
		var share := _skirt_weight(arrays, v, skirt_binds)
		if share <= 0.001:
			continue
		var sums := {}
		for k in per:
			var b := bones[v * per + k]
			if not skirt_binds.has(b):
				sums[b] = sums.get(b, 0.0) + weights[v * per + k]
		var p := mesh_to_skel * verts[v]
		var ang := atan2(p.x, p.z - zc)
		# neighbouring chains around the body
		var i1 := 0
		while i1 < sorted.size() and sorted[i1].angle < ang:
			i1 += 1
		var c0: Dictionary = sorted[(i1 - 1 + sorted.size()) % sorted.size()]
		var c1: Dictionary = sorted[i1 % sorted.size()]
		var span := wrapf(c1.angle - c0.angle, 0.0, TAU)
		var t := clampf(wrapf(ang - c0.angle, 0.0, TAU) / maxf(span, 0.0001), 0.0, 1.0)
		t = t * t * (3.0 - 2.0 * t)
		for pair in [[c0, 1.0 - t], [c1, t]]:
			var chain: Dictionary = pair[0]
			var wa: float = pair[1] * share
			if wa <= 0.0001:
				continue
			var ys := []
			for b in chain.bones:
				ys.append(skel.get_bone_global_rest(b).origin.y)
			# position along the chain: 0 at the first joint, 3 at the hem
			var s := 0.0
			if p.y <= ys[-1]:
				s = ys.size() - 1.0
			elif p.y < ys[0]:
				for j in ys.size() - 1:
					if p.y >= ys[j + 1]:
						s = j + clampf((ys[j] - p.y) / maxf(ys[j] - ys[j + 1], 0.0001), 0.0, 1.0)
						break
			# bone k owns the middle of its segment; joints are shared by both bones
			for k in 3:
				var wk := clampf(1.0 - absf(s - (k + 0.5)), 0.0, 1.0)
				if k == 0 and s < 0.5: wk = 1.0
				if k == 2 and s > 2.5: wk = 1.0
				if wk > 0.0:
					var bi: int = bind_of[skel.get_bone_name(chain.bones[k])]
					sums[bi] = sums.get(bi, 0.0) + wa * wk
		_write_weights(bone_arr, weight_arr, v, per, sums)
	arrays[Mesh.ARRAY_BONES] = PackedInt32Array(bone_arr)
	arrays[Mesh.ARRAY_WEIGHTS] = PackedFloat32Array(weight_arr)
