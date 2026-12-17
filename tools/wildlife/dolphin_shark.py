"""Builds the low-poly bottlenose dolphin and blacktip reef shark (metres, nose +Y, up +Z).

Run inside Blender with the orca module (orca.py) as `kit`: its Builder cuts the markings.
Proportions are fractions of the body length.
"""
import math

import bmesh
import bpy
from mathutils import Vector

DOLPHIN_L, SHARK_L = 2.5, 1.6
D_BACK, D_SIDE, D_BELLY = (0.27, 0.3, 0.35), (0.42, 0.455, 0.51), (0.9, 0.9, 0.9)
S_TOP, S_BELLY = (0.62, 0.51, 0.38), (0.94, 0.94, 0.92)
S_TIP, S_PALE, S_GILL = (0.03, 0.03, 0.035), (0.9, 0.86, 0.78), (0.2, 0.195, 0.18)
EYE = (0.02, 0.02, 0.025)

# z from the nose, half width, top, bottom, height of the pale belly's edge
DOLPHIN = [
    (0.004, 0.012, -0.030, -0.048, -0.040), (0.030, 0.020, -0.021, -0.053, -0.036),
    (0.052, 0.027, -0.012, -0.057, -0.033), (0.064, 0.042, 0.016, -0.061, -0.034),
    (0.088, 0.056, 0.038, -0.066, -0.038), (0.130, 0.072, 0.056, -0.074, -0.052),
    (0.200, 0.085, 0.077, -0.086, -0.068), (0.300, 0.092, 0.095, -0.098, -0.072),
    (0.400, 0.092, 0.101, -0.100, -0.070), (0.500, 0.083, 0.095, -0.093, -0.068),
    (0.580, 0.070, 0.081, -0.081, -0.067), (0.635, 0.060, 0.071, -0.071, -0.066),
    (0.740, 0.040, 0.052, -0.051, -0.026), (0.850, 0.019, 0.034, -0.030, -0.012),
    (0.910, 0.010, 0.018, -0.016, -0.004),
]
SHARK = [
    (0.004, 0.014, 0.012, -0.003, 0.000), (0.025, 0.034, 0.020, -0.014, -0.005),
    (0.050, 0.045, 0.027, -0.024, -0.011), (0.100, 0.057, 0.045, -0.041, -0.022),
    (0.200, 0.066, 0.075, -0.052, -0.033), (0.330, 0.067, 0.100, -0.058, -0.041),
    (0.450, 0.058, 0.090, -0.056, -0.040), (0.550, 0.046, 0.071, -0.045, -0.033),
    (0.590, 0.040, 0.063, -0.040, -0.029), (0.650, 0.031, 0.050, -0.032, -0.023),
    (0.720, 0.020, 0.030, -0.027, -0.019), (0.775, 0.013, 0.016, -0.025, -0.018),
]


def mid(r, head):
    return (r[2] + r[3]) / 2 if r[0] < head else 0.0


def top(st, z, i=2):
    for a, b in zip(st, st[1:]):
        if a[0] <= z <= b[0]:
            return a[i] + (b[i] - a[i]) * (z - a[0]) / (b[0] - a[0])
    return st[-1][i]


def body(kit, bd, st, head, colour, nose, tail):
    """Lofts the stations; colour(z, panel) with panels 0 (back) to 5 (keel), 4 and 5 belly."""
    def ring(r, s):
        z, w, t, b, edge = r
        m = mid(r, head)
        e = math.asin(max(-1, min(1, (edge - m) / ((t - m) if edge > m else (m - b)))))
        out = []
        for a in (math.pi / 2, 0.82, 0.2, (0.2 + e) / 2, e, (e - math.pi / 2) / 2, -math.pi / 2):
            h = m + ((t - m) if a > 0 else (m - b)) * math.sin(a)
            out.append(kit.P(s * w * max(0, math.cos(a)) ** 0.9, z, h))
        return out

    for s in (-1, 1):
        rings = [ring(r, s) for r in st]
        for i, (A, B) in enumerate(zip(rings, rings[1:])):
            z = (st[i][0] + st[i + 1][0]) / 2
            ref = kit.P(0, z, (mid(st[i], head) + mid(st[i + 1], head)) / 2)
            for k in range(6):
                c = colour(z, k)
                upper, lower = c if isinstance(c[0], tuple) else (c, c)
                bd.tri(A[k], B[k], B[k + 1], upper, ref)
                bd.tri(A[k], B[k + 1], A[k + 1], lower, ref)
        for k in range(6):
            bd.tri(kit.P(0, *nose), rings[0][k], rings[0][k + 1], colour(0, k), kit.P(0, 0.03, nose[1]))
            bd.tri(kit.P(0, *tail), rings[-1][k], rings[-1][k + 1], colour(0.8, 0), kit.P(0, st[-1][0] - 0.02, 0))


def fin(bd, rows, tip, bands, tip_col, lead=None):
    """Lens-shaped sections [front, ridge, ridge, rear]; bands = (upper, lower) colour per band."""
    for (a, b), (up, lo) in zip(zip(rows, rows[1:]), bands):
        ref = (a[1] + a[2] + b[1] + b[2]) / 4
        bd.quad(a[0], b[0], b[1], a[1], up, ref)
        bd.quad(a[1], b[1], b[3], a[3], up, ref)
        bd.quad(a[0], b[0], b[2], a[2], lead or lo, ref)
        bd.quad(a[2], b[2], b[3], a[3], lo, ref)
    a = rows[-1]
    ref = (a[1] + a[2]) / 2
    for m, c in ((1, tip_col[0]), (2, tip_col[1])):
        bd.tri(a[0], a[m], tip, c, ref)
        bd.tri(a[m], a[3], tip, c, ref)


def upright(kit, rows):
    """Sections of a fin in the centre plane from (front z, front h, rear z, rear h, thickness)."""
    out = []
    for fz, fh, rz, rh, t in rows:
        z, h = fz + (rz - fz) * 0.4, fh + (rh - fh) * 0.4
        out.append((kit.P(0, fz, fh), kit.P(t, z, h), kit.P(-t, z, h), kit.P(0, rz, rh)))
    return out


def paired(kit, s, root, tip, rows, front=0.45):
    """Sections of a side fin along root -> tip, each (position, chord, thickness); points (x, z, h)."""
    r0, r1 = (Vector((s * p[0], -p[1], p[2])) for p in (root, tip))
    sp = (r1 - r0).normalized()
    ch = Vector((0, -1, 0))
    ch = (ch - sp * ch.dot(sp)).normalized()
    nr = ch.cross(sp)
    nr = nr if nr.z > 0 else -nr

    def pt(u, c, t):
        v = r0 + (r1 - r0) * u + ch * c + nr * t
        return kit.P(v.x, -v.y, v.z)

    return [(pt(u, -c * front, 0), pt(u, -c * 0.1, t), pt(u, -c * 0.1, -t), pt(u, c * (1 - front), 0))
            for u, c, t in rows], kit.P(s * tip[0], tip[1], tip[2])


def dot(z, h, rz, rh, n=6):
    return [(z + rz * math.cos(math.tau * i / n), h + rh * math.sin(math.tau * i / n)) for i in range(n)]


def dolphin(kit):
    kit.L = DOLPHIN_L
    bd = kit.Builder()

    def colour(z, k):
        if k > 3 and z < 0.635:
            return D_BELLY
        # The lighter side band narrows to a point towards the tail.
        end = {2: 0.5, 3: 0.635}.get(k, 0)
        if z < end:
            return D_SIDE
        return (D_BACK, D_SIDE) if z < end + 0.1 and end else D_BACK

    body(kit, bd, DOLPHIN, 0.12, colour, (-0.002, -0.039), (0.945, 0))
    bd.paint(dot(0.117, -0.010, 0.0095, 0.0075), EYE)
    b = top(DOLPHIN, 0.48) - 0.004
    rows = upright(kit, [(0.415, top(DOLPHIN, 0.415) - 0.004, 0.545, top(DOLPHIN, 0.545) - 0.004, 0.010),
                         (0.457, b + 0.030, 0.532, b + 0.030, 0.007), (0.490, b + 0.056, 0.531, b + 0.056, 0.005),
                         (0.515, b + 0.073, 0.540, b + 0.073, 0.003)])
    fin(bd, rows, kit.P(0, 0.553, b + 0.081), [(D_BACK, D_BACK)] * 3, (D_BACK, D_BACK))
    for s in (-1, 1):
        rows, tip = paired(kit, s, (0.070, 0.245, -0.060), (0.165, 0.350, -0.125),
                           [(0, 0.070, 0.009), (0.3, 0.068, 0.008), (0.62, 0.050, 0.006), (0.86, 0.028, 0.003)])
        fin(bd, rows, tip, [(D_BACK, D_SIDE)] * 3, (D_BACK, D_SIDE))
        rows = []
        for x, le, te, t in ((0, 0.892, 0.960, 0.009), (0.045, 0.912, 0.978, 0.007), (0.09, 0.940, 0.990, 0.005),
                             (0.12, 0.970, 1.002, 0.003)):
            h, m = 0.12 * x * x, le + (te - le) * 0.35
            rows.append((kit.P(s * x, le, h), kit.P(s * x, m, h + t), kit.P(s * x, m, h - t), kit.P(s * x, te, h)))
        fin(bd, rows, kit.P(s * 0.138, 1.010, 0.002), [(D_BACK, D_SIDE)] * 3, (D_BACK, D_SIDE))
    return bd


def shark(kit):
    kit.L = SHARK_L
    bd = kit.Builder()
    body(kit, bd, SHARK, 0.0, lambda z, k: S_BELLY if k > 3 else S_TOP, (-0.001, 0.004), (0.846, -0.033))
    bd.paint(dot(0.070, 0.003, 0.008, 0.007), EYE)
    bd.paint([(0.060, -0.028), (0.064, -0.024), (0.108, -0.025), (0.106, -0.029)], S_GILL)
    for i in range(3):
        z = 0.188 + 0.016 * i
        bd.paint([(z + 0.003, -0.030), (z + 0.008, -0.030), (z + 0.005, 0.016), (z, 0.016)], S_GILL)
    sand, tips = (S_TOP, S_TOP), (S_TIP, S_TIP)
    rows = upright(kit, [(0.330, top(SHARK, 0.330) - 0.004, 0.466, top(SHARK, 0.466) - 0.004, 0.008),
                         (0.366, 0.136, 0.444, 0.136, 0.006), (0.387, 0.163, 0.441, 0.158, 0.004),
                         (0.410, 0.187, 0.440, 0.187, 0.003)])
    fin(bd, rows, kit.P(0, 0.437, 0.200), [sand, sand, tips], tips)
    rows = upright(kit, [(0.648, 0.047, 0.715, 0.028, 0.004), (0.679, 0.064, 0.709, 0.060, 0.002)])
    fin(bd, rows, kit.P(0, 0.708, 0.084), [sand], tips)
    rows = upright(kit, [(0.655, -0.028, 0.708, -0.024, 0.004), (0.680, -0.053, 0.706, -0.050, 0.002)])
    fin(bd, rows, kit.P(0, 0.710, -0.072), [(S_BELLY, S_BELLY)], tips)
    # The tail: a long low upper lobe with a black trailing edge, a black-tipped lower lobe.
    rows = upright(kit, [(0.760, -0.005, 0.851, -0.036, 0.008), (0.851, 0.060, 0.908, 0.017, 0.005),
                         (0.950, 0.110, 0.968, 0.080, 0.003)])
    fin(bd, rows, kit.P(0, 1.0, 0.128), [sand, sand], tips)
    rows = upright(kit, [(0.760, -0.005, 0.851, -0.036, 0.008), (0.822, -0.083, 0.857, -0.060, 0.004)])
    fin(bd, rows, kit.P(0, 0.867, -0.113), [sand], tips)
    bd.paint([(0.852, -0.042), (0.912, 0.012), (0.972, 0.078), (0.963, 0.087), (0.842, -0.029)], S_TIP)
    for s in (-1, 1):
        rows, tip = paired(kit, s, (0.054, 0.265, -0.030), (0.190, 0.345, -0.112),
                           [(0, 0.096, 0.008), (0.35, 0.076, 0.006), (0.68, 0.054, 0.004), (0.88, 0.034, 0.002)], 0.5)
        fin(bd, rows, tip, [(S_TOP, S_BELLY), (S_TOP, S_BELLY), tips], tips)
        rows, tip = paired(kit, s, (0.030, 0.552, -0.034), (0.078, 0.592, -0.080),
                           [(0, 0.066, 0.004), (0.6, 0.044, 0.002)], 0.5)
        fin(bd, rows, tip, [(S_TOP, S_BELLY)], tips)
    return bd


WHITE_L = 4.5
W_BACK, W_SIDE, W_BELLY = (0.29, 0.295, 0.31), (0.41, 0.425, 0.445), (0.93, 0.93, 0.92)
WHITE_SHARK = [
    (0.005, 0.009, 0.005, -0.007, -0.004), (0.040, 0.030, 0.019, -0.028, -0.018),
    (0.085, 0.047, 0.032, -0.050, -0.031), (0.136, 0.060, 0.045, -0.072, -0.041),
    (0.230, 0.074, 0.060, -0.089, -0.054), (0.360, 0.076, 0.074, -0.098, -0.061),
    (0.490, 0.068, 0.069, -0.086, -0.058), (0.560, 0.058, 0.060, -0.073, -0.043),
    (0.630, 0.047, 0.047, -0.056, -0.021), (0.715, 0.034, 0.031, -0.028, -0.009),
    (0.805, 0.023, 0.019, -0.012, -0.003), (0.850, 0.014, 0.014, -0.010, -0.002),
]


def white_shark(kit):
    kit.L = WHITE_L
    st = WHITE_SHARK
    bd = kit.Builder()
    body(kit, bd, st, 0.0, lambda z, k: W_BELLY if k > 3 else (W_BACK if k < 2 else W_SIDE), (-0.002, -0.001), (0.885, 0.002))
    bd.paint(dot(0.068, 0.004, 0.0065, 0.0065), EYE)
    bd.paint([(0.070, -0.045), (0.074, -0.039), (0.106, -0.037), (0.104, -0.041)], EYE)
    for i in range(5):
        z = 0.214 + 0.015 * i
        bd.paint([(z + 0.004, -0.046), (z + 0.008, -0.046), (z + 0.004, 0.022), (z, 0.022)], S_GILL)
    back, side = (W_BACK, W_BACK), (W_SIDE, W_SIDE)
    b = top(st, 0.42) - 0.004
    rows = upright(kit, [(0.362, top(st, 0.362) - 0.004, 0.474, top(st, 0.474) - 0.004, 0.009),
                         (0.392, b + 0.036, 0.462, b + 0.034, 0.007), (0.417, b + 0.070, 0.457, b + 0.070, 0.005),
                         (0.437, b + 0.094, 0.456, b + 0.094, 0.003)])
    fin(bd, rows, kit.P(0, 0.455, b + 0.107), [back] * 3, back)
    for sign, i, z, c in ((1, 2, 0.705, back), (-1, 3, 0.728, (W_BELLY, W_BELLY))):
        a = [kit.P(0, z, top(st, z, i) - sign * 0.002), kit.P(0, z + 0.026, top(st, z + 0.026, i) - sign * 0.002),
             kit.P(0, z + 0.027, top(st, z, i) + sign * 0.014)]
        for x in (-0.003, 0.003):
            w = kit.P(x, z + 0.015, top(st, z, i) - sign * 0.003)
            bd.tri(a[0], w, a[2], c[0], kit.P(-x, z + 0.01, 0))
            bd.tri(w, a[1], a[2], c[0], kit.P(-x, z + 0.01, 0))
    up = upright(kit, [(0.810, 0.003, 0.905, 0.001, 0.008), (0.880, 0.084, 0.924, 0.055, 0.006),
                       (0.940, 0.131, 0.965, 0.106, 0.003)])
    fin(bd, up, kit.P(0, 1.0, 0.153), [back, back], back)
    low = upright(kit, [(0.810, 0.003, 0.905, 0.001, 0.008), (0.864, -0.066, 0.906, -0.038, 0.005),
                        (0.902, -0.101, 0.921, -0.076, 0.003)])
    fin(bd, low, kit.P(0, 0.932, -0.113), [side, back], back)
    for s in (-1, 1):
        rows, tip = paired(kit, s, (0.060, 0.312, -0.060), (0.205, 0.400, -0.150),
                           [(0, 0.102, 0.009), (0.3, 0.084, 0.008), (0.62, 0.058, 0.006), (0.86, 0.034, 0.003)], 0.5)
        fin(bd, rows, tip, [(W_SIDE, W_BELLY), (W_SIDE, W_BELLY), (W_SIDE, W_BELLY)], (W_SIDE, S_TIP))
        rows, tip = paired(kit, s, (0.030, 0.630, -0.046), (0.072, 0.672, -0.078),
                           [(0, 0.058, 0.004), (0.55, 0.036, 0.002)])
        fin(bd, rows, tip, [(W_SIDE, W_BELLY)], (W_SIDE, W_BELLY))
    return bd


def to_mesh(kit, bd, name, material, dissolve=3.0):
    colours = sorted({t[3] for t in bd.tris})
    verts = [tuple(v) for t in bd.tris for v in t[:3]]
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts, [], [(i, i + 1, i + 2) for i in range(0, len(verts), 3)])
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.faces.ensure_lookup_table()
    for f, t in zip(bm.faces, bd.tris):
        f.material_index = colours.index(t[3])
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0004)
    bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(dissolve), use_dissolve_boundaries=False,
                             verts=bm.verts, edges=bm.edges, delimit={"MATERIAL"})
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bm.to_mesh(me)
    bm.free()
    me.validate()  # drops any duplicate face the merge left where fins share an edge
    ca = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    for p in me.polygons:
        p.use_smooth = False
        for li in p.loop_indices:
            ca.data[li].color = kit.lin(colours[p.material_index])
        p.material_index = 0
    me.materials.append(material)
    return me
