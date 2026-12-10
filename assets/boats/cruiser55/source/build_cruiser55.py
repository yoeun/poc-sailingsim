#!/usr/bin/env python3
"""Cruiser 55: low poly 55 ft cruising sloop for the sailing sim.

Proportions follow the published particulars of a modern 55 ft production cruiser
(LOA 16.93 m incl. sprit, LWL 16.05 m, beam 4.99 m, draft 2.55 m, fractional sloop,
twin wheels under a mainsheet arch, twin spade rudders, hard chine aft, plumb bow,
fold-down transom platform). Original low poly design, no maker names or logos.

Game axes (same as boat/hull_mesh.gd): metres, +Y up, waterline at y = 0,
bow toward -Z, stern toward +Z, starboard +X.

Usage: python3 build_cruiser55.py OUT.glb [stations.json] [--hardtop]
--hardtop swaps the canvas sprayhood for a hard top bimini (node "Hardtop").
Needs only numpy.
"""
import json
import math
import struct
import sys

import numpy as np

# ---------------------------------------------------------------- particulars
Z_BOW = -8.20  # stem at deck
Z_STERN = 8.20  # transom
L = Z_STERN - Z_BOW  # 16.4 m hull
HALF_BEAM = 2.495  # beam 4.99 m
MAST_Z = -1.70
MAST_TOP_Y = 26.0
HOUNDS_Y = 23.0  # forestay attachment (fractional)
BOOM_Y = 3.75
BOOM_LEN = 6.4
ARCH_Z = 4.25
WHEEL_Z = 4.55
WHEEL_X = 1.30
WHEEL_R = 0.58
RUDDER_Z = 6.30
RUDDER_X = 1.20
JIB_TACK = (0.0, 1.95, -8.25)
SOLE_Y = 0.95
CABIN_FRONT_Z = -5.3
CABIN_AFT_Z = 0.7
COCKPIT_AFT_Z = 7.55
GATE_W = 1.0  # half width of the transom gate / swim platform
GATE_HINGE_Y = 0.25
STEP_Y = 0.62  # step between the cockpit sole and the lowered platform
STEP_Z = 7.85
SIDE_DECK = 0.62
CABIN_SIDE_DECK = 0.62  # minimum walkway between coachroof and deck edge

COL = {
    "topsides": (0.93, 0.93, 0.91),
    "boot": (0.08, 0.10, 0.14),
    "bottom": (0.20, 0.22, 0.26),
    "chine": (0.55, 0.57, 0.60),
    "window": (0.05, 0.07, 0.10),
    "deck": (0.86, 0.86, 0.83),
    "teak": (0.62, 0.45, 0.27),
    "cushion": (0.80, 0.78, 0.72),
    "spar": (0.18, 0.19, 0.21),
    "steel": (0.78, 0.79, 0.80),
    "rig": (0.12, 0.12, 0.12),
    "lead": (0.25, 0.25, 0.27),
    "sail": (0.95, 0.94, 0.90),
    "canvas": (0.30, 0.33, 0.36),
    "canopy": (0.17, 0.19, 0.22),
    "glass": (0.55, 0.70, 0.78),
}


def v3(*a):
    return np.array(a, dtype=np.float64)


class Mesh:
    """Flat shaded triangles grouped by material, each oriented on creation."""

    def __init__(self):
        self.tris = {}

    def tri(self, mat, a, b, c, out=None, at=None):
        a, b, c = (np.asarray(p, dtype=np.float64) for p in (a, b, c))
        n = np.cross(b - a, c - a)
        if np.linalg.norm(n) < 1e-9:
            return
        ref = None
        if out is not None:
            ref = np.asarray(out, dtype=np.float64)
        elif at is not None:
            ref = (a + b + c) / 3.0 - np.asarray(at, dtype=np.float64)
        if ref is not None and np.dot(n, ref) < 0:
            b, c = c, b
        self.tris.setdefault(mat, []).append((a, b, c))

    def quad(self, mat, a, b, c, d, out=None, at=None):
        self.tri(mat, a, b, c, out, at)
        self.tri(mat, a, c, d, out, at)

    def count(self):
        return sum(len(t) for t in self.tris.values())


def box(m, mat, c, s, rot_y=0.0):
    c = np.asarray(c, float)
    hx, hy, hz = (x / 2 for x in s)
    cr, sr = math.cos(rot_y), math.sin(rot_y)
    p = []
    for dx in (-hx, hx):
        for dy in (-hy, hy):
            for dz in (-hz, hz):
                p.append(c + v3(dx * cr + dz * sr, dy, -dx * sr + dz * cr))
    faces = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    for f in faces:
        m.quad(mat, *[p[i] for i in f], at=c)


def rod(m, mat, a, b, r, sides=4):
    """Prism of radius r from a to b (rigging, rails, spars)."""
    a, b = np.asarray(a, float), np.asarray(b, float)
    d = b - a
    ln = np.linalg.norm(d)
    if ln < 1e-6:
        return
    d /= ln
    up = v3(0, 1, 0) if abs(d[1]) < 0.9 else v3(1, 0, 0)
    u = np.cross(d, up)
    u /= np.linalg.norm(u)
    w = np.cross(d, u)
    ring = [r * (math.cos(2 * math.pi * k / sides + math.pi / sides) * u
                 + math.sin(2 * math.pi * k / sides + math.pi / sides) * w) for k in range(sides)]
    for k in range(sides):
        k2 = (k + 1) % sides
        mid = (a + b) / 2
        out = (ring[k] + ring[k2]) / 2
        m.quad(mat, a + ring[k], a + ring[k2], b + ring[k2], b + ring[k], out=out)
        del mid
    if sides > 2:
        for k in range(1, sides - 1):
            m.tri(mat, a + ring[0], a + ring[k], a + ring[k + 1], out=-d)
            m.tri(mat, b + ring[0], b + ring[k], b + ring[k + 1], out=d)


def loft(m, mats, sections, center, cap_start=True, cap_end=True):
    """Closed loft through sections (each a list of points, same count, a ring).
    mats[k] colours the band from point k to k+1."""
    n = len(sections[0])
    for i in range(len(sections) - 1):
        A, B = sections[i], sections[i + 1]
        for k in range(n):
            k2 = (k + 1) % n
            cen = center(i) if callable(center) else center
            m.quad(mats[k], A[k], A[k2], B[k2], B[k], at=cen)
    for cap, sec, sgn in ((cap_start, sections[0], -1), (cap_end, sections[-1], 1)):
        if not cap:
            continue
        c = np.mean(sec, axis=0)
        nrm = np.cross(sections[-1][0] - sections[0][0], v3(0, 0, 0)) if False else None
        far = np.mean(sections[-1], axis=0) - np.mean(sections[0], axis=0)
        for k in range(n):
            m.tri(mats[0] if len(set(mats)) == 1 else mats[-1], c, sec[k], sec[(k + 1) % n], out=sgn * far)


# ------------------------------------------------------------------- hull shape
def u_of(z):
    return (z - Z_BOW) / L


def half_beam(z):
    u = u_of(z)
    s = min(max(u / 0.62, 0.0), 1.0)
    hb = HALF_BEAM * (1 - (1 - s) ** 2.1) ** 0.75
    hb *= 1 - 0.06 * max(0.0, (u - 0.7) / 0.3) ** 2
    return hb


def sheer(z):
    u = u_of(z)
    return 1.36 + 0.40 * (1 - u) ** 2.6 + 0.04 * u ** 3


def keel_y(z):
    u = u_of(z)
    if u <= 0.45:
        return -0.28 - 0.34 * math.sin(math.pi / 2 * u / 0.45)
    return -0.62 + 0.80 * ((u - 0.45) / 0.55) ** 1.6


def wl_half(z):
    """Half breadth at the turn of the bilge (around the waterline)."""
    u = u_of(z)
    s = min(max(u / 0.5, 0.0), 1.0)
    w = 2.12 * (1 - (1 - s) ** 2.2) ** 0.8
    return w * (1 - 0.30 * max(0.0, (u - 0.55) / 0.45) ** 1.4)


def chine_amount(z):
    return min(max((u_of(z) - 0.22) / 0.3, 0.0), 1.0)


LEVELS = [0.16, 0.0]  # boot stripe top and bottom (antifouling below)


def hull_profile(z):
    """Deck edge to keel on the starboard side (x >= 0), top to bottom."""
    hb, sh, k = half_beam(z), sheer(z), keel_y(z)
    ca = chine_amount(z)
    ch_y = 0.62
    step = 0.13 * ca
    wl = min(wl_half(z), hb * 0.97)
    y3 = max(-0.14, k + 0.07)
    pts = [
        (hb, sh),
        (hb * 0.995, ch_y),
        (max(hb * 0.995 - step, wl), ch_y - 0.06 * ca),
        (wl, y3),
        (wl * 0.55, k + 0.3 * (y3 - k)),
        (0.0, k),
    ]
    # Insert boot stripe levels so the colour bands have edges.
    for lv in LEVELS:
        for i in range(len(pts) - 1):
            (x0, y0), (x1, y1) = pts[i], pts[i + 1]
            if y0 >= lv > y1:
                t = (y0 - lv) / (y0 - y1)
                pts.insert(i + 1, (x0 + (x1 - x0) * t, lv))
                break
        else:
            pts.insert(len(pts) - 1, pts[-1])
    return [v3(x, y, z) for x, y in pts]


def hull_stations():
    zs = []
    # Denser at the bow where the shape changes fastest.
    for i in range(23):
        t = i / 22
        zs.append(Z_BOW + L * (t ** 1.35))
    return zs


def band_mat(a, b, top_index):
    y = (a[1] + b[1]) / 2
    if top_index == 1:  # chine step face
        return "chine"
    if y > LEVELS[0] + 1e-4:
        return "topsides"
    if y > LEVELS[1] + 1e-4:
        return "boot"
    return "bottom"


def build_hull():
    m = Mesh()
    zs = hull_stations()
    profs = [hull_profile(z) for z in zs]
    hub = lambda p: v3(0, 0.55, p[2])  # outward reference axis
    for i in range(len(zs) - 1):
        A, B = profs[i], profs[i + 1]
        for k in range(len(A) - 1):
            mat = band_mat(A[k], A[k + 1], k)
            if mat == "topsides" and k == 1 and False:
                pass
            for side in (1, -1):
                f = v3(side, 1, 1)
                a, b, c, d = A[k] * f, A[k + 1] * f, B[k + 1] * f, B[k] * f
                cen = (a + b + c + d) / 4
                ref = cen - hub(cen)
                ref[2] = 0 if abs(ref[0]) > 0.02 or abs(ref[1]) > 0.02 else -1
                m.quad(mat, a, b, c, d, out=ref if np.linalg.norm(ref) > 0 else v3(0, 0, -1))
    # Plumb stem: profiles at the bow have zero breadth, so sides meet at the stem.
    # Transom: close the last profile, flat face aft.
    # The middle of the transom is the gate (SwimPlatform): leave an opening from the hinge up to the deck.
    T = list(profs[-1])
    for i in range(len(T) - 1):
        if T[i][1] >= GATE_HINGE_Y > T[i + 1][1]:
            t = (T[i][1] - GATE_HINGE_Y) / (T[i][1] - T[i + 1][1])
            T.insert(i + 1, T[i] + (T[i + 1] - T[i]) * t)
            break
    for k in range(len(T) - 1):
        mat = band_mat(T[k], T[k + 1], k)
        if mat == "chine":
            mat = "topsides"
        a, b = T[k], T[k + 1]
        if b[1] >= GATE_HINGE_Y - 1e-6:
            ga, gb = v3(GATE_W, a[1], a[2]), v3(GATE_W, b[1], b[2])
            for f in (v3(1, 1, 1), v3(-1, 1, 1)):
                m.quad(mat, a * f, b * f, gb * f, ga * f, out=v3(0, 0, 1))
        else:
            m.quad(mat, a, b, b * v3(-1, 1, 1), a * v3(-1, 1, 1), out=v3(0, 0, 1))
    return m, zs, profs


def hull_windows(m):
    """Dark hull ports: one long band forward and one short port aft, set lower.
    The aft port's top edge is level with the long port's bottom edge.
    Each port is cut into strips that follow the hull's curve."""
    for z0, z1, y0, y1, slant, n in ((-5.4, 0.9, 1.08, 1.28, 0.3, 14), (1.2, 2.5, 0.90, 1.08, 0.15, 4)):
        for i in range(n):
            za, zb = z0 + (z1 - z0) * i / n, z0 + (z1 - z0) * (i + 1) / n
            # Top edge is shorter (slanted ends), bottom edge is the full length.
            ta = z0 + slant + (z1 - 0.1 - z0 - slant) * i / n
            tb = z0 + slant + (z1 - 0.1 - z0 - slant) * (i + 1) / n
            for side in (1, -1):
                x = lambda z: side * (half_beam(z) * 0.995 + 0.015)
                m.quad("window", v3(x(za), y0, za), v3(x(zb), y0, zb), v3(x(tb), y1, tb), v3(x(ta), y1, ta),
                       out=v3(side, 0, 0))


# ------------------------------------------------------------------- deck
def deck_y(z, x=0.0):
    return sheer(z) + 0.05 * (1 - (x / max(half_beam(z), 0.1)) ** 2)


def build_deck():
    m = Mesh()
    zs = sorted(set([float(z) for z in hull_stations()] + [c[0] for c in CABIN_SECS]))
    up = v3(0, 1, 0)
    # Foredeck and aft deck full width, side decks along the cabin and cockpit.
    for i in range(len(zs) - 1):
        za, zb = zs[i], zs[i + 1]
        for side in (1, -1):
            ea = v3(side * half_beam(za), sheer(za), za)
            eb = v3(side * half_beam(zb), sheer(zb), zb)

            def inner(z):
                if z >= COCKPIT_AFT_Z:
                    return GATE_W
                if z <= CABIN_FRONT_Z:
                    return 0.0
                if z < CABIN_AFT_Z:
                    return max(cabin_hw(z) - 0.03, 0.0)  # tucks under the coachroof
                return max(half_beam(z) - SIDE_DECK, 0.0)

            ia = v3(side * inner(za), deck_y(za, inner(za)), za)
            ib = v3(side * inner(zb), deck_y(zb, inner(zb)), zb)
            if (za < CABIN_FRONT_Z < zb) or (za < COCKPIT_AFT_Z < zb):
                # split at the boundary so the inner edge is a clean step
                zc = CABIN_FRONT_Z if za < CABIN_FRONT_Z < zb else COCKPIT_AFT_Z
                ec = v3(side * half_beam(zc), sheer(zc), zc)
                for (z1, e1), (z2, e2) in (((za, ea), (zc, ec)), ((zc, ec), (zb, eb))):
                    mid = (z1 + z2) / 2
                    w = 0.0 if mid < CABIN_FRONT_Z else GATE_W if mid > COCKPIT_AFT_Z else max(half_beam(mid) - SIDE_DECK, 0)
                    i1 = v3(side * w, deck_y(z1, w), z1)
                    i2 = v3(side * w, deck_y(z2, w), z2)
                    m.quad("teak", e1, e2, i2, i1, out=up)
            else:
                m.quad("teak", ea, eb, ib, ia, out=up)
    # Toe rails.
    for i in range(len(zs) - 1):
        for side in (1, -1):
            a = v3(side * half_beam(zs[i]), sheer(zs[i]), zs[i])
            b = v3(side * half_beam(zs[i + 1]), sheer(zs[i + 1]), zs[i + 1])
            h = v3(0, 0.06, 0)
            m.quad("teak" if False else "deck", a, b, b + h, a + h, out=v3(side, 0, 0))
    # Teak on the aft deck.
    z0 = COCKPIT_AFT_Z + 0.02
    hb = half_beam(Z_STERN) - 0.1
    y = sheer(Z_STERN) + 0.012
    for sd in (1, -1):
        m.quad("teak", v3(sd * (GATE_W + 0.05), y, z0), v3(sd * hb, y, z0), v3(sd * hb, y, Z_STERN - 0.02),
               v3(sd * (GATE_W + 0.05), y, Z_STERN - 0.02), out=up)
    return m


CABIN_SECS = ((CABIN_FRONT_Z, 0.42, 1.78), (-5.0, 0.80, 1.86), (-4.6, 1.15, 1.95), (-4.0, 1.48, 2.05),
              (-3.0, 1.82, 2.12), (-2.0, 1.88, 2.15), (-1.0, 1.88, 2.16), (CABIN_AFT_Z, 1.88, 2.16))


def cabin_hw(z):
    """Coachroof half-width at its foot: narrow pointed nose, and always a walkable side deck."""
    zz = [c[0] for c in CABIN_SECS]
    w = float(np.interp(z, zz, [c[1] for c in CABIN_SECS]))
    return min(w, half_beam(z) - CABIN_SIDE_DECK)


def build_coachroof():
    """Long low coachroof with a dark window band and forward-raked front."""
    m = Mesh()
    secs = []
    for z, _, top in CABIN_SECS:
        w = cabin_hw(z)
        base = deck_y(z, w) - 0.05
        # The window band sits on the deck and narrows to a point at the coachroof's front.
        h = 0.32 * min(1.0, max(0.0, (z - CABIN_FRONT_Z) / 2.3)) ** 0.8
        lo = min(0.04, h)
        ring = [
            v3(w, base, z), v3(w - 0.005, base + lo, z), v3(w - 0.06 * h / 0.32, base + h, z),
            v3(w - 0.22, top, z), v3(-(w - 0.22), top, z), v3(-(w - 0.06 * h / 0.32), base + h, z),
            v3(-(w - 0.005), base + lo, z), v3(-w, base, z),
        ]
        secs.append(ring)
    mats = ["deck", "window", "deck", "deck", "deck", "window", "deck", "deck"]
    cen = v3(0, 1.4, -2.0)
    loft(m, mats, secs, cen, cap_start=False, cap_end=False)
    # Front: dark windscreen band above white base.
    f = secs[0]
    m.quad("deck", f[0], f[1], f[6], f[7], out=v3(0, 0, -1))
    m.quad("window", f[1], f[2], f[5], f[6], out=v3(0, 0.3, -1))
    m.quad("deck", f[2], f[3], f[4], f[5], out=v3(0, 0.3, -1))
    # Aft face (companionway bulkhead) with a dark door.
    a = secs[-1]
    m.quad("deck", a[0], a[3], a[4], a[7], out=v3(0, 0, 1))
    m.quad("deck", a[0], a[7], a[7] - v3(0, a[7][1] - SOLE_Y, 0), a[0] - v3(0, a[0][1] - SOLE_Y, 0), out=v3(0, 0, 1))
    door = [v3(-0.38, SOLE_Y + 0.05, CABIN_AFT_Z + 0.01), v3(0.38, SOLE_Y + 0.05, CABIN_AFT_Z + 0.01),
            v3(0.38, 2.0, CABIN_AFT_Z + 0.01), v3(-0.38, 2.0, CABIN_AFT_Z + 0.01)]
    m.quad("window", *door, out=v3(0, 0, 1))
    # Flush hatches on the roof.
    for z in (-4.0, -2.4, -0.8):
        y = 2.14 + 0.005 if z > -4 else 2.03
        m.quad("window", v3(-0.35, y, z - 0.3), v3(0.35, y, z - 0.3), v3(0.35, y, z + 0.3), v3(-0.35, y, z + 0.3),
               out=v3(0, 1, 0))
    # Foredeck hatches.
    for z in (-6.4,):
        y = deck_y(z) + 0.03
        m.quad("window", v3(-0.32, y, z - 0.3), v3(0.32, y, z - 0.3), v3(0.32, y, z + 0.3), v3(-0.32, y, z + 0.3),
               out=v3(0, 1, 0))
    return m


def build_dodger():
    """Fixed sprayhood over the companionway (canvas), sitting on the coachroof."""
    m = Mesh()
    z0, z1 = CABIN_AFT_Z - 1.15, CABIN_AFT_Z - 0.02
    roof, hi, w = 2.16, 2.85, 1.6
    fb = [v3(-w, roof, z0), v3(w, roof, z0)]
    ft = [v3(-w + 0.2, hi, z0 + 0.45), v3(w - 0.2, hi, z0 + 0.45)]
    bt = [v3(-w + 0.2, hi, z1), v3(w - 0.2, hi, z1)]
    bb = [v3(-w, roof, z1), v3(w, roof, z1)]
    m.quad("canvas", fb[0], fb[1], ft[1], ft[0], out=v3(0, 0.7, -1))
    m.quad("canvas", ft[0], ft[1], bt[1], bt[0], out=v3(0, 1, 0))
    for s, i in ((1, 1), (-1, 0)):
        m.quad("canvas", fb[i], ft[i], bt[i], bb[i], out=v3(s, 0.2, 0))
    # Open aft end shows a dark interior.
    m.quad("window", bb[0], bb[1], bt[1], bt[0], out=v3(0, 0, 1))
    m.quad("window", v3(-1.15, 2.32, z0 + 0.11), v3(1.15, 2.32, z0 + 0.11), v3(1.0, 2.75, z0 + 0.38),
           v3(-1.0, 2.75, z0 + 0.38), out=v3(0, 0.7, -1))
    return m


def build_hardtop():
    """Hard top as on the reference photos (side, aerial and close aerial).
    - Dark, nearly flat bimini roof with rounded side edges and three windows across the top.
    - Side skirts from the roof edge down to coachroof height, each holding one trapezoid
      window (long at the top, short at the bottom). Below that the sides stay open.
    - A raked clear windscreen standing on the coachroof, wrapping aft at its ends.
    - A white arc at the aft end: broad legs down to the side decks beside the helms and a
      band over the roof. It carries the mainsheet traveller.
    - A dark sunshade running aft from the arc over the helms."""
    m = Mesh()
    za = WHEEL_Z - 0.85  # aft edge of the roof, at the arc
    zf = -0.30  # front edge of the roof, top of the windscreen
    roof_y = 2.98
    W = 1.78  # roof half width
    cab_y = 2.16  # coachroof top / foot of the side skirts and windscreen
    skirt_y = 2.16  # down to the white coachroof side below

    def two(mat, a, b, c, d, out):
        m.quad(mat, a, b, c, d, out=out)
        m.quad(mat, a, b, c, d, out=-np.asarray(out, float))

    # Roof cross-section: flat middle, rounded down at the edges.
    prof = [(-1.0, -0.16), (-0.93, -0.05), (-0.8, 0.0), (-0.3, 0.03), (0.3, 0.03), (0.8, 0.0), (0.93, -0.05), (1.0, -0.16)]
    zs = list(np.linspace(zf, za, 4))  # three bays: one roof window each
    rp = lambda xn, dy, z: v3(xn * W, roof_y + dy, z)
    for a in range(3):
        z0, z1 = zs[a], zs[a + 1]
        # Four equally thick dark frames: the two between bays (0.16 + 0.16) and both ends
        # (0.32 visible; the aft one ends at the white arc band, which covers the last 0.25).
        cuts = [z0, z0 + (0.32 if a == 0 else 0.16), z1 - (0.57 if a == 2 else 0.16), z1]
        for b in range(3):
            for k in range(len(prof) - 1):
                (x0, y0), (x1, y1) = prof[k], prof[k + 1]
                pts = (rp(x0, y0, cuts[b]), rp(x1, y1, cuts[b]), rp(x1, y1, cuts[b + 1]), rp(x0, y0, cuts[b + 1]))
                o = v3((x0 + x1) * 0.3, 1, 0)
                win = b == 1 and 2 <= k <= 4
                if win:
                    m.quad("glass", *pts, out=o)
                else:
                    two("canopy", *pts, out=o)
    # Side skirts with a trapezoid window, from the roof edge down to coachroof height.
    for sd in (1, -1):
        top = lambda z: v3(sd * W, roof_y - 0.16, z)
        bot = lambda z: v3(sd * 1.60, skirt_y, z)
        zt0, zt1 = zf + 0.34, za - 0.85  # window top edge (long); dark frame aft to the arch
        zb0, zb1 = zf + 0.74, za - 1.20  # window bottom edge (shorter)
        f = lambda p, q, t: p + (q - p) * t
        ty, by = 0.07, 0.93  # nearly the full height of the skirt
        T0, T1 = f(top(zt0), bot(zt0), ty), f(top(zt1), bot(zt1), ty)
        B0, B1 = f(top(zb0), bot(zb0), by), f(top(zb1), bot(zb1), by)
        o = v3(sd, 0.05, 0)
        m.quad("glass", B0, B1, T1, T0, out=o)
        for p_, q_ in ((B0, B1), (B1, T1), (T1, T0)):  # front edge open: glass runs on into the wrap
            rod(m, "canopy", p_, q_, 0.03, 4)
        # Dark frame around it.
        two("canopy", top(zf), top(za), T1, T0, out=o)
        # Forward of the side window the roof's dark frame runs down to the coachroof.
        two("canopy", top(zf), T0, B0, bot(zf + 0.4), out=o)
        two("canopy", T1, top(za), bot(za), B1, out=o)
        two("canopy", bot(zf + 0.4), B0, B1, bot(za), out=o)
    # Raked windscreen on the coachroof, wrapping aft at its ends.
    foot_z = zf - 1.30
    tops = [rp(x, y, zf) for x, y in prof]
    feet = [v3(x * 1.48, cab_y, foot_z + 0.75 * abs(x) ** 3) for x, _ in prof]
    for k in range(len(prof) - 1):
        o = v3((prof[k][0] + prof[k + 1][0]) * 0.4, 0.6, -1)
        m.quad("glass", feet[k], feet[k + 1], tops[k + 1], tops[k], out=o)
    for e in (0, -1):
        # No corner post: the windscreen is one clear piece wrapping from front to side.
        # Side wrap: a glass triangle from the roof's front corner down to the coachroof side,
        # between the windscreen's foot and the bimini's side panel.
        sdn = np.sign(tops[e][0])
        aft_foot = v3(sdn * 1.60, cab_y, zf + 0.4)
        m.quad("glass", feet[e], aft_foot, tops[e], tops[e] + v3(0, 0.0001, 0), out=v3(sdn, 0, 0))
        m.tri("glass", feet[e], aft_foot, tops[e], out=v3(-sdn, 0, 0))
        rod(m, "canopy", feet[e], aft_foot, 0.04, 4)
    for a_, b_ in zip(feet, feet[1:]):
        rod(m, "canopy", a_, b_, 0.04, 4)
    # White arc: a band over the roof's aft edge and broad legs down to the side decks.
    band = [rp(x * 1.03, y + 0.05, 0) for x, y in prof]
    for k in range(len(prof) - 1):
        a, b = band[k], band[k + 1]
        for zz, sg in ((za - 0.25, -1), (za + 0.12, 1)):
            m.quad("deck", a + v3(0, -0.12, zz), b + v3(0, -0.12, zz), b + v3(0, 0.03, zz), a + v3(0, 0.03, zz),
                   out=v3(0, 0, sg))
        m.quad("deck", a + v3(0, 0.03, za - 0.25), b + v3(0, 0.03, za - 0.25), b + v3(0, 0.03, za + 0.12),
               a + v3(0, 0.03, za + 0.12), out=v3(0, 1, 0))
        m.quad("deck", a + v3(0, -0.12, za - 0.25), b + v3(0, -0.12, za - 0.25), b + v3(0, -0.12, za + 0.12),
               a + v3(0, -0.12, za + 0.12), out=v3(0, -1, 0))
    for sd in (1, -1):
        # Legs stand directly on the side deck.
        xt, xb = sd * (W + 0.06), sd * min(half_beam(za) - SIDE_DECK + 0.12, 2.0)
        yb = deck_y(za, abs(xb))
        # Leg: wide at the deck (fore and aft), narrowing up to the roof band.
        quad_out = [v3(xb, yb, za - 1.0), v3(xb, yb, za + 0.15), v3(xt, roof_y - 0.12, za + 0.12),
                    v3(xt, roof_y - 0.12, za - 0.25)]
        quad_in = [p + v3(-sd * 0.10, 0, 0) for p in quad_out]
        m.quad("deck", *quad_out, out=v3(sd, 0.1, 0))
        m.quad("deck", *quad_in, out=v3(-sd, 0, 0))
        for i0 in range(4):
            i1 = (i0 + 1) % 4
            mid = (quad_out[i0] + quad_out[i1]) / 2
            m.quad("deck", quad_out[i0], quad_out[i1], quad_in[i1], quad_in[i0],
                   out=mid - (quad_out[0] + quad_out[2]) / 2)
    # Dark sunshade aft of the arc over the helms, rounded like a cap's brim: its aft edge is
    # an ellipse in plan and it curves down toward the edges and the tip.
    sw = 0.92
    xs = np.linspace(-1, 1, 11)
    ts = [0.0, 0.35, 0.7, 1.0]
    def brim(xn, t):
        L = 0.95 * math.sqrt(max(0.0, 1 - 0.92 * xn * xn))
        y = roof_y + 0.04 - 0.10 * t * t - 0.10 * xn * xn * (0.4 + t)
        return v3(xn * W * sw, y, za + 0.12 + t * L)
    for a in range(len(ts) - 1):
        for k in range(len(xs) - 1):
            p0, p1 = brim(xs[k], ts[a]), brim(xs[k + 1], ts[a])
            q0, q1 = brim(xs[k + 1], ts[a + 1]), brim(xs[k], ts[a + 1])
            two("canopy", p0, p1, q0, q1, out=v3(0, 1, 0))
    # The coachroof's sides (white, with the slim window band) continue aft under the
    # hard top to the foot of the arch legs, closing the forward cockpit at the sides.
    w, top = 1.85, 2.16
    z0w, z1w = CABIN_AFT_Z, za + 0.15  # runs to the back of the arch
    for sd in (1, -1):
        sec = lambda z: [v3(sd * w, deck_y(z, w) - 0.05, z), v3(sd * (w - 0.005), deck_y(z, w) - 0.01, z),
                         v3(sd * (w - 0.06), deck_y(z, w) + 0.27, z), v3(sd * (w - 0.22), top, z),
                         v3(sd * (w - 0.40), top, z), v3(sd * (w - 0.40), SOLE_Y + 0.5, z)]
        A, B = sec(z0w), sec(z1w)
        mats = ["deck", "window", "deck", "deck", "deck"]
        for k in range(5):
            o = v3(sd, 0.3, 0) if k < 4 else v3(-sd, 0, 0)
            m.quad(mats[k], A[k], A[k + 1], B[k + 1], B[k], out=o)
        for S, sg in ((B, 1), (A, -1)):
            for k in range(1, 5):
                m.tri("deck", S[0], S[k], S[k + 1], out=v3(0, 0, sg))
    # Mainsheet traveller on the arc.
    box(m, "steel", (0, roof_y + 0.13, za - 0.06), (1.6, 0.05, 0.1))
    return m


def build_cockpit():
    m = Mesh()
    z0, z1 = CABIN_AFT_Z, COCKPIT_AFT_Z

    def inner(z):
        return half_beam(z) - SIDE_DECK

    # Sole (teak) and well walls up to deck.
    zs = np.linspace(z0, z1, 8)
    for i in range(len(zs) - 1):
        a, b = zs[i], zs[i + 1]
        m.quad("teak", v3(-inner(a), SOLE_Y, a), v3(inner(a), SOLE_Y, a), v3(inner(b), SOLE_Y, b),
               v3(-inner(b), SOLE_Y, b), out=v3(0, 1, 0))
        for s in (1, -1):
            m.quad("deck", v3(s * inner(a), SOLE_Y, a), v3(s * inner(b), SOLE_Y, b),
                   v3(s * inner(b), deck_y(b, inner(b)), b), v3(s * inner(a), deck_y(a, inner(a)), a),
                   out=v3(-s, 0, 0))
    # Aft wall up to the aft deck.
    w = inner(z1)
    for sd in (1, -1):
        m.quad("deck", v3(sd * GATE_W, SOLE_Y, z1), v3(sd * w, SOLE_Y, z1), v3(sd * w, deck_y(z1, w), z1),
               v3(sd * GATE_W, deck_y(z1, GATE_W), z1), out=v3(0, 0, -1))
    # Walkway through the transom gate: sole, a step, and the jambs either side.
    g = GATE_W
    m.quad("teak", v3(-g, SOLE_Y, z1), v3(g, SOLE_Y, z1), v3(g, SOLE_Y, STEP_Z), v3(-g, SOLE_Y, STEP_Z), out=v3(0, 1, 0))
    m.quad("deck", v3(-g, STEP_Y, STEP_Z), v3(g, STEP_Y, STEP_Z), v3(g, SOLE_Y, STEP_Z), v3(-g, SOLE_Y, STEP_Z),
           out=v3(0, 0, 1))
    zg = Z_STERN - 0.1  # just inside the closed gate
    m.quad("teak", v3(-g, STEP_Y, STEP_Z), v3(g, STEP_Y, STEP_Z), v3(g, STEP_Y, zg), v3(-g, STEP_Y, zg),
           out=v3(0, 1, 0))
    m.quad("deck", v3(-g, GATE_HINGE_Y, zg), v3(g, GATE_HINGE_Y, zg), v3(g, STEP_Y, zg),
           v3(-g, STEP_Y, zg), out=v3(0, 0, 1))
    for sd in (1, -1):
        x = sd * g
        top = lambda z: deck_y(z, g)
        m.quad("deck", v3(x, SOLE_Y, z1), v3(x, STEP_Y, STEP_Z), v3(x, top(STEP_Z), STEP_Z), v3(x, top(z1), z1),
               out=v3(-sd, 0, 0))
        m.quad("deck", v3(x, SOLE_Y, z1), v3(x, SOLE_Y, STEP_Z), v3(x, STEP_Y, STEP_Z), v3(x, SOLE_Y, z1) + v3(0, 0, 0.001),
               out=v3(-sd, 0, 0))
        m.quad("deck", v3(x, GATE_HINGE_Y, STEP_Z), v3(x, GATE_HINGE_Y, Z_STERN), v3(x, top(Z_STERN), Z_STERN),
               v3(x, top(STEP_Z), STEP_Z), out=v3(-sd, 0, 0))
    # Forward seating: U settee port, L settee stbd, tables.
    for s in (1, -1):
        box(m, "cushion", (s * 1.62, 1.30, 2.2), (0.75, 0.7, 2.9))
        box(m, "cushion", (s * 1.62, 1.75, 2.2), (0.15, 0.5, 2.9)) if False else None
        box(m, "teak", (s * 0.75, 1.55, 2.2), (0.75, 0.06, 1.7))  # table tops
        box(m, "deck", (s * 0.75, 1.25, 2.2), (0.12, 0.6, 0.5))
    # Helm consoles in front of each wheel, chart plotter pods.
    for s in (1, -1):
        box(m, "deck", (s * WHEEL_X, 1.45, WHEEL_Z - 0.55), (0.75, 1.0, 0.4))
        box(m, "window", (s * WHEEL_X, 2.0, WHEEL_Z - 0.6), (0.55, 0.32, 0.08))
    # No centre pedestal: the walkway between the helms stays open to the aft lounges.
    # Aft dinettes: a U-shaped booth each side around a table (converts to a sundeck).
    for s in (1, -1):
        seat_y, seat_h = SOLE_Y + 0.22, 0.44
        box(m, "cushion", (s * 1.60, seat_y, 6.42), (0.5, seat_h, 2.05))  # outboard seat
        box(m, "cushion", (s * 0.98, seat_y, 5.62), (0.75, seat_h, 0.45))  # forward end
        box(m, "cushion", (s * 0.98, seat_y, 7.22), (0.75, seat_h, 0.45))  # aft end
        box(m, "cushion", (s * 1.81, 1.62, 6.42), (0.1, 0.45, 2.05))  # backrest outboard
        box(m, "cushion", (s * 1.2, 1.62, 7.48), (1.25, 0.45, 0.1))  # backrest aft
        box(m, "teak", (s * 0.98, 1.66, 6.42), (0.62, 0.05, 1.0))  # table
        box(m, "deck", (s * 0.98, 1.3, 6.42), (0.12, 0.7, 0.12))  # table leg
    # Winches.
    for s in (1, -1):
        for z in (3.6, 5.3):
            rod(m, "steel", (s * (inner(z) + 0.05), 1.45, z), (s * (inner(z) + 0.05), 1.72, z), 0.11, 8)
    return m


def build_arch():
    """Mainsheet arch over the helms."""
    m = Mesh()
    top = 3.05
    for s in (1, -1):
        foot = v3(s * (half_beam(ARCH_Z) - 0.2), sheer(ARCH_Z) + 0.03, ARCH_Z)
        knee = v3(s * 1.55, top, ARCH_Z)
        rod(m, "spar", foot, knee, 0.09, 4)
        rod(m, "spar", foot + v3(0, 0, 0.18), knee + v3(0, 0, 0.18), 0.09, 4)
    box(m, "spar", (0, top + 0.03, ARCH_Z + 0.09), (3.2, 0.14, 0.4))
    box(m, "steel", (0, top - 0.06, ARCH_Z + 0.09), (2.4, 0.04, 0.06))  # traveller
    return m


def build_keel():
    m = Mesh()
    # L-shaped fin with a bulb, root inside the hull.
    root_y, tip_y = -0.30, -2.05
    secs = []
    for y, zl, zt, t in ((root_y, -1.55, 0.05, 0.14), (tip_y, -0.95, 0.05, 0.10)):
        secs.append([v3(0, y, zl), v3(t, y, zl + (zt - zl) * 0.35), v3(0, y, zt), v3(-t, y, zl + (zt - zl) * 0.35)])
    loft(m, ["lead"] * 4, secs, v3(0, -1.2, -0.6))
    # Bulb.
    bulb = []
    for z, r in ((-1.45, 0.0), (-1.2, 0.17), (-0.6, 0.27), (0.2, 0.27), (0.75, 0.15), (1.0, 0.0)):
        ring = [v3(r * 1.25 * math.cos(a), -2.30 + r * math.sin(a), z) for a in np.linspace(0, 2 * math.pi, 9)[:-1]]
        bulb.append(ring)
    for i in range(len(bulb) - 1):
        for k in range(8):
            k2 = (k + 1) % 8
            m.quad("lead", bulb[i][k], bulb[i][k2], bulb[i + 1][k2], bulb[i + 1][k], at=v3(0, -2.30, bulb[i][0][2]))
    return m


def build_rudder():
    """One spade rudder in pivot space: stock along +Y at the origin."""
    m = Mesh()
    secs = []
    for y, c, t, fwd in ((0.15, 0.70, 0.07, 0.17), (-1.75, 0.46, 0.045, 0.10)):
        secs.append([v3(0, y, -fwd), v3(t, y, -fwd + c * 0.3), v3(0, y, -fwd + c),
                     v3(-t, y, -fwd + c * 0.3)])
    loft(m, ["bottom"] * 4, secs, v3(0, -0.8, 0.15))
    return m


def build_wheel():
    """Wheel in pivot space: hub at the origin, turns about +Z."""
    m = Mesh()
    n = 16
    rim = [v3(WHEEL_R * math.cos(2 * math.pi * k / n), WHEEL_R * math.sin(2 * math.pi * k / n), 0) for k in range(n)]
    for k in range(n):
        rod(m, "steel", rim[k], rim[(k + 1) % n], 0.025, 4)
    for k in range(0, n, 4):
        rod(m, "steel", v3(0, 0, -0.02), rim[k], 0.015, 4)
    rod(m, "spar", v3(0, 0, -0.08), v3(0, 0, 0.06), 0.06, 6)
    return m


def build_platform():
    """Fold-down swim platform in pivot space: hinge along X at the origin,
    closed (vertical, forming the lower transom). Rotate +X ~90 deg to open."""
    m = Mesh()
    w = GATE_W - 0.01
    h = deck_y(Z_STERN, GATE_W) - GATE_HINGE_Y
    box(m, "topsides", (0, h / 2, 0.055), (2 * w, h, 0.07))
    # Teak on the inner face: it faces up once the platform is lowered.
    m.quad("teak", v3(-w + 0.05, 0.05, 0.015), v3(w - 0.05, 0.05, 0.015), v3(w - 0.05, h - 0.05, 0.015),
           v3(-w + 0.05, h - 0.05, 0.015), out=v3(0, 0, -1))
    # Dark seam on the outer face so the platform reads from astern.
    m.quad("boot", v3(-w, h - 0.03, 0.092), v3(w, h - 0.03, 0.092), v3(w, h, 0.092), v3(-w, h, 0.092),
           out=v3(0, 0, 1))
    return m


def build_bowsprit():
    m = Mesh()
    y = sheer(Z_BOW) + 0.05
    box(m, "deck", (0, y, Z_BOW - 0.2), (0.34, 0.16, 0.9))
    rod(m, "steel", (0, y + 0.08, Z_BOW - 0.6), (0, y + 0.08, Z_BOW + 0.1), 0.05, 6)  # roller
    box(m, "steel", (0, y - 0.18, Z_BOW - 0.62), (0.12, 0.28, 0.22))  # anchor
    rod(m, "spar", (0, y + 0.1, -8.25), (0, y + 0.32, -8.25), 0.1, 8)  # furler drum
    return m


def build_rails():
    """Pulpit, pushpit, stanchions and two lifelines each side."""
    m = Mesh()
    zs = np.linspace(-7.2, 7.6, 12)
    tops = []
    for z in zs:
        for s in (1, -1):
            x = s * (half_beam(z) - 0.08)
            b = v3(x, sheer(z), z)
            rod(m, "steel", b, b + v3(0, 0.7, 0), 0.016, 4)
        tops.append(z)
    for s in (1, -1):
        for hgt in (0.68, 0.38):
            for i in range(len(zs) - 1):
                a = v3(s * (half_beam(zs[i]) - 0.08), sheer(zs[i]) + hgt, zs[i])
                b = v3(s * (half_beam(zs[i + 1]) - 0.08), sheer(zs[i + 1]) + hgt, zs[i + 1])
                rod(m, "rig", a, b, 0.008, 3)
    # Pulpit hoop.
    pts = [v3(s * (half_beam(z) - 0.08), sheer(z) + 0.7, z) for s, z in ((1, -7.2), (0.4, -7.9), (-0.4, -7.9), (-1, -7.2))]
    for i in range(3):
        rod(m, "steel", pts[i], pts[i + 1], 0.02, 4)
    for p in pts[1:3]:
        rod(m, "steel", p - v3(0, 0.7, 0), p, 0.018, 4)
    return m


# ------------------------------------------------------------------- rig
def build_mast():
    m = Mesh()
    base_y = 2.16
    secs = []
    for y, cw, cl in ((base_y, 0.16, 0.30), (HOUNDS_Y, 0.13, 0.24), (MAST_TOP_Y, 0.08, 0.14)):
        secs.append([v3(cw, y, 0), v3(cw * 0.7, y, cl * 0.5), v3(-cw * 0.7, y, cl * 0.5), v3(-cw, y, 0),
                     v3(-cw * 0.7, y, -cl * 0.5), v3(cw * 0.7, y, -cl * 0.5)])
    loft(m, ["spar"] * 6, secs, lambda i: v3(0, secs[i][0][1] + 1, 0))
    # Swept spreaders.
    for y, span in ((9.2, 1.45), (15.6, 1.05), (20.6, 0.65)):
        for s in (1, -1):
            rod(m, "spar", v3(0, y, 0), v3(s * span, y, 0.55 * span), 0.04, 4)
    return m


def spreader_tips(side):
    return [v3(side * span, y, MAST_Z + 0.55 * span) for y, span in ((9.2, 1.45), (15.6, 1.05), (20.6, 0.65))]


def build_standing_rigging():
    m = Mesh()
    r = 0.012
    mast = lambda y: v3(0, y, MAST_Z)
    for s in (1, -1):
        chain = v3(s * (half_beam(0.0) - 0.12), sheer(0.0), MAST_Z + 1.5)
        tips = spreader_tips(s)
        # Cap shroud over all spreader tips to the hounds.
        path = [chain] + tips + [mast(HOUNDS_Y)]
        for a, b in zip(path, path[1:]):
            rod(m, "rig", a, b, r, 3)
        # Lowers.
        rod(m, "rig", chain - v3(0, 0, 0.6), mast(9.2), r, 3)
    rod(m, "rig", v3(*JIB_TACK), mast(HOUNDS_Y), r * 1.2, 3)  # forestay
    split = v3(0, 6.0, 7.2)
    rod(m, "rig", mast(MAST_TOP_Y), split, r, 3)  # backstay
    for s in (1, -1):
        rod(m, "rig", split, v3(s * 1.6, sheer(8.0) + 0.05, 7.95), r, 3)
    return m


def build_boom():
    """Boom in pivot space: gooseneck at the origin, boom along +Z."""
    m = Mesh()
    secs = []
    for z, h, w in ((0.0, 0.18, 0.10), (BOOM_LEN * 0.6, 0.30, 0.16), (BOOM_LEN, 0.20, 0.12)):
        secs.append([v3(w, 0, z), v3(w, -h, z), v3(-w, -h, z), v3(-w, 0, z)])
    loft(m, ["spar"] * 4, secs, lambda i: v3(0, -0.1, secs[i][0][2] + 0.01))
    # Vang.
    rod(m, "spar", v3(0, -0.2, 1.4), v3(0, -1.3, 0.12), 0.035, 4)
    # Mainsheet blocks down to the arch.
    ms_z = (WHEEL_Z - 0.85 - 0.06 if HARDTOP else ARCH_Z + 0.09) - MAST_Z
    rod(m, "rig", v3(0, -0.25, ms_z), v3(0, (3.12 if HARDTOP else 3.15) - BOOM_Y, ms_z),
        0.01, 3)
    return m


def build_mainsail():
    """Mainsail in boom pivot space. Square-top roach, slight camber, 4 battens."""
    m = Mesh()
    luff_top = MAST_TOP_Y - 0.4 - BOOM_Y
    rows = 6
    pts = []
    for i in range(rows + 1):
        t = i / rows
        y = 0.1 + t * (luff_top - 0.1)
        chord = BOOM_LEN * 0.97 * (1 - t) + 1.6 * t + 0.55 * math.sin(math.pi * t) * (1 - t)
        draft = 0.08 * chord * (1 - 0.6 * t)
        row = []
        for j, f in enumerate((0.0, 0.25, 0.5, 0.75, 1.0)):
            x = draft * math.sin(math.pi * f) * (1 if j else 0)
            row.append(v3(x, y, 0.08 + chord * f))
        pts.append(row)
    for i in range(rows):
        for j in range(4):
            m.quad("sail", pts[i][j], pts[i][j + 1], pts[i + 1][j + 1], pts[i + 1][j], out=v3(1, 0, 0))
    return m


def build_jib():
    """Self-tacking jib in its own pivot space: tack at the origin."""
    m = Mesh()
    tack = v3(*JIB_TACK)
    stay = v3(0, HOUNDS_Y, MAST_Z) - tack
    head = stay * 0.94
    clew = v3(0, 2.75 - tack[1], -1.25 - tack[2])
    rows = 5
    for i in range(rows):
        for (a0, b0), (a1, b1) in [((i / rows, (i + 1) / rows), (i / rows, (i + 1) / rows))]:
            pass
    # Rows from foot to head: luff point along the stay, leech point towards the head.
    luff = [head * (i / rows) for i in range(rows + 1)]
    leech = [clew + (head - clew) * (i / rows) for i in range(rows + 1)]
    for i in range(rows):
        for (p, q, r, s_) in ((luff[i], leech[i], leech[i + 1], luff[i + 1]),):
            mid0 = (p + q) / 2 + v3(0.35 * (1 - i / rows), 0, 0)
            mid1 = (s_ + r) / 2 + v3(0.35 * (1 - (i + 1) / rows), 0, 0)
            m.quad("sail", p, mid0, mid1, s_, out=v3(1, 0, 0))
            m.quad("sail", mid0, q, r, mid1, out=v3(1, 0, 0))
    return m


# ------------------------------------------------------------------- glTF
class GLB:
    def __init__(self):
        self.nodes, self.meshes, self.materials, self.accessors, self.views = [], [], [], [], []
        self.bin = bytearray()
        self.mat_index = {}

    def material(self, name):
        if name not in self.mat_index:
            c = COL[name]
            mat = {"name": name, "pbrMetallicRoughness": {"baseColorFactor": [*c, 1.0],
                                                          "metallicFactor": 0.3 if name == "steel" else 0.0,
                                                          "roughnessFactor": 0.85}}
            if name == "sail":
                mat["doubleSided"] = True
            if name == "glass":
                mat["pbrMetallicRoughness"]["baseColorFactor"][3] = 0.3
                mat["pbrMetallicRoughness"]["roughnessFactor"] = 0.1
                mat["alphaMode"] = "BLEND"
                mat["doubleSided"] = True
            self.mat_index[name] = len(self.materials)
            self.materials.append(mat)
        return self.mat_index[name]

    def _view(self, data, target):
        while len(self.bin) % 4:
            self.bin.append(0)
        off = len(self.bin)
        self.bin += data
        self.views.append({"buffer": 0, "byteOffset": off, "byteLength": len(data), "target": target})
        return len(self.views) - 1

    def mesh(self, name, m: Mesh):
        prims = []
        for mat, tris in m.tris.items():
            P = np.array([p for t in tris for p in t], dtype=np.float32)
            N = []
            for a, b, c in tris:
                n = np.cross(b - a, c - a)
                n = n / np.linalg.norm(n)
                N += [n, n, n]
            N = np.array(N, dtype=np.float32)
            pv = self._view(P.tobytes(), 34962)
            nv = self._view(N.tobytes(), 34962)
            self.accessors.append({"bufferView": pv, "componentType": 5126, "count": len(P), "type": "VEC3",
                                   "min": P.min(0).tolist(), "max": P.max(0).tolist()})
            self.accessors.append({"bufferView": nv, "componentType": 5126, "count": len(N), "type": "VEC3"})
            prims.append({"attributes": {"POSITION": len(self.accessors) - 2, "NORMAL": len(self.accessors) - 1},
                          "material": self.material(mat)})
        self.meshes.append({"name": name, "primitives": prims})
        return len(self.meshes) - 1

    def node(self, name, m=None, t=(0, 0, 0), children=(), extras=None):
        n = {"name": name}
        if any(t):
            n["translation"] = [float(x) for x in t]
        if m is not None:
            n["mesh"] = self.mesh(name, m)
        if children:
            n["children"] = list(children)
        if extras:
            n["extras"] = extras
        self.nodes.append(n)
        return len(self.nodes) - 1

    def write(self, path, root):
        doc = {"asset": {"version": "2.0", "generator": "build_cruiser55.py"},
               "scene": 0, "scenes": [{"name": "Cruiser55", "nodes": [root]}],
               "nodes": self.nodes, "meshes": self.meshes, "materials": self.materials,
               "accessors": self.accessors, "bufferViews": self.views,
               "buffers": [{"byteLength": len(self.bin)}]}
        js = json.dumps(doc, separators=(",", ":")).encode()
        js += b" " * ((4 - len(js) % 4) % 4)
        while len(self.bin) % 4:
            self.bin.append(0)
        total = 12 + 8 + len(js) + 8 + len(self.bin)
        with open(path, "wb") as f:
            f.write(struct.pack("<III", 0x46546C67, 2, total))
            f.write(struct.pack("<II", len(js), 0x4E4F534A) + js)
            f.write(struct.pack("<II", len(self.bin), 0x004E4942) + bytes(self.bin))


HARDTOP = "--hardtop" in sys.argv


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    sys.argv[1:] = args
    out = sys.argv[1] if len(sys.argv) > 1 else "cruiser55.glb"
    g = GLB()
    counts = {}

    def add(name, m, **kw):
        counts[name] = m.count() if m else 0
        return g.node(name, m, **kw)

    hull, zs, profs = build_hull()
    hull_windows(hull)
    kids = [
        add("Hull", hull),
        add("Deck", build_deck()),
        add("Coachroof", build_coachroof()),
        add("Hardtop", build_hardtop()) if HARDTOP else add("Dodger", build_dodger()),
        add("Cockpit", build_cockpit()),
        *([] if HARDTOP else [add("Arch", build_arch())]),
        add("Keel", build_keel()),
        add("Bowsprit", build_bowsprit()),
        add("Rails", build_rails()),
        add("SwimPlatform", build_platform(), t=(0, GATE_HINGE_Y, Z_STERN - 0.092),
            extras={"motion": "hinge along X; rotate +X 90 deg to lower"}),
    ]
    for side, nm in ((-1, "Port"), (1, "Stbd")):
        kids.append(add("Rudder" + nm, build_rudder(), t=(side * RUDDER_X, 0.0, RUDDER_Z),
                        extras={"motion": "stock, turns about Y"}))
        kids.append(add("Wheel" + nm, build_wheel(), t=(side * WHEEL_X, 1.78, WHEEL_Z),
                        extras={"motion": "hub, turns about Z"}))
    sail_node = add("Mainsail", build_mainsail(), extras={"motion": "child of Boom"})
    kids.append(add("Boom", build_boom(), t=(0, BOOM_Y, MAST_Z + 0.16), children=[sail_node],
                    extras={"motion": "gooseneck, swings about Y"}))
    kids.append(add("Jib", build_jib(), t=JIB_TACK, extras={"motion": "tack, swings about the forestay"}))
    kids.append(add("Mast", build_mast(), t=(0, 0, MAST_Z)))
    kids.append(add("StandingRigging", build_standing_rigging()))
    root = g.node("Cruiser55", None, children=kids,
                  extras={"loa_m": 16.93, "hull_m": L, "beam_m": 4.99, "draft_m": 2.55, "lwl_m": 16.05,
                          "axes": "+Y up, waterline y=0, bow -Z, starboard +X"})
    g.write(out, root)
    total = sum(counts.values())
    print(json.dumps({"triangles": counts, "total": total}, indent=1))
    if len(sys.argv) > 2:
        # Stations in BoatType form: Vector4(z, half_beam, deck_y, keel_y).
        pick = np.linspace(Z_BOW, Z_STERN, 11)
        st = [[round(float(z), 3), round(half_beam(z), 3), round(sheer(z), 3), round(keel_y(z), 3)] for z in pick]
        with open(sys.argv[2], "w") as f:
            json.dump({"stations": st}, f, indent=1)


if __name__ == "__main__":
    main()
