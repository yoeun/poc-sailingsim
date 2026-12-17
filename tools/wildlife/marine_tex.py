"""Plain near and far meshes for the animals with markings, plus one texture each.

The texture is baked from the detailed model (humpback.py, orca.py, dolphin_shark.py) in three strips:
the side view (body and upright fins), then the side fins and flukes from above and from below.
Left and right share the strips. `kit` = orca.py, `ds` = dolphin_shark.py, `hb` = humpback.py.
"""
import math

import bpy
import numpy as np
from mathutils import Matrix, Vector

SIZE = 1024  # px, texture width and height
SPAN = 1.08  # texture width in body lengths
Y0 = -0.56  # tail end of the strips, in body lengths
SIDE, FIN = (1.0, 1.0, 1.0), (1.0, 1.0, 0.5)  # face labels until the UVs are set
LENGTH = {"humpback": 13.0, "orca_male": 7.0, "orca_female": 7.0, "dolphin": 2.5, "reef_shark": 1.6,
          "great_white": 4.5}
# Stations kept from the detailed tables: near, far.
KEEP = {"humpback": ((0, 1, 3, 4, 5, 7, 9, 11, 12, 14, 16), (0, 2, 4, 7, 10, 13, 16)),
        "orca": ((0, 1, 2, 3, 5, 6, 7, 9, 11, 13), (0, 1, 3, 5, 7, 10, 13)),
        "dolphin": ((0, 2, 3, 4, 5, 7, 8, 9, 11, 13, 14), (0, 2, 3, 5, 8, 11, 14)),
        "reef_shark": ((0, 1, 2, 3, 4, 5, 6, 7, 9, 11), (0, 2, 4, 5, 7, 9, 11)),
        "great_white": ((0, 1, 2, 3, 4, 5, 6, 8, 9, 11), (0, 2, 4, 5, 7, 9, 11))}
ANGLES = {"near": (90, 42, 0, -45, -90), "far": (90, 22, -38, -90)}


class Swap:
    """Replaces attributes for the length of a with block."""

    def __init__(self, *items):
        self.items = items

    def __enter__(self):
        self.old = [getattr(o, n) for o, n, _ in self.items]
        for o, n, v in self.items:
            setattr(o, n, v)

    def __exit__(self, *_):
        for (o, n, _), v in zip(self.items, self.old):
            setattr(o, n, v)


def run(kit, ds, name):
    if name.startswith("orca"):
        kit.L = LENGTH[name]
        bd = kit.Builder()
        kit.body(bd)
        kit.fins(bd, name == "orca_male")
        return bd
    return {"dolphin": ds.dolphin, "reef_shark": ds.shark, "great_white": ds.white_shark}[name](kit)


def detail_parts(kit, ds, hb, name):
    """The detailed model as two triangle lists: body with upright fins, side fins with flukes."""
    if name == "humpback":
        for part in (hb.V, hb.F, hb.C):
            part.clear()
        hb.body()
        hb.details()
        n = len(hb.F)
        hb.flippers()
        hb.flukes()
        tris = [(*(Vector(hb.V[i]) for i in f), c) for f, c in zip(hb.F, hb.C)]
        return tris[: n - 32] + tris[n - 8 : n], tris[n:]  # not the 24 knob faces
    flat = []

    def split(real, pos):
        def wrapped(bd, rows, tip, *args, **kw):
            n = len(bd.tris)
            real(bd, rows, tip, *args, **kw)
            if abs(tip.x) > 1e-6:
                flat.extend(bd.tris[n:])
                del bd.tris[n:]
        return wrapped

    with Swap((ds, "fin", split(ds.fin, 0)), (kit, "blade", split(kit.blade, 0))):
        bd = run(kit, ds, name)
    return [(*t[:3], kit.lin(t[3])) for t in bd.tris], [(*t[:3], kit.lin(t[3])) for t in flat]


def strips(name, side_tris, fin_tris):
    """(low, high) of each strip in body lengths, with a margin."""
    ln = LENGTH[name]
    hs = [v.z / ln for t in side_tris for v in t[:3]]
    xs = [abs(v.x) / ln for t in fin_tris for v in t[:3]]
    return (min(hs) - 0.01, max(hs) + 0.01), (0.0, max(xs) + 0.01)


def bake(name, side_tris, fin_tris, path):
    """Renders the three strips with flat colours and writes the texture."""
    ln = LENGTH[name]
    side, fin = strips(name, side_tris, fin_tris)
    scene = bpy.data.scenes.new("BakeStrips")
    scene.render.film_transparent = True
    scene.view_settings.view_transform = "Standard"
    scene.render.dither_intensity = 0
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    mat = bpy.data.materials.new("StripEmit")
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out, emit, col = (nt.nodes.new(n) for n in ("ShaderNodeOutputMaterial", "ShaderNodeEmission", "ShaderNodeVertexColor"))
    col.layer_name = "Col"
    nt.links.new(col.outputs[0], emit.inputs[0])
    nt.links.new(emit.outputs[0], out.inputs[0])
    cam = bpy.data.objects.new("StripCam", bpy.data.cameras.new("StripCam"))
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = SPAN * ln
    cam.data.clip_end = 20 * ln
    scene.collection.objects.link(cam)
    scene.camera = cam
    atlas = np.zeros((SIZE, SIZE, 4), np.float32)
    row, offsets = 0, []
    right = Vector((0, 1, 0))
    for tris, (lo, hi), back in ((side_tris, side, Vector((1, 0, 0))), (fin_tris, fin, Vector((0, 0, 1))),
                                 (fin_tris, fin, Vector((0, 0, -1)))):
        up = back.cross(right)
        me = bpy.data.meshes.new("strip")
        me.from_pydata([tuple(v) for t in tris for v in t[:3]], [], [(i, i + 1, i + 2) for i in range(0, 3 * len(tris), 3)])
        ca = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
        for i, t in enumerate(tris):
            for j in range(3):
                ca.data[3 * i + j].color = t[3]
        me.materials.append(mat)
        obj = bpy.data.objects.new("strip", me)
        scene.collection.objects.link(obj)
        px = math.ceil((hi - lo) / SPAN * SIZE)
        centre = right * (Y0 + SPAN / 2) * ln + up * (lo + px / SIZE * SPAN / 2) * ln + back * 5 * ln
        cam.matrix_world = Matrix.Translation(centre) @ Matrix((right, up, back)).transposed().to_4x4()
        scene.render.resolution_x, scene.render.resolution_y = SIZE, px
        scene.render.filepath = path + ".strip.png"
        bpy.ops.render.render(write_still=True, scene=scene.name)
        img = bpy.data.images.load(path + ".strip.png", check_existing=False)
        a = np.array(img.pixels[:], np.float32).reshape(px, SIZE, 4)
        bpy.data.images.remove(img)
        bpy.data.objects.remove(obj)
        atlas[row:row + px] = spread(a)
        offsets.append(row / SIZE)
        row += px
    assert row <= SIZE, f"{name}: strips need {row} px"
    bpy.data.scenes.remove(scene)
    atlas[..., 3] = 1
    if row <= SIZE - 32:
        atlas[-32:, -32:] = 1  # a white corner for faces that keep their own colour
    img = bpy.data.images.new(name + "_pattern", SIZE, SIZE, alpha=False)
    img.pixels = atlas.ravel().tolist()
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()
    return img, (side[0], fin[0], offsets)


def spread(a):
    """Grows the colours past the outline, so no edge ever shows the empty background."""
    solid = a[..., 3] > 0.99
    for _ in range(60):
        if solid.all():
            break
        new, filled = a.copy(), solid.copy()
        for axis, step in ((0, 1), (0, -1), (1, 1), (1, -1)):
            from_, ok = np.roll(a, step, axis), np.roll(solid, step, axis)
            edge = [slice(None)] * 2
            edge[axis] = 0 if step == 1 else -1
            ok[tuple(edge)] = False
            take = ok & ~filled
            new[take] = from_[take]
            filled |= take
        a, solid = new, filled
    if not solid.all():
        a[~solid] = a[solid].mean(axis=0)
    return a


def plain(kit, ds, hb, name, level):
    """The plain mesh: level "near" or "far". Faces are labelled SIDE or FIN."""
    far = level == "far"
    angles = [math.radians(a) for a in ANGLES[level]]
    key = "orca" if name.startswith("orca") else name

    def loft(bd, rings, centres, nose, tail):
        """rings: closed rings of points."""
        n = len(rings[0])
        for p, q, c0, c1 in zip(rings, rings[1:], centres, centres[1:]):
            for k in range(n):
                j = (k + 1) % n
                a, b = (k, j) if k < n // 2 else (j, k)
                bd.quad(p[a], q[a], q[b], p[b], SIDE, (c0 + c1) / 2)
        for k in range(n):
            j = (k + 1) % n
            bd.tri(nose, rings[0][k], rings[0][j], SIDE, centres[1])
            bd.tri(tail, rings[-1][k], rings[-1][j], SIDE, centres[-2])

    def body(bd, st, mid, nose, tail):
        rings, centres = [], []
        for r in (st[i] for i in KEEP[key][1 if far else 0]):
            z, w, t, b = r[:4]
            m = mid(r)
            half = [(w * max(0, math.cos(a)) ** 0.9 * (1.08 if far else 1.0), m + ((t - m) if a > 0 else (m - b)) * math.sin(a))
                    for a in angles]
            ring = half + [(-x, h) for x, h in half[-2:0:-1]]
            rings.append([kit.P(x, z, h) for x, h in ring])
            centres.append(kit.P(0, z, m))
        loft(bd, rings, centres, kit.P(0, *nose), kit.P(0, *tail))

    def fin(bd, rows, tip, *_args, **_kw):
        label = FIN if abs(tip.x) > 1e-6 else SIDE
        n = len(rows)
        keep = sorted({0, n // 2, n - 1})
        rows = [rows[i] for i in keep]
        if not far:
            for a, b in zip(rows, rows[1:]):
                ref = (a[1] + a[2] + b[1] + b[2]) / 4
                for i, j in ((0, 1), (1, 3), (0, 2), (2, 3)):
                    bd.quad(a[i], b[i], b[j], a[j], label, ref)
            a = rows[-1]
            ref = (a[1] + a[2]) / 2
            for i, j in ((0, 1), (1, 3), (0, 2), (2, 3)):
                bd.tri(a[i], a[j], tip, label, ref)
            return
        slab(bd, [(r[0], r[3]) for r in rows], tip, label)

    def slab(bd, rows, tip, label):
        """A flat fin: one sheet if upright, two just apart if its top and underside differ."""
        gap = kit.P(0, 0.5, 0.001)
        mid = sum((p for r in rows for p in r), Vector()) / (2 * len(rows))
        for side in (1, -1) if label == FIN else (0,):
            off, away = gap * side, (kit.P(0, 0.5, -side) if side else kit.P(-1, 0.5, 0))
            small = 0.04 if side < 0 else 0.0
            pts = [(a.lerp(d, small) + off, d.lerp(a, small) + off) for a, d in rows]
            end = tip.lerp(mid, small) + off
            for a, b in zip(pts, pts[1:]):
                bd.quad(a[0], b[0], b[1], a[1], label, a[0] + away)
            bd.tri(*pts[-1], end, label, end + away)

    if name == "humpback":
        kit.L = hb.L
        bd = kit.Builder()
        ang = [0, 45, 90, 135, 180, 225, 270, 315] if not far else [15, 90, 165, 218, 270, 322]
        with Swap((hb, "ANG", [math.radians(a) for a in ang])):
            st = [hb.R[i] for i in KEEP[key][1 if far else 0]]
            loft(bd, [hb.ring(r) for r in st], [hb.P(0, r[0], r[4]) for r in st], hb.P(0, -0.004, 0.038), hb.P(0, 0.975, 0.053))
        if far:
            bd.tri(hb.P(0, 0.5, hb.top(0.5) - 0.003), hb.P(0, 0.612, hb.top(0.565) + 0.021),
                   hb.P(0, 0.625, hb.top(0.625) - 0.003), SIDE, hb.P(1, 0.55, 0))
        else:
            for part in (hb.V, hb.F, hb.C):
                part.clear()
            hb.details()
            faces = hb.F[:-8]  # all but the eyes, which the texture has
            for i, f in enumerate(faces):
                bd.tris.append((*(Vector(hb.V[j]) for j in f), hb.KNOB if i >= len(faces) - 24 else SIDE))
        for s in (-1, 1):
            rows, tip = ds.paired(kit, s, (0.088, 0.295, -0.030), (0.300, 0.455, -0.185),
                                  [(0, 0.070, 0.013), (0.18, 0.082, 0.012), (0.54, 0.074, 0.009), (0.88, 0.047, 0.005)], 0.42)
            for i, (a, b, c, d) in enumerate(rows):
                flat, ridge = a.lerp(d, 0.32), a.lerp(d, 0.14)
                rows[i] = (a, ridge + b - flat, ridge + c - flat, d)
            if far:
                slab(bd, [(r[0], r[3]) for r in (rows[0], rows[2], rows[3])], tip, FIN)
            else:
                fin(bd, rows, tip)
            table = [(0, 0.885, 0.995), (0.05, 0.912, 1.02), (0.1, 0.932, 1.012), (0.15, 0.955, 1.022), (0.2, 0.983, 1.02),
                     (0.235, 1.01, 1.032)]
            rows = [(hb.P(s * x, a, hb.FLUKE_H + 0.3 * x * x), hb.P(s * x, b, hb.FLUKE_H + 0.3 * x * x))
                    for x, a, b in (table[::2] + table[-1:] if far else table)]
            slab(bd, rows, hb.P(s * 0.255, 1.038, hb.FLUKE_H + 0.02), FIN)
        return bd

    def labelled(bd):
        """Small parts the builders colour directly (the great white's second fin) join the side view."""
        bd.tris = [t if t[3] in (SIDE, FIN) else (*t[:3], SIDE) for t in bd.tris]
        return bd

    nopaint = (kit.Builder, "paint", lambda *_: None)
    if key == "orca":
        with Swap(nopaint, (kit, "blade", fin),
                  (kit, "body", lambda bd: body(bd, kit.R, kit.mid, (-0.002, -0.014), (0.955, 0)))):
            return labelled(run(kit, ds, name))
    with Swap(nopaint, (ds, "fin", fin),
              (ds, "body", lambda _k, bd, st, head, _c, nose, tail: body(bd, st, lambda r: ds.mid(r, head), nose, tail))):
        return labelled(run(kit, ds, name))


def add_uvs(me, name, layout):
    """Sets each face's UVs from its strip and turns the labels back to white."""
    ln = LENGTH[name]
    side0, fin0, offsets = layout
    ca = me.color_attributes["Col"]
    layer = me.uv_layers.new(name="UVMap")
    for p in me.polygons:
        c = ca.data[p.loop_start].color
        if c[0] < 0.99:  # keeps its own colour: points at the white corner
            for li in p.loop_indices:
                layer.data[li].uv = (1 - 16 / SIZE, 1 - 16 / SIZE)
            continue
        is_fin = c[2] < 0.9
        strip = 0 if not is_fin else (1 if p.normal.z > 0 else 2)
        for li in p.loop_indices:
            v = me.vertices[me.loops[li].vertex_index].co
            up = abs(v.x) / ln - fin0 if is_fin else v.z / ln - side0
            layer.data[li].uv = ((v.y / ln - Y0) / SPAN, offsets[strip] + up / SPAN)
            ca.data[li].color = (1, 1, 1, 1)


def material(name, img):
    mat = bpy.data.materials.new(name + "_tex")
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Roughness"].default_value = 0.6
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    col = nt.nodes.new("ShaderNodeVertexColor")
    col.layer_name = "Col"
    mul = nt.nodes.new("ShaderNodeVectorMath")
    mul.operation = "MULTIPLY"
    nt.links.new(tex.outputs[0], mul.inputs[0])
    nt.links.new(col.outputs[0], mul.inputs[1])
    nt.links.new(mul.outputs[0], bsdf.inputs["Base Color"])
    return mat
