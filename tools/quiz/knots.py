#!/usr/bin/env python3
"""Draws the 8 knot pictures of the quiz (ticket 63) as SVG line art:

    python3 tools/quiz/knots.py

writes assets/quiz/knots/<id>.svg (512 x 512, white background, no text) for bowline,
cleat_hitch, clove_hitch, figure_eight, reef_knot, round_turn, sheet_bend and rolling_hitch.
The output is deterministic: running it again rewrites identical files.

How a picture is made:
- Each rope is a list of 3D control points (x, y in the picture, z towards the viewer). A
  centripetal Catmull-Rom spline through them gives cubic Beziers for the drawing and a fine
  sampling for the analysis. Rope round an object comes from wrap(): points on a helix round
  the post, rail or ring, seen a little from above or the side so the turns open up.
- A rope piece is a dark outline stroke, a tan body stroke, diagonal lay lines and, near both
  ends of the rope, two whipping rings.
- Free knots: each rope is drawn whole, then crossings are found on the sampled centrelines and
  at each one a short piece of the strand with the larger z is drawn again on top, so the strand
  under it shows a clean gap in its outline.
- Knots on an object (post, rail, ring, cleat, all at z = 0): the ropes are cut into short
  chunks (and wherever they pass z = 0) and the chunks and the object are drawn back to front by
  z, so rope behind the object is hidden by it and turns that overlap near its edges stack right.
- `python3 tools/quiz/knots.py --report` lists every crossing found (which strand is over).

Only basic SVG that Godot's ThorVG importer renders is used: rect, circle, ellipse and path
(M/L/C/Q/Z) with plain stroke and fill attributes. No text, groups, styles or gradients.
"""

from __future__ import annotations

import bisect
import math
import os
import sys
from dataclasses import dataclass, field
from typing import Callable

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_DIR = os.path.join(ROOT, "assets", "quiz", "knots")

SIZE = 512
ROPE_BODY = 24.0  # body stroke width of a normal rope
OUTLINE = 3.0  # dark outline on each side of the body
ROPE_FILL = "#c9a66b"
ROPE_DARK = "#4a3b22"
LAY_COLOUR = "#9c7c45"
LAY_WIDTH = 2.0
LAY_STEP = 10.0  # distance between lay lines along the rope
WHIP_RINGS = (3.0, 9.0)  # distance of the two whipping rings from a rope end
WHIP_WIDTH = 3.0
OBJ_FILL = "#8f9499"
OBJ_LINE = "#4d5257"
OBJ_LINE_WIDTH = 3.0

SAMPLES_PER_SEG = 48  # Bezier samples per spline segment (analysis)
CROSS_STEP = 2.0  # spacing of the resampled centreline used to find crossings
CHUNK = 18.0  # usual length of the pieces a rope round an object is drawn in
MIN_CHUNK = 16.0  # longer than a round end's radius, so it never reaches past the next piece

P3 = tuple[float, float, float]
Bezier = tuple[P3, P3, P3, P3]


# ---------------------------------------------------------------------------------------------
# Geometry


def _lerp3(a: P3, b: P3, t: float) -> P3:
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t)


def _bez_point(b: Bezier, t: float) -> P3:
    u = 1.0 - t
    w0, w1, w2, w3 = u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t
    return (
        w0 * b[0][0] + w1 * b[1][0] + w2 * b[2][0] + w3 * b[3][0],
        w0 * b[0][1] + w1 * b[1][1] + w2 * b[2][1] + w3 * b[3][1],
        w0 * b[0][2] + w1 * b[1][2] + w2 * b[2][2] + w3 * b[3][2],
    )


def _bez_tangent(b: Bezier, t: float) -> tuple[float, float]:
    u = 1.0 - t
    dx = 3 * u * u * (b[1][0] - b[0][0]) + 6 * u * t * (b[2][0] - b[1][0]) + 3 * t * t * (b[3][0] - b[2][0])
    dy = 3 * u * u * (b[1][1] - b[0][1]) + 6 * u * t * (b[2][1] - b[1][1]) + 3 * t * t * (b[3][1] - b[2][1])
    n = math.hypot(dx, dy)
    if n < 1e-9:
        return (1.0, 0.0)
    return (dx / n, dy / n)


def _bez_split(b: Bezier, t: float) -> tuple[Bezier, Bezier]:
    p01, p12, p23 = _lerp3(b[0], b[1], t), _lerp3(b[1], b[2], t), _lerp3(b[2], b[3], t)
    p012, p123 = _lerp3(p01, p12, t), _lerp3(p12, p23, t)
    mid = _lerp3(p012, p123, t)
    return (b[0], p01, p012, mid), (mid, p123, p23, b[3])


def _bez_sub(b: Bezier, t0: float, t1: float) -> Bezier:
    if t1 < 1.0:
        b = _bez_split(b, t1)[0]
    if t0 > 0.0:
        b = _bez_split(b, t0 / t1)[1]
    return b


def catmull_rom(points: list[P3]) -> list[Bezier]:
    """Centripetal Catmull-Rom spline through the points, as cubic Beziers (knots from xy)."""
    pts = list(points)
    first = tuple(2 * a - b for a, b in zip(pts[0], pts[1]))
    last = tuple(2 * a - b for a, b in zip(pts[-1], pts[-2]))
    ext: list[P3] = [first] + pts + [last]  # type: ignore[list-item]
    segs: list[Bezier] = []
    for i in range(1, len(ext) - 2):
        p0, p1, p2, p3 = ext[i - 1], ext[i], ext[i + 1], ext[i + 2]
        d01 = max(math.hypot(p1[0] - p0[0], p1[1] - p0[1]) ** 0.5, 1e-3)
        d12 = max(math.hypot(p2[0] - p1[0], p2[1] - p1[1]) ** 0.5, 1e-3)
        d23 = max(math.hypot(p3[0] - p2[0], p3[1] - p2[1]) ** 0.5, 1e-3)
        m1 = tuple(
            d12 * ((p1[k] - p0[k]) / d01 - (p2[k] - p0[k]) / (d01 + d12) + (p2[k] - p1[k]) / d12)
            for k in range(3)
        )
        m2 = tuple(
            d12 * ((p2[k] - p1[k]) / d12 - (p3[k] - p1[k]) / (d12 + d23) + (p3[k] - p2[k]) / d23)
            for k in range(3)
        )
        b1 = tuple(p1[k] + m1[k] / 3 for k in range(3))
        b2 = tuple(p2[k] - m2[k] / 3 for k in range(3))
        segs.append((p1, b1, b2, p2))  # type: ignore[arg-type]
    return segs


class Rope:
    """One rope: a smooth centreline with z, sampled by arc length."""

    def __init__(self, points: list[P3], body: float = ROPE_BODY) -> None:
        self.body = body
        self.segs = catmull_rom(points)
        self._s: list[float] = []
        self._at: list[tuple[int, float, float, float, float]] = []  # seg, t, x, y, z
        s = 0.0
        prev: P3 | None = None
        for i, b in enumerate(self.segs):
            for k in range(0 if i == 0 else 1, SAMPLES_PER_SEG + 1):
                t = k / SAMPLES_PER_SEG
                p = _bez_point(b, t)
                if prev is not None:
                    s += math.hypot(p[0] - prev[0], p[1] - prev[1])
                self._s.append(s)
                self._at.append((i, t, p[0], p[1], p[2]))
                prev = p
        self.length = s

    @property
    def outer(self) -> float:
        return self.body + 2 * OUTLINE

    def locate(self, s: float) -> tuple[int, float]:
        """(segment, t) at arc length s."""
        s = min(max(s, 0.0), self.length)
        j = bisect.bisect_left(self._s, s)
        if j <= 0:
            return 0, 0.0
        if j >= len(self._s):
            return len(self.segs) - 1, 1.0
        s0, s1 = self._s[j - 1], self._s[j]
        f = 0.0 if s1 - s0 < 1e-9 else (s - s0) / (s1 - s0)
        seg0, t0 = self._at[j - 1][0], self._at[j - 1][1]
        seg1, t1 = self._at[j][0], self._at[j][1]
        if seg0 != seg1:
            seg0, t0 = seg1, 0.0
        return seg0, t0 + (t1 - t0) * f

    def point(self, s: float) -> P3:
        seg, t = self.locate(s)
        return _bez_point(self.segs[seg], t)

    def tangent(self, s: float) -> tuple[float, float]:
        seg, t = self.locate(s)
        return _bez_tangent(self.segs[seg], t)

    def sub_beziers(self, s0: float, s1: float) -> list[Bezier]:
        a_seg, a_t = self.locate(s0)
        b_seg, b_t = self.locate(s1)
        out: list[Bezier] = []
        for i in range(a_seg, b_seg + 1):
            t0 = a_t if i == a_seg else 0.0
            t1 = b_t if i == b_seg else 1.0
            if t1 - t0 > 1e-6:
                out.append(_bez_sub(self.segs[i], t0, t1))
        return out

    def resampled(self, step: float) -> list[tuple[float, float, float, float]]:
        """(s, x, y, z) every `step` along the rope (and at its end)."""
        n = max(2, int(math.ceil(self.length / step)) + 1)
        out = []
        for k in range(n):
            s = min(k * step, self.length)
            p = self.point(s)
            out.append((s, p[0], p[1], p[2]))
        return out


@dataclass
class Obj:
    """A grey object (post, rail, ring, cleat): its z level and SVG elements."""

    z: float
    svg: list[str]


@dataclass
class Knot:
    ropes: list[Rope]
    objects: list[Obj] = field(default_factory=list)


@dataclass
class Crossing:
    over: int  # rope index
    s_over: float
    under: int
    s_under: float
    x: float
    y: float
    angle: float  # degrees between the strands, 0..90
    dz: float


# ---------------------------------------------------------------------------------------------
# Crossings


def _seg_intersect(
    a0: tuple[float, float], a1: tuple[float, float], b0: tuple[float, float], b1: tuple[float, float]
) -> tuple[float, float] | None:
    rx, ry = a1[0] - a0[0], a1[1] - a0[1]
    sx, sy = b1[0] - b0[0], b1[1] - b0[1]
    den = rx * sy - ry * sx
    if abs(den) < 1e-12:
        return None
    qx, qy = b0[0] - a0[0], b0[1] - a0[1]
    u = (qx * sy - qy * sx) / den
    v = (qx * ry - qy * rx) / den
    if 0.0 <= u < 1.0 and 0.0 <= v < 1.0:
        return u, v
    return None


def find_crossings(ropes: list[Rope]) -> list[Crossing]:
    samples = [r.resampled(CROSS_STEP) for r in ropes]
    cell = 12.0
    grid: dict[tuple[int, int], list[tuple[int, int]]] = {}
    for ri, sm in enumerate(samples):
        for k in range(len(sm) - 1):
            x0, y0 = sm[k][1], sm[k][2]
            x1, y1 = sm[k + 1][1], sm[k + 1][2]
            for gx in range(int(min(x0, x1) // cell), int(max(x0, x1) // cell) + 1):
                for gy in range(int(min(y0, y1) // cell), int(max(y0, y1) // cell) + 1):
                    grid.setdefault((gx, gy), []).append((ri, k))
    seen: set[tuple[int, int, int, int]] = set()
    raw: list[tuple[int, float, int, float, float, float]] = []
    for items in grid.values():
        for i in range(len(items)):
            for j in range(i + 1, len(items)):
                (ra, ka), (rb, kb) = items[i], items[j]
                if (ra, ka) > (rb, kb):
                    ra, ka, rb, kb = rb, kb, ra, ka
                if ra == rb and abs(ka - kb) * CROSS_STEP < 2.5 * ropes[ra].outer:
                    continue
                key = (ra, ka, rb, kb)
                if key in seen:
                    continue
                seen.add(key)
                sa, sb = samples[ra], samples[rb]
                a0, a1 = (sa[ka][1], sa[ka][2]), (sa[ka + 1][1], sa[ka + 1][2])
                b0, b1 = (sb[kb][1], sb[kb][2]), (sb[kb + 1][1], sb[kb + 1][2])
                hit = _seg_intersect(a0, a1, b0, b1)
                if hit is None:
                    continue
                u, v = hit
                s_a = sa[ka][0] + (sa[ka + 1][0] - sa[ka][0]) * u
                s_b = sb[kb][0] + (sb[kb + 1][0] - sb[kb][0]) * v
                x = sa[ka][1] + (sa[ka + 1][1] - sa[ka][1]) * u
                y = sa[ka][2] + (sa[ka + 1][2] - sa[ka][2]) * u
                raw.append((ra, s_a, rb, s_b, x, y))
    raw.sort()
    merged: list[tuple[int, float, int, float, float, float]] = []
    for c in raw:
        # The same crossing found from neighbouring grid cells or sample segments.
        if any(m[0] == c[0] and m[2] == c[2] and abs(m[1] - c[1]) < 10 and abs(m[3] - c[3]) < 10
               for m in merged):
            continue
        merged.append(c)
    out = []
    for ra, s_a, rb, s_b, x, y in merged:
        za, zb = ropes[ra].point(s_a)[2], ropes[rb].point(s_b)[2]
        ta, tb = ropes[ra].tangent(s_a), ropes[rb].tangent(s_b)
        cos = abs(ta[0] * tb[0] + ta[1] * tb[1])
        angle = math.degrees(math.acos(min(1.0, cos)))
        if za >= zb:
            out.append(Crossing(ra, s_a, rb, s_b, x, y, angle, za - zb))
        else:
            out.append(Crossing(rb, s_b, ra, s_a, x, y, angle, zb - za))
    return out


# ---------------------------------------------------------------------------------------------
# SVG


def _f(v: float) -> str:
    s = f"{v:.1f}"
    if s.endswith(".0"):
        s = s[:-2]
    return "0" if s == "-0" else s


def _path_d(bez: list[Bezier]) -> str:
    parts = [f"M{_f(bez[0][0][0])} {_f(bez[0][0][1])}"]
    for b in bez:
        parts.append(
            f"C{_f(b[1][0])} {_f(b[1][1])} {_f(b[2][0])} {_f(b[2][1])} {_f(b[3][0])} {_f(b[3][1])}"
        )
    return "".join(parts)


def _stroke(d: str, colour: str, width: float, cap: str = "round") -> str:
    return (
        f'<path d="{d}" fill="none" stroke="{colour}" stroke-width="{_f(width)}" '
        f'stroke-linecap="{cap}" stroke-linejoin="round"/>'
    )


def _circle(x: float, y: float, r: float, fill: str) -> str:
    return f'<circle cx="{_f(x)}" cy="{_f(y)}" r="{_f(r)}" fill="{fill}"/>'


def _lay_positions(rope: Rope) -> list[float]:
    """Arc lengths of the lay lines: clear of the whipping, and none on bends so tight (in the
    picture) that neighbouring lay lines would cross."""
    margin = WHIP_RINGS[1] + 9.0
    out = []
    s = margin
    while s <= rope.length - margin:
        a, b = rope.tangent(s - 4.0), rope.tangent(s + 4.0)
        turn = math.acos(max(-1.0, min(1.0, a[0] * b[0] + a[1] * b[1])))
        if turn / 8.0 < 1.0 / (rope.body * 0.75):
            out.append(s)
        s += LAY_STEP
    return out


def _clip_segment(
    p: tuple[float, float], q: tuple[float, float], planes: list[tuple[P3, tuple[float, float], float]]
) -> tuple[tuple[float, float], tuple[float, float]] | None:
    """The part of segment pq on the kept side of each plane (point, normal, sign)."""
    t0, t1 = 0.0, 1.0
    for (ox, oy, _), (nx, ny), sign in planes:
        fp = ((p[0] - ox) * nx + (p[1] - oy) * ny) * sign
        fq = ((q[0] - ox) * nx + (q[1] - oy) * ny) * sign
        if fp < 0 and fq < 0:
            return None
        if fp < 0:
            t0 = max(t0, fp / (fp - fq))
        elif fq < 0:
            t1 = min(t1, fp / (fp - fq))
    if t1 - t0 < 0.05:
        return None
    return (
        (p[0] + (q[0] - p[0]) * t0, p[1] + (q[1] - p[1]) * t0),
        (p[0] + (q[0] - p[0]) * t1, p[1] + (q[1] - p[1]) * t1),
    )


def draw_rope(
    rope: Rope, s0: float, s1: float, round_ends: tuple[bool, bool] = (False, False)
) -> list[str]:
    """Outline, body, lay lines and whipping of the rope between arc lengths s0 and s1. A piece
    has butt ends, or round ones where round_ends asks (as discs, since a path has one cap)."""
    whole = s0 <= 0.0 and s1 >= rope.length
    if whole:
        d = _path_d(rope.sub_beziers(0.0, rope.length))
        els = [_stroke(d, ROPE_DARK, rope.outer), _stroke(d, ROPE_FILL, rope.body)]
    else:
        # A piece: butt ends. The outline runs 1 px past the ends so pieces meeting end to end
        # leave no light seam in it; the body runs 2.5 px past so the outline's ends never show
        # across the rope, and body discs on the ends hide the outline where a sharp bend folds it.
        tips = []
        if s0 <= 0.0 or round_ends[0]:
            tips.append(rope.point(max(0.0, s0)))
        if s1 >= rope.length or round_ends[1]:
            tips.append(rope.point(min(rope.length, s1)))
        d_out = _path_d(rope.sub_beziers(max(0.0, s0 - 1.0), min(rope.length, s1 + 1.0)))
        d_body = _path_d(rope.sub_beziers(max(0.0, s0 - 2.5), min(rope.length, s1 + 2.5)))
        els = [_stroke(d_out, ROPE_DARK, rope.outer, "butt")]
        els += [_circle(p[0], p[1], rope.outer / 2, ROPE_DARK) for p in tips]
        els.append(_stroke(d_body, ROPE_FILL, rope.body, "butt"))
        els += [_circle(p[0], p[1], rope.body / 2, ROPE_FILL) for p in tips]
        for s in (s0, s1):
            if 0.0 < s < rope.length:
                p = rope.point(s)
                els.append(_circle(p[0], p[1], rope.body / 2, ROPE_FILL))
    a = rope.body * 0.37
    lays = []
    # A piece's lay lines reach as far as its end discs, cut square there so none pokes out
    # past the piece onto whatever lies beyond it.
    ext = rope.body / 2
    lo, hi = max(0.0, s0 - ext), min(rope.length, s1 + ext)
    clip = []
    if not whole:
        clip = [(rope.point(lo), rope.tangent(lo), 1.0), (rope.point(hi), rope.tangent(hi), -1.0)]
    for s in _lay_positions(rope):
        if lo - 2 * a <= s <= hi + 2 * a:
            x, y, _ = rope.point(s)
            tx, ty = rope.tangent(s)
            nx, ny = -ty, tx
            dx, dy = (nx + tx) * a, (ny + ty) * a
            seg = _clip_segment((x - dx, y - dy), (x + dx, y + dy), clip)
            if seg is not None:
                (ax, ay), (bx, by) = seg
                lays.append(f"M{_f(ax)} {_f(ay)}L{_f(bx)} {_f(by)}")
    if lays:
        els.append(_stroke("".join(lays), LAY_COLOUR, LAY_WIDTH))
    whips = []
    half = rope.body / 2 + OUTLINE
    for s in [w for w in WHIP_RINGS] + [rope.length - w for w in WHIP_RINGS]:
        if s0 - rope.body / 2 - 1.0 <= s <= s1 + rope.body / 2 + 1.0:
            x, y, _ = rope.point(s)
            tx, ty = rope.tangent(s)
            nx, ny = -ty, tx
            ax, ay, bx, by = x - nx * half, y - ny * half, x + nx * half, y + ny * half
            whips.append(f"M{_f(ax)} {_f(ay)}L{_f(bx)} {_f(by)}")
    if whips:
        els.append(_stroke("".join(whips), ROPE_DARK, WHIP_WIDTH, "butt"))
    return els


def _report(name: str, crossings: list[Crossing]) -> None:
    for c in crossings:
        flag = "  <-- CLOSE" if c.dz < 0.5 else ""
        flag += "  <-- SHALLOW" if c.angle < 25 else ""
        print(
            f"  {name}: ({c.x:5.0f},{c.y:5.0f}) over rope {c.over} at {c.s_over:5.0f},"
            f" under rope {c.under} at {c.s_under:5.0f}, angle {c.angle:3.0f}, dz {c.dz:5.1f}{flag}"
        )


def _chunk_cuts(rope: Rope, levels: list[float]) -> list[float]:
    """Where to cut a rope into chunks: about every CHUNK, and wherever it passes from one side
    of an object's level to the other, so each chunk lies wholly in front of or behind it."""
    cuts = {0.0, rope.length}
    sm = rope.resampled(1.0)
    for (sa, _, _, za), (sb, _, _, zb) in zip(sm, sm[1:]):
        for lv in levels:
            if (za > lv) != (zb > lv):
                cuts.add(sa + (sb - sa) * (lv - za) / (zb - za))
    out: list[float] = []
    for c in sorted(cuts):
        if out and c - out[-1] < MIN_CHUNK and c < rope.length:
            continue
        if len(out) > 1 and c - out[-1] < MIN_CHUNK:
            out.pop()
        if out:
            n = max(1, min(int((c - out[-1]) // MIN_CHUNK), round((c - out[-1]) / CHUNK)))
            out += [out[-1] + (c - out[-1]) * k / n for k in range(1, n)]
        out.append(c)
    return out


def render(knot: Knot, name: str = "", report: bool = False) -> str:
    """The knot as an SVG document.

    Free knots: every rope whole, then at each crossing a piece of the upper strand again.
    Knots on an object: every rope cut into short chunks drawn back to front by z together with
    the object (painter's order), since turns round an object overlap themselves near its edges.
    """
    ropes = knot.ropes
    crossings = find_crossings(ropes)
    if report:
        _report(name, crossings)
    layers: list[tuple[float, int, list[str]]] = []  # z, order, elements
    out = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{SIZE}" height="{SIZE}" '
        f'viewBox="0 0 {SIZE} {SIZE}">',
        f'<rect x="0" y="0" width="{SIZE}" height="{SIZE}" fill="#ffffff"/>',
    ]
    if knot.objects:
        for obj in knot.objects:
            layers.append((obj.z, len(layers), obj.svg))
        for rope in ropes:
            cuts = _chunk_cuts(rope, [obj.z for obj in knot.objects])
            spans = list(zip(cuts, cuts[1:]))
            keys = [(rope.point((a + b) / 2)[2], len(layers) + i) for i, (a, b) in enumerate(spans)]
            for i, (a, b) in enumerate(spans):
                # Where the neighbour is drawn later, this end is round: the neighbour covers
                # the cap except on the outside of a bend, where it fills the gap butt ends leave.
                start = i > 0 and keys[i - 1] > keys[i]
                end = i + 1 < len(spans) and keys[i + 1] > keys[i]
                layers.append((keys[i][0], keys[i][1], draw_rope(rope, a, b, (start, end))))
    else:
        for rope in ropes:
            out += draw_rope(rope, 0.0, rope.length)
        for c in sorted(crossings, key=lambda c: (c.over, c.s_over)):
            over, under = ropes[c.over], ropes[c.under]
            th = math.radians(max(c.angle, 12.0))
            h = min((under.outer / 2) / math.sin(th) + (over.outer / 2) / math.tan(th) + 12.0, 120.0)
            lo, hi = max(0.0, c.s_over - h), min(over.length, c.s_over + h)
            layers.append((over.point(c.s_over)[2], len(layers), draw_rope(over, lo, hi)))
    for _, _, els in sorted(layers, key=lambda layer: (layer[0], layer[1])):
        out += els
    out.append("</svg>")
    return "\n".join(out) + "\n"


# ---------------------------------------------------------------------------------------------
# Helpers for the knots


def obj_style() -> str:
    return (
        f'fill="{OBJ_FILL}" stroke="{OBJ_LINE}" stroke-width="{_f(OBJ_LINE_WIDTH)}" '
        'stroke-linejoin="round"'
    )


def wrap(
    fn: Callable[[float, float], P3], knots: list[tuple[float, float]], step: float = 15.0
) -> list[P3]:
    """Points around an object: fn(u, angle_deg) -> point, with (u, angle) linear between knots."""
    pts: list[P3] = []
    for (u0, a0), (u1, a1) in zip(knots, knots[1:]):
        n = max(1, int(math.ceil(abs(a1 - a0) / step)))
        for k in range(n):
            f = k / n
            pts.append(fn(u0 + (u1 - u0) * f, a0 + (a1 - a0) * f))
    pts.append(fn(*knots[-1]))
    return pts


def _sin(deg: float) -> float:
    return math.sin(math.radians(deg))


def _cos(deg: float) -> float:
    return math.cos(math.radians(deg))


# ---------------------------------------------------------------------------------------------
# The knots


def bowline() -> Knot:
    """Fixed loop at the bottom, small loop (the rabbit hole) in the standing part, the end up
    through it, round behind the standing part and back down through it; tail inside the loop."""
    pts: list[P3] = [
        (256, 24, 0),  # standing part
        (256, 70, 0),
        (256, 128, 3),  # the collar passes behind here
        (256, 170, 0),
        (256, 200, -3),  # the small loop's crossing: the loop side lies on top
        (230, 218, -1),
        (208, 236, -3),  # the tail crosses over here
        (180, 262, 0),
        (172, 300, 0),
        (196, 334, 3),
        (216, 342, 4),  # the tail goes under here
        (256, 346, 4),
        (298, 338, 4),  # the end comes up under here
        (326, 312, 0),
        (334, 274, 0),
        (318, 236, -4),
        (298, 220, -4),  # the end comes out over here
        (276, 206, -1),
        (256, 200, 3),  # over the standing part
        (232, 190, 0),
        (206, 184, -3),  # the tail crosses over here
        (176, 190, 0),
        (150, 214, 0),
        (134, 260, 0),
        (126, 330, 0),  # the loop
        (132, 404, 0),
        (164, 464, 0),
        (222, 490, 0),
        (278, 480, 0),
        (302, 448, 0),
        (300, 400, 0),
        (298, 342, -6),  # up through the small loop
        (296, 290, 0),
        (298, 222, 6),
        (296, 176, 0),
        (286, 144, 0),
        (256, 128, -6),  # round behind the standing part
        (226, 134, 0),
        (210, 154, 0),
        (206, 184, 6),
        (208, 234, 8),  # back down through the small loop
        (212, 290, 2),
        (216, 342, -6),
        (218, 380, 0),
        (220, 424, 0),  # tail inside the loop, beside the loop's leg
    ]
    return Knot([Rope(pts)])


def figure_eight() -> Knot:
    """Stopper: the standing part runs into the knot, the 8 forms round it, short tail out."""
    pts: list[P3] = [
        (34, 262, 0),  # standing part
        (110, 262, 0),
        (190, 262, 1),
        (226, 262, 0),
        (262, 262, -1),
        (312, 264, 1),
        (350, 246, 0),
        (366, 196, 0),
        (340, 146, 0),
        (290, 128, 0),
        (246, 146, 0),
        (234, 196, -1),
        (262, 262, 1),
        (272, 310, 0),
        (250, 360, 0),
        (196, 376, 0),
        (156, 346, 0),
        (164, 296, 0),
        (190, 262, -1),
        (212, 222, 0),
        (234, 196, 1),
        (270, 196, 0),
        (300, 222, 0),
        (312, 264, -1),
        (324, 306, 0),
        (360, 330, 0),
        (420, 334, 0),
        (470, 332, 0),  # tail
    ]
    return Knot([Rope(pts)])


def reef_knot() -> Knot:
    """Two ropes, each bight round the other's two parts (right over left, left over right):
    every rope goes over, under, over, under... and each end lies beside its own standing part."""
    cx, cy, r, inner = 320.0, 256.0, 86.0, 31.0  # A's bight (centre, radius); B's parts at cy +- inner
    xc = math.sqrt(r * r - inner * inner)  # where B's parts cross A's bight, from its centre
    ang = math.degrees(math.asin(inner / r))
    ox = SIZE - cx  # centre of B's bight
    a: list[P3] = [
        (34, cy - inner, 0),  # A's standing part
        (80, cy - inner, 0),
        (ox - xc, cy - inner, 1),  # over B's bight
        (ox + 20, cy - inner - 4, 0),
        (256, cy - (inner + r) / 2, -1),  # under B's top strand
        (cx - 20, cy - r + 2, 0),
        (cx, cy - r, 0),
        (cx + r * _cos(-60), cy + r * _sin(-60), 0),
        (cx + r * _cos(-ang), cy + r * _sin(-ang), 1),  # over B's top strand
        (cx + r, cy, 0),
        (cx + r * _cos(ang), cy + r * _sin(ang), -1),  # under B's bottom strand
        (cx + r * _cos(60), cy + r * _sin(60), 0),
        (cx, cy + r, 0),
        (cx - 20, cy + r - 2, 0),
        (256, cy + (inner + r) / 2, 1),  # over B's bottom strand
        (ox + 20, cy + inner + 4, 0),
        (ox - xc, cy + inner, -1),  # under B's bight
        (96, cy + inner, 0),
        (78, cy + inner, 0),  # A's end
    ]
    # B is A turned half a turn. Reef, not thief: both short ends lie at the bottom, so B's
    # bottom strand (the image of A's long top strand) is its short end and the other way round.
    b = [(SIZE - x, SIZE - y, 0.0) for x, y, _ in a]
    b[0], b[1] = (434, cy + inner, 0.0), (416, cy + inner, 0.0)
    b[-2], b[-1] = (432, cy - inner, 0.0), (478, cy - inner, 0.0)
    return Knot([Rope(a), Rope(b)])


def sheet_bend() -> Knot:
    """A bight in the thick rope; the thin one comes up through it, goes round behind both its
    legs and is tucked under itself, so both short ends lie on the same side."""
    thick = 32.0
    cx, cy, r = 320.0, 256.0, 70.0
    big: list[P3] = [
        (24, cy - r, 0),  # thick standing part
        (120, cy - r, 0),
        (280, cy - r, 0),
        (cx, cy - r, 0),
        (cx + r * _cos(-45), cy + r * _sin(-45), 0),
        (cx + r, cy, 0),
        (cx + r * _cos(45), cy + r * _sin(45), 0),
        (cx, cy + r, 0),
        (280, cy + r, 0),
        (160, cy + r, 0),
        (100, cy + r, 0),  # thick end
    ]
    thin: list[P3] = [
        (488, 262, -8),  # thin standing part
        (440, 258, -8),
        (cx + r, 256, -8),  # up through the bight from behind
        (352, 262, 0),
        (330, 276, 6),
        (312, 298, 8),
        (298, cy + r, 8),  # over the bottom leg
        (284, 366, 0),
        (250, 372, -4),
        (226, cy + r, -8),  # round behind both legs
        (220, 256, -8),
        (226, cy - r, -8),
        (248, 146, 0),
        (282, 146, 4),
        (300, cy - r, 8),  # over the top leg
        (314, 226, 4),
        (334, 270, 2),  # under itself
        (354, 298, 3),
        (cx + r * _cos(45) + 4, cy + r * _sin(45) + 6, 3),  # over the bight
        (396, 350, 0),
        (414, 378, 0),  # thin end
    ]
    return Knot([Rope(big, body=thick), Rope(thin)])


TILT = 0.3  # posts are seen a little from above: near side lower, far side higher
SKEW = 0.4  # rails and rings are seen a little from the side: near side shifted sideways


def clove_hitch() -> Knot:
    """Two turns round a post, the second crossing over the first, both ends out from under it."""
    cx, hw, R = 256.0, 32.0, 46.0
    bump = 14.0

    def post(y: float, th: float) -> P3:
        z = R * _cos(th)
        return (cx + R * _sin(th), y + TILT * z, z)

    def riding(y: float, th: float) -> P3:
        z = R * _cos(th)
        y = 256 - 92 * _sin(th - 360)
        return (cx + R * _sin(th), y + TILT * z, z + bump * max(0.0, _cos(th)))

    yr = TILT * R
    pts: list[P3] = [(34, 306 + yr, R), (110, 306 + yr, R), (180, 306 + yr, R)]
    pts += wrap(post, [(306, 0), (348, 270)])[:-1]
    pts += wrap(riding, [(0, 270), (0, 450)])[:-1]
    pts += wrap(post, [(164, 450), (200, 630), (206, 720)])
    pts += [(330, 206 + yr, R), (400, 206 + yr, R), (478, 206 + yr, R)]
    top = 52
    shape = [
        f'<rect x="{_f(cx - hw)}" y="{top}" width="{_f(2 * hw)}" height="{SIZE - top + 4}" '
        f'{obj_style()}/>',
        f'<ellipse cx="{_f(cx)}" cy="{top}" rx="{_f(hw)}" ry="{_f(hw * TILT)}" {obj_style()}/>',
    ]
    return Knot([Rope(pts)], [Obj(0.0, shape)])


def rolling_hitch() -> Knot:
    """Load to the left: two riding turns over the standing part on the load side, then a hitch
    on the other side with the end tucked under it."""
    cy, hh, R = 256.0, 26.0, 40.0
    bump = 12.0

    def rail(x: float, ph: float) -> P3:
        z = R * _sin(ph)  # seen a little from the side, so the turns open up
        return (x + SKEW * z, cy - R * _cos(ph), z)

    def riding(x: float, ph: float) -> P3:
        z = R * _sin(ph)
        return (x + SKEW * z, cy - R * _cos(ph), z + bump * max(0.0, _sin(ph)))

    pts: list[P3] = [(28, 334, 0), (64, 322, 0), (96, 306, 0)]
    pts += wrap(rail, [(118, 180), (290, 0), (262, -180)])[:-1]  # standing part, along the front
    pts += wrap(riding, [(262, -180), (216, -360)])[:-1]  # first riding turn over it
    pts += wrap(rail, [(216, -360), (198, -540)])[:-1]
    pts += wrap(riding, [(198, -540), (152, -720)])[:-1]  # second riding turn
    pts += wrap(rail, [(152, -720), (162, -765), (360, -855), (370, -900)])[:-1]  # across behind
    pts += wrap(riding, [(370, -900), (420, -1080)])[:-1]  # the hitch on the other side
    pts += wrap(rail, [(420, -1080), (444, -1170), (452, -1260), (404, -1350), (380, -1400)])
    pts += [(360, 196, 20), (346, 184, 14)]  # the end, tucked under the hitch
    shape = [f'<rect x="16" y="{_f(cy - hh)}" width="480" height="{_f(2 * hh)}" rx="5" {obj_style()}/>']
    return Knot([Rope(pts)], [Obj(0.0, shape)])


def round_turn() -> Knot:
    """Round turn on a ring (two full turns), then two half hitches round the standing part."""
    rcx, rcy, rr, bar = 256.0, 110.0, 74.0, 13.0
    Rw = 27.0

    def ring(al: float, ph: float) -> P3:
        cxa, cya = rcx + rr * _cos(al), rcy + rr * _sin(al)
        nx, ny = _cos(al), _sin(al)
        z = Rw * _sin(ph)  # seen a little from the side, so the turns open up
        return (cxa - Rw * _cos(ph) * nx - SKEW * z, cya - Rw * _cos(ph) * ny, z)

    def half_hitch(y: float) -> list[P3]:
        """Across the standing part's front, round it, back behind it and up over itself."""
        return [
            (292, y - 8, -1),
            (262, y, -4),
            (226, y + 2, 0),
            (188, y + 4, 6),  # over the standing part
            (150, y + 10, 2),
            (128, y + 30, 0),
            (134, y + 54, 0),
            (158, y + 64, -2),
            (188, y + 60, -6),  # behind the standing part
            (222, y + 54, 0),
            (248, y + 36, 2),
            (262, y, 4),  # up over its own part
        ]

    pts: list[P3] = [(186, 494, 0), (186, 420, 0), (187, 320, 0), (186, 252, 0), (184, 214, 6)]
    pts += wrap(ring, [(131, 140), (71, -510)])[1:]
    pts += [(298, 232, 0), (306, 262, 0), (310, 290, 0)]
    pts += half_hitch(320)
    pts += [(268, 292, 2), (284, 274, 4), (312, 266, 4), (338, 276, 0)]  # over the hauling part
    pts += [(350, 310, 0), (346, 360, 0), (322, 396, 0)]
    pts += half_hitch(414)
    pts += [(272, 394, 2), (288, 384, 0)]
    k = 0.93  # the drawing above, a little smaller, for margins
    pts = [(256 + (x - 256) * k, 256 + (y - 256) * k, z) for x, y, z in pts]
    rcy, rr = 256 + (rcy - 256) * k, rr * k
    ring_line = f'cx="{_f(rcx)}" cy="{_f(rcy)}" r="{_f(rr)}" fill="none"'
    shape = [
        f'<rect x="248" y="14" width="16" height="{_f(rcy - rr - 14)}" {obj_style()}/>',  # eye bolt
        f'<circle {ring_line} stroke="{OBJ_LINE}" stroke-width="{_f(2 * bar)}"/>',
        f'<circle {ring_line} stroke="{OBJ_FILL}" stroke-width="{_f(2 * bar - 2 * OBJ_LINE_WIDTH)}"/>',
    ]
    return Knot([Rope(pts)], [Obj(0.0, shape)])


def cleat_hitch() -> Knot:
    """Horn cleat seen from above: the line round the far horn, a figure-eight over the top and a
    locking hitch whose tail lies under the last crossing."""
    cy = 256.0
    pts: list[P3] = [
        (318, 496, 0),  # from the winch
        (330, 430, 0),
        (340, 360, 0),
        (346, 318, 0),
        (372, 298, -2),
        (388, 256, -6),  # under the right horn
        (372, 214, -2),
        (338, 200, 2),
        (300, 218, 6),
        (256, 256, 8),  # first diagonal
        (212, 294, 6),
        (174, 312, 2),
        (140, 298, -2),
        (124, 256, -6),  # under the left horn
        (140, 214, -2),
        (174, 200, 2),
        (212, 216, 10),
        (256, 256, 14),  # second diagonal, over the first
        (300, 296, 10),
        (340, 318, 6),
        (392, 320, 0),
        (424, 292, -3),
        (434, 256, -6),  # under the right horn again, further out
        (420, 218, -3),
        (388, 194, 2),
        (350, 206, 6),
        (318, 238, 6),
        (290, 274, 4),  # the tail, locked under the second diagonal
        (268, 304, 3),
        (254, 330, 2),
    ]
    k = 1.12  # the drawing above, a little larger round the cleat's centre
    pts = [(256 + (x - 256) * k, 256 + (y - 256) * k, z) for x, y, z in pts]
    pts[0] = (pts[0][0], 486.0, 0.0)
    horns = (
        "M50 250Q42 256 50 262C110 271 170 284 256 281C342 284 402 271 462 262"
        "Q470 256 462 250C402 241 342 228 256 231C170 228 110 241 50 250Z"
    )
    shape = [
        f'<rect x="148" y="{_f(cy - 36)}" width="216" height="72" rx="30" {obj_style()}/>',
        f'<path d="{horns}" {obj_style()}/>',
    ]
    return Knot([Rope(pts)], [Obj(0.0, shape)])


KNOTS: dict[str, Callable[[], Knot]] = {
    "bowline": bowline,
    "cleat_hitch": cleat_hitch,
    "clove_hitch": clove_hitch,
    "figure_eight": figure_eight,
    "reef_knot": reef_knot,
    "round_turn": round_turn,
    "sheet_bend": sheet_bend,
    "rolling_hitch": rolling_hitch,
}


def main() -> None:
    report = "--report" in sys.argv
    os.makedirs(OUT_DIR, exist_ok=True)
    for name, make in KNOTS.items():
        svg = render(make(), name, report)
        with open(os.path.join(OUT_DIR, f"{name}.svg"), "w", encoding="utf-8", newline="\n") as f:
            f.write(svg)
        print(f"wrote assets/quiz/knots/{name}.svg")


if __name__ == "__main__":
    main()
