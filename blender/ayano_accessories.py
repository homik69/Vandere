"""Builds Ayano's outfit accessories around the imported model and exports
each one as its own .glb in SKELETON space (Godot attaches them to the
"head neck upper" bone and cancels the bone's rest transform).

Run:  Blender -b --factory-startup --python blender/ayano_accessories.py -- [render_dir]
Also saves blender/ayano_accessories.blend so the meshes can be tweaked by hand.
"""
import bpy, bmesh, math, sys, os
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
GLB = os.path.join(ROOT, "main/resources/models/ayano/ayane.glb")
OUT = os.path.join(ROOT, "main/resources/models/ayano/accessories")
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
RENDER_DIR = argv[0] if argv else None

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=GLB)
for o in list(bpy.data.objects):
    if o.name.startswith("Icosphere"):
        bpy.data.objects.remove(o)
arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
body = next(o for o in bpy.data.objects if o.type == "MESH" and o.parent == arm)

# BVH of the posed (rest) body in world space, for snapping accessories to the head.
dg = bpy.context.evaluated_depsgraph_get()
ev = body.evaluated_get(dg)
bm = bmesh.new(); bm.from_object(ev, dg); bm.transform(body.matrix_world)
bvh = BVHTree.FromBMesh(bm)

def bone_world(name):
    return arm.matrix_world @ arm.data.bones[name].head_local

def surface(origin, direction):
    """First body hit from `origin` along `direction` (world)."""
    hit = bvh.ray_cast(Vector(origin), Vector(direction).normalized(), 2.0)
    return hit[0]

HEAD = bone_world("head neck upper")
EYE_L = bone_world("head eyeball left")
EYE_R = bone_world("head eyeball right")
# Front of the face at eye height (character faces -Y in Blender).
eye_z = EYE_L.z
face_front = surface((EYE_L.x, -1.0, eye_z), (0, 1, 0))
top = surface((0, 0.0, 3.0), (0, 0, -1))
print("head bone", HEAD, "eye", EYE_L, "face front", face_front, "top", top)

def mat(name, rgb, rough=0.5, metal=0.0):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    p = m.node_tree.nodes["Principled BSDF"]
    p.inputs["Base Color"].default_value = (*rgb, 1)
    p.inputs["Roughness"].default_value = rough
    p.inputs["Metallic"].default_value = metal
    m.diffuse_color = (*rgb, 1)
    return m

def new_obj(name, bm_):
    me = bpy.data.meshes.new(name)
    bm_.to_mesh(me); bm_.free()
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    return o

def join(name, objs):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    objs[0].name = name
    objs[0].data.name = name
    return objs[0]

def shade_smooth(o, angle=50):
    for p in o.data.polygons:
        p.use_smooth = True
    try:
        o.data.set_sharp_from_angle(angle=math.radians(angle))
    except Exception:
        pass

def torus(name, center, major, minor, rot=Matrix(), segs=32, rsegs=8, material=None, scale=(1, 1, 1)):
    bpy.ops.mesh.primitive_torus_add(major_radius=major, minor_radius=minor, major_segments=segs, minor_segments=rsegs)
    o = bpy.context.active_object; o.name = name
    o.scale = scale; bpy.ops.object.transform_apply(scale=True)
    o.matrix_world = Matrix.Translation(center) @ rot
    if material: o.data.materials.append(material)
    return o

def tube_along(name, points, radius, material=None, sides=8):
    """A smooth tube through `points` (world), via a curve converted to mesh."""
    cu = bpy.data.curves.new(name, "CURVE"); cu.dimensions = "3D"
    sp = cu.splines.new("POLY"); sp.points.add(len(points) - 1)
    for i, p in enumerate(points):
        sp.points[i].co = (*p, 1)
    cu.bevel_depth = radius; cu.bevel_resolution = sides // 4; cu.use_fill_caps = True
    o = bpy.data.objects.new(name, cu); bpy.context.scene.collection.objects.link(o)
    bpy.context.view_layer.objects.active = o; o.select_set(True)
    bpy.ops.object.convert(target="MESH")
    o = bpy.context.active_object
    if material: o.data.materials.append(material)
    return o

ACCESSORIES = []

# --- Glasses --------------------------------------------------------------------
def make_glasses():
    frame = mat("Frame", (0.05, 0.05, 0.06), 0.35)
    lens = mat("Lens", (0.8, 0.9, 1.0), 0.05)
    lens.blend_method = "BLEND" if hasattr(lens, "blend_method") else None
    y = face_front.y - 0.012
    rim_r = 0.019
    parts = []
    for s, eye in ((1, EYE_L), (-1, EYE_R)):
        cx = s * max(abs(eye.x) * 1.0, 0.034)
        c = Vector((cx, y, eye_z - 0.002))
        parts.append(torus("rim", c, rim_r, 0.0018, Matrix.Rotation(math.radians(90), 4, "X"), material=frame, scale=(1.08, 0.9, 1)))
        # Lens disc
        bpy.ops.mesh.primitive_circle_add(vertices=24, radius=rim_r * 0.98, fill_type="NGON", location=c, rotation=(math.radians(90), 0, 0))
        l = bpy.context.active_object; l.scale = (1.08, 0.9, 1); bpy.ops.object.transform_apply(scale=True)
        l.data.materials.append(lens); parts.append(l)
        # Temple arm: from the rim's outer edge back along the side of the head to the ear.
        outer = Vector((s * (abs(cx) + rim_r * 1.05), y, eye_z + 0.004))
        side = surface((s * 1.0, y + 0.06, eye_z), (-s, 0, 0))
        side_x = (side.x + s * 0.006) if side else s * 0.085
        ear = surface((s * 1.0, y + 0.13, eye_z - 0.01), (-s, 0, 0))
        ear_x = (ear.x + s * 0.004) if ear else side_x
        pts = [outer, Vector((side_x, y + 0.02, eye_z + 0.004)), Vector((side_x, y + 0.07, eye_z + 0.002)),
               Vector((ear_x, y + 0.12, eye_z - 0.008)), Vector((ear_x - s * 0.004, y + 0.135, eye_z - 0.025))]
        parts.append(tube_along("temple", pts, 0.0016, frame))
    bridge = [Vector((0.034 - rim_r * 1.0, y, eye_z + 0.003)), Vector((0, y - 0.002, eye_z + 0.008)), Vector((-0.034 + rim_r * 1.0, y, eye_z + 0.003))]
    parts.append(tube_along("bridge", bridge, 0.0017, frame))
    o = join("glasses", parts); shade_smooth(o)
    return o

# --- Cat-ear headband ---------------------------------------------------------------
def make_cat_ears():
    band = mat("Band", (0.08, 0.08, 0.09), 0.4)
    inner = mat("EarInner", (0.95, 0.6, 0.7), 0.6)
    parts = []
    # Arc over the head, hugging the hair: sample the hair surface around an arc.
    center = Vector((0, -0.005, top.z - 0.11))
    pts = []
    for i in range(17):
        a = math.radians(-78 + 156 * i / 16)
        d = Vector((math.sin(a), 0.0, math.cos(a)))
        hit = surface(center + d * 0.5, -d)
        p = hit + d * 0.006 if hit else center + d * 0.13
        pts.append(p)
    parts.append(tube_along("band", pts, 0.004, band))
    for s in (1, -1):
        a = math.radians(s * 38)
        d = Vector((math.sin(a), 0.0, math.cos(a)))
        base = surface(center + d * 0.5, -d) + d * 0.004
        ear = bmesh.new()
        # Triangular, slightly cupped ear: outer shell + pink inner face.
        w, h, t = 0.032, 0.055, 0.010
        right = Vector((math.cos(a), 0, -math.sin(a))) # along the head surface, sideways
        verts = [base - right * w - Vector((0, t, 0)), base + right * w - Vector((0, t, 0)), base + right * w + Vector((0, t, 0)), base - right * w + Vector((0, t, 0)),
                 base + d * h + right * w * 0.25 * s + Vector((0, 0.004, 0))]
        vs = [ear.verts.new(v) for v in verts]
        for f in ((0, 1, 4), (1, 2, 4), (2, 3, 4), (3, 0, 4), (3, 2, 1, 0)):
            ear.faces.new([vs[i] for i in f])
        o = new_obj("ear", ear); o.data.materials.append(band); parts.append(o)
        # inner pink face, just in front of the front face
        e2 = bmesh.new()
        fwd = Vector((0, -t - 0.0012, 0))
        iv = [base - right * w * 0.6 + fwd + d * 0.008, base + right * w * 0.6 + fwd + d * 0.008, base + d * h * 0.78 + right * w * 0.2 * s + fwd * 0.5]
        e2.faces.new([e2.verts.new(v) for v in iv])
        o = new_obj("ear_inner", e2); o.data.materials.append(inner); parts.append(o)
    o = join("cat_ears", parts); shade_smooth(o, 35)
    return o

# --- Ribbon bow at the base of the ponytail ----------------------------------------------
def make_bow():
    ribbon = mat("Ribbon", (0.7, 0.05, 0.1), 0.5)
    base = bone_world("head hair back 1")
    back = surface(Vector((0, 1.0, base.z + 0.005)), (0, -1, 0))
    c = (back if back else base) + Vector((0, 0.012, 0.005))
    parts = []
    for s in (1, -1):
        # Each loop: a flattened torus tilted outward.
        # Each loop: a puffy, pinched teardrop (sphere squashed flat, narrow at the knot).
        bpy.ops.mesh.primitive_uv_sphere_add(segments=24, ring_count=12, radius=1.0)
        loop = bpy.context.active_object
        for v in loop.data.vertices:
            x, y, z = v.co
            pinch = 0.45 + 0.55 * (x + 1.0) / 2.0  # thin at x=-1 (knot side), full at x=+1
            v.co = Vector((x * 0.045 + 0.045, y * 0.012 * pinch, z * 0.03 * pinch))
        loop.matrix_world = Matrix.Translation(c + Vector((0, 0.004, 0.004))) @ Matrix.Scale(s, 4, Vector((1, 0, 0))) @ Matrix.Rotation(math.radians(14), 4, "Y")
        loop.data.materials.append(ribbon)
        parts.append(loop)
        tail = tube_along("tail", [c + Vector((s * 0.008, 0.008, -0.01)), c + Vector((s * 0.028, 0.02, -0.05)), c + Vector((s * 0.04, 0.03, -0.095))], 0.009, ribbon)
        tail.scale = (1, 0.45, 1); parts.append(tail)
    bpy.ops.mesh.primitive_uv_sphere_add(segments=16, ring_count=8, radius=0.016, location=c + Vector((0, 0.006, 0)))
    knot = bpy.context.active_object; knot.scale = (1.0, 0.7, 1.15); knot.data.materials.append(ribbon); parts.append(knot)
    for p in parts:
        bpy.context.view_layer.objects.active = p; p.select_set(True)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    o = join("hair_bow", parts); shade_smooth(o)
    return o

# --- Beret -------------------------------------------------------------------------
def make_beret():
    felt = mat("Felt", (0.15, 0.15, 0.35), 0.9)
    c = Vector((0.02, 0.02, top.z - 0.058))
    bpy.ops.mesh.primitive_uv_sphere_add(segments=32, ring_count=16, radius=1.0, location=(0, 0, 0))
    o = bpy.context.active_object; o.name = "beret"
    # Squash into a puffy disc, then flatten the underside into a rim.
    for v in o.data.vertices:
        x, y, z = v.co
        z = z * 0.36 if z > 0 else z * 0.1
        v.co = Vector((x * 0.125, y * 0.13, z * 0.125))
    o.matrix_world = Matrix.Translation(c) @ Matrix.Rotation(math.radians(-14), 4, "Y") @ Matrix.Rotation(math.radians(2), 4, "X")
    bpy.ops.mesh.primitive_cylinder_add(vertices=8, radius=0.005, depth=0.016, location=c + Vector((-0.004, 0.0, 0.048)))
    stem = bpy.context.active_object
    o.data.materials.append(felt); stem.data.materials.append(felt)
    o = join("beret", [o, stem]); shade_smooth(o, 60)
    return o

# --- Flower hair clip --------------------------------------------------------------------
def make_flower_clip():
    petal_m = mat("Petal", (1.0, 0.75, 0.85), 0.6)
    heart_m = mat("FlowerHeart", (1.0, 0.85, 0.2), 0.5)
    d = Vector((0.75, -0.25, 0.6)).normalized()  # upper left side of the head, slightly forward
    centre = Vector((0, 0.0, top.z - 0.09))
    pos = surface(centre + d * 0.6, -d) + d * 0.006
    parts = []
    up = d
    side = up.cross(Vector((0, -1, 0))).normalized()
    fwd = side.cross(up).normalized()
    for i in range(5):
        a = math.tau * i / 5
        off = (side * math.cos(a) + fwd * math.sin(a)) * 0.02
        bpy.ops.mesh.primitive_uv_sphere_add(segments=12, ring_count=6, radius=1.0, location=(0, 0, 0))
        p = bpy.context.active_object
        p.scale = (0.016, 0.011, 0.005)
        bpy.ops.object.transform_apply(scale=True)
        m = Matrix((side, fwd, up)).transposed().to_4x4()
        p.matrix_world = Matrix.Translation(pos + off) @ m @ Matrix.Rotation(a, 4, "Z")
        p.data.materials.append(petal_m); parts.append(p)
    bpy.ops.mesh.primitive_uv_sphere_add(segments=12, ring_count=6, radius=0.009, location=pos + up * 0.005)
    h = bpy.context.active_object; h.data.materials.append(heart_m); parts.append(h)
    o = join("flower_clip", parts); shade_smooth(o)
    return o

ACCESSORIES = [make_glasses(), make_cat_ears(), make_bow(), make_beret(), make_flower_clip()]

# --- Export ------------------------------------------------------------------------------
os.makedirs(OUT, exist_ok=True)
to_skel = arm.matrix_world.inverted()
for o in ACCESSORIES:
    bpy.ops.object.select_all(action="DESELECT")
    o.select_set(True); bpy.context.view_layer.objects.active = o
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    world_copy = o.data.copy()
    o.data.transform(to_skel)  # world -> armature (skeleton) space
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, o.name + ".glb"), use_selection=True, export_format="GLB",
                              export_apply=True, export_yup=True, export_materials="EXPORT")
    o.data = world_copy  # back to world space for the preview / .blend
    print("exported", o.name)

bpy.ops.wm.save_as_mainfile(filepath=os.path.join(ROOT, "blender/ayano_accessories.blend"))

# --- Preview renders ------------------------------------------------------------------------
if RENDER_DIR:
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.display.shading.light = "STUDIO"; sc.display.shading.color_type = "MATERIAL"
    sc.render.resolution_x = 600; sc.render.resolution_y = 600
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
    cam.data.lens = 85
    target = Vector((0, 0.03, 1.68))
    for name, pos in (("front", (0.0, -0.9, 1.7)), ("side", (0.9, -0.05, 1.7)), ("back", (-0.45, 0.8, 1.85)), ("q", (0.6, -0.6, 1.85))):
        cam.location = pos
        cam.rotation_euler = (target - Vector(pos)).to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = os.path.join(RENDER_DIR, f"acc_{name}.png")
        bpy.ops.render.render(write_still=True)
