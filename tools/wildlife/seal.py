"""The harbour seal, swimming and hauled out, near and far, with one painted coat texture.

Metres, nose +Y, up +Z. Hauled out, the belly rests at height 0. Run inside Blender.
Texture: across = nose to tail; up = round the body from the back (0) to the belly (BODY), the
same on both sides; the strip above BODY colours the flippers.
"""
import math

import bpy
import numpy as np
from mathutils import Vector

LENGTH = 1.6
SIZE = 512
BODY = 0.86
BACK, SIDE, BELLY = (0.36, 0.40, 0.46), (0.60, 0.63, 0.66), (0.93, 0.92, 0.89)
SPOT, FLECK, DARK = (0.17, 0.18, 0.21), (0.72, 0.74, 0.75), (0.04, 0.04, 0.045)
FACE = (0.66, 0.67, 0.67)
FLIPPER, EDGE = (0.46, 0.49, 0.53), (0.24, 0.26, 0.29)

# z from the nose, half width, top, bottom (fractions of the length)
SWIM = [(0.010, 0.026, 0.042, 0.002), (0.040, 0.040, 0.054, -0.008), (0.060, 0.058, 0.078, -0.018),
        (0.095, 0.068, 0.088, -0.034), (0.135, 0.068, 0.082, -0.052), (0.185, 0.084, 0.086, -0.078),
        (0.250, 0.110, 0.100, -0.100), (0.350, 0.134, 0.112, -0.118), (0.480, 0.137, 0.110, -0.118),
        (0.600, 0.116, 0.092, -0.100), (0.720, 0.084, 0.066, -0.072), (0.820, 0.050, 0.040, -0.042),
        (0.880, 0.032, 0.026, -0.026)]
HAULED = [(0.010, 0.026, 0.200, 0.160), (0.040, 0.040, 0.212, 0.152), (0.060, 0.058, 0.236, 0.142),
          (0.095, 0.068, 0.247, 0.124), (0.135, 0.068, 0.238, 0.090), (0.185, 0.084, 0.224, 0.044),
          (0.250, 0.112, 0.230, 0.010), (0.350, 0.136, 0.236, 0.000), (0.480, 0.138, 0.212, 0.000),
          (0.600, 0.116, 0.172, 0.002), (0.720, 0.084, 0.126, 0.008), (0.820, 0.050, 0.092, 0.022),
          (0.880, 0.032, 0.078, 0.032)]
FAR = (0, 3, 5, 7, 9, 11)


def paint(path):
    """The coat: light sides, a darker back, spots, eyes, nose and mouth."""
    rng = np.random.default_rng(115)
    n = int(SIZE * BODY)
    z = (np.arange(SIZE) + 0.5) / SIZE
    a = (np.arange(n) + 0.5) / n  # 0 = back, 1 = belly
    zz, aa = np.meshgrid(z, a)
    back, side, belly, spot, fleck, dark, flip, edge = (np.array(c) for c in (BACK, SIDE, BELLY, SPOT, FLECK, DARK, FLIPPER, EDGE))

    def step(x, lo, hi):
        t = np.clip((x - lo) / (hi - lo), 0, 1)
        return (t * t * (3 - 2 * t))[..., None]

    img = back + (side - back) * step(aa, 0.12, 0.40)
    img = img + (belly - img) * step(aa, 0.36, 0.62)
    # A paler muzzle and cheeks.
    img = img + (np.array(FACE) - img) * step(0.06 - zz, 0.0, 0.03) * step(aa, 0.15, 0.4) * (1 - step(aa, 0.6, 0.8))
    girth = np.interp(z, [0, 0.05, 0.1, 0.2, 0.35, 0.47, 0.6, 0.75, 0.9], [0.02, 0.05, 0.07, 0.08, 0.12, 0.13, 0.11, 0.065, 0.02]) * math.pi

    def blot(cz, ca, r, col, wobble=0.25):
        """An uneven spot of radius r (fraction of the length), true to size round the body."""
        g = np.interp(cz, z, girth)
        dz, da = (zz - cz) / r, (aa - ca) * g / r
        ang = np.arctan2(da, dz)
        p1, p2 = rng.uniform(0, 6.28, 2)
        edge_r = 1 + wobble * (np.sin(2 * ang + p1) * 0.6 + np.sin(3 * ang + p2) * 0.6)
        img[np.hypot(dz, da) < edge_r] = col

    def scatter(count, lo, hi, r0, r1, col, gap):
        done = []
        for _ in range(count * 30):
            if len(done) >= count:
                break
            cz, ca, r = rng.uniform(0.13, 0.86), rng.uniform(lo, hi), rng.uniform(r0, r1)
            g = np.interp(cz, z, girth)
            if all(math.hypot(cz - q[0], (ca - q[1]) * g) > (r + q[2]) * gap for q in done):
                done.append((cz, ca, r))
                blot(cz, ca, r, col)

    scatter(45, 0.0, 0.42, 0.0030, 0.0060, fleck, 2.2)
    scatter(130, 0.0, 0.40, 0.0030, 0.0068, spot, 1.9)
    scatter(45, 0.40, 0.62, 0.0026, 0.0048, spot * 1.5, 3.0)
    # The face: a dark nose, the mouth, big dark eyes with a pale rim, whisker dots.
    img[(zz < 0.014) & (aa < 0.62)] = dark
    mouth = 0.70 - 1.2 * (zz - 0.02)
    img[(zz < 0.052) & (np.abs(aa - mouth) < 0.016)] = dark
    blot(0.068, 0.325, 0.0150, np.array(FACE), 0.0)
    blot(0.067, 0.325, 0.0120, dark, 0.0)
    blot(0.102, 0.36, 0.0040, dark, 0.0)  # the ear opening
    for i in range(3):
        for j in range(2):
            blot(0.022 + 0.009 * i, 0.50 + 0.06 * j, 0.0016, spot, 0.0)
    full = np.ones((SIZE, SIZE, 4), np.float32)
    full[:n, :, :3] = img
    m = SIZE - n
    toes = 0.5 + 0.5 * np.cos(np.linspace(0, 5 * 2 * math.pi, m))  # five toes across the flipper
    u = z[None, :, None]
    strip = flip + (edge - flip) * np.clip(u * 1.4 - 0.3, 0, 1)
    full[n:, :, :3] = strip * (1 - 0.22 * (1 - toes[:, None, None]) * np.clip(u * 2, 0, 1))
    out = bpy.data.images.new("seal_pattern", SIZE, SIZE, alpha=False)
    out.pixels = full.ravel().tolist()
    out.filepath_raw = path
    out.file_format = "PNG"
    out.save()
    return out


def build(name, material, hauled, far):
    st = HAULED if hauled else SWIM
    st = [st[i] for i in FAR] if far else st
    angles = [math.radians(a) for a in ((90, 30, -30, -90) if far else (90, 45, 0, -45, -90))]
    verts, uvs = [], []

    def pt(x, z, h):
        return Vector((x * LENGTH, (0.5 - z) * LENGTH, h * LENGTH))

    def tri(a, b, c, ref):
        pts = [a, b, c]
        n = (b[0] - a[0]).cross(c[0] - a[0])
        if n.length < 1e-9:
            return
        if n.dot((a[0] + b[0] + c[0]) / 3 - ref) < 0:
            pts = [a, c, b]
        for p, uv in pts:
            verts.append(tuple(p))
            uvs.append(uv)

    nose = (0.0, 0.182 if hauled else 0.022)
    tail = (0.910, 0.055 if hauled else 0.0)
    for s in (-1, 1):
        rings = []
        for z, w, t, b in st:
            m, r = (t + b) / 2, (t - b) / 2
            grow = 1.06 if far else 1.0
            rings.append([(pt(s * w * grow * math.cos(a), z, m + r * math.sin(a)), (z, BODY * (0.5 - a / math.pi)))
                          for a in angles])
        mids = [pt(0, z, (t + b) / 2) for z, _w, t, b in st]
        for i, (p, q) in enumerate(zip(rings, rings[1:])):
            ref = (mids[i] + mids[i + 1]) / 2
            for k in range(len(angles) - 1):
                tri(p[k], q[k], q[k + 1], ref)
                tri(p[k], q[k + 1], p[k + 1], ref)
        for k in range(len(angles) - 1):
            for end, ring, ref in ((nose, rings[0], mids[1]), (tail, rings[-1], mids[-2])):
                v = (ring[k][1][1] + ring[k + 1][1][1]) / 2
                tri((pt(0, *end), (end[0] + 0.002, v)), ring[k], ring[k + 1], ref)

        def fin(points):
            """points: ((x, z, h), along 0..1, across 0..1), a fan from the first."""
            f = [(pt(s * x, z, h), (u * 0.96 + 0.02, BODY + 0.01 + v * (0.98 - BODY))) for (x, z, h), u, v in points]
            for b, c in zip(f[1:], f[2:]):
                tri(f[0], b, c, f[0][0] - Vector((0, 0, 1)))

        if hauled:  # planted under the chest, toes forward; the hind flippers a fan just off the rock
            fin([((0.092, 0.290, 0.060), 0, 1), ((0.068, 0.205, 0.080), 0, 0), ((0.126, 0.158, 0.012), 0.8, 0),
                 ((0.150, 0.146, 0.004), 1, 0.35), ((0.178, 0.168, 0.004), 1, 0.7), ((0.170, 0.212, 0.008), 0.7, 1)])
        else:
            fin([((0.102, 0.345, -0.060), 0, 1), ((0.084, 0.255, -0.050), 0, 0), ((0.150, 0.330, -0.118), 0.6, 0),
                 ((0.176, 0.400, -0.146), 1, 0.3), ((0.160, 0.438, -0.146), 1, 0.7), ((0.134, 0.420, -0.112), 0.6, 1)])
        h = 0.055 if hauled else 0.0
        fin([((0.004, 0.865, h), 0, 0.5), ((0.040, 0.890, h + 0.014), 0.1, 0), ((0.088, 0.972, h + 0.040), 0.85, 0),
             ((0.082, 0.994, h + 0.028), 1, 0.3), ((0.052, 1.000, h + 0.004), 1, 0.65), ((0.012, 0.980, h - 0.018), 0.9, 1)])
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts, [], [(i, i + 1, i + 2) for i in range(0, len(verts), 3)])
    ca = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    layer = me.uv_layers.new(name="UVMap")
    for i, uv in enumerate(uvs):
        layer.data[i].uv = uv
        ca.data[i].color = (1, 1, 1, 1)
    me.materials.append(material)
    return me
