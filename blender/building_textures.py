"""Tileable textures for the buildings (school, shrine, houses).

The building materials in Godot map these with object-space triplanar
projection, so the models need no UVs. One texture tile = TILE metres (see the
uv1_scale in the .tres materials).

Run:  Blender -b --factory-startup --python blender/building_textures.py
"""
import os, sys, math
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from foliage_textures import save_png, fbm, periodic_noise  # noqa: E402

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
OUT = os.path.join(ROOT, "main/resources/models/buildings/textures")


def rgba(rgb):
    return np.dstack([np.clip(rgb, 0, 1), np.ones(rgb.shape[:2], np.float32)])


def normal_from(height, strength):
    dx = np.roll(height, -1, 1) - np.roll(height, 1, 1)
    dy = np.roll(height, -1, 0) - np.roll(height, 1, 0)
    n = np.stack([-dx * strength, dy * strength, np.ones_like(dx)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    return rgba(n * 0.5 + 0.5)


def wood_floor(size=1024, planks=8, seed=1):
    """Varnished floor boards running along U (one tile = 2 m)."""
    rng = np.random.default_rng(seed)
    h, w = size, size
    v = np.arange(h)[:, None] / h * planks
    plank = np.floor(v).astype(int)
    fv = v - plank
    grain = fbm(w, h, 6, 96, 4, rng)
    streak = fbm(w, h, 3, 256, 2, rng)
    tones = rng.uniform(0.82, 1.12, planks)
    offs = rng.uniform(0, 1, planks)
    u = (np.arange(w)[None, :] / w + offs[plank % planks]) % 1.0
    joint_u = np.minimum(u * 2 % 1.0, 1 - (u * 2 % 1.0))  # board ends every half tile
    base = np.array([0.62, 0.43, 0.26], np.float32)
    k = tones[plank % planks][..., None] * (0.85 + 0.25 * grain[..., None] + 0.1 * streak[..., None])
    rgb = base * k
    seam = np.clip(1 - np.minimum(fv, 1 - fv) * planks * 10, 0, 1) + np.clip(1 - joint_u * w / 3, 0, 1)
    rgb *= (1 - 0.55 * np.clip(seam, 0, 1))[..., None]
    height = 0.6 + 0.2 * grain - 0.5 * np.clip(seam, 0, 1)
    return rgba(rgb), normal_from(height, 3.0)


def wood_grain(size=512, seed=2):
    """Neutral wood grain for beams, posts and furniture (tinted by vertex colour)."""
    rng = np.random.default_rng(seed)
    g = fbm(size, size, 4, 48, 4, rng)
    rings = np.sin((np.arange(size)[:, None] / size * 40 + g * 6) * math.pi) * 0.5 + 0.5
    v = 0.75 + 0.2 * rings * g + 0.12 * fbm(size, size, 2, 128, 2, rng)
    rgb = np.stack([v, v * 0.97, v * 0.94], -1)
    return rgba(rgb), normal_from(rings * 0.5, 1.5)


def tatami(size=1024, seed=3):
    """One tatami mat (1.8 x 0.9 m, so the tile is stretched by the material): woven
    rush with a dark cloth border along the long edges."""
    rng = np.random.default_rng(seed)
    h, w = size // 2, size
    y = np.arange(h)[:, None] / h
    x = np.arange(w)[None, :] / w
    weave = 0.5 + 0.5 * np.sin(y * h * math.pi * 0.9) * 0.6 + 0.2 * np.sin(x * w * math.pi * 0.25)
    var = fbm(w, h, 8, 4, 3, rng)
    base = np.array([0.72, 0.68, 0.42], np.float32)
    rgb = base * (0.85 + 0.12 * weave + 0.12 * var)[..., None]
    border = (y < 0.06) | (y > 0.94)
    rgb[np.broadcast_to(border, rgb.shape[:2])] = np.array([0.12, 0.13, 0.12])
    height = np.where(border, 0.8, 0.5 + 0.1 * weave)
    return rgba(rgb), normal_from(height.astype(np.float32), 2.0)


def shoji(size=512, cells=(3, 4)):
    """Paper panel with a wooden lattice (one tile = one 0.9 x 1.8 m door panel)."""
    h, w = size, size // 2
    y = np.arange(h)[:, None] / h
    x = np.arange(w)[None, :] / w
    def bars(t, n, width):
        f = (t * n) % 1.0
        return np.minimum(f, 1 - f) < width
    lattice = bars(x, cells[0], 0.04) | bars(y, cells[1] * 2, 0.04 * 2)
    frame = (x < 0.05) | (x > 0.95) | (y < 0.03) | (y > 0.97) | ((y > 0.7) & (y < 0.73))
    paper = np.array([0.95, 0.93, 0.86], np.float32) * (0.97 + 0.03 * np.sin(y * 200))[..., None]
    wood = np.array([0.55, 0.4, 0.26], np.float32)
    rgb = np.where((lattice | frame)[..., None], wood, paper)
    # lower panel is solid wood (koshi-ita)
    rgb = np.where((y > 0.73)[..., None] & ~frame[..., None], wood * 0.85, rgb)
    rgb = np.broadcast_to(rgb, (h, w, 3)).astype(np.float32)
    return rgba(rgb)


def roof_tiles(size=512, seed=4):
    """Kawara: rows of curved grey clay tiles, ridges running along V."""
    rng = np.random.default_rng(seed)
    h, w = size, size
    x = np.arange(w)[None, :] / w
    y = np.arange(h)[:, None] / h
    cols, rows = 4, 4
    fx = (x * cols) % 1.0
    fy = (y * rows) % 1.0
    profile = np.abs(np.sin(fx * math.pi))                  # round channel tiles
    overlap = np.clip(1 - fy * 6, 0, 1)                     # shadow line where rows overlap
    var = fbm(w, h, 4, 4, 2, rng)
    k = 0.55 + 0.35 * profile - 0.35 * overlap + 0.12 * var
    rgb = np.stack([k * 0.42, k * 0.44, k * 0.47], -1)
    height = profile * 0.8 - overlap * 0.4
    return rgba(rgb.astype(np.float32)), normal_from(height.astype(np.float32), 5.0)


def plaster(size=512, seed=5):
    rng = np.random.default_rng(seed)
    n = fbm(size, size, 16, 16, 4, rng)
    v = 0.9 + 0.1 * n
    return rgba(np.stack([v, v, v], -1)), normal_from(n * 0.3, 2.0)


def main():
    os.makedirs(OUT, exist_ok=True)
    for name, fn in [("wood_floor", wood_floor), ("wood_grain", wood_grain), ("tatami", tatami),
                     ("roof_tiles", roof_tiles), ("plaster", plaster)]:
        alb, nrm = fn()
        save_png(os.path.join(OUT, name + "_albedo.png"), alb)
        save_png(os.path.join(OUT, name + "_normal.png"), nrm)
    save_png(os.path.join(OUT, "shoji_albedo.png"), shoji())


main()
