"""Builds the low-poly green sea turtle (metres, nose +Y, up +Z).

Run inside Blender with orca.py as `kit` (Builder, P) and dolphin_shark.py's to_mesh.
s = metres back from the shell's front edge; t = s / SHELL.
"""
import math

SHELL = 0.8
SEAM, CREAM, SKIN = (0.76, 0.69, 0.52), (0.88, 0.82, 0.6), (0.66, 0.63, 0.45)
DARK, RED, AMBER = (0.31, 0.155, 0.07), (0.42, 0.21, 0.085), (0.55, 0.32, 0.125)
SCALE, SCALE2 = (0.24, 0.15, 0.1), (0.36, 0.22, 0.13)
EYE = (0.02, 0.02, 0.02)

WIDTH = [(0, 0.10), (0.05, 0.155), (0.13, 0.208), (0.25, 0.255), (0.42, 0.285), (0.55, 0.278), (0.7, 0.232),
         (0.82, 0.165), (0.92, 0.088), (1, 0.0)]
RIDGE = [(0, 0.035), (0.1, 0.092), (0.3, 0.152), (0.5, 0.156), (0.7, 0.122), (0.86, 0.066), (1, 0.008)]
T = [0.05, 0.21, 0.40, 0.59, 0.77, 0.95]  # seams between the middle plates
M = [0.13, 0.305, 0.495, 0.68, 0.86]  # where the side plates' seams meet the middle plates
A = [None, 0.052, 0.056, 0.052, 0.040, None]
B = [0.088, 0.098, 0.094, 0.078, None]


def interp(table, t):
    for (a, x), (b, y) in zip(table, table[1:]):
        if t <= b:
            return x + (y - x) * max(0, t - a) / (b - a)
    return table[-1][1]


def turtle(kit):
    kit.L = 1.0
    bd = kit.Builder()

    def pt(x, s, h):
        return kit.P(x, 0.18 + s, h)

    def inner(t):
        """Half width of the line where the rim plates start."""
        return 0.84 * interp(WIDTH, (t - 0.05) / 0.9)

    def dome(x, t):
        w = interp(WIDTH, t)
        return pt(x, t * SHELL, interp(RIDGE, t) * max(0, 1 - (abs(x) / w) ** 2.2) ** 0.8)

    below = pt(0, 0.4, -0.3)

    def plate(poly, tones):
        """One shell plate: a pale seam around a slightly raised starburst."""
        n = len(poly)
        c = (sum(p[0] for p in poly) / n, sum(p[1] for p in poly) / n)
        outer = [dome(*p) for p in poly]
        small = [(c[0] + (p[0] - c[0]) * 0.9, c[1] + (p[1] - c[1]) * 0.9) for p in poly]
        ring = [dome(*p) for p in small]
        # The burst starts near the plate's back edge, as on a real shell.
        hub = dome(c[0], c[1] + 0.035)
        hub.z += 0.006
        k = 0
        for i in range(n):
            j = (i + 1) % n
            bd.quad(outer[i], outer[j], ring[j], ring[i], SEAM, below)
            mid = (ring[i] + ring[j]) / 2
            for a, b in ((ring[i], mid), (mid, ring[j])):
                bd.tri(a, b, hub, tones[k % len(tones)], below)
                k += 1

    edge = [T[0]]
    for i, m in enumerate(M):
        edge += [m] if i == len(M) - 1 else [m, (m + M[i + 1]) / 2]
    edge.append(T[5])
    a = [inner(T[0]), *A[1:5], inner(T[5])]
    b = [*B[:4], inner(M[4])]
    for i in range(5):
        plate([(-a[i], T[i]), (a[i], T[i]), (b[i], M[i]), (a[i + 1], T[i + 1]), (-a[i + 1], T[i + 1]), (-b[i], M[i])],
              (RED, AMBER, DARK))
    for s in (-1, 1):
        for i in range(4):
            h = (M[i] + M[i + 1]) / 2
            poly = [(b[i], M[i]), (a[i + 1], T[i + 1]), (b[i + 1], M[i + 1]), (inner(M[i + 1]), M[i + 1]),
                    (inner(h), h), (inner(M[i]), M[i])]
            if i == 3:
                poly.pop(2)  # the last side plate ends in a point at the rim
            if i == 0:
                poly.insert(0, (a[0], T[0]))
            plate([(s * x, t) for x, t in poly], (DARK, AMBER, RED))
        # Rim plates, each with a pale seam at its front; then the cream underside.
        rim = [pt(s * interp(WIDTH, (t - 0.05) / 0.9), (t - 0.05) / 0.9 * SHELL, 0.0) for t in edge]
        inn = [dome(s * inner(t), t) for t in edge]
        low = [pt(s * 0.74 * interp(WIDTH, (t - 0.05) / 0.9), (0.06 + (t - 0.05) * 0.93) * SHELL, -0.07) for t in edge]
        for i in range(len(edge) - 1):
            p, q = inn[i].lerp(inn[i + 1], 0.13), rim[i].lerp(rim[i + 1], 0.13)
            bd.quad(inn[i], p, q, rim[i], SEAM, below)
            bd.quad(p, inn[i + 1], rim[i + 1], q, RED if i % 2 else SCALE2, below)
            up = pt(0, 0.4, 0.1)
            bd.quad(rim[i], rim[i + 1], low[i + 1], low[i], CREAM, up)
            bd.tri(low[i], low[i + 1], pt(0, 0.4, -0.078), CREAM, up)
        if s < 0:
            r, n, w = rim[0], inn[0], low[0]
        else:
            bd.quad(n, inn[0], rim[0], r, SCALE2, below)  # the plate over the neck
            bd.quad(r, rim[0], low[0], w, CREAM, pt(0, 0.4, 0))
            bd.tri(w, low[0], pt(0, 0.4, -0.078), CREAM, pt(0, 0.4, 0.1))

    # Neck and head: distance ahead of the shell, half width, top, bottom.
    st = [(-0.07, 0.088, 0.034, -0.058), (0.05, 0.056, 0.040, -0.042), (0.10, 0.056, 0.056, -0.036),
          (0.155, 0.064, 0.070, -0.034), (0.20, 0.052, 0.060, -0.030), (0.236, 0.026, 0.034, -0.022)]
    ang = [math.pi * (0.125 + 0.25 * k) for k in range(8)]
    rings = [[pt(w * 1.05 * math.cos(g), -f, (hi + lo) / 2 + (hi - lo) / 2 * 1.05 * math.sin(g)) for g in ang]
             for f, w, hi, lo in st]
    for i, (p, q) in enumerate(zip(rings, rings[1:])):
        ref = sum(p + q, pt(0, 0, 0) * 0) / 16
        for k in range(8):
            j = (k + 1) % 8
            up, cheek = k in (0, 1, 2), k in (3, 7)
            if i < 2:
                c = (SKIN, SKIN) if up or cheek else (CREAM, CREAM)
            elif up:
                c = (SCALE, SCALE2)
            elif cheek and i < 4:
                c = (SCALE, SEAM)
            else:
                c = (CREAM, CREAM)
            if k < 2 or k in (6, 7):
                bd.tri(p[k], q[k], q[j], c[0], ref)
                bd.tri(p[k], q[j], p[j], c[1], ref)
            else:  # mirrored split, so both sides match
                bd.tri(p[j], q[j], q[k], c[0], ref)
                bd.tri(p[j], q[k], p[k], c[1], ref)
    for k in range(8):
        bd.tri(rings[-1][k], rings[-1][(k + 1) % 8], pt(0, -0.248, 0.004), SCALE2 if k < 3 else CREAM, pt(0, -0.2, 0.01))
    for r, c in ((0.0165, SEAM), (0.0105, EYE)):
        bd.paint([(0.18 - 0.183 + r * math.cos(g * math.tau / 6), 0.030 + r * 0.85 * math.sin(g * math.tau / 6))
                  for g in range(6)], c)

    # Flippers: (front x, s), (rear x, s), height, half thickness; then the tip.
    front = [((0.140, 0.035), (0.215, 0.185), -0.022, 0.018), ((0.265, -0.010), (0.305, 0.135), -0.026, 0.015),
             ((0.375, 0.010), (0.385, 0.140), -0.032, 0.011), ((0.475, 0.070), (0.455, 0.168), -0.038, 0.008),
             ((0.542, 0.138), (0.516, 0.198), -0.044, 0.005)]
    rear = [((0.135, 0.640), (0.050, 0.730), -0.022, 0.012), ((0.215, 0.745), (0.110, 0.850), -0.030, 0.008),
            ((0.240, 0.850), (0.165, 0.915), -0.036, 0.004)]

    def scales(p, q, n, seed):
        """Small scales in three staggered columns, 3 mm proud of the pale skin of one flipper band."""
        long = (q[1] - p[1]).length
        for col, (m, k, v0, v1) in enumerate(((0, 1, 0.0, 1.0), (1, 3, 0.0, 0.5), (1, 3, 0.5, 1.0))):
            cuts = [i / n for i in range(n + 1)]
            if col == 1:  # shifted by half a scale
                cuts = [0.0] + [(i + 0.5) / n for i in range(n)] + [1.0]
            wide = ((p[k] - p[m]).length + (q[k] - q[m]).length) / 2
            for i, (u0, u1) in enumerate(zip(cuts, cuts[1:])):
                gu, gv = 0.0035 / long, 0.0035 / wide
                c = [p[m].lerp(q[m], u).lerp(p[k].lerp(q[k], u), v)
                     for u, v in ((u0 + gu, v0 + gv), (u1 - gu, v0 + gv), (u1 - gu, v1 - gv), (u0 + gu, v1 - gv))]
                for w in c:
                    w.z += 0.003
                bd.quad(*c, (SCALE, SCALE2, RED)[(i + col + seed) % 3], c[0] + kit.P(0, 0.5, -1))

    for s in (-1, 1):
        for rows, tip in ((front, (0.572, 0.212, -0.048)), (rear, (0.222, 0.935, -0.040))):
            sec = []
            for (fx, fs), (rx, rs), h, th in rows:
                mx, ms = fx + (rx - fx) * 0.4, fs + (rs - fs) * 0.4
                sec.append((pt(s * fx, fs, h), pt(s * mx, ms, h + th), pt(s * mx, ms, h - th), pt(s * rx, rs, h)))
            for i, (p, q) in enumerate(zip(sec, sec[1:])):
                ref = (p[1] + p[2] + q[1] + q[2]) / 4
                bd.quad(p[0], q[0], q[1], p[1], SEAM, ref)
                bd.quad(p[1], q[1], q[3], p[3], SEAM, ref)
                scales(p, q, 2 if i == 3 else 3, i)
                bd.quad(p[0], q[0], q[2], p[2], CREAM, ref)
                bd.quad(p[2], q[2], q[3], p[3], CREAM, ref)
            e, p = pt(s * tip[0], tip[1], tip[2]), sec[-1]
            ref = (p[1] + p[2]) / 2
            for m, c in ((1, SCALE), (2, CREAM)):
                bd.tri(p[0], p[m], e, c, ref)
                bd.tri(p[m], p[3], e, c, ref)
        bd.tri(pt(0, 0.76, 0.0), pt(s * 0.022, 0.77, -0.02), pt(0, 0.865, -0.022), SKIN, pt(-s * 0.1, 0.8, -0.05))
    return bd
