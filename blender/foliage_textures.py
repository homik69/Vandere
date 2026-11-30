"""Paints the foliage and bark textures for the Japanese environment props.

Every foliage texture is an RGBA "card": leaves / blossoms drawn with soft
anti-aliased shapes on a transparent background, in a rough blob so the card's
square outline never shows. The props in environment_models.py put many of these
cards around their branches.

Pure numpy, no Blender API needed (it runs inside Blender's Python because that
has numpy). Writes PNGs to main/resources/models/environment/textures/.

Run:  Blender -b --factory-startup --python blender/foliage_textures.py
"""
import math, os, struct, zlib
import numpy as np

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
OUT = os.path.join(ROOT, "main/resources/models/environment/textures")


# --- PNG ---------------------------------------------------------------------------------

def save_png(path, img):
    """img: float HxWx4 (straight alpha, 0..1) or HxWx3."""
    a = (np.clip(img, 0, 1) * 255 + 0.5).astype(np.uint8)
    h, w, c = a.shape
    raw = b"".join(b"\x00" + a[y].tobytes() for y in range(h))
    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6 if c == 4 else 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)
    print("saved", path)


# --- Canvas --------------------------------------------------------------------------------

class Canvas:
    """Straight-alpha RGBA canvas with 'over' compositing of shapes."""

    def __init__(self, size, seed):
        self.s = size
        self.img = np.zeros((size, size, 4), np.float32)
        self.rng = np.random.default_rng(seed)

    def window(self, cx, cy, r):
        x0, x1 = max(int(cx - r) - 2, 0), min(int(cx + r) + 3, self.s)
        y0, y1 = max(int(cy - r) - 2, 0), min(int(cy + r) + 3, self.s)
        if x0 >= x1 or y0 >= y1:
            return None
        yy, xx = np.mgrid[y0:y1, x0:x1].astype(np.float32)
        return (slice(y0, y1), slice(x0, x1)), xx + 0.5, yy + 0.5

    def over(self, sl, rgb, alpha):
        dst = self.img[sl]
        a = alpha[..., None]
        out_a = a + dst[..., 3:4] * (1 - a)
        out_rgb = (rgb * a + dst[..., :3] * dst[..., 3:4] * (1 - a)) / np.maximum(out_a, 1e-6)
        dst[..., :3] = out_rgb
        dst[..., 3:4] = out_a

    def shade(self, cx, cy, r, amount):
        """Soft shadow on what's already drawn (doesn't add coverage)."""
        w = self.window(cx, cy, r)
        if not w:
            return
        sl, xx, yy = w
        d = np.hypot(xx - cx, yy - cy) / r
        k = 1 - amount * np.clip(1 - d, 0, 1) ** 1.5
        self.img[sl][..., :3] *= k[..., None]

    def line(self, x0, y0, x1, y1, w0, w1, c0, c1, soft=1.0):
        """Tapered capsule from (x0,y0) width w0 to (x1,y1) width w1, colour c0 -> c1."""
        r = max(w0, w1) + math.hypot(x1 - x0, y1 - y0)
        win = self.window((x0 + x1) / 2, (y0 + y1) / 2, r / 2 + max(w0, w1) + 2)
        if not win:
            return
        sl, xx, yy = win
        dx, dy = x1 - x0, y1 - y0
        L2 = max(dx * dx + dy * dy, 1e-6)
        t = np.clip(((xx - x0) * dx + (yy - y0) * dy) / L2, 0, 1)
        d = np.hypot(xx - (x0 + dx * t), yy - (y0 + dy * t))
        w = w0 + (w1 - w0) * t
        alpha = np.clip((w * 0.5 - d) / soft + 0.5, 0, 1)
        rgb = np.asarray(c0, np.float32) * (1 - t[..., None]) + np.asarray(c1, np.float32) * t[..., None]
        self.over(sl, rgb, alpha)

    def local(self, cx, cy, r, angle):
        """Window + coordinates in a frame rotated by `angle` (v along the shape's axis)."""
        win = self.window(cx, cy, r)
        if not win:
            return None
        sl, xx, yy = win
        ca, sa = math.cos(angle), math.sin(angle)
        dx, dy = xx - cx, yy - cy
        u = dx * ca + dy * sa
        v = -dx * sa + dy * ca
        return sl, u, v


def aa(sd, soft=1.0):
    """Signed distance (negative inside, in px) -> coverage."""
    return np.clip(0.5 - sd / soft, 0, 1)


def lerp(a, b, t):
    a = np.asarray(a, np.float32)
    b = np.asarray(b, np.float32)
    t = np.asarray(t, np.float32)[..., None] if np.ndim(t) else t
    return a + (b - a) * t


def blob_points(c, n, radius, squash=1.0, edge_bias=0.55):
    """Random points inside a soft circular blob in the middle of the card."""
    pts = []
    s = c.s
    while len(pts) < n:
        x, y = c.rng.uniform(-1, 1, 2)
        d = math.hypot(x, y * squash)
        if d > 1:
            continue
        # Thin out towards the rim so the card edge is ragged, not a hard circle.
        if c.rng.random() > 1 - edge_bias * d ** 3:
            continue
        pts.append((s / 2 + x * radius, s / 2 + y * radius))
    return pts


# --- Shapes ----------------------------------------------------------------------------------

def petal(c, cx, cy, angle, length, width, base_col, tip_col, notch=0.22, curl=0.0):
    """One sakura-style petal growing from (cx,cy) in direction `angle`."""
    r = length * 1.1
    loc = c.local(cx + math.cos(angle) * length * 0.5, cy + math.sin(angle) * length * 0.5, r, angle - math.pi / 2)
    if not loc:
        return
    sl, u, v = loc
    # v runs along the petal: -L/2 (base) .. +L/2 (tip)
    t = np.clip(v / length + 0.5, 0, 1)
    halfw = width * (np.sin(np.pi * np.clip(t * 0.92 + 0.04, 0, 1)) ** 0.55) * (0.55 + 0.45 * t)
    sd = np.maximum(np.abs(u) - halfw, np.abs(v) - length * 0.5)
    if notch > 0:
        nd = np.hypot(u, v - length * 0.56) - length * notch
        sd = np.maximum(sd, -nd)
    alpha = aa(sd)
    vein = 0.04 * np.cos(u / max(width, 1) * 9.0) * t
    shadeb = 0.82 + 0.18 * t - curl * np.abs(u) / max(width, 1) * 0.15
    rgb = lerp(base_col, tip_col, np.clip(t * 1.2, 0, 1)) * (shadeb - vein)[..., None]
    c.over(sl, rgb, alpha)


def sakura_flower(c, cx, cy, size, rot, tint=0.0):
    pink_tip = np.array([0.98, 0.72 - 0.15 * tint, 0.82 - 0.08 * tint])
    pale = np.array([1.0, 0.93, 0.95])
    c.shade(cx + size * 0.15, cy + size * 0.2, size * 1.2, 0.35)
    for k in range(5):
        a = rot + k * math.tau / 5 + c.rng.uniform(-0.12, 0.12)
        petal(c, cx, cy, a, size * c.rng.uniform(0.9, 1.05), size * 0.42, pale, pink_tip)
    # eye + stamens
    loc = c.local(cx, cy, size * 0.35, 0)
    sl, u, v = loc
    d = np.hypot(u, v)
    c.over(sl, lerp([0.85, 0.25, 0.4], [0.95, 0.55, 0.65], np.clip(d / (size * 0.25), 0, 1)), aa(d - size * 0.24, 1.5))
    for k in range(10):
        a = c.rng.uniform(0, math.tau)
        L = size * c.rng.uniform(0.35, 0.5)
        ex, ey = cx + math.cos(a) * L, cy + math.sin(a) * L
        c.line(cx, cy, ex, ey, 1.2, 0.9, (0.95, 0.75, 0.8), (1.0, 0.9, 0.85))
        c.line(ex, ey, ex, ey, 2.4, 2.4, (0.95, 0.75, 0.35), (0.95, 0.75, 0.35))


def sakura_bud(c, cx, cy, size, angle):
    loc = c.local(cx, cy, size, angle)
    sl, u, v = loc
    sd = np.hypot(u / 0.6, v) - size * 0.5
    t = np.clip(v / size + 0.5, 0, 1)
    c.over(sl, lerp([0.85, 0.35, 0.5], [0.98, 0.7, 0.8], t), aa(sd))


def leaf(c, cx, cy, angle, length, width, col_a, col_b, rib=(1.1, 1.1, 1.0), serrate=0.0, power=0.8):
    """Pointed leaf from its base at (cx,cy)."""
    loc = c.local(cx + math.cos(angle) * length * 0.5, cy + math.sin(angle) * length * 0.5, length * 0.6, angle - math.pi / 2)
    if not loc:
        return
    sl, u, v = loc
    t = np.clip(v / length + 0.5, 0, 1)
    halfw = width * np.clip(np.sin(np.pi * t), 0, 1) ** power * (1 + serrate * np.sin(t * 60))
    sd = np.maximum(np.abs(u) - halfw, np.abs(v) - length * 0.5)
    alpha = aa(sd)
    side = np.clip(u / max(width, 1), -1, 1)
    rgb = lerp(col_a, col_b, 0.5 + 0.35 * side)
    ribm = np.clip(1 - np.abs(u) / 1.2, 0, 1)
    rgb = rgb * (1 + (np.asarray(rib) - 1) * ribm[..., None])
    rgb *= (0.8 + 0.2 * np.sin(np.pi * t))[..., None]
    c.over(sl, rgb, alpha)


def maple_leaf(c, cx, cy, size, angle, col):
    loc = c.local(cx, cy, size * 1.1, angle)
    if not loc:
        return
    sl, u, v = loc
    phi = np.arctan2(u, -v)  # 0 = leaf tip direction (up)
    r = np.hypot(u, v)
    lobes = np.zeros_like(r)
    for k in range(7):
        ang = (k - 3) * 0.48
        reach = size * (1.0 - 0.13 * abs(k - 3)) * (0.6 if abs(k - 3) == 3 else 1.0)
        d = np.abs(np.angle(np.exp(1j * (phi - ang))))
        lobes = np.maximum(lobes, reach * np.clip(1 - d / 0.3, 0, 1) ** 0.75)
    edge = np.maximum(lobes, size * 0.28) * (1 + 0.035 * np.sin(phi * 46))
    sd = r - edge
    alpha = aa(sd)
    # veins along the lobe centres
    vein = np.zeros_like(r)
    for k in range(7):
        ang = (k - 3) * 0.48
        d = np.abs(np.angle(np.exp(1j * (phi - ang)))) * r
        vein = np.maximum(vein, np.clip(1 - d / 1.3, 0, 1))
    base = np.asarray(col, np.float32)
    rgb = base * (0.78 + 0.25 * np.clip(r / size, 0, 1))[..., None]
    rgb = rgb * (1 - 0.18 * vein)[..., None]
    c.over(sl, rgb, alpha)
    # stem
    a = angle + math.pi / 2
    c.line(cx, cy, cx + math.cos(a) * size * 0.6, cy + math.sin(a) * size * 0.6, 2.2, 1.4, base * 0.6, base * 0.7)


def needle_tuft(c, cx, cy, size, dark, light):
    n = 46
    for k in range(n):
        a = c.rng.uniform(0, math.tau)
        L = size * c.rng.uniform(0.55, 1.0)
        ex, ey = cx + math.cos(a) * L, cy + math.sin(a) * L
        mx, my = cx + math.cos(a) * L * 0.1, cy + math.sin(a) * L * 0.1
        k2 = c.rng.uniform(0.7, 1.1)
        c.line(mx, my, ex, ey, 2.2, 1.0, np.asarray(dark) * k2, np.asarray(light) * k2)
    c.over(*_disc(c, cx, cy, size * 0.05, (0.18, 0.2, 0.1)))


def _disc(c, cx, cy, r, col):
    sl, xx, yy = c.window(cx, cy, r + 2)
    d = np.hypot(xx - cx, yy - cy) - r
    return sl, np.broadcast_to(np.asarray(col, np.float32), d.shape + (3,)), aa(d)


def azalea_flower(c, cx, cy, size, rot, col):
    c.shade(cx + size * 0.1, cy + size * 0.15, size * 1.2, 0.35)
    deep = np.asarray(col) * 0.75
    for k in range(5):
        a = rot + k * math.tau / 5
        petal(c, cx, cy, a, size, size * 0.55, deep, col, notch=0.0)
    loc = c.local(cx, cy, size * 0.3, 0)
    sl, u, v = loc
    d = np.hypot(u, v)
    c.over(sl, np.broadcast_to(deep * 0.7, d.shape + (3,)), aa(d - size * 0.18, 1.5))
    for k in range(5):
        a = c.rng.uniform(0, math.tau)
        L = size * 0.75
        c.line(cx, cy, cx + math.cos(a) * L, cy + math.sin(a) * L, 1.2, 1.0, (0.95, 0.85, 0.85), (0.6, 0.15, 0.25))


# --- Cards --------------------------------------------------------------------------------------

BRANCH_DARK = (0.22, 0.13, 0.11)
BRANCH_LIGHT = (0.38, 0.25, 0.2)


def twigs(c, n, length, width, dark=BRANCH_DARK, light=BRANCH_LIGHT, spread=0.9):
    """A few branching twigs from the card centre outwards; returns their points."""
    s = c.s
    pts = []
    for i in range(n):
        a = c.rng.uniform(0, math.tau)
        x, y = s / 2, s / 2
        w = width
        steps = 6
        for k in range(steps):
            a += c.rng.uniform(-0.35, 0.35)
            L = length / steps
            nx, ny = x + math.cos(a) * L, y + math.sin(a) * L
            c.line(x, y, nx, ny, w, w * 0.8, dark, light)
            pts.append((nx, ny))
            if c.rng.random() < 0.45:
                b = a + c.rng.choice([-1, 1]) * c.rng.uniform(0.5, 0.9)
                bx, by = nx + math.cos(b) * L * 1.6, ny + math.sin(b) * L * 1.6
                c.line(nx, ny, bx, by, w * 0.6, w * 0.35, dark, light)
                pts.append((bx, by))
            x, y, w = nx, ny, w * 0.8
    return pts


def sakura_card(size=1024, seed=1):
    c = Canvas(size, seed)
    # Thin, soft twigs: the 3D branches carry the structure, these only fill the gaps.
    twigs(c, 3, size * 0.36, size * 0.009, (0.42, 0.28, 0.27), (0.55, 0.38, 0.36))
    pts = blob_points(c, 250, size * 0.45)
    for (x, y) in pts:
        f = c.rng.uniform(0.85, 1.15)
        if c.rng.random() < 0.12:
            sakura_bud(c, x, y, size * 0.022 * f, c.rng.uniform(0, math.tau))
        else:
            sakura_flower(c, x, y, size * 0.034 * f, c.rng.uniform(0, math.tau), c.rng.uniform(0, 1))
    # a few young bronze-green leaves peeking out
    for (x, y) in blob_points(c, 8, size * 0.4):
        leaf(c, x, y, c.rng.uniform(0, math.tau), size * 0.05, size * 0.016, (0.4, 0.5, 0.2), (0.5, 0.55, 0.24))
    return c.img


def maple_card(size=1024, seed=2):
    c = Canvas(size, seed)
    twigs(c, 5, size * 0.42, size * 0.012, (0.25, 0.15, 0.12), (0.4, 0.22, 0.16))
    palette = [(0.78, 0.1, 0.06), (0.68, 0.06, 0.08), (0.86, 0.22, 0.05), (0.9, 0.38, 0.06), (0.92, 0.55, 0.1), (0.6, 0.08, 0.1)]
    for (x, y) in blob_points(c, 150, size * 0.45):
        col = np.asarray(palette[c.rng.integers(len(palette))]) * c.rng.uniform(0.85, 1.1)
        c.shade(x + 6, y + 8, size * 0.06, 0.3)
        maple_leaf(c, x, y, size * c.rng.uniform(0.045, 0.06), c.rng.uniform(0, math.tau), col)
    return c.img


def pine_card(size=1024, seed=3):
    c = Canvas(size, seed)
    twigs(c, 6, size * 0.4, size * 0.02, (0.25, 0.18, 0.13), (0.35, 0.26, 0.18))
    for (x, y) in blob_points(c, 95, size * 0.44):
        k = c.rng.uniform(0.8, 1.1)
        c.shade(x + 5, y + 7, size * 0.09, 0.35)
        needle_tuft(c, x, y, size * c.rng.uniform(0.07, 0.1), np.array([0.08, 0.2, 0.1]) * k, np.array([0.24, 0.4, 0.18]) * k)
    return c.img


def bamboo_card(size=1024, seed=4):
    """Sprays of long narrow leaves hanging from thin twigs (card hangs vertically)."""
    c = Canvas(size, seed)
    s = size
    for i in range(7):
        x = s * c.rng.uniform(0.15, 0.85)
        y = s * c.rng.uniform(0.05, 0.3)
        a = math.pi / 2 + c.rng.uniform(-0.6, 0.6)
        for k in range(5):
            L = s * 0.1
            nx, ny = x + math.cos(a) * L, y + math.sin(a) * L
            c.line(x, y, nx, ny, 3.0, 2.4, (0.42, 0.45, 0.2), (0.5, 0.52, 0.24))
            for side in (-1, 1):
                if c.rng.random() < 0.8:
                    la = a + side * c.rng.uniform(0.35, 0.8)
                    k2 = c.rng.uniform(0.8, 1.1)
                    leaf(c, nx, ny, la, s * c.rng.uniform(0.15, 0.22), s * 0.022,
                         np.array([0.28, 0.45, 0.12]) * k2, np.array([0.45, 0.6, 0.2]) * k2, (1.15, 1.15, 1.0), power=0.6)
            x, y = nx, ny
            a += c.rng.uniform(-0.25, 0.25)
    return c.img


def azalea_card(size=1024, seed=5):
    c = Canvas(size, seed)
    for (x, y) in blob_points(c, 260, size * 0.46):
        k = c.rng.uniform(0.8, 1.1)
        leaf(c, x, y, c.rng.uniform(0, math.tau), size * 0.06, size * 0.022,
             np.array([0.1, 0.25, 0.08]) * k, np.array([0.2, 0.38, 0.12]) * k, (1.2, 1.2, 1.1))
    palette = [(0.95, 0.35, 0.6), (0.98, 0.5, 0.7), (0.85, 0.2, 0.45), (0.98, 0.75, 0.85)]
    for (x, y) in blob_points(c, 26, size * 0.38):
        azalea_flower(c, x, y, size * 0.045, c.rng.uniform(0, math.tau), np.asarray(palette[c.rng.integers(len(palette))]))
    return c.img


def petals_card(size=1024, seed=6):
    """Fallen sakura petals for the ground."""
    c = Canvas(size, seed)
    for (x, y) in blob_points(c, 420, size * 0.47, edge_bias=0.9):
        k = c.rng.uniform(0.8, 1.0)
        petal(c, x, y, c.rng.uniform(0, math.tau), size * 0.03, size * 0.014,
              np.array([1.0, 0.9, 0.93]) * k, np.array([0.97, 0.7, 0.8]) * k, curl=c.rng.uniform(0, 1))
    return c.img


# --- Bark --------------------------------------------------------------------------------------

def periodic_noise(w, h, cx, cy, rng):
    """Tileable smooth value noise with cx x cy cells."""
    g = rng.random((cy, cx)).astype(np.float32)
    x = np.arange(w, dtype=np.float32) / w * cx
    y = np.arange(h, dtype=np.float32) / h * cy
    xi = np.floor(x).astype(int)
    yi = np.floor(y).astype(int)
    xf = x - xi
    yf = y - yi
    xf = xf * xf * (3 - 2 * xf)
    yf = yf * yf * (3 - 2 * yf)
    x0, x1 = xi % cx, (xi + 1) % cx
    y0, y1 = yi % cy, (yi + 1) % cy
    a = g[np.ix_(y0, x0)] * (1 - xf) + g[np.ix_(y0, x1)] * xf
    b = g[np.ix_(y1, x0)] * (1 - xf) + g[np.ix_(y1, x1)] * xf
    return a * (1 - yf[:, None]) + b * yf[:, None]


def fbm(w, h, cx, cy, octaves, rng):
    out = np.zeros((h, w), np.float32)
    amp, tot = 1.0, 0.0
    for o in range(octaves):
        out += periodic_noise(w, h, cx * 2 ** o, cy * 2 ** o, rng) * amp
        tot += amp
        amp *= 0.5
    return out / tot


def bark(w=512, h=1024, seed=7):
    """Neutral bark detail (tinted by the vertex colour): vertical fissures plus
    the horizontal lenticel marks cherry bark has. Returns (albedo, normal)."""
    rng = np.random.default_rng(seed)
    warp = fbm(w, h, 4, 4, 3, rng)
    fiss = fbm(w, h, 10, 3, 4, rng)
    xs = (np.arange(w)[None, :] / w + 0.08 * warp) % 1.0
    fiss_idx = (xs * w).astype(int) % w
    ridges = 1 - np.abs(np.take_along_axis(fiss, fiss_idx, axis=1) * 2 - 1)
    ridges = np.clip(ridges, 0, 1) ** 2.2
    grain = fbm(w, h, 64, 16, 2, rng)
    height = 0.55 * ridges + 0.25 * grain + 0.2 * fbm(w, h, 8, 8, 3, rng)
    # lenticels: short horizontal dashes
    len_mask = np.zeros((h, w), np.float32)
    for i in range(160):
        y = rng.integers(0, h)
        x = rng.integers(0, w)
        L = rng.integers(10, 30)
        xsl = (np.arange(x, x + L) % w)
        len_mask[y % h, xsl] = 1
        len_mask[(y + 1) % h, xsl] = 0.6
    height = height - 0.35 * len_mask
    v = 0.62 + 0.42 * height
    alb = np.stack([v, v * 0.97, v * 0.95], -1)
    alb[..., :3] *= (1 - 0.35 * len_mask)[..., None]
    alb = np.dstack([alb, np.ones((h, w), np.float32)])
    dx = np.roll(height, -1, 1) - np.roll(height, 1, 1)
    dy = np.roll(height, -1, 0) - np.roll(height, 1, 0)
    n = np.stack([-dx * 6, dy * 6, np.ones_like(dx)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    nrm = np.dstack([n * 0.5 + 0.5, np.ones((h, w), np.float32)])
    return alb, nrm


def main():
    os.makedirs(OUT, exist_ok=True)
    for name, fn in [("sakura_card", sakura_card), ("maple_card", maple_card), ("pine_card", pine_card),
                     ("bamboo_card", bamboo_card), ("azalea_card", azalea_card), ("petals_card", petals_card)]:
        save_png(os.path.join(OUT, name + ".png"), fn())
    alb, nrm = bark()
    save_png(os.path.join(OUT, "bark_albedo.png"), alb)
    save_png(os.path.join(OUT, "bark_normal.png"), nrm)


if __name__ == "__main__":
    main()
