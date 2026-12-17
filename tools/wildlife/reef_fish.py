"""The two schooling reef fish, near and far (0.12 m, nose +Y, up +Z), coloured per face.

Run inside Blender with orca.py as `kit`. Proportions are fractions of the length; heights too.
"""
import math

LENGTH = 0.12
EYE, PALE = (0.02, 0.02, 0.025), (0.95, 0.95, 0.92)
F_BACK, F_STRIPE, F_LINE, F_BELLY = (0.3, 0.58, 0.84), (0.95, 0.8, 0.12), (0.16, 0.4, 0.8), (0.87, 0.93, 0.97)
F_FIN, F_STREAK = (0.66, 0.8, 0.92), (0.08, 0.1, 0.16)
T_BODY, T_LOW, T_FIN = (1.0, 0.84, 0.04), (0.99, 0.8, 0.035), (0.96, 0.75, 0.03)

# z from the nose, half width, top, bottom
FUSILIER = [(0.10, 0.044, 0.058, -0.082), (0.34, 0.066, 0.118, -0.128), (0.60, 0.050, 0.096, -0.092),
            (0.80, 0.015, 0.044, -0.014)]
TANG = [(0.07, 0.020, -0.004, -0.066), (0.17, 0.042, 0.125, -0.130), (0.36, 0.058, 0.215, -0.210),
        (0.60, 0.050, 0.200, -0.195), (0.77, 0.024, 0.078, -0.076), (0.85, 0.012, 0.044, -0.044)]


def body(kit, bd, st, cuts, colours, nose, tail):
    """cuts(top, bottom) gives the heights of the lines between the side's colour panels."""
    for s in (-1, 1):
        rings = []
        for z, w, t, b in st:
            m = (t + b) / 2
            hs = [t, *cuts(t, b), b]
            rings.append([kit.P(s * w * math.sqrt(max(0, 1 - ((h - m) / (t - m)) ** 2)), z, h) for h in hs])
        for i, (p, q) in enumerate(zip(rings, rings[1:])):
            ref = kit.P(0, (st[i][0] + st[i + 1][0]) / 2, 0)
            for k, c in enumerate(colours):
                bd.quad(p[k], q[k], q[k + 1], p[k + 1], c, ref)
        for k, c in enumerate(colours):
            bd.tri(kit.P(0, *nose), rings[0][k], rings[0][k + 1], c, kit.P(0, 0.3, 0))
            bd.tri(kit.P(0, *tail), rings[-1][k], rings[-1][k + 1], c, kit.P(0, 0.5, 0))


def sheet(kit, bd, pts, col):
    """An upright flat fin, a fan from its first point; the shader draws both sides."""
    p = [kit.P(0, *q) for q in pts]
    for a, b in zip(p[1:], p[2:]):
        bd.tri(p[0], a, b, col, kit.P(-1, 0.5, 0))


def spot(kit, bd, x, z, h, rz, rh, col):
    for s in (-1, 1):
        p = [kit.P(s * x, z + i * rz, h + j * rh) for i, j in ((1, 0), (0, 1), (-1, 0), (0, -1))]
        bd.quad(*p, col, kit.P(0, z, h))


def side_fin(kit, bd, a, b, c, col):
    for s in (-1, 1):
        bd.tri(*(kit.P(s * x, z, h) for x, z, h in (a, b, c)), col, kit.P(0, 0.3, 0))


def fusilier(kit):
    """Blue and gold fusilier, Caesio caerulaurea."""
    kit.L = LENGTH
    bd = kit.Builder()
    body(kit, bd, FUSILIER, lambda t, b: (b + (t - b) * 0.84, b + (t - b) * 0.68, b + (t - b) * 0.6),
         (F_BACK, F_STRIPE, F_LINE, F_BELLY), (0, -0.040), (0.85, 0.014))
    spot(kit, bd, 0.0450, 0.092, -0.022, 0.026, 0.026, EYE)
    sheet(kit, bd, [(0.28, 0.104), (0.38, 0.152), (0.70, 0.082), (0.72, 0.066)], F_FIN)
    sheet(kit, bd, [(0.52, -0.104), (0.58, -0.136), (0.73, -0.050)], F_FIN)
    # Long forked tail, a dark streak along the middle of each lobe.
    for root, tip, inner in (((0.80, 0.044), (1.0, 0.190), (0.915, 0.062)), ((0.80, -0.014), (1.0, -0.150), (0.915, -0.030))):
        side = 1 if tip[1] > 0 else -1
        a, b = (0.83, 0.014 + 0.018 * side), (0.83, 0.014 + 0.006 * side)
        sheet(kit, bd, [tip, root, a], F_FIN)
        sheet(kit, bd, [tip, a, b, (0.90, 0.016 + 0.034 * side)], F_STREAK)
        sheet(kit, bd, [tip, (0.90, 0.016 + 0.034 * side), b, (0.875, 0.014)], F_FIN)
    side_fin(kit, bd, (0.056, 0.225, -0.030), (0.092, 0.365, -0.012), (0.056, 0.235, -0.060), F_FIN)
    return bd


def tang(kit):
    """Yellow tang, Zebrasoma flavescens."""
    kit.L = LENGTH
    bd = kit.Builder()
    body(kit, bd, TANG, lambda t, b: ((t + b) / 2,), (T_BODY, T_LOW), (0, -0.046), (0.88, 0.0))
    spot(kit, bd, 0.0425, 0.188, 0.052, 0.024, 0.026, EYE)
    spot(kit, bd, 0.0250, 0.800, 0.0, 0.030, 0.008, PALE)  # the spine that gives surgeonfish their name
    sheet(kit, bd, [(0.50, 0.150), (0.18, 0.128), (0.28, 0.215), (0.44, 0.285), (0.62, 0.305), (0.76, 0.250), (0.825, 0.150),
                    (0.775, 0.070)], T_FIN)
    sheet(kit, bd, [(0.50, -0.150), (0.34, -0.205), (0.48, -0.270), (0.63, -0.288), (0.76, -0.235), (0.825, -0.140),
                    (0.775, -0.068)], T_FIN)
    sheet(kit, bd, [(0.84, 0.0), (0.85, 0.042), (0.99, 0.118), (0.975, 0.0), (0.99, -0.118), (0.85, -0.042)], T_FIN)
    side_fin(kit, bd, (0.052, 0.285, 0.000), (0.092, 0.415, 0.030), (0.054, 0.30, -0.065), T_FIN)
    return bd


def far(kit, yellow):
    """A faceted body and a tail: 10 triangles or fewer."""
    kit.L = LENGTH
    bd = kit.Builder()
    if yellow:
        nose, up, low, root, side = (0, -0.046), (0.50, 0.300), (0.52, -0.285), (0.86, 0.0), (0.060, 0.38, 0.0)
        cols = (T_BODY, T_LOW)
        sheet(kit, bd, [(0.84, 0.0), (0.99, 0.118), (0.99, -0.118)], T_FIN)
    else:
        nose, up, low, root, side = (0, -0.040), (0.36, 0.135), (0.36, -0.130), (0.84, 0.014), (0.068, 0.34, 0.040)
        cols = (F_BACK, F_BELLY)
        for h in (0.190, -0.150):
            sheet(kit, bd, [(0.82, 0.014), (1.0, h), (0.89, 0.014)], F_FIN)
    for s in (-1, 1):
        m, o = kit.P(s * side[0], side[1], side[2]), kit.P(0, 0.4, 0)
        for a, b, c in ((nose, up, cols[0]), (up, root, cols[0]), (root, low, cols[1]), (low, nose, cols[1])):
            bd.tri(kit.P(0, *a), kit.P(0, *b), m, c, o)
    return bd
