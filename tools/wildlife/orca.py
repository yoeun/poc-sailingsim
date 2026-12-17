"""Builds the low-poly orca (metres, nose +Y, up +Z), male or female. Run inside Blender.

Proportions are fractions of the body length L. The white belly's edge is a column of the body
mesh; the eye patch and the saddle are cut into the body's triangles from the side.
"""
import math

import bmesh
import bpy
from mathutils import Vector

L = 7.0
BLACK = (0.03, 0.032, 0.04)
WHITE = (0.95, 0.95, 0.94)
SADDLE = (0.52, 0.54, 0.57)

# z from the nose, half width, top, bottom, height of the white belly's edge
R = [
    (0.006, 0.020, 0.004, -0.032, -0.014), (0.035, 0.046, 0.034, -0.052, -0.021),
    (0.08, 0.068, 0.060, -0.070, -0.030), (0.15, 0.088, 0.084, -0.090, -0.054),
    (0.23, 0.102, 0.102, -0.107, -0.094), (0.32, 0.110, 0.115, -0.118, -0.111),
    (0.42, 0.109, 0.119, -0.121, -0.104), (0.52, 0.097, 0.108, -0.111, -0.048),
    (0.60, 0.081, 0.091, -0.092, -0.010), (0.65, 0.070, 0.080, -0.079, -0.013),
    (0.68, 0.063, 0.073, -0.071, -0.034), (0.78, 0.040, 0.053, -0.048, -0.024),
    (0.86, 0.023, 0.037, -0.032, -0.018),
    (0.92, 0.012, 0.022, -0.018, -0.008),
]
EYE = [(0.072, 0.008), (0.083, 0.021), (0.105, 0.027), (0.135, 0.023), (0.170, 0.008),
       (0.176, -0.001), (0.150, -0.010), (0.105, -0.012), (0.080, -0.005)]
SADDLES = [
    [(0.455, 0.140), (0.625, 0.140), (0.625, 0.074), (0.560, 0.062), (0.500, 0.060), (0.455, 0.080)],
    [(0.440, 0.082), (0.505, 0.082), (0.500, 0.055), (0.465, 0.026), (0.400, 0.004), (0.425, 0.040)],
]
# height above the back, front z, rear z, half thickness; then the tip (height, z)
DORSAL = {
    True: ([(0, 0.335, 0.485, 0.012), (0.045, 0.362, 0.459, 0.010), (0.11, 0.382, 0.446, 0.007),
            (0.18, 0.398, 0.438, 0.005), (0.218, 0.410, 0.434, 0.003)], (0.232, 0.424)),
    False: ([(0, 0.350, 0.470, 0.010), (0.035, 0.384, 0.459, 0.008), (0.072, 0.416, 0.462, 0.005),
             (0.100, 0.446, 0.474, 0.003)], (0.112, 0.480)),
}


def lin(c):
    return tuple((x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4) for x in c) + (1.0,)


def P(x, z, h):
    return Vector((x * L, -(z - 0.5) * L, h * L))


def side(v):
    """(z, h) of a point: its place in the side view."""
    return (0.5 - v.y / L, v.z / L)


class Builder:
    def __init__(self):
        self.tris = []

    def tri(self, a, b, c, col, ref):
        n = (b - a).cross(c - a)
        if n.length < 1e-7:
            return
        if n.dot((a + b + c) / 3 - ref) < 0:
            b, c = c, b
        self.tris.append((a, b, c, col))

    def quad(self, a, b, c, d, col, ref):
        self.tri(a, b, c, col, ref)
        self.tri(a, c, d, col, ref)

    def paint(self, poly, col):
        """Cuts the convex side-view polygon into the triangles and colours the inside."""
        area = sum(p[0] * q[1] - q[0] * p[1] for p, q in zip(poly, poly[1:] + poly[:1]))
        poly = poly if area > 0 else poly[::-1]
        out = []
        for a, b, c, old in self.tris:
            inside, rest = [a, b, c], []
            for p, q in zip(poly, poly[1:] + poly[:1]):
                def dist(v):
                    z, h = side(v)
                    d = (q[0] - p[0]) * (h - p[1]) - (q[1] - p[1]) * (z - p[0])
                    return 0.0 if abs(d) < 1e-9 else d
                keep, cut = [], []
                for i, v in enumerate(inside):
                    w = inside[(i + 1) % len(inside)]
                    dv, dw = dist(v), dist(w)
                    if dv >= 0:
                        keep.append(v)
                    if dv <= 0:
                        cut.append(v)
                    if dv * dw < 0:
                        m = v.lerp(w, dv / (dv - dw))
                        keep.append(m)
                        cut.append(m)
                if len(cut) > 2:
                    rest.append(cut)
                inside = keep
                if len(inside) < 3:
                    break
            if len(inside) < 3:
                out.append((a, b, c, old))
                continue
            for ring, colour in [(r, old) for r in rest] + [(inside, col)]:
                for i in range(1, len(ring) - 1):
                    t = (ring[0], ring[i], ring[i + 1])
                    if (t[1] - t[0]).cross(t[2] - t[0]).length > 1e-5:
                        out.append((*t, colour))
        self.tris = out


def mid(r):
    return (r[2] + r[3]) / 2 if r[0] < 0.1 else 0.0


def ring(r, s):
    """One side of a station: top, two upper points, one above the edge, the edge, belly, keel."""
    z, w, t, b, edge = r
    m = mid(r)
    f = max(-1, min(1, (edge - m) / ((t - m) if edge > m else (m - b))))
    e = math.asin(f)
    out = []
    for a in (math.pi / 2, 0.82, 0.2, (0.2 + e) / 2, e, (e - math.pi / 2) / 2, -math.pi / 2):
        h = m + ((t - m) if a > 0 else (m - b)) * math.sin(a)
        out.append(P(s * w * max(0, math.cos(a)) ** 0.9, z, h))
    return out


def top(z):
    for a, b in zip(R, R[1:]):
        if a[0] <= z <= b[0]:
            return a[2] + (b[2] - a[2]) * (z - a[0]) / (b[0] - a[0])
    return 0.0


def body(bd):
    for s in (-1, 1):
        rings = [ring(r, s) for r in R]
        for i, (A, B) in enumerate(zip(rings, rings[1:])):
            z = (R[i][0] + R[i + 1][0]) / 2
            ref = P(0, z, (mid(R[i]) + mid(R[i + 1])) / 2)
            for k in range(6):
                white = k > 3 and (z < 0.68 or z > 0.86)
                bd.quad(A[k], B[k], B[k + 1], A[k + 1], WHITE if white else BLACK, ref)
        for k in range(6):
            bd.tri(P(0, -0.002, -0.014), rings[0][k], rings[0][k + 1], WHITE if k > 3 else BLACK, P(0, 0.02, -0.014))
            bd.tri(P(0, 0.955, 0), rings[-1][k], rings[-1][k + 1], BLACK, P(0, 0.92, 0))
    bd.paint(EYE, WHITE)
    for poly in SADDLES:
        bd.paint(poly, SADDLE)


def blade(bd, rows, tip, upper, lower, lead=None):
    """A fin of lens-shaped sections [front, upper ridge, lower ridge, rear] ending in a tip."""
    for a, b in zip(rows, rows[1:]):
        ref = (a[1] + a[2] + b[1] + b[2]) / 4
        bd.quad(a[0], b[0], b[1], a[1], upper, ref)
        bd.quad(a[1], b[1], b[3], a[3], upper, ref)
        bd.quad(a[0], b[0], b[2], a[2], lead or lower, ref)
        bd.quad(a[2], b[2], b[3], a[3], lower, ref)
    a = rows[-1]
    ref = (a[1] + a[2]) / 2
    for m, c in ((1, upper), (2, lead or lower)):
        bd.tri(a[0], a[m], tip, c, ref)
        bd.tri(a[m], a[3], tip, c, ref)


def fins(bd, male):
    rows, (th, tz) = DORSAL[male]
    base = top(0.41) - 0.008
    sec = []
    for i, (h, f, r, t) in enumerate(rows):
        hf, hr = (top(f) - 0.004, top(r) - 0.004) if i == 0 else (base + h, base + h)
        m = f + (r - f) * 0.4
        sec.append((P(0, f, hf), P(t, m, (hf + hr) / 2), P(-t, m, (hf + hr) / 2), P(0, r, hr)))
    blade(bd, sec, P(0, tz, base + th), BLACK, BLACK)

    size = 1.0 if male else 0.78
    for s in (-1, 1):
        r0 = Vector((s * 0.082, -0.205, -0.062))
        r1 = r0 + Vector((s * 0.110, -0.095, -0.088)) * size
        sp = (r1 - r0).normalized()
        ch = Vector((0, -1, 0))
        ch = (ch - sp * ch.dot(sp)).normalized()
        nr = ch.cross(sp)
        nr = nr if nr.z > 0 else -nr

        def pt(u, c, t):
            v = r0 + (r1 - r0) * u + ch * c + nr * t
            return P(v.x, -v.y, v.z)

        sec = [(pt(u, -c * 0.45 * size, 0), pt(u, -c * 0.1 * size, t), pt(u, -c * 0.1 * size, -t),
                pt(u, c * 0.55 * size, 0))
               for u, c, t in ((0, 0.058, 0.010), (0.3, 0.088, 0.009), (0.62, 0.098, 0.007), (0.88, 0.068, 0.004))]
        blade(bd, sec, pt(1, 0.008, 0), BLACK, BLACK)

        sec = []
        for x, le, te, t in ((0, 0.888, 0.975, 0.010), (0.05, 0.912, 0.992, 0.008), (0.1, 0.942, 1.0, 0.005),
                             (0.135, 0.972, 1.008, 0.003)):
            h = 0.12 * x * x
            m = le + (te - le) * 0.3
            sec.append((P(s * x, le, h), P(s * x, m, h + t), P(s * x, m, h - t), P(s * x, te, h)))
        blade(bd, sec, P(s * 0.155, 1.012, 0.003), BLACK, WHITE, lead=BLACK)


def build(material, male):
    bd = Builder()
    body(bd)
    fins(bd, male)
    colours = [BLACK, WHITE, SADDLE]
    verts = [tuple(v) for t in bd.tris for v in t[:3]]
    me = bpy.data.meshes.new("orca_male" if male else "orca_female")
    me.from_pydata(verts, [], [(i, i + 1, i + 2) for i in range(0, len(verts), 3)])
    # Merge the flat slivers the cuts leave (never across a colour), then triangulate again.
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.faces.ensure_lookup_table()
    for f, t in zip(bm.faces, bd.tris):
        f.material_index = colours.index(t[3])
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.002)
    bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(1.5), use_dissolve_boundaries=False,
                             verts=bm.verts, edges=bm.edges, delimit={"MATERIAL"})
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bm.to_mesh(me)
    bm.free()
    ca = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    for p in me.polygons:
        p.use_smooth = False
        for li in p.loop_indices:
            ca.data[li].color = lin(colours[p.material_index])
        p.material_index = 0
    me.materials.append(material)
    return me
