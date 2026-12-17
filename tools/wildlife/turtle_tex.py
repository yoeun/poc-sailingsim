"""The sea turtle as a plain mesh plus one pattern texture, near and far.

The texture is the detailed turtle (turtle_958.py) seen from straight above, SPAN metres wide.
Faces coloured TEX take it by their place in that view; all others point at a white corner and
keep their vertex colour (final colour = texture x vertex colour).
"""
import math

SPAN = 1.24
TEX = (1.0, 1.0, 1.0)
WHITE_UV = (0.95, 0.05)


def uv(v):
    """Place of a point (Blender metres) in the texture."""
    return (v.x / SPAN + 0.5, v.y / SPAN + 0.5)


def build(kit, src, far=False):
    """src = the turtle_958 module (its tables give the outline)."""
    kit.L = 1.0
    bd = kit.Builder()
    sh = src.SHELL

    def pt(x, s, h):
        return kit.P(x, 0.18 + s, h)

    def dome(k, t):
        """Point at share k of the half width."""
        w = src.interp(src.WIDTH, t)
        return pt(k * w, t * sh, src.interp(src.RIDGE, t) * max(0, 1 - abs(k) ** 2.2) ** 0.8)

    below, above = pt(0, 0.4, -0.3), pt(0, 0.4, 0.3)
    ts = [0, 0.13, 0.42, 0.7, 0.9, 1] if far else [0, 0.05, 0.13, 0.25, 0.42, 0.55, 0.7, 0.82, 0.92, 1]
    ks = [0, 1] if far else [0, 0.45, 0.84, 1]
    for s in (-1, 1):
        for t0, t1 in zip(ts, ts[1:]):
            for k0, k1 in zip(ks, ks[1:]):
                bd.quad(dome(s * k0, t0), dome(s * k0, t1), dome(s * k1, t1), dome(s * k1, t0), TEX, below)
            if far:
                h = pt(0, 0.4, -0.07)
                bd.tri(dome(s, t0), dome(s, t1), h, src.CREAM, above)
            else:
                lo = [pt(s * 0.74 * src.interp(src.WIDTH, t), (0.06 + t * 0.84) * sh, -0.07) for t in (t0, t1)]
                bd.quad(dome(s, t0), dome(s, t1), lo[1], lo[0], src.CREAM, pt(0, 0.4, 0.1))
                bd.quad(lo[0], lo[1], pt(0, (0.06 + t1 * 0.84) * sh, -0.07), pt(0, (0.06 + t0 * 0.84) * sh, -0.07),
                        src.CREAM, above)
        w = src.interp(src.WIDTH, 0)
        a = [pt(0, 0, src.RIDGE[0][1]), pt(s * w, 0, 0)]
        b = [pt(s * 0.74 * w, 0.048, -0.07), pt(0, 0.048, -0.07)]
        if not far:
            bd.quad(a[0], a[1], b[0], b[1], src.CREAM, pt(0, 0.4, 0))

    # Neck and head, vertex coloured.
    st = [(-0.06, 0.080, 0.032, -0.056), (0.085, 0.056, 0.048, -0.038), (0.155, 0.064, 0.070, -0.034),
          (0.205, 0.050, 0.058, -0.030), (0.238, 0.024, 0.032, -0.020)]
    n = 4 if far else 6
    if far:
        st = [(-0.05, 0.046, 0.028, -0.034), (0.085, 0.050, 0.052, -0.036), (0.18, 0.054, 0.062, -0.032),
              (0.238, 0.022, 0.030, -0.018)]
    ang = [math.tau * (k + 0.5) / n for k in range(n)]
    grow = 1.2 if far else 1.1
    rings = [[pt(w * grow * math.cos(g), -f, (hi + lo) / 2 + (hi - lo) / 2 * grow * math.sin(g)) for g in ang]
             for f, w, hi, lo in st]
    for i, (p, q) in enumerate(zip(rings, rings[1:])):
        ref = sum(p + q, pt(0, 0, 0) * 0) / (2 * n)
        for k in range(n):
            j = (k + 1) % n
            m, o = (k, j) if k in (0, n - 2, n - 1) else (j, k)
            top = k < n // 2 - 1 if n == 6 else k == 0
            if i == 0:
                c = (src.SKIN, src.SKIN)
            elif top:
                c = (src.SCALE, src.SCALE2)
            else:
                c = (src.SCALE, src.SEAM) if i == 1 and not far and k in (2, 5) else (src.CREAM, src.CREAM)
            bd.tri(p[m], q[m], q[o], c[0], ref)
            bd.tri(p[m], q[o], p[o], c[1], ref)
    r = rings[-1]
    for k in range(1, n - 1):
        bd.tri(r[0], r[k], r[k + 1], src.SCALE2 if k == 1 and not far else src.CREAM, pt(0, 0, 0))
    if not far:
        for s in (-1, 1):
            for rad, x, c in ((0.017, 0.0665, src.SEAM), (0.0105, 0.0685, src.EYE)):
                dots = [pt(s * (x - 0.22 * (0.013 + rad * math.cos(g))), -0.168 - rad * math.cos(g),
                           0.028 + rad * 0.9 * math.sin(g)) for g in (i * math.tau / 6 for i in range(6))]
                for i in range(1, 5):
                    bd.tri(dots[0], dots[i], dots[i + 1], c, pt(0, -0.168, 0.028))

    front = [((0.140, 0.035), (0.215, 0.185), -0.022, 0.018), ((0.265, -0.010), (0.305, 0.135), -0.026, 0.015),
             ((0.375, 0.010), (0.385, 0.140), -0.032, 0.011), ((0.475, 0.070), (0.455, 0.168), -0.038, 0.008),
             ((0.542, 0.138), (0.516, 0.198), -0.044, 0.005)]
    rear = [((0.135, 0.640), (0.050, 0.730), -0.022, 0.012), ((0.215, 0.745), (0.110, 0.850), -0.030, 0.008),
            ((0.240, 0.850), (0.165, 0.915), -0.036, 0.004)]
    if far:
        front, rear = [front[0], front[2], front[4]], [rear[0], rear[2]]
    for s in (-1, 1):
        for rows, tip in ((front, (0.572, 0.212, -0.048)), (rear, (0.222, 0.935, -0.040))):
            sec = []
            for (fx, fs), (rx, rs), h, th in rows:
                mx, ms = fx + (rx - fx) * 0.4, fs + (rs - fs) * 0.4
                sec.append((pt(s * fx, fs, h), pt(s * mx, ms, h + th), pt(s * rx, rs, h)))
            for p, q in zip(sec, sec[1:]):
                ref = (p[0] + p[2] + q[0] + q[2]) / 4 - kit.P(0, 0.5, 0.2)
                if far:  # one sheet, seen from both sides
                    bd.quad(p[0], q[0], q[2], p[2], TEX, ref)
                    continue
                bd.quad(p[0], q[0], q[1], p[1], TEX, ref)
                bd.quad(p[1], q[1], q[2], p[2], TEX, ref)
                bd.quad(p[0], q[0], q[2], p[2], src.CREAM, ref + kit.P(0, 0.5, 0.5))
            e, p = pt(s * tip[0], tip[1], tip[2]), sec[-1]
            ref = e - kit.P(0, 0.5, 0.2)
            if far:
                bd.tri(p[0], p[2], e, TEX, ref)
            else:
                bd.tri(p[0], p[1], e, TEX, ref)
                bd.tri(p[1], p[2], e, TEX, ref)
                bd.tri(p[0], p[2], e, src.CREAM, ref + kit.P(0, 0.5, 0.5))
        if not far:
            bd.tri(pt(0, 0.76, 0.0), pt(s * 0.022, 0.77, -0.02), pt(0, 0.865, -0.022), src.SKIN, pt(-s * 0.1, 0.8, -0.05))
    return bd


def add_uvs(kit, me):
    """Planar UVs for the white (TEX) faces, the white corner for the rest."""
    ca = me.color_attributes["Col"]
    layer = me.uv_layers.new(name="UVMap")
    for p in me.polygons:
        tex = min(ca.data[p.loop_start].color[:3]) > 0.999
        for li in p.loop_indices:
            layer.data[li].uv = uv(me.vertices[me.loops[li].vertex_index].co) if tex else WHITE_UV
