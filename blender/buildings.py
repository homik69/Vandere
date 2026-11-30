"""Japanese buildings with walkable interiors: school, shrine hall, house.

Each building is built from boxes / slabs into a few meshes grouped by material
and whether they collide. Object names follow Godot's import suffixes:
  "<name>-col"      -> mesh + trimesh StaticBody (walls, floors, furniture)
  "<name>-colonly"  -> invisible collision only (ramps over stairs, desk blocks)
Empties named "Light_*" mark where Godot's Building script puts interior lights,
"Seat_<kind>_*" where players can sit (kind: chair / floor; the empty's +Y is the
direction the sitter faces, its origin the middle of the seat surface).

Local space: +Z up, the entrance faces -Y (= +Z in Godot), ground level at z=0.

Run:  Blender -b --factory-startup --python blender/buildings.py -- [preview_dir]
(textures: blender/building_textures.py). Saves blender/buildings.blend.
"""
import bpy, bmesh, math, os, sys, random
from mathutils import Vector, Matrix

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
OUT = os.path.join(ROOT, "main/resources/models/buildings")
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
PREVIEW = argv[0] if argv else None

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


def material(name, color, rough=0.8, alpha=1.0, emission=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    vc = nt.nodes.new("ShaderNodeVertexColor")
    vc.layer_name = "Col"
    nt.links.new(vc.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = rough
    if alpha < 1:
        bsdf.inputs["Alpha"].default_value = alpha
        if hasattr(m, "surface_render_method"):
            m.surface_render_method = "BLENDED"
    if emission:
        bsdf.inputs["Emission Color"].default_value = (1, 1, 1, 1)
        bsdf.inputs["Emission Strength"].default_value = emission
    m.diffuse_color = (*color, alpha)
    return m


MAT = {n: material(n, c, *rest) for n, c, *rest in [
    ("Plaster", (0.9, 0.88, 0.82)),
    ("Concrete", (0.6, 0.6, 0.58)),
    ("WoodFloor", (0.6, 0.42, 0.26)),
    ("Wood", (0.45, 0.3, 0.2)),
    ("Tatami", (0.7, 0.66, 0.4)),
    ("Shoji", (0.95, 0.93, 0.86)),
    ("RoofTiles", (0.3, 0.32, 0.35)),
    ("Glass", (0.7, 0.85, 0.9), 0.05, 0.25),
    ("Metal", (0.6, 0.62, 0.64), 0.4),
    ("Paint", (1, 1, 1), 0.6),
    ("LightPanel", (1, 1, 1), 0.5, 1.0, 4.0),
    ("Stone", (0.6, 0.6, 0.57), 0.9),
]}

# Colours (sRGB) used as vertex colours; the materials' textures are neutral.
CREAM = (0.93, 0.9, 0.82)
WHITE = (0.96, 0.96, 0.95)
GREY = (0.62, 0.62, 0.6)
DARK_GREY = (0.32, 0.33, 0.34)
WOOD_DARK = (0.38, 0.25, 0.17)
WOOD_MID = (0.62, 0.45, 0.3)
WOOD_LIGHT = (0.85, 0.7, 0.5)
VERMILION = (0.82, 0.2, 0.09)
BLACK = (0.08, 0.08, 0.08)
BOARD_GREEN = (0.13, 0.27, 0.2)
METAL = (0.7, 0.72, 0.74)
NAVY = (0.15, 0.2, 0.35)


class Builder:
    """Collects geometry per (material, collides) into bmeshes."""

    def __init__(self, name, scale=1.0):
        self.name = name
        self.scale = scale  # uniform scale applied to everything on export
        self.parts = {}
        self.palette = []
        self.lights = []
        self.seats = []
        self.ramps = bmesh.new()
        self.blocks = bmesh.new()

    def _part(self, mat, collide):
        key = (mat, collide)
        if key not in self.parts:
            bm = bmesh.new()
            bm.faces.layers.int.new("cid")
            self.parts[key] = bm
        return self.parts[key]

    def _cid(self, color):
        color = tuple(round(c, 4) for c in color)
        if color not in self.palette:
            self.palette.append(color)
        return self.palette.index(color)

    def _faces(self, bm, verts, faces, color):
        cid = bm.faces.layers.int["cid"] if bm.faces.layers.int.get("cid") is not None else None
        vs = [bm.verts.new(v) for v in verts]
        for f in faces:
            face = bm.faces.new([vs[i] for i in f])
            if cid is not None:
                face[cid] = self._cid(color)

    def box(self, mat, mn, mx, color=(1, 1, 1), collide=True, matrix=None):
        x0, y0, z0 = mn
        x1, y1, z1 = mx
        if x1 <= x0 or y1 <= y0 or z1 <= z0:
            return
        v = [(x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0),
             (x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)]
        if matrix:
            v = [tuple(matrix @ Vector(p)) for p in v]
        faces = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
        self._faces(self._part(mat, collide), v, faces, color)

    def slab(self, mat, top, thick, color=(1, 1, 1), collide=True):
        """Quad `top` (4 points, CCW from above) extruded down by `thick`."""
        bot = [(p[0], p[1], p[2] - thick) for p in top]
        v = list(top) + bot
        faces = [(0, 1, 2, 3), (7, 6, 5, 4), (0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0)]
        self._faces(self._part(mat, collide), v, faces, color)

    def prism(self, mat, profile, x0, x1, color=(1, 1, 1), collide=True):
        """Extrude a convex (y, z) profile (CCW seen from +X) along X: gables, wedges."""
        n = len(profile)
        v = [(x0, y, z) for y, z in profile] + [(x1, y, z) for y, z in profile]
        faces = [tuple(reversed(range(n))), tuple(range(n, 2 * n))]
        for i in range(n):
            j = (i + 1) % n
            faces.append((i, j, n + j, n + i))
        self._faces(self._part(mat, collide), v, faces, color)

    def cylinder(self, mat, centre, radius, z0, z1, color=(1, 1, 1), collide=True, sides=12, axis="z"):
        cx, cy, cz = centre
        v = []
        for z in (z0, z1):
            for k in range(sides):
                a = math.tau * k / sides
                c, s = math.cos(a) * radius, math.sin(a) * radius
                if axis == "z":
                    v.append((cx + c, cy + s, z))
                elif axis == "x":
                    v.append((z, cy + c, cz + s))
                else:
                    v.append((cx + c, z, cz + s))
        faces = [tuple(reversed(range(sides))), tuple(range(sides, 2 * sides))]
        for k in range(sides):
            k2 = (k + 1) % sides
            faces.append((k, k2, sides + k2, sides + k))
        if axis == "y":
            faces = [tuple(reversed(f)) for f in faces]
        self._faces(self._part(mat, collide), v, faces, color)

    def ramp(self, x0, x1, y0, z0, y1, z1, width_axis="x"):
        """Invisible walkable slope for stairs (from (y0,z0) to (y1,z1) across x0..x1)."""
        bm = self.ramps
        if width_axis == "x":
            pts = [(x0, y0, z0), (x1, y0, z0), (x1, y1, z1), (x0, y1, z1)]
        else:  # ramp runs along X: x0->x1 rises z0->z1, across y0..y1
            pts = [(x0, y0, z0), (x0, y1, z0), (x1, y1, z1), (x1, y0, z1)]
        f = bm.faces.new([bm.verts.new(p) for p in pts])
        f.normal_update()
        if f.normal.z < 0:
            f.normal_flip()

    def block(self, mn, mx):
        """Invisible collision box (e.g. a whole desk + chair)."""
        bmesh.ops.create_cube(self.blocks, size=1.0, matrix=Matrix.Translation((Vector(mn) + Vector(mx)) / 2)
                              @ Matrix.Diagonal((*(Vector(mx) - Vector(mn)), 1)))

    def light(self, name, pos):
        self.lights.append((name, pos))

    def seat(self, kind, pos, facing):
        """A place to sit: `pos` = middle of the seat surface, `facing` = (x, y) the sitter looks."""
        self.seats.append((kind, pos, math.atan2(-facing[0], facing[1])))

    # -- walls --------------------------------------------------------------------------

    def wall(self, mat, axis, fixed, a0, a1, z0, z1, t, openings=(), color=(1, 1, 1), glass=True, frame=METAL, floor=None):
        """Wall along `axis` ('x' or 'y') at the other coordinate = fixed, from a0 to a1,
        with rectangular openings (start, end, bottom, top). Windows get glass + frames
        unless they reach the floor (doors)."""
        def seg(s, e, zb, zt):
            if axis == "x":
                self.box(mat, (s, fixed - t / 2, zb), (e, fixed + t / 2, zt), color)
            else:
                self.box(mat, (fixed - t / 2, s, zb), (fixed + t / 2, e, zt), color)
        cur = a0
        for (s, e, zb, zt) in sorted(openings):
            if s > cur:
                seg(cur, s, z0, z1)
            if zb > z0:
                seg(s, e, z0, zb)
            if zt < z1:
                seg(s, e, zt, z1)
            if glass and zb > (z0 if floor is None else floor) + 0.1:
                self.window(axis, fixed, s, e, zb, zt, frame)
            cur = e
        if cur < a1:
            seg(cur, a1, z0, z1)

    def window(self, axis, fixed, s, e, zb, zt, frame=METAL, pane_w=0.9):
        def bx(mat, a, b, za, zb_, th, col, collide=True):
            if axis == "x":
                self.box(mat, (a, fixed - th, za), (b, fixed + th, zb_), col, collide)
            else:
                self.box(mat, (fixed - th, a, za), (fixed + th, b, zb_), col, collide)
        bx("Glass", s, e, zb, zt, 0.01, (0.8, 0.9, 0.95))
        fw = 0.05
        bx("Metal", s, e, zb, zb + fw, 0.04, frame, False)
        bx("Metal", s, e, zt - fw, zt, 0.04, frame, False)
        bx("Metal", s, s + fw, zb, zt, 0.04, frame, False)
        bx("Metal", e - fw, e, zb, zt, 0.04, frame, False)
        n = max(1, round((e - s) / pane_w))
        for i in range(1, n):
            x = s + (e - s) * i / n
            bx("Metal", x - fw / 2, x + fw / 2, zb, zt, 0.04, frame, False)

    # -- output -------------------------------------------------------------------------

    def finish(self):
        if self.scale != 1.0:
            k = self.scale
            for bm in list(self.parts.values()) + [self.ramps, self.blocks]:
                bmesh.ops.scale(bm, vec=(k, k, k), verts=bm.verts)
            self.lights = [(n, tuple(c * k for c in p)) for n, p in self.lights]
            self.seats = [(kd, tuple(c * k for c in p), a) for kd, p, a in self.seats]
        root = bpy.data.objects.new(self.name, None)
        scene.collection.objects.link(root)
        objs = [root]
        for (mat, collide), bm in self.parts.items():
            name = f"{self.name}_{mat}" + ("-col" if collide else "")
            me = bpy.data.meshes.new(name)
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
            bm.normal_update()
            bm.to_mesh(me)
            bm.free()
            me.materials.append(MAT[mat])
            col = me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
            cids = me.attributes["cid"].data
            for poly in me.polygons:
                c = self.palette[cids[poly.index].value]
                for li in poly.loop_indices:
                    col.data[li].color_srgb = (*c, 1.0)
            me.attributes.remove(me.attributes["cid"])
            o = bpy.data.objects.new(name, me)
            scene.collection.objects.link(o)
            o.parent = root
            objs.append(o)
        bmesh.ops.recalc_face_normals(self.blocks, faces=self.blocks.faces)
        for bm, suffix in ((self.ramps, "Ramps"), (self.blocks, "Blocks")):
            if len(bm.faces) == 0:
                continue
            me = bpy.data.meshes.new(f"{self.name}_{suffix}-colonly")
            bm.to_mesh(me)
            bm.free()
            o = bpy.data.objects.new(me.name, me)
            scene.collection.objects.link(o)
            o.parent = root
            objs.append(o)
        for i, (kind, pos, yaw) in enumerate(self.seats):
            e = bpy.data.objects.new(f"Seat_{kind}_{i:03d}", None)
            e.location = pos
            e.rotation_euler = (0.0, 0.0, yaw)
            e.empty_display_type = "SINGLE_ARROW"
            e.empty_display_size = 0.3
            scene.collection.objects.link(e)
            e.parent = root
            objs.append(e)
        for name, pos in self.lights:
            e = bpy.data.objects.new("Light_" + name, None)
            e.location = pos
            e.empty_display_size = 0.3
            scene.collection.objects.link(e)
            e.parent = root
            objs.append(e)
        bpy.ops.object.select_all(action="DESELECT")
        for o in objs:
            o.select_set(True)
        bpy.context.view_layer.objects.active = root
        os.makedirs(OUT, exist_ok=True)
        kw = dict(filepath=os.path.join(OUT, self.name.lower() + ".glb"), use_selection=True, export_format="GLB",
                  export_apply=True, export_yup=True, export_materials="EXPORT", export_normals=True,
                  export_image_format="NONE")
        try:
            bpy.ops.export_scene.gltf(**kw, export_vertex_color="ACTIVE")
        except TypeError:
            bpy.ops.export_scene.gltf(**kw, export_colors=True)
        tris = sum(len(o.data.polygons) for o in objs if o.type == "MESH")
        print(f"exported {self.name}: {tris} faces, {len(self.lights)} lights, {len(self.seats)} seats")
        return root


# ==========================================================================================
# School: 2 floors. Classrooms along the front (south, windows on the students' left),
# corridor along the back, genkan with shoe lockers in the middle, stairs at the east end.
# ==========================================================================================

def auto_windows(a, b, z0, z1, w=2.4, gap=0.6, margin=0.5):
    n = max(1, int((b - a - 2 * margin + gap) // (w + gap)))
    total = n * w + (n - 1) * gap
    s = (a + b - total) / 2
    return [(s + i * (w + gap), s + i * (w + gap) + w, z0, z1) for i in range(n)]


def classroom(b, x0, x1, y0, y1, floor, ceil, tag):
    """Furniture for a classroom spanning x0..x1, y0..y1 (students face -X)."""
    # blackboard on the west wall + chalk tray, teacher's platform and desk
    bw = x0 + 0.08
    b.box("Wood", (bw, y0 + 1.2, floor + 0.85), (bw + 0.05, y1 - 1.2, floor + 2.15), WOOD_MID, False)
    b.box("Paint", (bw + 0.05, y0 + 1.3, floor + 0.95), (bw + 0.07, y1 - 1.3, floor + 2.05), BOARD_GREEN, False)
    b.box("Wood", (bw + 0.05, y0 + 1.3, floor + 0.9), (bw + 0.15, y1 - 1.3, floor + 0.95), WOOD_MID, False)
    b.box("Wood", (x0 + 0.1, y0 + 0.6, floor), (x0 + 1.3, y1 - 0.6, floor + 0.12), WOOD_MID, False)  # kyodan
    td = ((x0 + 1.7, (y0 + y1) / 2 - 0.6, floor), (x0 + 2.4, (y0 + y1) / 2 + 0.6, floor + 0.8))
    b.box("Wood", (td[0][0], td[0][1], floor + 0.74), (td[1][0], td[1][1], floor + 0.8), WOOD_MID, False)
    b.box("Metal", (td[0][0] + 0.02, td[0][1] + 0.02, floor), (td[1][0] - 0.02, td[1][1] - 0.02, floor + 0.74), (0.55, 0.57, 0.6), False)
    b.block(td[0], td[1])
    # clock above the board
    b.cylinder("Paint", (bw + 0.08, (y0 + y1) / 2, floor + 2.5), 0.18, bw + 0.06, bw + 0.11, WHITE, False, 16, "x")
    # student desks: rows along X, columns along Y
    cols = min(6, max(1, int((y1 - y0 - 1.4) // 1.3)))
    rows = min(6, max(1, int((x1 - x0 - 5.0) // 1.4)))
    for r in range(rows):
        for c in range(cols):
            x = x0 + 3.6 + r * 1.4
            y = y0 + 1.2 + c * ((y1 - y0 - 2.4) / max(1, cols - 1))
            # desk (top 0.45 x 0.6) and chair behind it (+X)
            b.box("Wood", (x - 0.22, y - 0.3, floor + 0.7), (x + 0.22, y + 0.3, floor + 0.73), WOOD_LIGHT, False)
            b.box("Metal", (x - 0.2, y - 0.28, floor + 0.55), (x + 0.2, y + 0.28, floor + 0.6), (0.4, 0.42, 0.45), False)
            for lx in (-0.19, 0.17):
                for ly in (-0.27, 0.25):
                    b.box("Metal", (x + lx, y + ly, floor), (x + lx + 0.02, y + ly + 0.02, floor + 0.7), (0.4, 0.42, 0.45), False)
            cx = x + 0.5
            b.box("Wood", (cx - 0.19, y - 0.19, floor + 0.42), (cx + 0.19, y + 0.19, floor + 0.45), WOOD_LIGHT, False)
            b.box("Wood", (cx + 0.17, y - 0.18, floor + 0.6), (cx + 0.2, y + 0.18, floor + 0.85), WOOD_LIGHT, False)
            for lx in (-0.17, 0.15):
                for ly in (-0.17, 0.15):
                    b.box("Metal", (cx + lx, y + ly, floor), (cx + lx + 0.02, y + ly + 0.02, floor + 0.42), (0.4, 0.42, 0.45), False)
            b.block((x - 0.23, y - 0.31, floor), (cx + 0.21, y + 0.31, floor + 0.75))
            b.seat("chair", (cx, y, floor + 0.45), (-1, 0))
    # cubby lockers along the back (east) wall
    lx0 = x1 - 0.5
    b.box("Wood", (lx0, y0 + 0.8, floor), (x1 - 0.08, y1 - 0.8, floor + 1.1), WOOD_MID)
    n = int((y1 - y0 - 1.6) / 0.35)
    for i in range(n + 1):
        yy = y0 + 0.8 + i * (y1 - y0 - 1.6) / n
        b.box("Paint", (lx0 - 0.005, yy - 0.01, floor + 0.05), (lx0 + 0.01, yy + 0.01, floor + 1.05), WOOD_DARK, False)
    for zz in (0.37, 0.73):
        b.box("Paint", (lx0 - 0.005, y0 + 0.8, floor + zz), (lx0 + 0.01, y1 - 0.8, floor + zz + 0.02), WOOD_DARK, False)
    # ceiling lights
    nr = max(3, round((x1 - x0) / 3.5))
    for r in range(nr):
        for c in range(3):
            x = x0 + (x1 - x0) * (r + 0.5) / nr
            y = y0 + (y1 - y0) * (c + 0.5) / 3
            b.box("LightPanel", (x - 0.6, y - 0.08, ceil - 0.06), (x + 0.6, y + 0.08, ceil - 0.01), WHITE, False)
    nl = 2 if x1 - x0 > 11 else 1
    for i in range(nl):
        b.light(f"{tag}_{i}", (x0 + (x1 - x0) * (i + 0.5) / nl, (y0 + y1) / 2, ceil - 0.6))


def corridor_openings(rooms, fl, genkan=None):
    """Corridor-side wall of a row of classrooms: a door at each end, high windows between."""
    ops = []
    for a, c in rooms:
        ops += [(a + 0.5, a + 1.8, fl, fl + 2.4), (c - 1.8, c - 0.5, fl, fl + 2.4)]
        ops += auto_windows(a + 2.2, c - 2.2, fl + 1.2, fl + 2.3, 2.4, 0.6, 0.0)
    if genkan:
        ops.append((genkan[0], genkan[1], fl, fl + 2.8))
    return ops


def make_school():
    b = Builder("School")
    L, D = 21.0, 7.5          # half length (X), half depth (Y)
    CORR = 3.0                # classroom / corridor boundary (y); corridor is 4.5 m wide
    F1, F2 = 0.05, 4.05       # floor tops
    C1, C2 = 3.65, 7.65       # ceilings
    ROOF, PARA = 7.95, 8.75
    BASE = -0.7
    TE, TI = 0.3, 0.15
    STAIR = 16.0              # stair hall x STAIR..L
    GK = 4.0                  # genkan half width
    rooms1 = [(-L, -GK), (GK, STAIR)]
    rooms2 = [(-L, -7.0), (-7.0, 5.0), (5.0, STAIR)]
    WIN = (0.9, 2.9)          # window sill / head above the floor

    # stairs (switchback): flight A climbs -Y from the corridor to the landing,
    # flight B climbs +Y from the landing to the 2nd floor
    rise = (F2 - F1) / 2
    steps, run = 12, 3.6
    Y_START = CORR - 0.4
    Y_LAND = Y_START - run
    XDIV = (STAIR + L) / 2

    # --- floors / ceilings ---
    b.box("WoodFloor", (-L, -D, BASE), (-GK, CORR, F1), WOOD_MID)
    b.box("Concrete", (-GK, -D, BASE), (GK, CORR, F1), GREY)               # genkan
    b.box("WoodFloor", (GK, -D, BASE), (STAIR, CORR, F1), WOOD_MID)
    b.box("Concrete", (STAIR, -D, BASE), (L, CORR, F1), GREY)
    b.box("WoodFloor", (-L, CORR, BASE), (L, D, F1), WOOD_MID)            # corridor
    for (x0, y0, x1, y1) in ((-L, -D, STAIR, D), (STAIR, Y_START, L, D)):   # 2F slab with the stair hole
        b.box("Plaster", (x0, y0, C1), (x1, y1, F2 - 0.02), WHITE)
        b.box("WoodFloor", (x0, y0, F2 - 0.02), (x1, y1, F2), WOOD_MID)
    b.box("Plaster", (-L, -D, C2), (L, D, ROOF - 0.05), WHITE)            # roof slab
    b.box("Concrete", (-L, -D, ROOF - 0.05), (L, D, ROOF), (0.55, 0.56, 0.55))

    # --- exterior walls (two bands so windows of both floors fit) ---
    front1 = sum((auto_windows(a + 0.3, c - 0.3, F1 + WIN[0], F1 + WIN[1]) for a, c in rooms1), [])
    front1 += [(-2.4, 2.4, F1, F1 + 2.8), (STAIR + 1.0, L - 1.0, F1 + rise + 0.9, F1 + rise + 1.9)]
    front2 = sum((auto_windows(a + 0.3, c - 0.3, F2 + WIN[0], F2 + WIN[1]) for a, c in rooms2), [])
    front2 += [(STAIR + 1.0, L - 1.0, F2 + 0.9, F2 + 2.9)]
    back1 = auto_windows(-L + 0.4, L - 0.4, F1 + 0.9, F1 + 2.7, 2.0, 1.0)
    back2 = auto_windows(-L + 0.4, L - 0.4, F2 + 0.9, F2 + 2.7, 2.0, 1.0)
    for y, ops1, ops2 in ((-D, front1, front2), (D, back1, back2)):
        b.wall("Plaster", "x", y, -L - TE / 2, L + TE / 2, BASE, F2, TE, ops1, CREAM, floor=F1)
        b.wall("Plaster", "x", y, -L - TE / 2, L + TE / 2, F2, PARA, TE, ops2, CREAM)
    corr_end = lambda fl: (CORR + 0.8, D - 0.8, fl + 0.9, fl + 2.7)
    b.wall("Plaster", "y", -L, -D + TE / 2, D - TE / 2, BASE, F2, TE,
           auto_windows(-D + 0.3, CORR - 0.3, F1 + WIN[0], F1 + WIN[1]) + [corr_end(F1)], CREAM, floor=F1)
    b.wall("Plaster", "y", -L, -D + TE / 2, D - TE / 2, F2, PARA, TE,
           auto_windows(-D + 0.3, CORR - 0.3, F2 + WIN[0], F2 + WIN[1]) + [corr_end(F2)], CREAM)
    b.wall("Plaster", "y", L, -D + TE / 2, D - TE / 2, BASE, F2, TE,
           [(-D + 0.8, Y_LAND - 0.4, F1 + rise + 0.9, F1 + rise + 1.9), corr_end(F1)], CREAM, floor=F1)
    b.wall("Plaster", "y", L, -D + TE / 2, D - TE / 2, F2, PARA, TE,
           [(-D + 0.8, Y_START - 0.6, F2 + 0.9, F2 + 2.9), corr_end(F2)], CREAM)

    # exterior trim: plinth (cut at the entrance), floor band, window eyebrows, parapet cap
    for y, s in ((-D, -1), (D, 1)):
        y0, y1 = sorted((y + s * 0.13, y + s * 0.22))
        spans = [(-L - 0.22, -2.6), (2.6, L + 0.22)] if s < 0 else [(-L - 0.22, L + 0.22)]
        for xa, xb in spans:
            b.box("Concrete", (xa, y0, BASE), (xb, y1, 0.45), GREY, False)                       # plinth
        b.box("Concrete", (-L - 0.22, y0, C1), (L + 0.22, y1, F2 + 0.05), (0.75, 0.74, 0.7), False)  # floor band
        b.box("Concrete", (-L - 0.22, y0, PARA), (L + 0.22, y1, PARA + 0.08), (0.75, 0.74, 0.7), False)
    for zz in (F1 + WIN[1] + 0.1, F2 + WIN[1] + 0.1):
        b.box("Concrete", (-L + 0.2, -D - 0.75, zz), (-GK - 0.2, -D - 0.15, zz + 0.1), (0.8, 0.79, 0.75), False)
        b.box("Concrete", (GK + 0.2, -D - 0.75, zz), (STAIR, -D - 0.15, zz + 0.1), (0.8, 0.79, 0.75), False)
    for x in (-L, L):
        b.box("Concrete", (x - 0.22, -D - 0.2, PARA), (x + 0.22, D + 0.2, PARA + 0.08), (0.75, 0.74, 0.7), False)

    # entrance canopy + columns + doorstep
    CH = 3.5
    b.box("Concrete", (-4.2, -D - 3.6, CH), (4.2, -D - 0.15, CH + 0.25), (0.82, 0.81, 0.77))
    for x in (-3.8, 3.8):
        b.box("Concrete", (x - 0.22, -D - 3.4, 0.0), (x + 0.22, -D - 2.96, CH), (0.8, 0.79, 0.75))
    b.box("Concrete", (-3.4, -D - 2.9, -0.3), (3.4, -D - 0.15, F1), GREY)
    b.box("LightPanel", (-0.3, -D - 2.0, CH - 0.06), (0.3, -D - 1.4, CH), WHITE, False)
    b.light("Entrance", (0, -D - 1.8, CH - 0.4))
    b.box("Wood", (2.8, -D - 0.2, 0.9), (3.2, -D - 0.15, 2.3), WOOD_LIGHT, False)          # name plate
    b.box("Paint", (2.92, -D - 0.21, 1.05), (3.08, -D - 0.2, 2.15), BLACK, False)

    # clock tower above the entrance, stair house on the roof
    TT = ROOF + 2.8
    b.box("Plaster", (-2.2, -D - 0.1, ROOF), (2.2, -D + 3.2, TT), CREAM)
    b.box("Concrete", (-2.35, -D - 0.25, TT), (2.35, -D + 3.35, TT + 0.15), (0.75, 0.74, 0.7))
    cz = ROOF + 1.5
    b.cylinder("Paint", (0, -D - 0.12, cz), 1.0, -D - 0.16, -D - 0.1, WHITE, False, 24, "y")
    b.cylinder("Paint", (0, -D - 0.12, cz), 1.08, -D - 0.13, -D - 0.08, NAVY, False, 24, "y")
    b.box("Paint", (-0.035, -D - 0.19, cz), (0.035, -D - 0.17, cz + 0.75), BLACK, False)    # minute hand
    b.box("Paint", (0.0, -D - 0.2, cz - 0.035), (0.52, -D - 0.18, cz + 0.035), BLACK, False)  # hour hand
    b.box("Plaster", (STAIR, -2.0, ROOF), (L, CORR, ROOF + 2.4), CREAM)
    b.box("Concrete", (STAIR - 0.15, -2.15, ROOF + 2.4), (L + 0.15, CORR + 0.15, ROOF + 2.55), (0.75, 0.74, 0.7))

    # --- interior walls ---
    corr1 = corridor_openings(rooms1, F1, (-GK + 0.8, GK - 0.8))
    corr2 = corridor_openings(rooms2, F2)
    b.wall("Plaster", "x", CORR, -L + TE / 2, STAIR, F1, C1, TI, corr1, WHITE)
    b.wall("Plaster", "x", CORR, -L + TE / 2, STAIR, F2, C2, TI, corr2, WHITE)
    for x in (-GK, GK):
        b.wall("Plaster", "y", x, -D + TE / 2, CORR - TI / 2, F1, C1, TI, (), WHITE)
    for x in (-7.0, 5.0):
        b.wall("Plaster", "y", x, -D + TE / 2, CORR - TI / 2, F2, C2, TI, (), WHITE)
    b.wall("Plaster", "y", STAIR, -D + TE / 2, CORR + TI / 2, F1, C1, TI, (), WHITE)
    b.wall("Plaster", "y", STAIR, -D + TE / 2, Y_START, F2, C2, TI, (), WHITE)
    for fl in (F1, F2):                                                     # corridor wainscot
        b.box("Wood", (-L + 0.15, D - 0.17, fl), (L - 0.15, D - 0.15, fl + 0.9), WOOD_MID, False)
    # sliding doors, drawn slid open beside each doorway (away from the room's end wall)
    for rooms, fl in ((rooms1, F1), (rooms2, F2)):
        for a, c in rooms:
            for (s0, e0) in ((a + 1.8, a + 2.75), (c - 2.75, c - 1.8)):
                b.box("Wood", (s0, CORR - 0.13, fl), (e0, CORR - 0.09, fl + 2.4), WOOD_LIGHT, False)
                b.box("Glass", (s0 + 0.15, CORR - 0.135, fl + 1.2), (e0 - 0.15, CORR - 0.085, fl + 2.2), (0.8, 0.9, 0.95), False)

    # --- classrooms ---
    for (a, c), tag in zip(rooms1, ("1F_West", "1F_East")):
        classroom(b, a + 0.15 if a == -L else a + 0.08, c - 0.08, -D + 0.15, CORR - 0.08, F1, C1, tag)
    for (a, c), tag in zip(rooms2, ("2F_West", "2F_Middle", "2F_East")):
        classroom(b, a + 0.15 if a == -L else a + 0.08, c - 0.08, -D + 0.15, CORR - 0.08, F2, C2, tag)

    # --- genkan: shoe lockers (getabako) ---
    gy0, gy1 = -D + 2.4, CORR - 2.0
    for x in (-1.9, 1.9):
        b.box("Wood", (x - 0.22, gy0, F1), (x + 0.22, gy1, F1 + 1.8), WOOD_LIGHT)
        for side in (-1, 1):
            fx = x + side * 0.225
            n = int((gy1 - gy0) / 0.33)
            for i in range(n + 1):
                yy = gy0 + i * (gy1 - gy0) / n
                b.box("Paint", (fx - 0.006, yy - 0.01, F1 + 0.05), (fx + 0.006, yy + 0.01, F1 + 1.75), WOOD_DARK, False)
            for k in range(1, 6):
                zz = F1 + k * 0.3
                b.box("Paint", (fx - 0.006, gy0, zz), (fx + 0.006, gy1, zz + 0.02), WOOD_DARK, False)
    b.box("WoodFloor", (-GK + 0.1, CORR - 1.6, F1), (GK - 0.1, CORR - 0.08, F1 + 0.04), WOOD_MID, False)  # sunoko
    for y in (-D + 2.0, -1.0, CORR - 1.0):
        b.box("LightPanel", (-0.6, y - 0.08, C1 - 0.06), (0.6, y + 0.08, C1 - 0.01), WHITE, False)
    b.light("Genkan", (0, -1.5, C1 - 0.6))

    # --- corridor lights ---
    n = 9
    for i in range(n):
        x = -L + (2 * L) * (i + 0.5) / n
        for c in (C1, C2):
            b.box("LightPanel", (x - 0.6, (CORR + D) / 2 - 0.08, c - 0.06), (x + 0.6, (CORR + D) / 2 + 0.08, c - 0.01), WHITE, False)
    for i, x in enumerate((-14.0, 0.0, 14.0)):
        b.light(f"Corridor1_{i}", (x, (CORR + D) / 2, C1 - 0.5))
        b.light(f"Corridor2_{i}", (x, (CORR + D) / 2, C2 - 0.5))

    # --- stairs ---
    xa0, xa1 = STAIR + 0.1, XDIV - 0.05
    xb0, xb1 = XDIV + 0.05, L - 0.15
    tread = run / steps
    for i in range(steps):
        z = F1 + rise * (i + 1) / steps
        y_hi = Y_START - tread * i
        b.box("Concrete", (xa0, y_hi - tread, F1), (xa1, y_hi, z), (0.7, 0.7, 0.68), False)
        y_lo = Y_LAND + tread * i
        b.box("Concrete", (xb0, y_lo, F1 + rise), (xb1, y_lo + tread, F1 + rise + rise * (i + 1) / steps), (0.7, 0.7, 0.68), False)
    b.box("Concrete", (xa0, Y_LAND - 2.6, F1), (xb1, Y_LAND, F1 + rise), (0.7, 0.7, 0.68))  # landing (solid below)
    b.box("Concrete", (xb0, Y_LAND, F1), (xb1, Y_START, F1 + rise), (0.65, 0.65, 0.63))     # under flight 2
    b.box("Plaster", (xa1, Y_LAND, F1), (xb0, Y_START, F2 + 1.0), WHITE)                   # wall between flights
    b.ramp(xa0, xa1, Y_START, F1, Y_LAND, F1 + rise)
    b.ramp(xb0, xb1, Y_LAND, F1 + rise, Y_START, F2)
    b.box("Metal", (STAIR, Y_START - 0.04, F2), (xa1, Y_START + 0.02, F2 + 1.0), METAL)    # 2F edge over flight 1
    ly = Y_LAND - 2.6
    b.box("Metal", (xa0, ly - 0.02, F1 + rise + 0.9), (xb1, ly + 0.02, F1 + rise + 0.95), METAL, False)
    b.box("Plaster", (xa0, ly - 0.05, F1 + rise), (xb1, ly, F1 + rise + 0.9), WHITE)
    b.light("Stairs", (XDIV, 0.0, C2 - 0.5))
    b.light("StairsLow", (XDIV, Y_LAND - 1.3, C1 - 0.3))

    # --- schoolyard: gate, walls, flagpole, bicycle shelter, benches ---
    GY = -D - 17.0
    GW = 3.5                  # gate half width
    YW = L - 1.0              # yard wall x
    for x in (-GW, GW):
        b.box("Concrete", (x - 0.3, GY - 0.3, -0.4), (x + 0.3, GY + 0.3, 2.3), (0.78, 0.77, 0.73))
        b.box("Concrete", (x - 0.35, GY - 0.35, 2.3), (x + 0.35, GY + 0.35, 2.4), (0.68, 0.67, 0.64), False)
    b.box("Wood", (-GW - 0.25, GY - 0.32, 0.6), (-GW + 0.25, GY - 0.3, 1.9), WOOD_LIGHT, False)   # name plate
    b.box("Paint", (-GW - 0.05, GY - 0.33, 0.75), (-GW + 0.05, GY - 0.32, 1.75), BLACK, False)
    for sx in (-1, 1):
        xa, xb = sorted((sx * (GW + 0.3), sx * YW))
        b.box("Concrete", (xa, GY - 0.12, -0.4), (xb, GY + 0.12, 1.5), (0.82, 0.81, 0.77))
        b.box("Concrete", (xa - 0.05, GY - 0.17, 1.5), (xb + 0.05, GY + 0.17, 1.58), (0.6, 0.6, 0.58), False)
        b.box("Concrete", (sx * YW - 0.12, GY, -0.4), (sx * YW + 0.12, -D - 0.35, 1.5), (0.82, 0.81, 0.77))
        b.box("Concrete", (sx * YW - 0.17, GY, 1.5), (sx * YW + 0.17, -D - 0.35, 1.58), (0.6, 0.6, 0.58), False)
    for i in range(16):                                                     # sliding gate, open
        x = GW + 0.5 + i * 0.2
        b.box("Metal", (x, GY + 0.35, 0.05), (x + 0.03, GY + 0.4, 1.4), METAL, False)
    b.box("Metal", (GW + 0.4, GY + 0.33, 1.35), (GW + 3.6, GY + 0.42, 1.42), METAL)
    b.box("Metal", (GW + 0.4, GY + 0.33, 0.05), (GW + 3.6, GY + 0.42, 0.12), METAL)
    fx, fy = -L + 6.0, -D - 9.0
    b.cylinder("Metal", (fx, fy, 0), 0.06, -0.3, 10.0, METAL, True, 8)                    # flagpole
    b.cylinder("Concrete", (fx, fy, 0), 0.4, -0.3, 0.25, GREY, True, 12)
    sx0, sx1, sy0, sy1 = L - 8.0, L - 3.5, -D - 10.0, -D - 4.5                            # bicycle shelter
    for x in (sx0 + 0.3, sx1 - 0.3):
        for y in (sy0 + 0.3, sy1 - 0.3):
            b.box("Metal", (x - 0.05, y - 0.05, 0), (x + 0.05, y + 0.05, 2.4), (0.3, 0.45, 0.35))
    b.slab("Metal", [(sx0, sy0, 2.55), (sx1, sy0, 2.55), (sx1, sy1, 2.3), (sx0, sy1, 2.3)], 0.05, (0.35, 0.55, 0.42))
    for i in range(6):
        y = sy0 + 0.9 + i * 0.85
        b.box("Metal", (sx0 + 0.8, y, 0.0), (sx0 + 2.4, y + 0.04, 0.5), METAL, False)
    for x in (-12.0, -9.0, 9.0):                                                            # benches
        b.box("Wood", (x - 0.9, -D - 4.4, 0.42), (x + 0.9, -D - 4.0, 0.47), WOOD_MID)
        for lx in (-0.8, 0.75):
            b.box("Metal", (x + lx, -D - 4.35, 0), (x + lx + 0.05, -D - 4.05, 0.42), METAL)
        for sx in (-0.45, 0.45):
            b.seat("chair", (x + sx, -D - 4.2, 0.47), (0, -1))
    b.finish()


# ==========================================================================================
# Shrine hall (haiden): raised wooden floor on a stone base, vermilion posts, white walls,
# gable roof with chigi / katsuogi, altar inside, offering box, bell, komainu guardians.
# ==========================================================================================

def make_shrine():
    b = Builder("Shrine", scale=1.3)  # drawn at 1:1.3 so the hall is roomy for players
    FL = 1.2
    # stone base and approach
    b.box("Stone", (-4.2, -4.2, -0.5), (4.2, 4.2, 0.45), (0.66, 0.65, 0.61))
    b.box("Stone", (-1.6, -7.5, -0.5), (1.6, -4.2, 0.05), (0.62, 0.61, 0.58))
    for i in range(8):                                     # sando paving stones
        y = -8.0 - i * 1.1
        b.box("Stone", (-1.2, y - 0.9, -0.5), (1.2, y, 0.04), (0.6, 0.6, 0.57), False)
    # raised floor on posts
    b.box("Wood", (-3.5, -3.5, FL - 0.15), (3.5, 3.5, FL), WOOD_MID)
    for x in (-3.3, -1.1, 1.1, 3.3):
        for y in (-3.3, -1.1, 1.1, 3.3):
            b.box("Wood", (x - 0.1, y - 0.1, 0.45), (x + 0.1, y + 0.1, FL - 0.15), WOOD_DARK)
    # front stairs + ramp
    n = 7
    for i in range(n):
        z = 0.05 + (FL - 0.05) * (i + 1) / n
        y = -5.6 + 2.1 * i / n
        b.box("Wood", (-1.2, y, 0.05), (1.2, y + 2.1 / n, z), WOOD_MID, False)
    for x in (-1.3, 1.2):                                  # stair handrails
        b.slab("Wood", [(x, -5.6, 0.95), (x + 0.1, -5.6, 0.95), (x + 0.1, -3.5, FL + 0.8), (x, -3.5, FL + 0.8)], 0.08, VERMILION, False)
        b.box("Wood", (x, -5.6, 0.05), (x + 0.1, -5.5, 0.95), VERMILION, False)
        b.box("Wood", (x, -4.6, 0.05), (x + 0.1, -4.5, FL * 0.5 + 0.85), VERMILION, False)
        b.box("Wood", (x - 0.05, -5.65, 0.05), (x + 0.15, -3.5, 0.06), VERMILION, False)
    b.ramp(-1.2, 1.2, -5.6, 0.05, -3.5, FL)
    # veranda railing (open at the stairs)
    for (a, c, y) in ((-3.5, -1.2, -3.45), (1.2, 3.5, -3.45)):
        b.box("Wood", (a, y - 0.04, FL + 0.6), (c, y + 0.04, FL + 0.7), VERMILION)
        b.box("Wood", (a, y - 0.03, FL), (c, y + 0.03, FL + 0.6), VERMILION, False)
        b.block((a, y - 0.05, FL), (c, y + 0.05, FL + 0.7))
    for x in (-3.45, 3.45):
        b.box("Wood", (x - 0.04, -3.5, FL + 0.6), (x + 0.04, 3.5, FL + 0.7), VERMILION)
        b.block((x - 0.05, -3.5, FL), (x + 0.05, 3.5, FL + 0.7))
    b.box("Wood", (-3.5, 3.41, FL + 0.6), (3.5, 3.49, FL + 0.7), VERMILION)
    b.block((-3.5, 3.4, FL), (3.5, 3.5, FL + 0.7))
    # inner room: white walls between vermilion posts, open lattice doors at the front
    X, Y0, Y1, WT = 2.6, -1.8, 2.8, 4.0
    b.wall("Plaster", "x", Y1, -X, X, FL, WT, 0.12, (), WHITE)
    b.wall("Plaster", "y", -X, Y0, Y1, FL, WT, 0.12, [(0.0, 1.6, FL + 0.9, FL + 2.0)], WHITE, frame=WOOD_DARK)
    b.wall("Plaster", "y", X, Y0, Y1, FL, WT, 0.12, [(0.0, 1.6, FL + 0.9, FL + 2.0)], WHITE, frame=WOOD_DARK)
    b.wall("Plaster", "x", Y0, -X, X, FL, WT, 0.12, [(-1.6, 1.6, FL, FL + 2.3)], WHITE, glass=False)
    for x in (-X, -1.6, 1.6, X):
        for y in (Y0, Y1):
            b.box("Wood", (x - 0.12, y - 0.12, FL), (x + 0.12, y + 0.12, WT + 0.2), VERMILION)
    for y in (Y0, Y1):
        b.box("Wood", (-X - 0.15, y - 0.13, WT), (X + 0.15, y + 0.13, WT + 0.25), VERMILION)
        b.box("Wood", (-X - 0.15, y - 0.13, FL + 2.3), (X + 0.15, y + 0.13, FL + 2.42), VERMILION, False)
    # lattice doors folded up (shitomido) above the opening
    b.slab("Wood", [(-1.6, Y0 - 0.1, FL + 2.45), (1.6, Y0 - 0.1, FL + 2.45), (1.6, Y0 - 1.2, FL + 2.75), (-1.6, Y0 - 1.2, FL + 2.75)], 0.05, WOOD_DARK, False)
    b.box("Plaster", (-X, Y0, WT - 0.05), (X, Y1, WT), WHITE)                            # ceiling
    # gable roof (ridge along X), deep front overhang over the stairs
    RZ, EZ = 6.0, 3.85
    yf, yb = -5.4, 4.6
    over = 4.6
    b.slab("RoofTiles", [(-over, 0.0, RZ), (over, 0.0, RZ), (over, yf, EZ - 0.3), (-over, yf, EZ - 0.3)][::-1][::-1], 0.22, (0.4, 0.42, 0.45))
    b.slab("RoofTiles", [(-over, yb, EZ), (over, yb, EZ), (over, 0.0, RZ), (-over, 0.0, RZ)], 0.22, (0.4, 0.42, 0.45))
    b.box("RoofTiles", (-over - 0.2, -0.25, RZ - 0.1), (over + 0.2, 0.25, RZ + 0.25), (0.28, 0.3, 0.32))
    # gable walls
    for x0, x1 in ((-X - 0.05, -X + 0.05), (X - 0.05, X + 0.05)):
        b.prism("Plaster", [(Y0, WT), (Y1, WT), (Y1, 4.55), (0.0, RZ - 0.3), (Y0, 5.0)], x0, x1, WHITE, False)
    # chigi (crossed boards) and katsuogi (logs on the ridge)
    for x in (-over - 0.1, over + 0.1):
        for s in (-1, 1):
            m = Matrix.Translation((x, s * 0.35, RZ + 0.6)) @ Matrix.Rotation(s * 0.6, 4, "X")
            b.box("Wood", (-0.06, -0.08, -0.9), (0.06, 0.08, 0.9), VERMILION, False, m)
    for i in range(5):
        x = -3.2 + i * 1.6
        b.cylinder("Wood", (0, 0, RZ + 0.42), 0.14, x - 0.45, x + 0.45, (0.85, 0.65, 0.2), False, 10, "x")
    # altar: platform, mirror, sakaki vases, offering stands, gohei
    b.box("Wood", (-1.6, 1.9, FL), (1.6, 2.7, FL + 0.6), WOOD_LIGHT)
    b.box("Wood", (-0.9, 2.2, FL + 0.6), (0.9, 2.7, FL + 1.0), WOOD_LIGHT)
    b.cylinder("Metal", (0, 2.5, FL + 1.45), 0.28, 2.38, 2.43, (0.95, 0.8, 0.45), False, 24, "y")
    b.box("Wood", (-0.08, 2.4, FL + 1.0), (0.08, 2.5, FL + 1.2), WOOD_DARK, False)
    for x in (-1.2, 1.2):
        b.cylinder("Paint", (x, 2.3, 0), 0.08, FL + 0.6, FL + 0.85, WHITE, False, 10)
        b.cylinder("Paint", (x, 2.3, 0), 0.22, FL + 0.85, FL + 1.25, (0.2, 0.42, 0.18), False, 8)
    for x in (-0.6, 0.6):
        b.box("Wood", (x - 0.18, 2.0, FL + 0.6), (x + 0.18, 2.3, FL + 0.8), WOOD_LIGHT, False)
        b.cylinder("Paint", (x, 2.15, 0), 0.1, FL + 0.8, FL + 0.9, WHITE, False, 10)
    b.box("Wood", (-0.02, 2.0, FL + 1.0), (0.02, 2.04, FL + 1.9), WOOD_LIGHT, False)
    for k in range(4):
        b.box("Paint", (0.02 + (k % 2) * 0.06, 2.0, FL + 1.75 - k * 0.12), (0.1 + (k % 2) * 0.06, 2.02, FL + 1.87 - k * 0.12), WHITE, False)
    # shimenawa rope with shide over the opening
    for i in range(16):
        t = i / 15
        x = -1.7 + 3.4 * t
        sag = 0.25 * math.sin(math.pi * t)
        r = 0.12 + 0.06 * math.sin(math.pi * t)
        b.cylinder("Paint", (x, Y0 - 0.25, FL + 2.25 - sag), r, x - 0.12, x + 0.12, (0.85, 0.75, 0.45), False, 8, "x")
    for x in (-1.0, 0.0, 1.0):
        for k in range(3):
            b.box("Paint", (x - 0.06 + (k % 2) * 0.05, Y0 - 0.26, FL + 1.65 - k * 0.14), (x + 0.04 + (k % 2) * 0.05, Y0 - 0.25, FL + 1.8 - k * 0.14), WHITE, False)
    # offering box and bell
    b.box("Wood", (-0.8, -3.3, FL), (0.8, -2.6, FL + 0.7), WOOD_DARK)
    for i in range(7):
        x = -0.7 + i * 0.23
        b.box("Wood", (x, -3.31, FL + 0.68), (x + 0.12, -2.59, FL + 0.74), WOOD_MID, False)
    b.cylinder("Metal", (0, -2.95, 0), 0.22, FL + 2.9, FL + 3.25, (0.9, 0.75, 0.35), False, 14)
    for k in range(3):
        b.cylinder("Paint", (0.05 * k - 0.05, -2.95, 0), 0.03, FL + 0.9, FL + 2.9, (0.85, 0.15, 0.15) if k != 1 else WHITE, False, 6)
    # komainu (guardian lion-dogs) on pedestals along the approach
    for s in (-1, 1):
        x, y = s * 2.6, -9.5
        b.box("Stone", (x - 0.45, y - 0.45, -0.3), (x + 0.45, y + 0.45, 0.9), (0.6, 0.6, 0.57))
        b.box("Stone", (x - 0.5, y - 0.5, 0.9), (x + 0.5, y + 0.5, 1.0), (0.55, 0.55, 0.52))
        b.box("Stone", (x - 0.28, y - 0.1, 1.0), (x + 0.28, y + 0.35, 1.55), (0.66, 0.65, 0.62))     # haunches
        b.box("Stone", (x - 0.22, y - 0.35, 1.0), (x + 0.22, y + 0.0, 1.75), (0.66, 0.65, 0.62))     # chest
        b.box("Stone", (x - 0.26, y - 0.5, 1.7), (x + 0.26, y - 0.05, 2.15), (0.68, 0.67, 0.63))     # head
        b.box("Stone", (x - 0.3, y - 0.2, 1.8), (x + 0.3, y + 0.05, 2.25), (0.6, 0.6, 0.57), False)  # mane
        b.box("Stone", (x - 0.15, y - 0.56, 1.75), (x + 0.15, y - 0.48, 1.9), (0.5, 0.5, 0.48), False)
        b.box("Stone", (x - 0.06, y + 0.3, 1.4), (x + 0.06, y + 0.5, 1.9), (0.66, 0.65, 0.62), False)  # tail
    for s in (-1, 1):                                       # stone benches along the approach
        x = s * 3.6
        # (drawn at 1:1.3 like the rest of the shrine: 0.35 here = 0.45 m seat height)
        b.box("Stone", (x - 0.25, -8.4, 0.29), (x + 0.25, -6.6, 0.35), (0.62, 0.61, 0.58))
        for y in (-8.2, -6.9):
            b.box("Stone", (x - 0.2, y - 0.1, -0.2), (x + 0.2, y + 0.1, 0.29), (0.55, 0.55, 0.52))
        for y in (-8.0, -7.0):
            b.seat("chair", (x, y, 0.35), (-s, 0))
    b.light("Inside", (0, 0.6, WT - 0.6))
    b.light("Porch", (0, -3.0, FL + 2.0))
    b.finish()


# ==========================================================================================
# House (minka): earthen-floor entrance (doma), raised tatami room with tokonoma alcove,
# engawa veranda behind shoji, tiled gable roof.
# ==========================================================================================

def make_house():
    b = Builder("House")
    FL = 0.45                 # tatami room floor
    X0, X1, Y0, Y1 = -6.0, 6.0, -4.5, 4.5
    DOMA = -2.8               # earthen entrance floor x X0..DOMA
    WT = 3.3                  # wall top / ceiling
    LIN = WT - 0.5            # lintel (kamoi) under the transom: 2.35 m above the tatami
    TOKO = X1 - 2.2           # tokonoma alcove x TOKO..X1, y Y1-1..Y1
    ENG = 1.3                 # engawa depth
    # foundation stones + floors
    b.box("Stone", (X0 - 0.1, Y0 - 0.1, -0.5), (X1 + 0.1, Y1 + 0.1, 0.05), (0.55, 0.55, 0.52))
    b.box("Concrete", (X0, Y0, 0.0), (DOMA, Y1, 0.06), (0.5, 0.44, 0.36))                 # doma (earth)
    b.box("Wood", (DOMA, Y0, 0.05), (X1, Y1, FL - 0.06), WOOD_DARK)
    b.box("Tatami", (DOMA, Y0, FL - 0.06), (TOKO, Y1, FL), (1, 1, 1))
    b.box("Tatami", (TOKO, Y0, FL - 0.06), (X1, Y1 - 1.0, FL), (1, 1, 1))
    b.box("Wood", (TOKO, Y1 - 1.0, FL - 0.06), (X1, Y1, FL + 0.15), WOOD_MID)            # tokonoma floor
    b.box("Wood", (DOMA - 0.12, Y0, 0.05), (DOMA, Y1, FL), WOOD_MID)                      # agari-kamachi step edge
    b.ramp(DOMA - 0.9, DOMA, Y0 + 0.3, 0.06, Y1 - 0.3, FL, "y")
    # engawa veranda along the front of the tatami room
    b.box("Wood", (DOMA, Y0 - ENG, 0.05), (X1 + 0.3, Y0, FL - 0.03), WOOD_MID)
    for x in (DOMA, 0.5, 3.5, X1 + 0.25):
        b.box("Wood", (x - 0.07, Y0 - ENG, 0.05), (x + 0.07, Y0 - ENG + 0.14, WT), WOOD_DARK)
    b.box("Wood", (DOMA - 0.1, Y0 - ENG - 0.02, WT - 0.2), (X1 + 0.35, Y0 - ENG + 0.16, WT), WOOD_DARK)
    for i in range(3):                                         # step stones up to the veranda
        b.box("Stone", (0.9 + i * 0.1, Y0 - ENG - 0.8 - i * 0.02, -0.2), (2.0 + i * 0.1, Y0 - ENG - 0.1, 0.2), (0.6, 0.6, 0.57))
    b.ramp(0.8, 2.2, Y0 - ENG - 0.9, 0.0, Y0 - ENG, FL, "x")
    for x in (-2.1, -1.0, 3.0, 4.6):                       # sitting on the veranda edge
        b.seat("chair", (x, Y0 - ENG + 0.22, FL - 0.03), (0, -1))
    # walls: dark timber lower half, plaster upper half
    def timber_wall(axis, fixed, a0, a1, z0, ops=()):
        b.wall("Wood", axis, fixed, a0, a1, z0, 1.2, 0.12, [(s, e, zb, min(zt, 1.2)) for s, e, zb, zt in ops if zb < 1.2], WOOD_DARK, glass=False)
        b.wall("Plaster", axis, fixed, a0, a1, 1.2, WT, 0.12, [(s, e, max(zb, 1.2), zt) for s, e, zb, zt in ops if zt > 1.2], CREAM, glass=False)
    timber_wall("x", Y1, X0, X1, 0.05, [(-5.0, -3.6, 1.0, 2.3), (-1.0, 2.0, 0.9, 2.4)])
    timber_wall("y", X0, Y0, Y1, 0.05, [(-1.2, 0.8, 1.0, 2.3)])
    timber_wall("y", X1, Y0, Y1, 0.05, [(-0.9, 2.1, 0.9, 2.4)])
    DOOR = (X0 + 0.6, X0 + 2.2)
    timber_wall("x", Y0, X0, DOMA, 0.05, [(DOOR[0], DOOR[1], 0.06, 2.45)])               # doma front with door
    # front of the tatami room: eight shoji, the middle two slid open
    b.box("Wood", (DOMA, Y0 - 0.06, LIN), (X1, Y0 + 0.06, LIN + 0.1), WOOD_DARK)          # kamoi
    b.box("Plaster", (DOMA, Y0 - 0.04, LIN + 0.1), (X1, Y0 + 0.04, WT), CREAM)             # transom wall
    pw = (X1 - DOMA) / 8
    for i in range(8):
        if i in (3, 4):
            continue
        x = DOMA + i * pw
        b.box("Shoji", (x, Y0 - 0.03, FL), (x + pw, Y0 + 0.03, LIN), (1, 1, 1))
    b.box("Shoji", (DOMA + pw + 0.05, Y0 + 0.04, FL), (DOMA + 3 * pw, Y0 + 0.08, LIN), (1, 1, 1), False)
    # sliding front door of the doma (open)
    b.box("Wood", (DOOR[1], Y0 - 0.1, 0.06), (DOOR[1] + 0.8, Y0 - 0.05, 2.45), WOOD_MID, False)
    b.box("Shoji", (DOOR[1] + 0.1, Y0 - 0.11, 1.1), (DOOR[1] + 0.7, Y0 - 0.1, 2.3), (1, 1, 1), False)
    # partition between doma and tatami room: open below the lintel
    b.box("Wood", (DOMA - 0.06, Y0 + 0.06, LIN), (DOMA + 0.06, Y1, LIN + 0.1), WOOD_DARK)
    b.wall("Plaster", "y", DOMA, Y0 + 0.06, Y1, LIN + 0.1, WT, 0.1, (), CREAM)
    # posts and beams
    for x in (X0, DOMA, 0.5, 3.5, X1):
        for y in (Y0, Y1):
            b.box("Wood", (x - 0.1, y - 0.1, 0.05), (x + 0.1, y + 0.1, WT + 0.1), WOOD_DARK)
    for y in (Y0, Y1):
        b.box("Wood", (X0 - 0.1, y - 0.1, WT), (X1 + 0.1, y + 0.1, WT + 0.2), WOOD_DARK)
    b.box("Wood", (X0, Y0, WT - 0.05), (X1, Y1, WT), WOOD_LIGHT)                          # ceiling boards
    for x in (-3.5, -0.5, 2.5):                                                           # ceiling joists
        b.box("Wood", (x - 0.06, Y0, WT - 0.15), (x + 0.06, Y1, WT - 0.05), WOOD_DARK, False)
    # tiled gable roof (ridge along X); the front eave covers the engawa
    RZ, EZ = WT + 2.1, WT - 0.05
    ov, oy = 0.8, 1.2
    yf = Y0 - ENG - 0.6
    b.slab("RoofTiles", [(X0 - ov, yf, EZ - 0.3), (X1 + ov, yf, EZ - 0.3), (X1 + ov, 0.0, RZ), (X0 - ov, 0.0, RZ)], 0.18, (0.4, 0.42, 0.45))
    b.slab("RoofTiles", [(X0 - ov, 0.0, RZ), (X1 + ov, 0.0, RZ), (X1 + ov, Y1 + oy, EZ), (X0 - ov, Y1 + oy, EZ)], 0.18, (0.4, 0.42, 0.45))
    b.box("RoofTiles", (X0 - ov - 0.1, -0.22, RZ - 0.1), (X1 + ov + 0.1, 0.22, RZ + 0.22), (0.28, 0.3, 0.32))
    for x in (X0 - 0.05, X1 - 0.07):
        b.prism("Plaster", [(Y0, WT), (Y1, WT), (0.0, RZ - 0.2)], x, x + 0.12, CREAM, False)
    # tatami room: low table with cushions, a second sitting corner, chest, alcove
    def chabudai(cx, cy, r=0.6):
        b.cylinder("Wood", (cx, cy, 0), r, FL + 0.3, FL + 0.34, WOOD_MID, False, 24)
        for a in range(4):
            px, py = cx + r * 0.55 * math.cos(a * 1.5708), cy + r * 0.55 * math.sin(a * 1.5708)
            b.box("Wood", (px - 0.03, py - 0.03, FL), (px + 0.03, py + 0.03, FL + 0.3), WOOD_DARK, False)
        b.block((cx - r, cy - r, FL), (cx + r, cy + r, FL + 0.34))
        for (dx, dy) in ((0, -1.05), (0, 1.05), (-1.05, 0), (1.05, 0)):
            b.box("Paint", (cx + dx - 0.3, cy + dy - 0.3, FL), (cx + dx + 0.3, cy + dy + 0.3, FL + 0.08), (0.55, 0.2, 0.22), False)
            b.seat("floor", (cx + dx, cy + dy, FL + 0.08), (-dx, -dy))
    chabudai(0.6, 0.0)
    chabudai(-0.9, 2.9, 0.45)
    b.box("Wood", (X1 - 0.6, -3.9, FL), (X1 - 0.12, -1.7, FL + 1.1), WOOD_DARK)          # tansu chest
    for i in range(4):
        b.box("Metal", (X1 - 0.61, -2.85, FL + 0.15 + i * 0.25), (X1 - 0.6, -2.75, FL + 0.18 + i * 0.25), (0.15, 0.15, 0.15), False)
    sx = (TOKO + X1) / 2
    b.box("Paint", (sx - 0.22, Y1 - 0.08, FL + 0.7), (sx + 0.22, Y1 - 0.06, FL + 2.1), (0.92, 0.9, 0.82), False)   # scroll
    b.box("Paint", (sx - 0.17, Y1 - 0.09, FL + 1.1), (sx + 0.17, Y1 - 0.08, FL + 1.8), (0.25, 0.3, 0.28), False)
    b.cylinder("Paint", (TOKO + 0.5, Y1 - 0.4, 0), 0.1, FL + 0.15, FL + 0.45, (0.3, 0.35, 0.45), False, 10)    # vase
    b.box("Shoji", (DOMA + 0.3, Y1 - 0.7, FL), (DOMA + 0.7, Y1 - 0.3, FL + 0.7), (1, 1, 1), False)            # andon lamp
    b.box("Shoji", (X1 - 0.7, Y0 + 0.3, FL), (X1 - 0.3, Y0 + 0.7, FL + 0.7), (1, 1, 1), False)
    # doma: kamado stove, water jar
    b.box("Plaster", (X0 + 0.15, Y1 - 2.2, 0.06), (X0 + 1.4, Y1 - 0.15, 0.75), (0.7, 0.55, 0.42))
    for y in (Y1 - 1.7, Y1 - 0.7):
        b.cylinder("Metal", (X0 + 0.75, y, 0), 0.27, 0.75, 0.95, (0.15, 0.15, 0.15), False, 12)
    b.cylinder("Paint", (X0 + 0.55, Y0 + 1.2, 0), 0.3, 0.06, 0.8, (0.4, 0.3, 0.25), True, 12)
    b.light("Tatami", (0.8, 0.0, WT - 0.5))
    b.light("TatamiBack", (-0.9, 2.9, WT - 0.5))
    b.light("Doma", ((X0 + DOMA) / 2, 0.0, WT - 0.5))
    b.finish()


make_school()
make_shrine()
make_house()
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(ROOT, "blender/buildings.blend"))

if PREVIEW:
    sc = scene
    sc.render.engine = "BLENDER_EEVEE"
    sc.render.resolution_x = 1600
    sc.render.resolution_y = 900
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy = 4.0
    sun.rotation_euler = (math.radians(55), 0, math.radians(-35))
    sc.collection.objects.link(sun)
    world = bpy.data.worlds.new("w")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.55, 0.65, 0.8, 1)
    sc.world = world
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    roots = {o.name: o for o in bpy.data.objects if o.parent is None and o.type == "EMPTY"}
    roots["Shrine"].location = (40, 0, 0)
    roots["House"].location = (60, 0, 0)
    for name, loc, target in (("school", (-22, -42, 18), (0, -6, 2)), ("shrine", (52, -16, 6), (40, 0, 2.5)),
                              ("house", (68, -11, 5), (60, 0, 1.5))):
        cam.location = loc
        d = Vector(target) - Vector(loc)
        cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = os.path.join(PREVIEW, f"bld_{name}.png")
        bpy.ops.render.render(write_still=True)
