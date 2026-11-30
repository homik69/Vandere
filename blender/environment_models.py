"""Japanese-garden nature props for the map, placed with Terrain3D's instancer.

Trees are real branching trunks (bark texture + vertex colour) with their leaves
and blossoms on alpha "cards": quads textured with the leaf clusters painted by
blender/foliage_textures.py. The cards get normals pointing away from the canopy
centre, so the crown shades as one soft volume instead of flat planes.

Models (origin at the base, +Z up, exported as one .glb each):
  sakura_tree, sakura_tree_b, momiji_tree, black_pine, bamboo_grove, azalea_bush,
  rock_large, rocks_small, tree_stump, fallen_log, fallen_petals, stone_lantern, torii

Materials are named so Godot can swap in the real ones (see the .glb.import files):
  Bark, Sakura, Maple, PineNeedles, BambooLeaves, Azalea, Petals, BambooStalk,
  Rock, Stone, LanternGlow, ToriiPaint

Run:  Blender -b --factory-startup --python blender/environment_models.py -- [preview.png]
(run blender/foliage_textures.py first). Also saves blender/environment_models.blend.
"""
import bpy, bmesh, math, os, random, sys
from mathutils import Vector, Quaternion, noise

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
OUT = os.path.join(ROOT, "main/resources/models/environment")
TEX = os.path.join(OUT, "textures")
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
PREVIEW = argv[0] if argv else None

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


# --- Materials (for the preview render; Godot replaces them on import) ----------------------

def material(name, rough=0.85, image=None, alpha_clip=False, emission=None):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = rough
    vc = nt.nodes.new("ShaderNodeVertexColor")
    vc.layer_name = "Col"
    if image:
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.image = bpy.data.images.load(os.path.join(TEX, image))
        mul = nt.nodes.new("ShaderNodeMix")
        mul.data_type = "RGBA"
        mul.blend_type = "MULTIPLY"
        mul.inputs["Factor"].default_value = 1.0
        nt.links.new(tex.outputs["Color"], mul.inputs["A"])
        nt.links.new(vc.outputs["Color"], mul.inputs["B"])
        nt.links.new(mul.outputs["Result"], bsdf.inputs["Base Color"])
        if alpha_clip:
            gt = nt.nodes.new("ShaderNodeMath")
            gt.operation = "GREATER_THAN"
            gt.inputs[1].default_value = 0.45
            nt.links.new(tex.outputs["Alpha"], gt.inputs[0])
            nt.links.new(gt.outputs["Value"], bsdf.inputs["Alpha"])
            if hasattr(m, "surface_render_method"):
                m.surface_render_method = "DITHERED"
            if hasattr(m, "use_backface_culling"):
                m.use_backface_culling = False
    else:
        nt.links.new(vc.outputs["Color"], bsdf.inputs["Base Color"])
    if emission:
        bsdf.inputs["Emission Color"].default_value = (*emission, 1)
        bsdf.inputs["Emission Strength"].default_value = 3.0
    return m


BARK = material("Bark", 0.95, "bark_albedo.png")
SAKURA = material("Sakura", 0.8, "sakura_card.png", True)
MAPLE = material("Maple", 0.8, "maple_card.png", True)
PINE = material("PineNeedles", 0.85, "pine_card.png", True)
BAMBOO_LEAVES = material("BambooLeaves", 0.7, "bamboo_card.png", True)
AZALEA = material("Azalea", 0.75, "azalea_card.png", True)
PETALS = material("Petals", 0.8, "petals_card.png", True)
BAMBOO_STALK = material("BambooStalk", 0.45)
ROCK = material("Rock", 0.9)
STONE = material("Stone", 0.9)
GLOW = material("LanternGlow", 0.5, emission=(1.0, 0.72, 0.35))
PAINT = material("ToriiPaint", 0.55)


# --- Mesh helpers ------------------------------------------------------------------------------

def from_bmesh(name, bm, mats):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new(name, me)
    scene.collection.objects.link(o)
    for m in (mats if isinstance(mats, (list, tuple)) else [mats]):
        me.materials.append(m)
    return o


def paint(o, fn):
    """Vertex colours from fn(co, normal) -> (r, g, b) (sRGB, 0..1)."""
    me = o.data
    if "Col" not in me.color_attributes:
        me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
    attr = me.color_attributes["Col"]
    for poly in me.polygons:
        for li in poly.loop_indices:
            v = me.vertices[me.loops[li].vertex_index]
            r, g, b = fn(v.co, poly.normal)
            attr.data[li].color_srgb = (min(max(r, 0), 1), min(max(g, 0), 1), min(max(b, 0), 1), 1.0)


def shade(o, smooth=True):
    for p in o.data.polygons:
        p.use_smooth = smooth


def join(name, objs):
    objs = [o for o in objs if o]
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    o = objs[0]
    o.name = name
    o.data.name = name
    return o


def apply_transforms(o):
    bpy.ops.object.select_all(action="DESELECT")
    o.select_set(True)
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)


def outward_normals(o, centre_fn):
    """Custom normals pointing away from centre_fn(co) (soft volume shading)."""
    me = o.data
    me.normals_split_custom_set_from_vertices([(v.co - centre_fn(v.co)).normalized() for v in me.vertices])


def tube(bm, uv, points, radii, sides=8, seed=0.0, wobble=0.1, tex_size=(0.5, 1.0)):
    """Tapered tube with bark UVs (u around, v along the length, ~texel-square)."""
    rings = []
    dist = [0.0]
    for i in range(1, len(points)):
        dist.append(dist[-1] + (points[i] - points[i - 1]).length)
    circ = math.tau * max(radii[0], 0.01)
    u_rep = max(1, round(circ / tex_size[0]))
    prev_a = None
    for i, (p, r) in enumerate(zip(points, radii)):
        d = (points[min(i + 1, len(points) - 1)] - points[max(i - 1, 0)]).normalized()
        # parallel-transport the ring frame so the tube doesn't twist
        a = (prev_a - d * prev_a.dot(d)).normalized() if prev_a else d.orthogonal().normalized()
        prev_a = a
        b = d.cross(a).normalized()
        ring = []
        for k in range(sides):
            t = math.tau * k / sides
            w = 1.0 + wobble * noise.noise(Vector((k * 0.9, i * 0.7, seed)))
            ring.append(bm.verts.new(p + (a * math.cos(t) + b * math.sin(t)) * r * w))
        rings.append(ring)
    if uv is not None:
        pass
    for i in range(len(rings) - 1):
        for k in range(sides):
            k2 = (k + 1) % sides
            f = bm.faces.new((rings[i][k], rings[i][k2], rings[i + 1][k2], rings[i + 1][k]))
            u0, u1 = k / sides * u_rep, (k + 1) / sides * u_rep
            v0, v1 = dist[i] / tex_size[1], dist[i + 1] / tex_size[1]
            for loop, (uu, vv) in zip(f.loops, ((u0, v0), (u1, v0), (u1, v1), (u0, v1))):
                loop[uv].uv = (uu, vv)
            f.smooth = True
    cap = bm.faces.new(rings[-1])
    cap.smooth = True
    return rings


def card_quads(bm, uv, specs):
    """specs: (centre, normal, up_hint, size) -> one textured quad each."""
    for c, n, up, size in specs:
        n = n.normalized()
        b = (up - n * up.dot(n))
        if b.length < 1e-3:
            b = n.orthogonal()
        b.normalize()
        a = b.cross(n).normalized()
        h = size * 0.5
        vs = [bm.verts.new(c + (a * x + b * y) * h) for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        f = bm.faces.new(vs)
        for loop, t in zip(f.loops, ((0, 0), (1, 0), (1, 1), (0, 1))):
            loop[uv].uv = t
        f.smooth = True


def rand_unit(rng):
    while True:
        v = Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1)))
        if 0.05 < v.length <= 1:
            return v.normalized()


def bark_paint(base, ao_height=1.2, moss=0.0):
    def f(p, n):
        ao = 0.6 + 0.4 * min(1.0, max(0.0, (p.z + 0.3) / ao_height))
        k = (0.9 + 0.15 * noise.noise(p * 2.0)) * ao
        c = [base[i] * k for i in range(3)]
        m = moss * max(0.0, n.z) * (0.5 + 0.5 * noise.noise(p * 1.7))
        return tuple(c[i] * (1 - m) + (0.25, 0.33, 0.12)[i] * m for i in range(3))
    return f


def foliage_paint(centre, radius, dark=0.55, light=1.05, tint=(1, 1, 1)):
    """Cards: darker deep inside and underneath the crown (fake ambient occlusion)."""
    def f(p, n):
        d = p - centre
        up = max(0.0, min(1.0, 0.5 + 0.5 * d.z / radius))
        outer = max(0.0, min(1.0, d.length / radius))
        k = dark + (light - dark) * min(1.0, 0.25 + 0.45 * up + 0.4 * outer)
        k *= 0.95 + 0.1 * noise.noise(p * 1.3)
        return (tint[0] * k, tint[1] * k, tint[2] * k)
    return f


# --- Branching trees --------------------------------------------------------------------------

class TreeStyle:
    def __init__(self, **kw):
        self.depth = 3
        self.children = (2, 3)
        self.split = (0.45, 0.8)    # radians away from the parent direction
        self.length_falloff = 0.72
        self.radius_falloff = 0.68
        self.up = 0.08              # pull towards +Z per segment
        self.gravity = 0.0          # pull towards -Z, grows with depth
        self.wiggle = 0.25
        self.segments = 4
        self.min_sides = 4
        self.__dict__.update(kw)


def grow(bm, uv, tips, start, direction, length, radius, depth, rng, st, level=0):
    pts, radii = [start], [radius]
    d = direction.normalized()
    p = start
    end_r = radius * st.radius_falloff
    for s in range(1, st.segments + 1):
        d = (d + rand_unit(rng) * st.wiggle + Vector((0, 0, st.up - st.gravity * level))).normalized()
        p = p + d * (length / st.segments)
        pts.append(p)
        radii.append(radius + (end_r - radius) * s / st.segments)
    sides = max(st.min_sides, min(9, int(4 + radius * 30)))
    tube(bm, uv, pts, radii, sides, rng.random() * 10, 0.12)
    if depth == 0:
        tips.append((p, d, level))
        return
    # side twigs on the way (leaf anchors) for fuller crowns
    if level >= 1:
        tips.append((pts[len(pts) // 2], d, level + 0.5))
    n = rng.randint(*st.children)
    base_az = rng.uniform(0, math.tau)
    perp = d.orthogonal().normalized()
    for i in range(n):
        az = base_az + math.tau * i / n + rng.uniform(-0.4, 0.4)
        axis = Quaternion(d, az) @ perp
        cd = Quaternion(axis, rng.uniform(*st.split)) @ d
        grow(bm, uv, tips, p - d * radius * 0.5, cd, length * st.length_falloff * rng.uniform(0.85, 1.1),
             end_r * rng.uniform(0.85, 1.0), depth - 1, rng, st, level + 1)


def make_tree(name, seed, leaf_mat, style, trunk_height, trunk_radius, limbs, limb_angle, limb_length,
              cards_per_tip, card_size, card_spread, bark_col, leaf_tint=(1, 1, 1), lean=0.15, multi_trunk=1,
              card_up_bias=0.35):
    rng = random.Random(seed)
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    tips = []
    for t in range(multi_trunk):
        if multi_trunk == 1:
            off = Vector((0, 0, 0))
        else:
            off = Vector((math.cos(t * math.tau / multi_trunk), math.sin(t * math.tau / multi_trunk), 0)) * 0.18
        lean_v = Vector((rng.uniform(-lean, lean), rng.uniform(-lean, lean), 1)).normalized()
        if multi_trunk > 1:
            lean_v = (lean_v + off * 1.6).normalized()
        pts = [off + Vector((0, 0, -0.4)), off + Vector((0, 0, 0))]
        radii = [trunk_radius * 1.35, trunk_radius * 1.15]
        p = pts[-1]
        d = lean_v
        segs = 4
        for s in range(1, segs + 1):
            d = (d + rand_unit(rng) * 0.12).normalized()
            p = p + d * trunk_height / segs
            pts.append(p)
            radii.append(trunk_radius * (1 - 0.25 * s / segs))
        tube(bm, uv, pts, radii, 10, seed + t, 0.15)
        top, top_r = pts[-1], radii[-1]
        az0 = rng.uniform(0, math.tau)
        for i in range(limbs):
            az = az0 + math.tau * i / limbs + rng.uniform(-0.35, 0.35)
            out = Vector((math.cos(az), math.sin(az), 0))
            ang = limb_angle + rng.uniform(-0.15, 0.15)
            ld = (d * math.cos(ang) + out * math.sin(ang)).normalized()
            grow(bm, uv, tips, top - d * top_r, ld, limb_length * rng.uniform(0.85, 1.15), top_r * 0.8,
                 style.depth, rng, style)
    wood = from_bmesh(name + "_wood", bm, BARK)
    paint(wood, bark_paint(bark_col, ao_height=trunk_height))

    # Foliage cards around the branch tips.
    lo = min(t[0].z for t in tips)
    hi = max(t[0].z for t in tips)
    centre = Vector((sum(t[0].x for t in tips) / len(tips), sum(t[0].y for t in tips) / len(tips), lo + (hi - lo) * 0.35))
    radius = max((t[0] - centre).length for t in tips) + card_size * 0.5
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    specs = []
    for tip, d, level in tips:
        count = cards_per_tip if level == int(level) else max(1, cards_per_tip // 2)
        for k in range(count):
            c = tip + rand_unit(rng) * card_spread * rng.uniform(0.2, 1.0)
            out = (c - centre)
            out = out.normalized() if out.length > 1e-3 else Vector((0, 0, 1))
            n = (out * 0.6 + rand_unit(rng) * 0.8 + Vector((0, 0, card_up_bias))).normalized()
            specs.append((c, n, rand_unit(rng), card_size * rng.uniform(0.8, 1.2)))
    card_quads(bm, uv, specs)
    leaves = from_bmesh(name + "_leaves", bm, leaf_mat)
    outward_normals(leaves, lambda co: centre - Vector((0, 0, radius * 0.3)))
    paint(leaves, foliage_paint(centre, radius, tint=leaf_tint))
    print(f"  {name}: {len(tips)} tips, {len(specs)} cards")
    return join(name, [wood, leaves])


def make_sakura(name, seed, scale=1.0, weeping=False):
    st = TreeStyle(depth=3, children=(2, 3), split=(0.4, 0.75), length_falloff=0.7, radius_falloff=0.62,
                   up=0.05 if not weeping else -0.02, gravity=0.0 if not weeping else 0.12, wiggle=0.3)
    return make_tree(name, seed, SAKURA, st, trunk_height=1.5 * scale, trunk_radius=0.26 * scale, limbs=4,
                     limb_angle=0.85, limb_length=2.0 * scale, cards_per_tip=4, card_size=1.5 * scale,
                     card_spread=0.55 * scale, bark_col=(0.42, 0.3, 0.29), lean=0.2)


def make_momiji(name="momiji_tree", seed=12):
    st = TreeStyle(depth=3, children=(2, 3), split=(0.35, 0.7), length_falloff=0.72, radius_falloff=0.62,
                   up=0.12, wiggle=0.22)
    return make_tree(name, seed, MAPLE, st, trunk_height=1.4, trunk_radius=0.13, limbs=2, limb_angle=0.4,
                     limb_length=1.6, cards_per_tip=3, card_size=1.3, card_spread=0.5,
                     bark_col=(0.5, 0.47, 0.42), multi_trunk=2, lean=0.25)


# --- Japanese black pine (kuromatsu): leaning trunk, flat cloud-pruned pads --------------------

def make_black_pine(name="black_pine", seed=21):
    rng = random.Random(seed)
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    # S-shaped leaning trunk
    pts, radii = [], []
    lean = Vector((1, 0.3, 0)).normalized()
    for i in range(9):
        t = i / 8
        z = -0.4 + t * 6.0
        sway = math.sin(t * math.pi * 1.3) * 0.9 * t
        pts.append(Vector((lean.x * sway, lean.y * sway, z)))
        radii.append(0.27 * (1 - 0.75 * t) + 0.035)
    tube(bm, uv, pts, radii, 10, seed, 0.2)
    pads = []
    heights = [0.38, 0.5, 0.6, 0.7, 0.8, 0.9]
    for i, h in enumerate(heights):
        idx = h * 8
        i0 = int(idx)
        p0 = pts[i0].lerp(pts[min(i0 + 1, 8)], idx - i0)
        r0 = radii[i0]
        az = i * 2.4 + rng.uniform(-0.4, 0.4)
        out = Vector((math.cos(az), math.sin(az), 0))
        length = (2.4 - 1.6 * h) * rng.uniform(0.85, 1.15) + 0.6
        mid = p0 + out * length * 0.5 + Vector((0, 0, rng.uniform(-0.1, 0.25)))
        end = p0 + out * length + Vector((0, 0, rng.uniform(0.0, 0.35)))
        tube(bm, uv, [p0, mid, end], [r0 * 0.55, r0 * 0.35, 0.03], 6, seed + i, 0.15)
        pads.append((end, 1.25 - 0.4 * h))
    pads.append((pts[-1] + Vector((0, 0, 0.2)), 1.05))
    wood = from_bmesh(name + "_wood", bm, BARK)
    paint(wood, bark_paint((0.4, 0.36, 0.33), ao_height=5.0))

    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    specs = []
    for c, s in pads:
        # flat, domed cloud: mostly horizontal cards plus a ring of tilted ones for thickness
        for k in range(9):
            off = Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), 0)) * 0.8 * s
            n = (Vector((0, 0, 1)) + rand_unit(rng) * 0.35).normalized()
            specs.append((c + off + Vector((0, 0, rng.uniform(0.1, 0.45) * s)), n, rand_unit(rng), 1.7 * s))
        for k in range(10):
            az = k * math.tau / 10 + rng.uniform(-0.3, 0.3)
            out = Vector((math.cos(az), math.sin(az), 0))
            n = (out + Vector((0, 0, rng.uniform(0.3, 1.2)))).normalized()
            specs.append((c + out * 0.95 * s + Vector((0, 0, rng.uniform(0.0, 0.3) * s)), n, rand_unit(rng), 1.4 * s))
    card_quads(bm, uv, specs)
    leaves = from_bmesh(name + "_leaves", bm, PINE)
    pad_centres = [c for c, s in pads]

    def nearest_pad(co):
        return min(pad_centres, key=lambda c: (c - co).length_squared) - Vector((0, 0, 0.5))
    outward_normals(leaves, nearest_pad)

    def pf(p, n):
        best = min(pad_centres, key=lambda c: (c - p).length_squared)
        k = 0.6 + 0.5 * max(0.0, min(1.0, (p.z - best.z + 0.15) / 0.45))
        return (k, k, k)
    paint(leaves, pf)
    print(f"  {name}: {len(specs)} cards")
    return join(name, [wood, leaves])


# --- Bamboo -------------------------------------------------------------------------------------

def make_bamboo(name="bamboo_grove", seed=31):
    rng = random.Random(seed)
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    stalks = []
    for i in range(11):
        a, r = rng.uniform(0, math.tau), math.sqrt(rng.random()) * 0.75
        base = Vector((math.cos(a) * r, math.sin(a) * r, -0.3))
        h = rng.uniform(6.0, 9.0)
        rad = rng.uniform(0.045, 0.075)
        bend = Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), 0)) * 0.08 + Vector((base.x, base.y, 0)) * 0.12
        pts, radii = [], []
        z = 0.0
        while z < h:
            t = z / h
            p = base + Vector((0, 0, z)) + bend * (t * t * h)
            # little bulge at each node
            pts += [p, p + Vector((0, 0, 0.03))]
            radii += [rad * (1 - 0.35 * t) * 1.12, rad * (1 - 0.35 * t)]
            z += rng.uniform(0.3, 0.4) * (1 + 0.6 * t)
        tube(bm, uv, pts, radii, 5, i, 0.0)
        stalks.append((pts, h))
    stalk_obj = from_bmesh(name + "_stalks", bm, BAMBOO_STALK)

    def sp(p, n):
        t = max(0.0, min(1.0, p.z / 8.0))
        k = (0.85 + 0.15 * noise.noise(p * 3.0)) * (0.7 + 0.3 * min(1.0, (p.z + 0.3) / 1.5))
        return ((0.42 + 0.15 * t) * k, (0.55 + 0.08 * t) * k, 0.2 * k)
    paint(stalk_obj, sp)

    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    specs = []
    for pts, h in stalks:
        for p in pts[::2]:
            if p.z < h * 0.4 or rng.random() > 0.85:
                continue
            az = rng.uniform(0, math.tau)
            out = Vector((math.cos(az), math.sin(az), 0))
            n = (out.cross(Vector((0, 0, 1))) + Vector((0, 0, rng.uniform(-0.3, 0.3)))).normalized()
            size = rng.uniform(1.2, 1.7)
            # card hangs from the stalk: its top edge at the node
            c = p + out * size * 0.45 - Vector((0, 0, size * 0.35))
            specs.append((c, n, Vector((0, 0, 1)) + out * 0.3, size))
    card_quads(bm, uv, specs)
    leaves = from_bmesh(name + "_leaves", bm, BAMBOO_LEAVES)
    outward_normals(leaves, lambda co: Vector((0, 0, co.z - 1.0)))
    paint(leaves, lambda p, n: tuple([0.75 + 0.3 * min(1.0, p.z / 9.0)] * 3))
    print(f"  {name}: {len(specs)} cards")
    return join(name, [stalk_obj, leaves])


# --- Azalea bush (tsutsuji) ----------------------------------------------------------------------

def make_azalea(name="azalea_bush", seed=41):
    rng = random.Random(seed)
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    specs = []
    for k in range(34):
        d = rand_unit(rng)
        d.z = abs(d.z) * 0.9 + 0.1
        d.normalize()
        c = Vector((d.x * 0.75, d.y * 0.75, d.z * 0.6)) * rng.uniform(0.75, 1.0) + Vector((0, 0, 0.05))
        n = (d + rand_unit(rng) * 0.4).normalized()
        specs.append((c, n, rand_unit(rng), rng.uniform(0.6, 0.8)))
    card_quads(bm, uv, specs)
    o = from_bmesh(name, bm, AZALEA)
    outward_normals(o, lambda co: Vector((0, 0, -0.2)))
    paint(o, foliage_paint(Vector((0, 0, 0.25)), 0.8, 0.5, 1.05))
    return o


# --- Rocks --------------------------------------------------------------------------------------

def rock_paint(base):
    def f(p, n):
        k = 0.8 + 0.25 * (0.5 + 0.5 * noise.noise(p * 2.3))
        moss = max(0.0, n.z - 0.5) * 1.8 * (0.5 + 0.5 * noise.noise(p * 1.1 + Vector((5, 5, 5))))
        c = [base[i] * k for i in range(3)]
        t = min(1.0, moss)
        return tuple(c[i] * (1 - t) + (0.3, 0.4, 0.16)[i] * t for i in range(3))
    return f


def make_rock(name, seed, size=(1.5, 1.1, 1.1)):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=2, radius=1.0)
    o = from_bmesh(name, bm, ROCK)
    off = Vector((seed * 13.1, seed * 7.7, seed * 3.3))
    for v in o.data.vertices:
        co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
        co += v.normal * noise.noise(co * 1.2 + off) * 0.25 * min(size)
        co += v.normal * noise.noise(co * 3.5 + off) * 0.06 * min(size)
        co.z = max(co.z, -size[2] * 0.35)
        co.z += size[2] * 0.2
        v.co = co
    shade(o, False)
    paint(o, rock_paint((0.75, 0.74, 0.7)))
    return o


def make_rock_cluster(name="rocks_small", seed=51):
    rng = random.Random(seed)
    rocks = []
    for i in range(4):
        s = rng.uniform(0.22, 0.45)
        r = make_rock("r", seed + i * 5, (s * 1.3, s, s * 0.75))
        r.location = (rng.uniform(-0.6, 0.6), rng.uniform(-0.6, 0.6), 0)
        r.rotation_euler = (0, 0, rng.uniform(0, math.tau))
        apply_transforms(r)
        rocks.append(r)
    return join(name, rocks)


# --- Stump, log, petals ---------------------------------------------------------------------------

def make_stump(name="tree_stump", seed=61):
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    tube(bm, uv, [Vector((0, 0, -0.3)), Vector((0, 0, 0)), Vector((0, 0, 0.35)), Vector((0, 0, 0.5))],
         [0.5, 0.42, 0.36, 0.34], 12, seed, 0.15)
    o = from_bmesh(name, bm, BARK)

    def f(p, n):
        if n.z > 0.8 and p.z > 0.4:
            ring = 0.5 + 0.5 * math.sin(math.hypot(p.x, p.y) * 55)
            return (0.78 - 0.1 * ring, 0.62 - 0.1 * ring, 0.45 - 0.06 * ring)
        return bark_paint((0.45, 0.36, 0.3), moss=0.6)(p, n)
    paint(o, f)
    return o


def make_log(name="fallen_log", seed=71):
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    pts = [Vector(p) for p in ((-1.6, 0, 0.22), (-0.5, 0.05, 0.25), (0.6, -0.05, 0.24), (1.6, 0, 0.2))]
    rings = tube(bm, uv, pts, [0.3, 0.29, 0.27, 0.25], 10, seed, 0.12)
    bm.faces.new(list(reversed(rings[0])))
    o = from_bmesh(name, bm, BARK)

    def f(p, n):
        if abs(n.x) > 0.85:
            ring = 0.5 + 0.5 * math.sin(math.hypot(p.y, p.z - 0.22) * 55)
            return (0.75 - 0.1 * ring, 0.6 - 0.1 * ring, 0.42 - 0.05 * ring)
        return bark_paint((0.42, 0.34, 0.28), moss=1.0)(p, n)
    paint(o, f)
    for v in o.data.vertices:
        v.co.z -= 0.05
    return o


def make_petals(name="fallen_petals", seed=81):
    rng = random.Random(seed)
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    specs = []
    for k in range(3):
        c = Vector((rng.uniform(-0.6, 0.6), rng.uniform(-0.6, 0.6), 0.03 + 0.005 * k))
        specs.append((c, Vector((0, 0, 1)), Vector((math.cos(k * 2.1), math.sin(k * 2.1), 0)), rng.uniform(1.4, 2.0)))
    card_quads(bm, uv, specs)
    o = from_bmesh(name, bm, PETALS)
    paint(o, lambda p, n: (1, 1, 1))
    return o


# --- Stone lantern (kasuga-doro) ----------------------------------------------------------------

def prism(bm, sides, r0, r1, z0, z1, rot=0.0, centre=Vector((0, 0, 0)), caps=True):
    lo, hi = [], []
    for k in range(sides):
        a = rot + math.tau * k / sides
        d = Vector((math.cos(a), math.sin(a), 0))
        lo.append(bm.verts.new(centre + d * r0 + Vector((0, 0, z0))))
        hi.append(bm.verts.new(centre + d * r1 + Vector((0, 0, z1))))
    for k in range(sides):
        k2 = (k + 1) % sides
        bm.faces.new((lo[k], lo[k2], hi[k2], hi[k]))
    if caps:
        bm.faces.new(list(reversed(lo)))
        bm.faces.new(hi)


def rings_mesh(bm, rings, sides, rot=0.0, corner_lift=None):
    """Lathe through (radius, z) rings; corner_lift(k, ring_idx) -> (dr, dz) for upturned eaves."""
    vs = []
    for ri, (r, z) in enumerate(rings):
        ring = []
        for k in range(sides):
            a = rot + math.tau * k / sides
            dr, dz = corner_lift(k, ri) if corner_lift else (0, 0)
            ring.append(bm.verts.new(Vector((math.cos(a) * (r + dr), math.sin(a) * (r + dr), z + dz))))
        vs.append(ring)
    for i in range(len(vs) - 1):
        for k in range(sides):
            k2 = (k + 1) % sides
            bm.faces.new((vs[i][k], vs[i][k2], vs[i + 1][k2], vs[i + 1][k]))
    bm.faces.new(list(reversed(vs[0])))
    bm.faces.new(vs[-1])


def make_lantern(name="stone_lantern", seed=91):
    bm = bmesh.new()
    hexa = math.pi / 6
    prism(bm, 6, 0.42, 0.36, -0.2, 0.16, hexa)              # kiso (base)
    prism(bm, 6, 0.3, 0.2, 0.16, 0.24, hexa)
    prism(bm, 12, 0.12, 0.1, 0.24, 0.95)                    # sao (pillar)
    prism(bm, 12, 0.14, 0.14, 0.55, 0.61)                   # pillar band
    prism(bm, 6, 0.16, 0.37, 0.95, 1.08, hexa)              # chudai (platform)
    prism(bm, 6, 0.37, 0.35, 1.08, 1.14, hexa)
    prism(bm, 6, 0.3, 0.3, 1.14, 1.17, hexa)                # firebox floor
    for k in range(6):                                      # firebox corner posts
        a = hexa + math.tau * k / 6
        c = Vector((math.cos(a), math.sin(a), 0)) * 0.25
        prism(bm, 4, 0.045, 0.045, 1.17, 1.46, a + math.pi / 4, c)
    prism(bm, 6, 0.3, 0.3, 1.46, 1.5, hexa)                 # firebox ceiling

    def eave(k, ri):
        corner = 1.0 if k % 2 == 0 else 0.0
        return [(0, 0), (0.07 * corner, 0.07 * corner), (0.07 * corner, 0.08 * corner), (0.02 * corner, 0.03 * corner), (0, 0)][ri]
    rings_mesh(bm, [(0.34, 1.5), (0.58, 1.55), (0.58, 1.61), (0.32, 1.74), (0.09, 1.84)], 12, hexa, eave)  # kasa (roof)
    prism(bm, 12, 0.09, 0.07, 1.84, 1.9)
    bm2 = bmesh.new()
    bmesh.ops.create_uvsphere(bm2, u_segments=12, v_segments=8, radius=0.1)
    for v in bm2.verts:
        v.co.z *= 1.1
        if v.co.z > 0.05:
            v.co.x *= 1 - (v.co.z - 0.05) * 6
            v.co.y *= 1 - (v.co.z - 0.05) * 6
        v.co.z += 1.98
    stone = from_bmesh(name, bm, STONE)
    jewel = from_bmesh("hoju", bm2, STONE)
    o = join(name, [stone, jewel])
    shade(o, False)

    def f(p, n):
        k = 0.85 + 0.15 * noise.noise(p * 4.0)
        ao = 0.65 + 0.35 * min(1.0, max(0.0, (p.z + 0.2) / 0.8))
        c = [0.66 * k * ao, 0.65 * k * ao, 0.61 * k * ao]
        moss = max(0.0, n.z - 0.4) * (0.4 + 0.6 * noise.noise(p * 2.5 + Vector((3, 1, 2))))
        if p.z > 1.5:
            moss *= 1.4
        m = min(1.0, moss)
        return tuple(c[i] * (1 - m) + (0.32, 0.4, 0.17)[i] * m for i in range(3))
    paint(o, f)
    bm = bmesh.new()
    prism(bm, 6, 0.19, 0.19, 1.19, 1.42, hexa)              # the light inside
    glow = from_bmesh("glow", bm, GLOW)
    paint(glow, lambda p, n: (1, 1, 1))
    return join(name, [o, glow])


# --- Torii ---------------------------------------------------------------------------------------

def beam(bm, x0, x1, z, height, depth, sori=0.0, segments=10, flare=0.0):
    """Horizontal beam along X, curving up by `sori` at the ends (kasagi)."""
    rings = []
    for i in range(segments + 1):
        x = x0 + (x1 - x0) * i / segments
        t = (2 * (x - x0) / (x1 - x0) - 1)
        lift = sori * t * t
        h = height * (1 + flare * abs(t) ** 3)
        ring = [bm.verts.new(Vector((x, y, z + lift + zz))) for y, zz in ((-depth / 2, 0), (depth / 2, 0), (depth / 2, h), (-depth / 2, h))]
        rings.append(ring)
    for i in range(segments):
        for k in range(4):
            k2 = (k + 1) % 4
            bm.faces.new((rings[i][k], rings[i][k2], rings[i + 1][k2], rings[i + 1][k]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])


def make_torii(name="torii", seed=101):
    red = (0.82, 0.2, 0.09)
    black = (0.07, 0.065, 0.06)
    parts = []
    bm = bmesh.new()
    for sx in (-1, 1):
        prism(bm, 14, 0.2, 0.17, -0.4, 4.25, 0, Vector((sx * 1.75, 0, 0)))      # hashira (pillars)
    beam(bm, -2.25, 2.25, 3.45, 0.26, 0.16)                                    # nuki
    beam(bm, -0.11, 0.11, 3.7, 0.55, 0.12, segments=1)                         # gakuzuka (centre strut)
    beam(bm, -2.7, 2.7, 4.22, 0.22, 0.3, sori=0.12)                            # shimaki
    o = from_bmesh("red", bm, PAINT)
    paint(o, lambda p, n: tuple(c * (0.75 + 0.25 * min(1.0, (p.z + 0.4) / 2.0)) for c in red))
    parts.append(o)
    bm = bmesh.new()
    beam(bm, -3.05, 3.05, 4.44, 0.24, 0.44, sori=0.3, segments=16, flare=0.6)  # kasagi (black top)
    for sx in (-1, 1):
        prism(bm, 14, 0.25, 0.23, -0.4, 0.35, 0, Vector((sx * 1.75, 0, 0)))    # kamebara (base collars)
    o = from_bmesh("black", bm, PAINT)
    paint(o, lambda p, n: black)
    parts.append(o)
    o = join(name, parts)
    shade(o, False)
    return o


# --- Stone props --------------------------------------------------------------------------------

def stone_paint(base=(0.66, 0.65, 0.61), moss_amount=1.0):
    def f(p, n):
        k = 0.85 + 0.15 * noise.noise(p * 4.0)
        ao = 0.7 + 0.3 * min(1.0, max(0.0, (p.z + 0.1) / 0.6))
        c = [base[i] * k * ao for i in range(3)]
        m = moss_amount * max(0.0, n.z - 0.4) * (0.4 + 0.6 * noise.noise(p * 2.5 + Vector((3, 1, 2))))
        m = min(1.0, m)
        return tuple(c[i] * (1 - m) + (0.32, 0.4, 0.17)[i] * m for i in range(3))
    return f


def sphere(bm, centre, r, squash=(1, 1, 1), segs=(12, 8)):
    res = bmesh.ops.create_uvsphere(bm, u_segments=segs[0], v_segments=segs[1], radius=r)
    for v in res["verts"]:
        v.co = Vector((v.co.x * squash[0], v.co.y * squash[1], v.co.z * squash[2])) + Vector(centre)


def make_jizo(name="jizo", seed=111):
    """Jizo statue: little stone monk with a red bib and knitted cap."""
    bm = bmesh.new()
    prism(bm, 8, 0.32, 0.3, -0.2, 0.12, math.pi / 8)                   # pedestal
    prism(bm, 10, 0.2, 0.17, 0.12, 0.62)                                # robe
    sphere(bm, (0, 0, 0.62), 0.17, (1, 0.95, 0.6))                      # shoulders
    sphere(bm, (0, 0, 0.8), 0.13, (1, 1, 1.1))                          # head
    sphere(bm, (0, -0.12, 0.42), 0.05)                                  # hands (praying)
    o = from_bmesh(name, bm, STONE)
    shade(o, True)
    paint(o, stone_paint((0.68, 0.67, 0.63), 0.6))
    bm = bmesh.new()
    # bib: a flattened cone over the chest, and a cap
    res = bmesh.ops.create_cone(bm, cap_ends=True, segments=12, radius1=0.24, radius2=0.12, depth=0.24)
    for v in res["verts"]:
        v.co.y = v.co.y * 0.9 - 0.02
        v.co.z += 0.5
    sphere(bm, (0, 0, 0.86), 0.135, (1, 1, 0.8))
    cloth = from_bmesh("cloth", bm, PAINT)
    shade(cloth, True)
    paint(cloth, lambda p, n: (0.78, 0.12, 0.1))
    return join(name, [o, cloth])


def make_pagoda(name="stone_pagoda", seed=121):
    """Gorinto / five-tier stone pagoda (sekito)."""
    bm = bmesh.new()
    prism(bm, 4, 0.5, 0.46, -0.25, 0.25, math.pi / 4)                  # base block
    z = 0.25
    for i in range(5):
        r = 0.36 - i * 0.04
        prism(bm, 4, r * 0.62, r * 0.6, z, z + 0.16, math.pi / 4)        # body
        z += 0.16
        prism(bm, 4, r * 1.25, r * 1.1, z, z + 0.05, math.pi / 4)        # roof eaves
        prism(bm, 4, r * 1.1, r * 0.55, z + 0.05, z + 0.16, math.pi / 4) # roof slope
        z += 0.16
    prism(bm, 8, 0.05, 0.04, z, z + 0.25)                               # sorin spire
    sphere(bm, (0, 0, z + 0.32), 0.08, (1, 1, 1.3))
    o = from_bmesh(name, bm, STONE)
    shade(o, False)
    paint(o, stone_paint((0.6, 0.6, 0.57), 1.2))
    return o


def make_tsukubai(name="tsukubai", seed=131):
    """Stone water basin with a bamboo spout (kakei)."""
    rng = random.Random(seed)
    bm = bmesh.new()
    rings_mesh(bm, [(0.42, -0.2), (0.48, 0.2), (0.44, 0.42), (0.3, 0.42), (0.27, 0.3)], 14)
    sphere(bm, (0.75, 0.3, 0.0), 0.28, (1.2, 1, 0.7))                   # front stones
    sphere(bm, (-0.7, 0.4, 0.0), 0.22, (1, 1.2, 0.8))
    sphere(bm, (0.1, 0.85, 0.05), 0.3, (1.3, 1, 0.9))
    o = from_bmesh(name, bm, STONE)
    shade(o, False)
    paint(o, stone_paint((0.55, 0.56, 0.53), 1.5))
    bm = bmesh.new()
    prism(bm, 12, 0.29, 0.29, 0.3, 0.34)                                # water surface
    water = from_bmesh("water", bm, PAINT)
    paint(water, lambda p, n: (0.12, 0.2, 0.22))
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    tube(bm, uv, [Vector((0, -0.75, -0.2)), Vector((0, -0.75, 0.75))], [0.045, 0.045], 8, 1, 0.0)
    tube(bm, uv, [Vector((0, -0.8, 0.7)), Vector((0, -0.15, 0.62))], [0.03, 0.03], 8, 2, 0.0)
    pipe = from_bmesh("kakei", bm, BAMBOO_STALK)
    paint(pipe, lambda p, n: (0.55, 0.6, 0.3))
    # a wooden ladle resting on the basin
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    tube(bm, uv, [Vector((-0.35, 0.05, 0.44)), Vector((0.3, -0.05, 0.44))], [0.012, 0.012], 6, 3, 0.0)
    prism(bm, 10, 0.06, 0.06, 0.4, 0.5, 0, Vector((0.32, -0.05, 0)))
    ladle = from_bmesh("ladle", bm, PAINT)
    paint(ladle, lambda p, n: (0.75, 0.6, 0.4))
    return join(name, [o, water, pipe, ladle])


def make_stone_bench(name="stone_bench", seed=141):
    bm = bmesh.new()
    for x in (-0.55, 0.55):
        prism(bm, 4, 0.2, 0.18, -0.2, 0.36, math.pi / 4, Vector((x, 0, 0)))
    o = from_bmesh(name, bm, STONE)
    for v in o.data.vertices:
        v.co.y *= 1.4
    bm = bmesh.new()
    prism(bm, 4, 1.0, 1.0, 0.36, 0.48, math.pi / 4)
    top = from_bmesh("top", bm, STONE)
    for v in top.data.vertices:
        v.co.x *= 1.15
        v.co.y *= 0.36
    o = join(name, [o, top])
    shade(o, False)
    paint(o, stone_paint((0.62, 0.61, 0.58), 0.7))
    return o


def make_stele(name="stone_stele", seed=151):
    """Ishibumi: an upright memorial stone on a two-step base, with carved lines."""
    bm = bmesh.new()
    prism(bm, 4, 0.75, 0.7, -0.3, 0.15, math.pi / 4)
    prism(bm, 4, 0.55, 0.5, 0.15, 0.35, math.pi / 4)
    o = from_bmesh(name, bm, STONE)
    bm = bmesh.new()
    prism(bm, 4, 0.42, 0.38, 0.35, 1.9, math.pi / 4)
    slab = from_bmesh("slab", bm, STONE)
    for v in slab.data.vertices:
        v.co.y *= 0.35
        if v.co.z > 1.8:
            v.co.z += 0.12 * (1 - abs(v.co.x) / 0.3)
    o = join(name, [o, slab])
    shade(o, False)
    paint(o, stone_paint((0.45, 0.46, 0.45), 0.8))
    bm = bmesh.new()
    for k in range(5):                                                  # carved inscription
        prism(bm, 4, 0.03, 0.03, 0.6 + k * 0.05, 0.6 + k * 0.05 + 0.04, math.pi / 4, Vector((0.0, -0.105, 0.0)))
        prism(bm, 4, 0.03, 0.03, 1.0 + k * 0.12, 1.0 + k * 0.12 + 0.08, math.pi / 4, Vector((0.0, -0.105, 0.0)))
    carve = from_bmesh("carve", bm, PAINT)
    paint(carve, lambda p, n: (0.15, 0.15, 0.15))
    return join(name, [o, carve])


# --- Build -----------------------------------------------------------------------------------------

MODELS = [
    make_sakura("sakura_tree", 3, 1.0),
    make_sakura("sakura_tree_b", 8, 1.15, weeping=True),
    make_momiji("momiji_tree", 12),
    make_black_pine("black_pine", 21),
    make_bamboo("bamboo_grove", 31),
    make_azalea("azalea_bush", 41),
    make_rock("rock_large", 11),
    make_rock_cluster("rocks_small", 51),
    make_stump("tree_stump", 61),
    make_log("fallen_log", 71),
    make_petals("fallen_petals", 81),
    make_lantern("stone_lantern", 91),
    make_torii("torii", 101),
    make_jizo("jizo", 111),
    make_pagoda("stone_pagoda", 121),
    make_tsukubai("tsukubai", 131),
    make_stone_bench("stone_bench", 141),
    make_stele("stone_stele", 151),
]

os.makedirs(OUT, exist_ok=True)
for o in MODELS:
    bpy.ops.object.select_all(action="DESELECT")
    o.select_set(True)
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    kw = dict(filepath=os.path.join(OUT, o.name + ".glb"), use_selection=True, export_format="GLB",
              export_apply=True, export_yup=True, export_materials="EXPORT", export_normals=True,
              export_image_format="NONE")
    try:
        bpy.ops.export_scene.gltf(**kw, export_vertex_color="ACTIVE")
    except TypeError:
        bpy.ops.export_scene.gltf(**kw, export_colors=True)
    print("exported", o.name, len(o.data.polygons), "faces")

bpy.ops.wm.save_as_mainfile(filepath=os.path.join(ROOT, "blender/environment_models.blend"))

# --- Preview -----------------------------------------------------------------------------------------
if PREVIEW:
    x = 0.0
    for o in MODELS:
        w = o.dimensions.x
        o.location.x = x + w / 2
        x += w + 0.8
    sc = scene
    sc.render.engine = "BLENDER_EEVEE"
    sc.render.resolution_x = 2400
    sc.render.resolution_y = 700
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = x + 1
    cam.location = (x / 2, -40, 4.5)
    cam.rotation_euler = (math.radians(86), 0, 0)
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy = 4.0
    sun.rotation_euler = (math.radians(50), 0, math.radians(30))
    sc.collection.objects.link(sun)
    world = bpy.data.worlds.new("w")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.55, 0.65, 0.8, 1)
    world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.8
    sc.world = world
    sc.render.filepath = PREVIEW
    bpy.ops.render.render(write_still=True)
