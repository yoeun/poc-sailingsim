"""Builds the low-poly humpback (metres, nose +Y, up +Z) as mesh "humpback_v4".

Proportions are fractions of the body length L. Run inside Blender; returns the mesh from build().
"""
import math

import bpy
from mathutils import Vector

L = 13.0
BACK = (0.17, 0.19, 0.23)
FLANK = (0.1, 0.11, 0.135)
JAW = (0.085, 0.09, 0.105)
P1 = (0.96, 0.96, 0.95)
P2 = (0.74, 0.76, 0.8)
WHITE = (0.92, 0.92, 0.9)
KNOB = (0.36, 0.38, 0.42)
EYE = (0.02, 0.02, 0.025)

# Stations: z from the nose, half width, top, bottom, widest line (the mouth line on the head).
R = [
    (0.004, 0.032, 0.050, 0.014, 0.042), (0.045, 0.056, 0.059, -0.004, 0.045),
    (0.10, 0.073, 0.068, -0.021, 0.044), (0.145, 0.084, 0.080, -0.035, 0.036),
    (0.17, 0.090, 0.095, -0.043, 0.026), (0.20, 0.096, 0.093, -0.053, 0.014), (0.25, 0.103, 0.096, -0.066, 0.000),
    (0.33, 0.108, 0.097, -0.086, -0.004), (0.42, 0.106, 0.095, -0.099, -0.004),
    (0.50, 0.096, 0.090, -0.094, 0.000), (0.565, 0.083, 0.084, -0.081, 0.004),
    (0.62, 0.070, 0.070, -0.063, 0.008), (0.70, 0.051, 0.063, -0.036, 0.016),
    (0.78, 0.034, 0.060, -0.005, 0.028), (0.85, 0.021, 0.060, 0.020, 0.040),
    (0.91, 0.013, 0.060, 0.036, 0.048), (0.96, 0.006, 0.058, 0.046, 0.052),
]
NT, NB = 6, 10  # panels above and below the widest line
ANG = [math.pi * k / NT for k in range(NT)] + [math.pi + math.pi * k / NB for k in range(NB)]
N = NT + NB
FLUKE_H = 0.053

V, F, C = [], [], []


def lin(c):
    return tuple((x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4) for x in c) + (1.0,)


def P(x, z, h):
    return Vector((x * L, -(z - 0.5) * L, h * L))


def tri(a, b, c, col, ref):
    n = (b - a).cross(c - a)
    if n.length < 1e-7:
        return
    if n.dot((a + b + c) / 3 - ref) < 0:
        b, c = c, b
    k = len(V)
    V.extend([tuple(a), tuple(b), tuple(c)])
    F.append((k, k + 1, k + 2))
    C.append(lin(col))


def quad(a, b, c, d, col, ref, col2=None):
    tri(a, b, c, col, ref)
    tri(a, c, d, col2 or col, ref)


def ring(r):
    z, w, t, b, m = r
    head = max(0, min(1, (0.21 - z) / 0.07))
    out = []
    for a in ANG:
        c, s = math.cos(a), math.sin(a)
        x = w * math.copysign(abs(c) ** 0.85, c)
        h = m
        if s > 1e-6:
            # Ahead of the eyes the upper jaw is a thin flat plate, narrower than the lower jaw.
            x *= 1 - 0.1 * head
            h = m + (t - m) * s ** (0.85 - 0.6 * head)
        elif s < -1e-6:
            h = m + (b - m) * (-s) ** 0.95
        out.append(P(x, z, h))
    return out


def belly_colours(z, u):
    """(colour, second triangle's colour) of lower panel u (0 at the side, 4 at the keel)."""
    pleat = P1 if u % 2 == 0 or z > 0.5 else P2
    if z < 0.03:
        return (JAW, JAW) if u < 3 else (pleat, pleat)
    # First white panel: low on the sides, so the top of the flipper joins dark skin.
    edge = 2 if z < 0.42 else 3 if z < 0.5 else 4
    ragged = 0.42 < z < 0.66  # the panel above the edge is half white here
    if z > 0.85 or u < edge - 1 or (u < edge and not ragged):
        return (FLANK, FLANK) if z > 0.19 else (JAW, JAW)
    return (FLANK, P1) if u == edge - 1 else (pleat, pleat)


def top(z, x=0.0):
    for a, b in zip(R, R[1:]):
        if a[0] <= z <= b[0]:
            f = (z - a[0]) / (b[0] - a[0])
            w, t, m = (a[i] + (b[i] - a[i]) * f for i in (1, 2, 4))
            return m + (t - m) * math.sqrt(max(0, 1 - (x / (w * 0.86)) ** 2))
    return 0.0


def body():
    rings = [ring(r) for r in R]
    for i in range(len(R) - 1):
        z = (R[i][0] + R[i + 1][0]) / 2
        ref = P(0, z, (R[i][4] + R[i + 1][4]) / 2)
        A, B = rings[i], rings[i + 1]
        for k in range(N):
            j = (k + 1) % N
            if k < NT:
                c = (FLANK, FLANK) if k in (0, NT - 1) and z > 0.185 else (BACK, BACK)
            else:
                c = belly_colours(z, min(k - NT, N - 1 - k))
            # Mirror the split so both sides match.
            if k < NT // 2 or k >= NT + NB // 2:
                quad(B[k], A[k], A[j], B[j], c[0], ref, c[1]) if k < NT else quad(
                    A[j], B[j], B[k], A[k], c[0], ref, c[1])
            else:
                quad(B[j], A[j], A[k], B[k], c[0], ref, c[1]) if k < NT else quad(
                    A[k], B[k], B[j], A[j], c[0], ref, c[1])
    for k in range(N):
        j = (k + 1) % N
        tri(P(0, -0.004, 0.038), rings[0][k], rings[0][j], BACK if k < NT else JAW, P(0, 0.02, 0.038))
        tri(P(0, 0.975, 0.053), rings[-1][k], rings[-1][j], BACK, P(0, 0.95, 0.053))


def details():
    # The low hooked dorsal fin.
    pf, pm, pb = P(0, 0.5, top(0.5) - 0.003), P(0, 0.575, top(0.575) + 0.018), P(0, 0.625, top(0.625) - 0.003)
    tp, nt = P(0, 0.612, top(0.565) + 0.021), P(0, 0.6, top(0.6) + 0.006)
    for s in (-1, 1):
        w = P(s * 0.014, 0.57, top(0.57) - 0.006)
        for a, b in ((pf, pm), (pm, tp), (tp, nt), (nt, pb)):
            tri(w, a, b, FLANK, P(-s * 0.04, 0.57, 0.03))
    # Knuckles on the tail stock.
    for z in (0.72, 0.77, 0.82):
        for s in (-1, 1):
            a, b = P(0, z - 0.018, top(z - 0.018) - 0.001), P(0, z + 0.014, top(z + 0.014) - 0.001)
            q, e = P(0, z, top(z) + 0.006), P(s * 0.008, z, top(z) - 0.005)
            tri(a, e, q, BACK, P(0, z, 0.03))
            tri(e, b, q, BACK, P(0, z, 0.03))
    # Knobs on the upper jaw.
    for x, z in ((0, 0.03), (0.02, 0.055), (-0.02, 0.055), (0, 0.08), (0.034, 0.095), (-0.034, 0.095),
                 (0.02, 0.125), (-0.02, 0.125)):
        y = top(z) - (0.002 if x else 0)
        ap = P(x, z, y + 0.007)
        bs = [P(x + 0.007 * math.cos(q), z + 0.008 * math.sin(q), y - 0.002) for q in (0, 2.094, 4.189)]
        for j in range(3):
            tri(bs[j], bs[(j + 1) % 3], ap, KNOB, P(x, z, y - 0.01))
    for s in (-1, 1):
        for r, off, col in ((0.010, 0.0015, BACK), (0.006, 0.003, EYE)):
            q = [P(s * (0.094 + off), 0.203 + r * math.cos(t), 0.016 + 0.7 * r * math.sin(t))
                 for t in (0, 1.571, 3.142, 4.712)]
            quad(*q, col, P(0, 0.2, 0.01))


def flippers():
    # span, chord, half thickness, leading edge knob offset
    rows_def = [(0, 0.070, 0.013, 0), (0.18, 0.082, 0.012, 0.004), (0.36, 0.078, 0.010, -0.003),
                (0.54, 0.074, 0.009, 0.004), (0.72, 0.064, 0.007, -0.003), (0.88, 0.047, 0.005, 0.003)]
    for s in (-1, 1):
        r0, r1 = Vector((s * 0.088, -0.295, -0.030)), Vector((s * 0.300, -0.455, -0.185))
        sp = (r1 - r0).normalized()
        ch = Vector((0, -1, 0))
        ch = (ch - sp * ch.dot(sp)).normalized()
        nr = ch.cross(sp)
        nr = nr if nr.z > 0 else -nr

        def pt(u, c, t):
            v = r0 + (r1 - r0) * u + ch * c + nr * (t + 0.012 * math.sin(math.pi * u))
            return Vector((v.x * L, (v.y + 0.5) * L, v.z * L))

        rows = [(pt(u, -c * 0.42 - o, 0), pt(u, -c * 0.28, t), pt(u, -c * 0.1, -t), pt(u, c * 0.58, 0))
                for u, c, t, o in rows_def]
        tip = pt(1, 0.004, 0)
        for i, (a, b) in enumerate(zip(rows, rows[1:])):
            ref = (a[1] + a[2] + b[1] + b[2]) / 4
            quad(a[0], b[0], b[1], a[1], WHITE if i else FLANK, ref)
            quad(a[1], b[1], b[3], a[3], FLANK, ref)
            quad(a[0], b[0], b[2], a[2], WHITE, ref)
            quad(a[2], b[2], b[3], a[3], WHITE, ref)
        a = rows[-1]
        ref = (a[1] + a[2]) / 2
        for m in (1, 2):
            tri(a[0], a[m], tip, WHITE, ref)
            tri(a[m], a[3], tip, FLANK if m == 1 else WHITE, ref)


def flukes():
    # half span, leading edge, trailing edge, half thickness
    st = [(0, 0.885, 0.995, 0.012), (0.05, 0.912, 1.02, 0.010), (0.1, 0.932, 1.012, 0.008),
          (0.15, 0.955, 1.022, 0.006), (0.2, 0.983, 1.02, 0.004), (0.235, 1.01, 1.032, 0.002)]
    tx, tz = 0.255, 1.038
    for s in (-1, 1):
        for g in (1, -1):
            rows = []
            for x, le, te, h in st:
                y = FLUKE_H + 0.3 * x * x
                rows.append((P(s * x, le, y), P(s * x, le + (te - le) * 0.28, y + g * h), P(s * x, te, y)))
            under = g < 0
            for i, (a, b) in enumerate(zip(rows, rows[1:])):
                ref = (a[0] + a[2] + b[0] + b[2]) / 4 - Vector((0, 0, g * 0.05))
                quad(a[0], b[0], b[1], a[1], FLANK if under else BACK, ref)
                quad(a[1], b[1], b[2], a[2], WHITE if under and i < 4 else (FLANK if under else BACK), ref)
            q = P(s * tx, tz, FLUKE_H + 0.3 * tx * tx)
            a = rows[-1]
            ref = q - Vector((0, 0, g))
            tri(a[0], q, a[1], FLANK if under else BACK, ref)
            tri(a[1], q, a[2], FLANK if under else BACK, ref)


def build(material):
    body()
    details()
    flippers()
    flukes()
    me = bpy.data.meshes.new("humpback_v4")
    me.from_pydata(V, [], F)
    ca = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    for p in me.polygons:
        for li in p.loop_indices:
            ca.data[li].color = C[p.index]
    me.materials.append(material)
    return me
