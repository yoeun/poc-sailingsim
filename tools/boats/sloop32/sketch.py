import bpy, bmesh, math
from mathutils import Vector

SK = "Sketch_Sloop32"
if SK in bpy.data.collections:
    c = bpy.data.collections[SK]
    for o in list(c.objects):
        bpy.data.objects.remove(o, do_unlink=True)
    bpy.data.collections.remove(c)
coll = bpy.data.collections.new(SK)
bpy.context.scene.collection.children.link(coll)
for nm in ("Sample_A", "Sample_B", "Sample_C", "Sample_D_Clay"):
    if nm in bpy.context.view_layer.layer_collection.children:
        bpy.context.view_layer.layer_collection.children[nm].hide_viewport = True
        bpy.data.collections[nm].hide_render = True

X0 = 0.0
L = 9.4
B = 3.2


def hb(u):
    if u < 0.55:
        t = (0.55 - u) / 0.55
        return B / 2 * max(0.0, 1 - t ** 2.0) ** 0.72
    t = (u - 0.55) / 0.45
    return B / 2 * (1 - 0.18 * t ** 2)


def sheer(u):
    return 1.02 + 0.26 * (1 - u) ** 2.4 + 0.05 * u ** 2


def bottom(u):
    return -0.42 * math.sin(math.pi * min(1.0, u ** 0.8)) ** 0.75 + 0.12 * u ** 3


def Y(u):
    return L / 2 - u * L


# ---------- clay materials ----------
def clay(name, color, bump=0.06, rough=1.0):
    m = bpy.data.materials.get("SK_" + name) or bpy.data.materials.new("SK_" + name)
    m.use_nodes = True
    nt = m.node_tree
    for n in list(nt.nodes):
        if n.type not in ("BSDF_PRINCIPLED", "OUTPUT_MATERIAL"):
            nt.nodes.remove(n)
    b = nt.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*color, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = 0.0
    b.inputs["Specular IOR Level"].default_value = 0.2
    b.inputs["Coat Weight"].default_value = 0.0
    if bump:
        noise = nt.nodes.new("ShaderNodeTexNoise")
        noise.inputs["Scale"].default_value = 14
        noise.inputs["Detail"].default_value = 3
        bp = nt.nodes.new("ShaderNodeBump")
        bp.inputs["Strength"].default_value = bump
        nt.links.new(noise.outputs["Fac"], bp.inputs["Height"])
        nt.links.new(bp.outputs["Normal"], b.inputs["Normal"])
    return m


WHITE = clay("hull_white", (0.92, 0.89, 0.83))
STRIPE = clay("stripe_blue", (0.12, 0.22, 0.42))
BOTTOMC = clay("antifoul", (0.08, 0.18, 0.5))
TEAK = clay("teak", (0.5, 0.27, 0.13))
TEAK2 = clay("teak_alt", (0.45, 0.24, 0.11))
SEAM = clay("seam", (0.12, 0.08, 0.06), 0)
GLASS = clay("glass", (0.1, 0.14, 0.18), 0, 0.6)
METAL = clay("metal", (0.72, 0.72, 0.7))
DARK = clay("dark", (0.07, 0.06, 0.06), 0)
LEAD = clay("keel", (0.08, 0.18, 0.5))
WINCH = clay("winch", (0.22, 0.22, 0.24))


def finish(o, smooth=True, bevel=0.0, seg=4, angle=40):
    me = o.data
    for p in me.polygons:
        p.use_smooth = smooth
    if smooth:
        me.set_sharp_from_angle(angle=math.radians(angle))
    if bevel:
        md = o.modifiers.new("Bevel", "BEVEL")
        md.width = bevel
        md.segments = seg
        md.limit_method = "ANGLE"
        md.angle_limit = math.radians(30)
        md.harden_normals = True
    return o


def put(name, me, material, loc=(0, 0, 0), rot=(0, 0, 0)):
    o = bpy.data.objects.new(name, me)
    o.location = loc
    o.rotation_euler = rot
    if material:
        o.data.materials.append(material)
    coll.objects.link(o)
    return o


def box(name, size, loc, material, bevel=0.03, rot=(0, 0, 0), seg=4):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    return finish(put(name, me, material, loc, rot), True, min(bevel, min(size) * 0.45), seg)


def cyl(name, r, h, loc, material, rot=(0, 0, 0), r2=None, bevel=0.0, segs=32):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=segs, radius1=r, radius2=r if r2 is None else r2, depth=h)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    return finish(put(name, me, material, loc, rot), True, bevel, 3, 50)


def tube(name, pts, r, material, cyclic=False, kind="POLY"):
    cd = bpy.data.curves.new(name, "CURVE")
    cd.dimensions = "3D"
    cd.bevel_depth = r
    cd.bevel_resolution = 4
    cd.use_fill_caps = True
    sp = cd.splines.new(kind)
    sp.points.add(len(pts) - 1)
    for i, p in enumerate(pts):
        sp.points[i].co = (*p, 1)
    sp.use_cyclic_u = cyclic
    if kind == "NURBS":
        sp.use_endpoint_u = True
        sp.order_u = min(4, len(pts))
    o = bpy.data.objects.new(name, cd)
    o.data.materials.append(material)
    coll.objects.link(o)
    return o





def cabin_material():
    """White clay cabin with long rounded dark windows on both sides (shader mask)."""
    m = bpy.data.materials.get("SK_cabin_tex") or bpy.data.materials.new("SK_cabin_tex")
    m.use_nodes = True
    nt = m.node_tree
    for nd in list(nt.nodes):
        if nd.type not in ("BSDF_PRINCIPLED", "OUTPUT_MATERIAL"):
            nt.nodes.remove(nd)
    bs = nt.nodes["Principled BSDF"]
    bs.inputs["Roughness"].default_value = 1.0
    bs.inputs["Specular IOR Level"].default_value = 0.2

    def M(op, a, b=None):
        nd = nt.nodes.new("ShaderNodeMath")
        nd.operation = op
        for i_, v in enumerate((a, b)):
            if v is None:
                continue
            if isinstance(v, (int, float)):
                nd.inputs[i_].default_value = v
            else:
                nt.links.new(v, nd.inputs[i_])
        return nd.outputs[0]

    geo = nt.nodes.new("ShaderNodeNewGeometry")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(geo.outputs["Position"], sep.inputs["Vector"])
    nsep = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(geo.outputs["Normal"], nsep.inputs["Vector"])
    side = M("GREATER_THAN", M("ABSOLUTE", nsep.outputs["X"]), 0.45)
    at = nt.nodes.new("ShaderNodeAttribute")
    at.attribute_name = "zrel"
    py, pz = sep.outputs["Y"], at.outputs["Fac"]
    mask = None
    frame = None
    for (u0, u1) in ((0.315, 0.365), (0.395, 0.46), (0.485, 0.55), (0.575, 0.61)):
        yc = L / 2 - (u0 + u1) / 2 * L
        ha = (u1 - u0) * L / 2
        hb_, r = 0.065, 0.045
        dx = M("MAXIMUM", M("SUBTRACT", M("ABSOLUTE", M("SUBTRACT", py, yc)), ha - r), 0.0)
        dz = M("MAXIMUM", M("SUBTRACT", M("ABSOLUTE", M("SUBTRACT", pz, 0.23)), hb_ - r), 0.0)
        d = M("SUBTRACT", M("SQRT", M("ADD", M("MULTIPLY", dx, dx), M("MULTIPLY", dz, dz))), r)
        win = M("LESS_THAN", d, 0.0)
        frm = M("LESS_THAN", d, 0.022)
        mask = win if mask is None else M("MAXIMUM", mask, win)
        frame = frm if frame is None else M("MAXIMUM", frame, frm)
    mask = M("MULTIPLY", mask, side)
    frame = M("MULTIPLY", frame, side)
    # teak on the flat top, white where the top rolls over into the sides
    top = M("GREATER_THAN", nsep.outputs["Z"], 0.985)
    q = M("DIVIDE", sep.outputs["X"], 0.12)
    seam = M("LESS_THAN", M("FRACT", q), 0.1)
    tk = nt.nodes.new("ShaderNodeMix"); tk.data_type = "RGBA"
    nt.links.new(seam, tk.inputs["Factor"])
    tk.inputs["A"].default_value = (0.5, 0.28, 0.13, 1)
    tk.inputs["B"].default_value = (0.1, 0.07, 0.05, 1)
    base = nt.nodes.new("ShaderNodeMix"); base.data_type = "RGBA"
    nt.links.new(top, base.inputs["Factor"])
    base.inputs["A"].default_value = (0.92, 0.89, 0.83, 1)
    nt.links.new(tk.outputs["Result"], base.inputs["B"])
    fr = nt.nodes.new("ShaderNodeMix"); fr.data_type = "RGBA"
    nt.links.new(frame, fr.inputs["Factor"])
    nt.links.new(base.outputs["Result"], fr.inputs["A"])
    fr.inputs["B"].default_value = (0.75, 0.76, 0.77, 1)
    mix = nt.nodes.new("ShaderNodeMix"); mix.data_type = "RGBA"
    nt.links.new(mask, mix.inputs["Factor"])
    nt.links.new(fr.outputs["Result"], mix.inputs["A"])
    mix.inputs["B"].default_value = (0.1, 0.15, 0.2, 1)
    nt.links.new(mix.outputs["Result"], bs.inputs["Base Color"])
    bp = nt.nodes.new("ShaderNodeBump")
    bp.inputs["Strength"].default_value = 0.8
    bp.inputs["Distance"].default_value = 0.02
    bp.invert = True
    nt.links.new(mask, bp.inputs["Height"])
    nt.links.new(bp.outputs["Normal"], bs.inputs["Normal"])
    return m


def deck_material():
    """Planked teak deck as a texture: long seams every PW, staggered butt joints,
    a covering board along the edge (from the 'edge' attribute). Colour + bump only."""
    m = bpy.data.materials.get("SK_deck_tex") or bpy.data.materials.new("SK_deck_tex")
    m.use_nodes = True
    nt = m.node_tree
    for nd in list(nt.nodes):
        if nd.type not in ("BSDF_PRINCIPLED", "OUTPUT_MATERIAL"):
            nt.nodes.remove(nd)
    bs = nt.nodes["Principled BSDF"]
    bs.inputs["Roughness"].default_value = 1.0
    bs.inputs["Specular IOR Level"].default_value = 0.2

    def M(op, a, b=None, clamp=False):
        nd = nt.nodes.new("ShaderNodeMath")
        nd.operation = op
        nd.use_clamp = clamp
        for i_, v in enumerate((a, b)):
            if v is None:
                continue
            if isinstance(v, (int, float)):
                nd.inputs[i_].default_value = v
            else:
                nt.links.new(v, nd.inputs[i_])
        return nd.outputs[0]

    geo = nt.nodes.new("ShaderNodeNewGeometry")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(geo.outputs["Position"], sep.inputs["Vector"])
    px, py = sep.outputs["X"], sep.outputs["Y"]
    q = M("DIVIDE", px, 0.14)
    idx = M("FLOOR", q)
    fx = M("FRACT", q)
    seam_l = M("LESS_THAN", fx, 0.1)
    off = M("MULTIPLY", M("FRACT", M("MULTIPLY", idx, 0.618)), 3.0)
    fy = M("FRACT", M("DIVIDE", M("ADD", py, off), 3.0))
    seam_b = M("LESS_THAN", fy, 0.005)
    attr = nt.nodes.new("ShaderNodeAttribute")
    attr.attribute_name = "edge"
    edge = attr.outputs["Fac"]
    cover = M("LESS_THAN", edge, 0.155)
    cseam = M("MULTIPLY", M("GREATER_THAN", edge, 0.155), M("LESS_THAN", edge, 0.17))
    seam = M("MAXIMUM", M("MULTIPLY", M("MAXIMUM", seam_l, seam_b), M("SUBTRACT", 1.0, cover)), cseam)
    # plank tone variation
    wn = nt.nodes.new("ShaderNodeTexWhiteNoise")
    wn.noise_dimensions = "1D"
    nt.links.new(idx, wn.inputs["W"])
    tone = nt.nodes.new("ShaderNodeMix"); tone.data_type = "RGBA"
    nt.links.new(wn.outputs["Value"], tone.inputs["Factor"])
    tone.inputs["A"].default_value = (0.52, 0.29, 0.14, 1)
    tone.inputs["B"].default_value = (0.44, 0.24, 0.11, 1)
    cov = nt.nodes.new("ShaderNodeMix"); cov.data_type = "RGBA"
    nt.links.new(cover, cov.inputs["Factor"])
    nt.links.new(tone.outputs["Result"], cov.inputs["A"])
    cov.inputs["B"].default_value = (0.4, 0.21, 0.1, 1)
    sm = nt.nodes.new("ShaderNodeMix"); sm.data_type = "RGBA"
    nt.links.new(seam, sm.inputs["Factor"])
    nt.links.new(cov.outputs["Result"], sm.inputs["A"])
    sm.inputs["B"].default_value = (0.1, 0.07, 0.05, 1)
    nt.links.new(sm.outputs["Result"], bs.inputs["Base Color"])
    bp = nt.nodes.new("ShaderNodeBump")
    bp.inputs["Strength"].default_value = 0.6
    bp.inputs["Distance"].default_value = 0.01
    nt.links.new(M("SUBTRACT", 1.0, seam), bp.inputs["Height"])
    nt.links.new(bp.outputs["Normal"], bs.inputs["Normal"])
    return m

def camber(x, u):
    h = hb(u)
    s = min(1.0, abs(x) / max(h, 0.01))
    return sheer(u) + 0.06 * (1 - s * s) * h / (B / 2)


# ---------- hull (colour bands from a per-vertex attribute, clean lines) ----------
def sheer(u):
    return 0.94 + 0.3 * (1 - u) ** 2.2 + 0.06 * u ** 2

NS, MS = 72, 20
st = [i / (NS - 1) for i in range(NS)]
verts, rows, dsh = [], [], []
for u in st:
    h, zs, zb = hb(u), sheer(u), bottom(u)
    half = []
    for j in range(MS + 1):
        t = (j / MS) * (math.pi / 2)
        x = h * math.cos(t) ** 0.5
        z = zs - (zs - zb) * math.sin(t) ** 1.7
        dy = -(zs - z) * 0.5 * (1 - u) ** 6 + - (zs - z) * 0.3 * u ** 10
        half.append((x, Y(u) + dy, z, zs - z))
    full = [(-p[0], p[1], p[2], p[3]) for p in half] + list(reversed(half[:-1]))
    idx = []
    for p in full:
        idx.append(len(verts))
        verts.append((X0 + p[0], p[1], p[2]))
        dsh.append(p[3])
    rows.append(idx)
faces = []
n = len(rows[0])
for i in range(NS - 1):
    for j in range(n - 1):
        faces.append((rows[i][j], rows[i + 1][j], rows[i + 1][j + 1], rows[i][j + 1]))
# transom: close it up to the cambered deck line, not a straight line between the
# deck edges (that left a gap under the crowned aft deck)
me = bpy.data.meshes.new("SK_Hull")
me.from_pydata(verts, [], faces)
# transom with a recess cut down from the deck (after the real boat): the transom face
# is one U-notched outline; the recess has side walls, a rounded bottom and a back
# wall, open at the top where the aft deck is cut away
RW, RZ0, RD, RR = 1.6, 0.3, 0.2, 0.14
def y_tr(z):
    return Y(1.0) - 0.3 * (sheer(1.0) - z)
_h1 = hb(1.0)
bm_ = bmesh.new()
bm_.from_mesh(me)
bm_.verts.ensure_lookup_table()
_rowv = [bm_.verts[i] for i in rows[-1]]
def edge(a_, b_):
    return bm_.edges.get((a_, b_)) or bm_.edges.new((a_, b_))
# the U of the recess, from the starboard top corner down, across, up to port
u_pts = []
zt_r = camber(RW / 2, 1.0)
for k_ in range(6):
    u_pts.append((RW / 2, zt_r - (zt_r - (RZ0 + RR)) * k_ / 6))
for k_ in range(7):
    a_ = math.radians(0 - 90 * k_ / 6)
    u_pts.append((RW / 2 - RR + RR * math.cos(a_), RZ0 + RR + RR * math.sin(a_)))
for k_ in range(1, 6):
    u_pts.append((RW / 2 - RR - (RW - 2 * RR) * k_ / 6, RZ0))
for k_ in range(7):
    a_ = math.radians(270 - 90 * k_ / 6)
    u_pts.append((-RW / 2 + RR + RR * math.cos(a_), RZ0 + RR + RR * math.sin(a_)))
for k_ in range(1, 7):
    u_pts.append((-RW / 2, (RZ0 + RR) + (zt_r - (RZ0 + RR)) * k_ / 6))
U1 = [bm_.verts.new((X0 + x_, y_tr(z_), z_)) for x_, z_ in u_pts]
U2 = [bm_.verts.new((X0 + x_, y_tr(z_) + RD, z_)) for x_, z_ in u_pts]
top_r = [bm_.verts.new((X0 + x_, Y(1.0), camber(x_, 1.0))) for x_ in
         [_h1 - (_h1 - RW / 2) * k_ / 5 for k_ in range(1, 5)]]
top_l = [bm_.verts.new((X0 - x_, Y(1.0), camber(x_, 1.0))) for x_ in
         [RW / 2 + (_h1 - RW / 2) * k_ / 5 for k_ in range(1, 5)]]
loop = _rowv + top_r + U1 + top_l
le = [edge(loop[i], loop[(i + 1) % len(loop)]) for i in range(len(loop))]
res = bmesh.ops.triangle_fill(bm_, use_beauty=True, use_dissolve=False, edges=le)
fill = [f for f in res["geom"] if isinstance(f, bmesh.types.BMFace)]
for f in fill:
    f.normal_update()
    if f.normal.y > 0:
        f.normal_flip()
rec = []
for i in range(len(U1) - 1):
    f = bm_.faces.new((U1[i], U1[i + 1], U2[i + 1], U2[i]))
    f.normal_update()
    c_ = f.calc_center_median()
    if f.normal.x * (c_.x - X0) + f.normal.z * (c_.z - 0.6) > 0:
        f.normal_flip()
    rec.append(f)
back = bm_.faces.new(U2)
back.normal_update()
if back.normal.y > 0:
    back.normal_flip()
rec.append(back)
for f in rec:
    f.material_index = 1
YBACK = y_tr(zt_r) + RD   # where the aft deck is cut back to
bm_.to_mesh(me)
bm_.free()
at = me.attributes.new("dsheer", "FLOAT", "POINT")
for k, d in enumerate(dsh):
    at.data[k].value = d
for k in range(len(dsh), len(me.vertices)):
    at.data[k].value = 1.0  # recess: outside every band
hullmat = bpy.data.materials.get("SK_hull_bands") or bpy.data.materials.new("SK_hull_bands")
hullmat.use_nodes = True
nt = hullmat.node_tree
for nd in list(nt.nodes):
    if nd.type not in ("BSDF_PRINCIPLED", "OUTPUT_MATERIAL"):
        nt.nodes.remove(nd)
bs = nt.nodes["Principled BSDF"]
bs.inputs["Roughness"].default_value = 1.0
bs.inputs["Specular IOR Level"].default_value = 0.2
geo = nt.nodes.new("ShaderNodeNewGeometry")
sep = nt.nodes.new("ShaderNodeSeparateXYZ")
nt.links.new(geo.outputs["Position"], sep.inputs["Vector"])
rz = nt.nodes.new("ShaderNodeValToRGB")
rz.color_ramp.interpolation = "CONSTANT"
e = rz.color_ramp.elements
e[0].position = 0.0; e[0].color = (0.08, 0.18, 0.5, 1)     # blue antifouling
e[1].position = 0.52; e[1].color = (0.92, 0.89, 0.83, 1)   # white gap
e3 = e.new(0.535); e3.color = (0.06, 0.12, 0.36, 1)        # navy boot stripe
e4 = e.new(0.575); e4.color = (0.92, 0.89, 0.83, 1)        # topsides
mapz = nt.nodes.new("ShaderNodeMapRange")
mapz.inputs["From Min"].default_value = -0.5
mapz.inputs["From Max"].default_value = 0.5
nt.links.new(sep.outputs["Z"], mapz.inputs["Value"])
nt.links.new(mapz.outputs["Result"], rz.inputs["Fac"])
attr = nt.nodes.new("ShaderNodeAttribute")
attr.attribute_name = "dsheer"
rs = nt.nodes.new("ShaderNodeMapRange")
rs.inputs["From Min"].default_value = 0.0
rs.inputs["From Max"].default_value = 0.4
nt.links.new(attr.outputs["Fac"], rs.inputs["Value"])
band = nt.nodes.new("ShaderNodeValToRGB")
band.color_ramp.interpolation = "CONSTANT"
b = band.color_ramp.elements
b[0].position = 0.0; b[0].color = (0, 0, 0, 1)
b[0].color = (1, 1, 1, 1)                                  # wide band 0..0.15 below sheer
b[1].position = 0.4; b[1].color = (0, 0, 0, 1)
b3 = b.new(0.46); b3.color = (1, 1, 1, 1)                  # thin line 0.185..0.2
b4 = b.new(0.5); b4.color = (0, 0, 0, 1)
mix = nt.nodes.new("ShaderNodeMix"); mix.data_type = "RGBA"
_ns = nt.nodes.new("ShaderNodeSeparateXYZ")
nt.links.new(geo.outputs["Normal"], _ns.inputs["Vector"])
_side = nt.nodes.new("ShaderNodeMath"); _side.operation = "LESS_THAN"
_ab = nt.nodes.new("ShaderNodeMath"); _ab.operation = "ABSOLUTE"
nt.links.new(_ns.outputs["Y"], _ab.inputs[0])
nt.links.new(_ab.outputs[0], _side.inputs[0]); _side.inputs[1].default_value = 0.95
_bm = nt.nodes.new("ShaderNodeMath"); _bm.operation = "MULTIPLY"
_bw = nt.nodes.new("ShaderNodeRGBToBW")
nt.links.new(band.outputs["Color"], _bw.inputs[0])
nt.links.new(_bw.outputs[0], _bm.inputs[0]); nt.links.new(_side.outputs[0], _bm.inputs[1])
nt.links.new(_bm.outputs[0], mix.inputs["Factor"])
nt.links.new(rs.outputs["Result"], band.inputs["Fac"])
nt.links.new(rz.outputs["Color"], mix.inputs["A"])
mix.inputs["B"].default_value = (0.06, 0.12, 0.36, 1)
_rc = nt.nodes.new("ShaderNodeMath"); _rc.operation = "GREATER_THAN"
nt.links.new(attr.outputs["Fac"], _rc.inputs[0]); _rc.inputs[1].default_value = 0.9
_rm = nt.nodes.new("ShaderNodeMix"); _rm.data_type = "RGBA"
nt.links.new(_rc.outputs[0], _rm.inputs["Factor"])
nt.links.new(mix.outputs["Result"], _rm.inputs["A"])
_rm.inputs["B"].default_value = (0.92, 0.89, 0.83, 1)   # recess: a touch darker, reads as a step in
nt.links.new(_rm.outputs["Result"], bs.inputs["Base Color"])
hull = put("SK_Hull", me, hullmat)
me.materials.append(clay("recess", (0.86, 0.84, 0.8)))
finish(hull, True, 0, 4, 70)

# ---------- deck: one warm teak surface with pressed seams ----------
CP0, CP1 = 0.64, 0.955    # cockpit (u): longer aft, room to stand behind the wheel
CB0, CB1 = 0.17, CP0      # coachroof (u)
WL = 0.95                 # cockpit well half width





CW, SIDEDECK, CLR, CSL = 9.9, 0.44, 0.45, 0.95   # max half width, side deck, taper length, slope length (m)


def cabin_half(u):
    """Plan half width: the sides follow the hull at an even side-deck width, so the cabin
    narrows forward to a soft point (after Yoeun's photos)."""
    if not (CB0 <= u <= CB1):
        return 0.0
    # taper from the aft end: the side deck widens gradually toward the bow
    f_ = (CB1 - u) / (CB1 - CB0)
    w = min(CW, hb(u) - (SIDEDECK + 0.32 * f_ ** 1.4))
    d = (u - CB0) * L
    if d < CLR:  # taper forward to a rounded point
        t_ = d / CLR  # only the very front rounds off; elsewhere the sides follow the deck edge
        w *= math.sqrt(max(0.0, 1 - (1 - t_) ** 2)) ** 0.5
    return max(0.03, w)


def cabin_height(u):
    """The cabin top slopes down to the deck at the front."""
    d = max(0.0, (u - CB0) * L)
    t_ = min(1.0, d / CSL)
    return 0.08 + 0.34 * math.sin(t_ * math.pi / 2)  # rolls down to the deck at the front


def in_cockpit(x, u):
    return CP0 < u < CP1 and abs(x) < WL


deck_v, deck_f, drow = [], [], []
NJ = 24
for u in st:
    h = hb(u)
    row = []
    for j in range(-NJ, NJ + 1):
        x = j / NJ * h
        row.append(len(deck_v))
        deck_v.append((X0 + x, Y(u), camber(x, u)))
    drow.append(row)
for i in range(NS - 1):
    um = (st[i] + st[i + 1]) / 2
    for j in range(2 * NJ):
        xm = ((j + 0.5) / NJ - 1) * hb(um)
        if in_cockpit(xm, um):
            continue
        deck_f.append((drow[i][j], drow[i][j + 1], drow[i + 1][j + 1], drow[i + 1][j]))
for k_, v_ in enumerate(deck_v):
    if abs(v_[0] - X0) < RW / 2 + 0.01 and v_[1] < YBACK:
        deck_v[k_] = (v_[0], YBACK, camber(v_[0] - X0, (L / 2 - YBACK) / L))
dm = bpy.data.meshes.new("SK_Deck")
dm.from_pydata(deck_v, [], deck_f)
ea = dm.attributes.new("edge", "FLOAT", "POINT")
for k_, v_ in enumerate(deck_v):
    u_ = (L / 2 - v_[1]) / L
    ea.data[k_].value = hb(u_) - abs(v_[0] - X0)
finish(put("SK_Deck", dm, deck_material()), True, 0, 4, 50)

PW = 0.14
MARGIN = 0.17
fine = [i / 600 for i in range(601)]
px = 0.0
xs = [0.0]
k = 1
while k * PW < B / 2:
    xs += [k * PW, -k * PW]
    k += 1
for sx_ in xs:
    sx_ += PW / 2 if sx_ >= 0 else -PW / 2
    seg = []
    for u in fine + [2.0]:
        ok = u <= 1.0 and hb(u) - MARGIN > abs(sx_)
        if ok and CP0 - 0.01 < u < CP1 + 0.01 and abs(sx_) < WL + 0.02:
            ok = False
        if ok and cabin_half(u) and abs(sx_) < cabin_half(u) + 0.03:
            ok = False
        if ok:
            seg.append(u)
        elif seg:
            if len(seg) > 2:
                u0, u1 = seg[0], seg[-1]
                ym = (Y(u0) + Y(u1)) / 2
                pass
            seg = []
# covering board edge seam + chunky toe rail (rounded rectangle lofted along the sheer)
for sx in (-1, 1):
    pass


def loft_along(name, pts_fn, prof, material):
    vv, ff, rr = [], [], []
    for u in st[1:]:
        cx, cy, cz = pts_fn(u)
        r = []
        for (px_, pz_) in prof:
            r.append(len(vv))
            vv.append((cx + px_, cy, cz + pz_))
        rr.append(r)
    m_ = len(prof)
    for i in range(len(rr) - 1):
        for j in range(m_):
            ff.append((rr[i][j], rr[i][(j + 1) % m_], rr[i + 1][(j + 1) % m_], rr[i + 1][j]))
    ff.append(tuple(reversed(rr[0])))
    ff.append(tuple(rr[-1]))
    mm = bpy.data.meshes.new(name)
    mm.from_pydata(vv, [], ff)
    return finish(put(name, mm, material), True, 0, 4, 60)


def rrect(w, h, r, n=4):
    pts = []
    for cx, cz, a0 in ((w / 2 - r, h - r, 0), (-w / 2 + r, h - r, 90), (-w / 2 + r, r, 180), (w / 2 - r, r, 270)):
        for k_ in range(n + 1):
            a = math.radians(a0 + 90 * k_ / n)
            pts.append((cx + r * math.cos(a), cz + r * math.sin(a)))
    return pts


for sx in (-1, 1):
    loft_along("SK_ToeRail", lambda u, sx=sx: (X0 + sx * (hb(u) - 0.05), Y(u), sheer(u) - 0.005), rrect(0.07, 0.09, 0.025), TEAK2)

# ---------- coachroof: low, crisp-but-soft, angled sides ----------
NC = 60
cv, cf, cr = [], [], []
for i in range(NC + 1):
    s = i / NC
    u = CB0 + (CB1 - CB0) * s
    w = cabin_half(u)
    rise = 1.0
    z0 = camber(w, u) - 0.02
    ht = cabin_height(u)
    # near-vertical sides (5 cm lean-in), a soft rounded top edge, a gently cambered top
    r_ = min(0.09, w * 0.45, ht * 0.45)
    lean = min(0.05, w * 0.2)
    prof = []
    SIDE = 8
    for f in range(SIDE + 1):
        prof.append((-w + lean * f / SIDE, (ht - r_) * f / SIDE))
    cxL = -w + lean + r_
    for k in range(1, 6):
        a_ = math.radians(180 - 90 * k / 6)
        prof.append((cxL + r_ * math.cos(a_), ht - r_ + r_ * math.sin(a_)))
    tw = w - lean - r_
    K = 10
    for j in range(K + 1):
        xx = -tw + 2 * tw * j / K
        prof.append((xx, ht + 0.05 * (1 - (xx / max(tw, 0.01)) ** 2) * min(1.0, w / CW)))
    for k in range(1, 6):
        a_ = math.radians(90 - 90 * k / 6)
        prof.append((-cxL + r_ * math.cos(a_), ht - r_ + r_ * math.sin(a_)))
    for f in range(SIDE, -1, -1):
        prof.append((w - lean * f / SIDE, (ht - r_) * f / SIDE))
    row = []
    for (xx, zz) in prof:
        row.append(len(cv))
        cv.append((X0 + xx, Y(u), z0 + zz))
    cr.append(row)
for i in range(NC):
    for j in range(len(cr[0]) - 1):
        cf.append((cr[i][j], cr[i][j + 1], cr[i + 1][j + 1], cr[i + 1][j]))
cf.append(tuple(cr[0]))
cf.append(tuple(reversed(cr[-1])))
cm = bpy.data.meshes.new("SK_Coachroof")
cm.from_pydata(cv, [], cf)
cabin = finish(put("SK_Coachroof", cm, WHITE), True, 0, 4, 60)
# windows are drawn in the cabin's material (rounded rectangles from per-vertex
# coordinates), so they follow the cabin's curve exactly and cost no geometry
za = cm.attributes.new("zrel", "FLOAT", "POINT")
for k_, v_ in enumerate(cm.vertices):
    u_ = (L / 2 - v_.co.y) / L
    w_ = cabin_half(min(max(u_, CB0), CB1))
    za.data[k_].value = v_.co.z - (camber(w_, u_) - 0.02)
cm.materials.clear()
cm.materials.append(cabin_material())

# long dark side windows on the sloped cabin sides, teak handrails on top
for sx in (-1, 1):
    for (u, ln) in ((0.41, 1.45), (0.565, 0.75)):
        w = cabin_half(u)
        ht = 0.48
        zc = camber(w, u) - 0.02 + 0.22
        xw = w - 0.03
        pass

# no windscreen or dodger (Yoeun, 2026-12-17)
ya = Y(CB1)
zt = sheer(CB1) + 0.5

# ---------- companionway + cockpit, after Yoeun's cockpit photos ----------
def teak_panel(name, sx_, sy_, plank=0.075, margin=0.07):
    """Teak panel texture: planks fore and aft with black seams, a margin board all round.
    Uses the panel's own object coordinates (panel is a box centred on its origin)."""
    m = bpy.data.materials.new("SK_teakpanel_" + name)
    m.use_nodes = True
    nt = m.node_tree
    bs = nt.nodes["Principled BSDF"]
    bs.inputs["Roughness"].default_value = 1.0
    bs.inputs["Specular IOR Level"].default_value = 0.2

    def M(op, a_, b_=None):
        nd = nt.nodes.new("ShaderNodeMath"); nd.operation = op
        for i_, v in enumerate((a_, b_)):
            if v is None:
                continue
            if isinstance(v, (int, float)):
                nd.inputs[i_].default_value = v
            else:
                nt.links.new(v, nd.inputs[i_])
        return nd.outputs[0]
    tc = nt.nodes.new("ShaderNodeTexCoord")
    sp = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(tc.outputs["Object"], sp.inputs["Vector"])
    ax, ay = M("ABSOLUTE", sp.outputs["X"]), M("ABSOLUTE", sp.outputs["Y"])
    inner = M("MULTIPLY", M("LESS_THAN", ax, sx_ / 2 - margin), M("LESS_THAN", ay, sy_ / 2 - margin))
    edge = M("MULTIPLY", M("LESS_THAN", ax, sx_ / 2 - margin + 0.009), M("LESS_THAN", ay, sy_ / 2 - margin + 0.009))
    ring = M("SUBTRACT", edge, inner)  # seam round the margin board
    seam_l = M("MULTIPLY", M("LESS_THAN", M("FRACT", M("DIVIDE", M("ADD", sp.outputs["X"], 5.0), plank)), 0.11), inner)
    seam = M("MAXIMUM", ring, seam_l)
    wn = nt.nodes.new("ShaderNodeTexWhiteNoise"); wn.noise_dimensions = "1D"
    nt.links.new(M("FLOOR", M("DIVIDE", M("ADD", sp.outputs["X"], 5.0), plank)), wn.inputs["W"])
    tone = nt.nodes.new("ShaderNodeMix"); tone.data_type = "RGBA"
    nt.links.new(wn.outputs["Value"], tone.inputs["Factor"])
    tone.inputs["A"].default_value = (0.55, 0.36, 0.2, 1)
    tone.inputs["B"].default_value = (0.47, 0.3, 0.16, 1)
    sm = nt.nodes.new("ShaderNodeMix"); sm.data_type = "RGBA"
    nt.links.new(seam, sm.inputs["Factor"])
    nt.links.new(tone.outputs["Result"], sm.inputs["A"])
    sm.inputs["B"].default_value = (0.06, 0.05, 0.04, 1)
    nt.links.new(sm.outputs["Result"], bs.inputs["Base Color"])
    bp = nt.nodes.new("ShaderNodeBump"); bp.inputs["Strength"].default_value = 0.5
    bp.inputs["Distance"].default_value = 0.006
    nt.links.new(M("SUBTRACT", 1.0, seam), bp.inputs["Height"])
    nt.links.new(bp.outputs["Normal"], bs.inputs["Normal"])
    return m


def panel(name, size, loc, bevel=0.012):
    return box(name, size, loc, teak_panel(name, size[0], size[1]), bevel, seg=2)


GREYLEATHER = clay("wheel_leather", (0.62, 0.64, 0.63))
REDCARD = clay("compass_card", (0.72, 0.12, 0.1), 0)

y0, y1 = Y(CP0), Y(CP1)
zd = sheer(0.78)
cl = y0 - y1
SOLE = zd - 0.48
ymid = (y0 + y1) / 2
box("SK_WellBase", (WL * 2, cl, 0.06), (X0, ymid, SOLE - 0.04), WHITE, 0.0)
# teak sole: one panel between the benches
AFT_BENCH = 0.45                  # U-shaped seating: side benches run aft and wrap across the back
PY_WHEEL = y1 + AFT_BENCH + 0.6   # room to stand (or sit on the aft bench) behind the wheel
YB_END = y1 + AFT_BENCH
panel("SK_Sole", (2 * (WL - 0.5) - 0.04, y0 - YB_END - 0.04, 0.03), (X0, (y0 + YB_END) / 2, SOLE))
box("SK_AftBench", (2 * WL - 0.02, AFT_BENCH, 0.42), (X0, y1 + AFT_BENCH / 2, zd - 0.27), WHITE, 0.06)
panel("SK_AftSeat", (2 * WL - 0.14, AFT_BENCH - 0.1, 0.03), (X0, y1 + AFT_BENCH / 2, zd - 0.05))
for sx in (-1, 1):
    # white moulded bench with a teak seat panel inset on top
    bl_ = y0 - YB_END
    box("SK_BenchBody", (0.5, y0 - y1 - 0.02, 0.42), (X0 + sx * (WL - 0.25), ymid, zd - 0.27), WHITE, 0.06)
    panel("SK_Seat", (0.42, bl_ - 0.1, 0.03), (X0 + sx * (WL - 0.25), (y0 + YB_END) / 2, zd - 0.05))
    # coaming with teak cap
    box("SK_Coaming", (0.1, cl + 0.5, 0.32), (X0 + sx * (WL + 0.05), ymid + 0.25, zd + 0.15), WHITE, 0.045)
    box("SK_CoamingCap", (0.14, cl + 0.5, 0.04), (X0 + sx * (WL + 0.05), ymid + 0.25, zd + 0.33), TEAK, 0.018)
box("SK_WellFwd", (WL * 2, 0.06, 0.55), (X0, y0, zd - 0.22), WHITE, 0.03)
box("SK_WellAft", (WL * 2, 0.06, 0.5), (X0, y1, zd - 0.25), WHITE, 0.02)

# companionway: a teak door with louvres in a teak frame, a teak cap over it
ya = Y(CB1)
zt = sheer(CB1) + 0.5
dz0, dz1 = zd - 0.08, sheer(CB1) + 0.47
dh = dz1 - dz0
box("SK_DoorFrame", (0.66, 0.05, dh + 0.06), (X0, ya - 0.045, (dz0 + dz1) / 2), TEAK2, 0.025)
box("SK_Door", (0.54, 0.05, dh - 0.04), (X0, ya - 0.06, (dz0 + dz1) / 2 - 0.01), TEAK, 0.02)
for sx in (-1, 1):
    for k in range(6):
        box("SK_Louvre", (0.2, 0.03, 0.022), (X0 + sx * 0.13, ya - 0.09, dz1 - 0.12 - k * 0.045), TEAK2, 0.008,
            rot=(math.radians(-25), 0, 0))
box("SK_DoorCap", (0.8, 0.12, 0.05), (X0, ya - 0.06, dz1 + 0.04), TEAK2, 0.02)
box("SK_SlideHatch", (0.75, 0.9, 0.08), (X0, ya + 0.5, zt - 0.02), WHITE, 0.035)
# framed portlights in the cockpit's forward wall, either side of the door
for sx in (-1, 1):
    px_ = X0 + sx * 0.66
    pz_ = (zd - 0.05 + sheer(CB1) + 0.45) / 2 + 0.03   # between the seat tops and the cabin top
    box("SK_PortFrame", (0.42, 0.03, 0.22), (px_, y0 - 0.045, pz_), METAL, 0.07)
    box("SK_PortGlass", (0.32, 0.03, 0.13), (px_, y0 - 0.055, pz_), GLASS, 0.045)

# wheel: big stainless wheel with a grey leather rim; white pedestal, stainless
# guard arch over a white compass dome with a red card
py = PY_WHEEL
HUBZ = SOLE + 0.86
cyl("SK_Pedestal", 0.09, 0.78, (X0, py, SOLE + 0.39), WHITE, r2=0.075, bevel=0.02)
cyl("SK_PedFoot", 0.17, 0.06, (X0, py, SOLE + 0.04), WHITE, bevel=0.02)
box("SK_PedHead", (0.34, 0.26, 0.14), (X0, py, SOLE + 0.8), WHITE, 0.05)
cyl("SK_CompassDome", 0.13, 0.12, (X0, py - 0.02, SOLE + 0.93), WHITE, r2=0.1, bevel=0.03)
cyl("SK_CompassCard", 0.095, 0.02, (X0, py - 0.02, SOLE + 1.0), REDCARD, segs=24)
for sx in (-1, 1):
    cyl("SK_CupHolder", 0.05, 0.1, (X0 + sx * 0.21, py - 0.04, SOLE + 0.83), WHITE, bevel=0.012, segs=16)
tube("SK_GuardArch", [(X0 - 0.17, py + 0.06, SOLE + 0.78), (X0 - 0.17, py + 0.02, SOLE + 1.22),
                      (X0 + 0.17, py + 0.02, SOLE + 1.22), (X0 + 0.17, py + 0.06, SOLE + 0.78)], 0.024, METAL, kind="NURBS")
bpy.ops.mesh.primitive_torus_add(major_radius=0.52, minor_radius=0.03, major_segments=64, minor_segments=12,
                                 location=(X0, py - 0.17, HUBZ), rotation=(math.pi / 2, 0, 0))
w = bpy.context.active_object
w.name = "SK_WheelRim"
for c in list(w.users_collection):
    c.objects.unlink(w)
coll.objects.link(w)
w.data.materials.append(GREYLEATHER)
for p in w.data.polygons:
    p.use_smooth = True
for a in range(6):
    cyl("SK_Spoke", 0.014, 1.02, (X0, py - 0.17, HUBZ), METAL, rot=(0, a * math.pi / 3, 0), segs=10)
cyl("SK_Hub", 0.06, 0.12, (X0, py - 0.12, HUBZ), METAL, rot=(math.pi / 2, 0, 0), bevel=0.02)

# ---------- rig stubs (sails ignored) ----------
mx = Y(0.4)
cyl("SK_Mast", 0.1, 12.5, (X0, mx, sheer(0.4) + 0.62 + 6.25), METAL, r2=0.07, segs=24)
boom_z = sheer(0.4) + 0.62 + 1.1
bm_len = 3.6
cyl("SK_Boom", 0.075, bm_len, (X0, mx - bm_len / 2, boom_z), METAL, rot=(math.pi / 2, 0, 0), segs=20)
box("SK_Stemhead", (0.1, 0.3, 0.03), (X0, Y(0.012), camber(0.0, 0.012) + 0.025), METAL, 0.01, seg=2)
tube("SK_Forestay", [(X0, Y(0.004), camber(0.0, 0.004) + 0.12), (X0, mx, sheer(0.4) + 12.2)], 0.008, METAL)
tube("SK_Backstay", [(X0, Y(1.0) + 0.1, sheer(1) + 0.1), (X0, mx, sheer(0.4) + 12.6)], 0.008, METAL)
for sx in (-1, 1):
    tube("SK_Shroud", [(X0 + sx * (hb(0.4) - 0.12), mx, sheer(0.4) + 0.05), (X0 + sx * 0.7, mx, sheer(0.4) + 6.5),
                       (X0, mx, sheer(0.4) + 11.5)], 0.008, METAL)

# ---------- lifelines, stanchions, pulpit, pushpit, cleats ----------
RW_NOTCH = 1.6 / 2
SU = [0.13, 0.3, 0.47, 0.64, 0.8]
for sx in (-1, 1):
    for u in SU:
        sx_ = X0 + sx * (hb(u) - 0.14)
        cyl("SK_Stanchion", 0.022, 0.66, (sx_, Y(u), sheer(u) + 0.35), METAL, segs=12)
        cyl("SK_StanchionBase", 0.05, 0.05, (sx_, Y(u), sheer(u) + 0.05), METAL, bevel=0.015, segs=16)
    for hgt in (0.66, 0.36):
        tube("SK_Lifeline", [(X0 + sx * (hb(u) - 0.14), Y(u), sheer(u) + hgt) for u in [0.07] + SU + [0.9]], 0.011, METAL)
    for u, _cin in ((0.07, 0.25), (0.985, None)):
        _xo = (hb(u) - _cin) if _cin else (RW_NOTCH + 0.16)  # stern cleat inboard of the pushpit corner
        _cx, _cy, _cz = X0 + sx * _xo, Y(u), camber(_xo, u)
        box("SK_CleatBase", (0.05, 0.1, 0.03), (_cx, _cy, _cz + 0.015), METAL, 0.01, seg=2)
        box("SK_CleatHorn", (0.035, 0.24, 0.025), (_cx, _cy, _cz + 0.045), METAL, 0.011, seg=2)
# bow pulpit and stern pushpit: top and middle rails on stanchion legs with base pads
def catmull(ctrl, n=10):
    """Smooth path through every control point (Catmull-Rom), so rails meet their legs."""
    out = []
    P = [ctrl[0]] + ctrl + [ctrl[-1]]
    for i in range(1, len(P) - 2):
        p0, p1, p2, p3 = P[i - 1], P[i], P[i + 1], P[i + 2]
        for k in range(n):
            t = k / n
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t
                              + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3))
    out.append(ctrl[-1])
    return out


def rail_frame(name, pts_uv, legs_at):
    """pts_uv: (x offset from centre, u) along the rail; legs_at: indices that get a leg."""
    for hgt, r_ in ((0.66, 0.022), (0.36, 0.016)):
        ctrl = [Vector((X0 + x_, Y(u_) + dy_, camber(min(abs(x_), hb(u_)), u_) + hgt)) for x_, u_, dy_ in pts_uv]
        tube(name + "Rail", [tuple(p_) for p_ in catmull(ctrl)], r_, METAL)  # passes through every leg top
    for i_ in legs_at:
        x_, u_, dy_ = pts_uv[i_]
        zb_ = camber(min(abs(x_), hb(u_)), u_)
        tube(name + "Leg", [(X0 + x_, Y(u_) + dy_, zb_), (X0 + x_, Y(u_) + dy_, zb_ + 0.66)], 0.019, METAL)
        cyl(name + "Foot", 0.04, 0.03, (X0 + x_, Y(u_) + dy_, zb_ + 0.015), METAL, bevel=0.01, segs=14)


# pulpit: round the bow, legs on both sides and either side of the stem
rail_frame("SK_Pulpit", [(-(hb(0.07) - 0.14), 0.07, 0), (-(hb(0.035) - 0.12), 0.035, 0), (-0.14, 0.008, 0),
                         (0.14, 0.008, 0), (hb(0.035) - 0.12, 0.035, 0), (hb(0.07) - 0.14, 0.07, 0)],
           [0, 2, 3, 5])
# pushpit: one frame each side, round the quarter to beside the transom notch (open for the ladder)
for sg in (-1, 1):
    rail_frame("SK_Pushpit", [(sg * (hb(0.9) - 0.14), 0.9, 0), (sg * (hb(0.95) - 0.13), 0.95, 0),
                              (sg * (hb(0.99) - 0.13), 0.99, 0)], [0, 1, 2])  # follows the quarter
# anchor roller at the bow
# bow roller: a slim stainless fitting, two cheek plates with a dark roller at the tip
_bz = camber(0.0, 0.03) + 0.005
_by = Y(0.03)
box("SK_BowRollerBase", (0.16, 0.6, 0.02), (X0, _by - 0.1, _bz + 0.01), METAL, 0.006, seg=2)
for _sx in (-1, 1):
    box("SK_BowRollerCheek", (0.012, 0.95, 0.075), (X0 + _sx * 0.045, _by + 0.12, _bz + 0.045), METAL, 0.005, seg=2)
cyl("SK_BowRollerWheel", 0.034, 0.07, (X0, _by + 0.56, _bz + 0.045), WINCH, rot=(0, math.pi / 2, 0), segs=16)

# ---------- fin keel + spade rudder: lofted foil sections ----------
def foil(name, root_z, tip_z, root_chord, tip_chord, le_y_root, sweep, thick, material, n=24, rows=10):
    """Symmetric NACA-style foil lofted from root (inside the hull) to a rounded tip."""
    def half_t(x):
        return 5 * thick * (0.2969 * math.sqrt(x) - 0.126 * x - 0.3516 * x ** 2 + 0.2843 * x ** 3 - 0.1036 * x ** 4)
    xs_ = [0.5 * (1 - math.cos(math.pi * i / n)) for i in range(n + 1)]
    vv, ff, rr = [], [], []
    for r in range(rows + 1):
        f = r / rows
        z = root_z + (tip_z - root_z) * f
        c = root_chord + (tip_chord - root_chord) * f
        le = le_y_root - sweep * f
        if r == rows:  # tip: shrink for a rounded end
            c *= 0.85
            le -= c * 0.06
            z += 0.0
        ring = []
        for x in xs_:  # top side LE -> TE
            ring.append((X0 + half_t(x) * c, le - x * c, z))
        for x in reversed(xs_[1:-1]):
            ring.append((X0 - half_t(x) * c, le - x * c, z))
        idx = []
        for p in ring:
            idx.append(len(vv))
            vv.append(p)
        rr.append(idx)
    m_ = len(rr[0])
    for r in range(rows):
        for j in range(m_):
            ff.append((rr[r][j], rr[r][(j + 1) % m_], rr[r + 1][(j + 1) % m_], rr[r + 1][j]))
    # rounded tip cap: fan to a centre point slightly below
    tipc = sum((Vector(vv[i]) for i in rr[-1]), Vector()) / m_
    tipc.z -= 0.06
    ci = len(vv)
    vv.append(tuple(tipc))
    for j in range(m_):
        ff.append((rr[-1][j], rr[-1][(j + 1) % m_], ci))
    ff.append(tuple(reversed(rr[0])))
    mm = bpy.data.meshes.new(name)
    mm.from_pydata(vv, [], ff)
    return finish(put(name, mm, material), True, 0, 4, 80)


# fin keel: root buried in the canoe body, swept leading edge, ~1.85 m draft
foil("SK_Keel", -0.25, -1.85, 1.75, 1.05, Y(0.40), 0.55, 0.14, LEAD)
# spade rudder aft, just forward of the transom
foil("SK_Rudder", -0.05, -1.35, 0.62, 0.42, Y(0.86), 0.12, 0.13, BOTTOMC, n=16, rows=8)

# ---------- look: soft light, matte world, calm teal water ----------
sc = bpy.context.scene
sun = bpy.data.objects.get("Sun")
if sun:
    sun.data.energy = 3.2
    sun.data.angle = math.radians(12)
    sun.data.color = (1.0, 0.95, 0.86)
    sun.rotation_euler = (math.radians(48), math.radians(8), math.radians(215))
wn = sc.world.node_tree.nodes["Background"]
wn.inputs["Color"].default_value = (0.62, 0.78, 0.85, 1)
wn.inputs["Strength"].default_value = 1.1
wm = bpy.data.materials.get("Water")
if wm:
    b = wm.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (0.12, 0.5, 0.52, 1)
    b.inputs["Roughness"].default_value = 0.6
    b.inputs["Alpha"].default_value = 0.85
sc.view_settings.view_transform = "AgX"
sc.view_settings.look = "AgX - Medium High Contrast"
result = {"objects": len(coll.objects)}


# ---------- round 2: character details ----------
def cabin_top(u):
    return camber(cabin_half(u), u) - 0.02 + 0.55

# mast step plate
cyl("SK_MastStep", 0.2, 0.05, (X0, mx, cabin_top(0.4) + 0.0), METAL, bevel=0.015)
# seat fittings on the real surfaces (ray cast down onto the evaluated meshes)
dg = bpy.context.evaluated_depsgraph_get()


def surface_z(obj_name, x, y, z_from=5.0):
    o = bpy.data.objects[obj_name]
    inv = o.matrix_world.inverted()
    ok, loc, nor, _ = o.ray_cast(inv @ Vector((x, y, z_from)), Vector((0, 0, -1)), depsgraph=dg)
    return (o.matrix_world @ loc).z if ok else None


def draped_hatch(name, surf, x, y, sx_, sy_, n=8, lid=None):
    """A low framed hatch that follows the surface under it (no box): a white frame
    ring and a smoked lid, both draped on the ray-cast surface, given thickness."""
    def patch(nm, hx, hy, lift, hole, material, thick):
        vv, ff = [], []
        for i in range(n + 1):
            for j in range(n + 1):
                px_ = x - hx + 2 * hx * i / n
                py_ = y - hy + 2 * hy * j / n
                vv.append((px_, py_, (surface_z(surf, px_, py_) or 0) + lift))
        for i in range(n):
            for j in range(n):
                if hole and 0 < i < n - 1 and 0 < j < n - 1:
                    continue
                a0 = i * (n + 1) + j
                ff.append((a0, a0 + n + 1, a0 + n + 2, a0 + 1))
        mm = bpy.data.meshes.new(nm)
        mm.from_pydata(vv, [], ff)
        o = finish(put(nm, mm, material), True, 0)
        so = o.modifiers.new("Thick", "SOLIDIFY"); so.thickness = thick; so.offset = 1.0
        bv = o.modifiers.new("Soft", "BEVEL"); bv.width = 0.012; bv.segments = 2; bv.limit_method = "ANGLE"
        return o
    patch(name + "Frame", sx_ / 2, sy_ / 2, 0.0, True, WHITE, 0.045)
    patch(name + "Lid", sx_ / 2 - sx_ / n, sy_ / 2 - sy_ / n, 0.0, False, lid or GLASS, 0.03)


# teak handrails along the cabin top, following its edge in plan and its surface in height
HR_IN = 0.3   # in from the cabin's edge
for sx in (-1, 1):
    us_ = [0.36 + (0.58 - 0.36) * k_ / 24 for k_ in range(25)]
    pts_ = []
    for u_ in us_:
        x_ = X0 + sx * (cabin_half(u_) - HR_IN)
        pts_.append((x_, Y(u_), surface_z("SK_Coachroof", x_, Y(u_)) + 0.075))
    tube("SK_Handrail", pts_, 0.028, TEAK2, kind="NURBS")
    for k_ in range(0, 25, 6):
        x_, y_, z_ = pts_[k_]
        box("SK_HandrailFoot", (0.05, 0.07, 0.09), (x_, y_, z_ - 0.045), TEAK2, 0.02)
# winches on the aft end of the cabin top, either side of the sliding hatch
for sx in (-1, 1):
    _wx, _wy = X0 + sx * 0.62, Y(CB1) + 0.35
    _wz = surface_z("SK_Coachroof", _wx, _wy)
    cyl("SK_WinchBase", 0.13, 0.08, (_wx, _wy, _wz + 0.04), WINCH, r2=0.12, bevel=0.02)
    cyl("SK_WinchDrum", 0.1, 0.16, (_wx, _wy, _wz + 0.16), METAL, r2=0.085, bevel=0.02)
    cyl("SK_WinchCap", 0.07, 0.05, (_wx, _wy, _wz + 0.265), WINCH, bevel=0.015)
draped_hatch("SK_AnchorLocker", "SK_Deck", X0, Y(0.075), 0.42, 0.36, n=6, lid=WHITE)
draped_hatch("SK_FwdHatch", "SK_Coachroof", X0, Y(0.28), 0.56, 0.56)
draped_hatch("SK_MidHatch", "SK_Coachroof", X0 - 0.3, Y(0.47), 0.46, 0.46)
draped_hatch("SK_MidHatch2", "SK_Coachroof", X0 + 0.3, Y(0.47), 0.46, 0.46)
mz = surface_z("SK_Coachroof", X0, mx + 0.3)
bpy.data.objects["SK_MastStep"].location.z = surface_z("SK_Coachroof", X0, mx - 0.25) or bpy.data.objects["SK_MastStep"].location.z
ut = 0.6
tz_ = min(surface_z("SK_Coachroof", X0 + dx, Y(ut)) for dx in (-0.5, 0.0, 0.5))
box("SK_Traveller", (1.2, 0.08, 0.06), (X0, Y(ut), tz_ + 0.02), METAL, 0.025)
box("SK_TravellerCar", (0.16, 0.13, 0.08), (X0 + 0.15, Y(ut), tz_ + 0.08), WINCH, 0.03)
# anchor locker hatch on the foredeck
# transom: teak name board and a stowed boarding ladder
ty = Y(1.0) + 0.02
tz = sheer(1.0) - 0.28


def transom_y(x, z):
    o = bpy.data.objects["SK_Hull"]
    ok, loc, nor, _ = o.ray_cast(Vector((x, -L, z)), Vector((0, 1, 0)), depsgraph=bpy.context.evaluated_depsgraph_get())
    return loc.y if ok else Y(1.0)


# ---------- stern, after the real boat: recessed transom, teak step, centred ladder,
# teak cap rail across the top, name in blue letters ----------
NAVY = clay("letters", (0.08, 0.12, 0.32), 0)
hull = bpy.data.objects["SK_Hull"]
yT = y_tr(0.8)
RZ1 = camber(RW / 2, 1.0)
dg = bpy.context.evaluated_depsgraph_get()

# teak step at the bottom of the recess
yR = y_tr(RZ0) + RD
box("SK_TransomStep", (RW - 0.25, RD + 0.08, 0.06), (X0, yR - (RD + 0.08) / 2, RZ0 + 0.03), TEAK, 0.02)
# centred stainless ladder from the step to the cap rail, top loop
LX = 0.2
ztop = camber(0.0, 1.0) + 0.1
for sx in (-1, 1):
    tube("SK_LadderRail", [(X0 + sx * LX, yR - 0.16, RZ0 + 0.06), (X0 + sx * LX, YBACK - 0.06, ztop - 0.12)], 0.022, METAL)
tube("SK_LadderTop", [(X0 - LX, YBACK - 0.06, ztop - 0.12), (X0 - LX, YBACK - 0.03, ztop - 0.02),
                      (X0 + LX, YBACK - 0.03, ztop - 0.02), (X0 + LX, YBACK - 0.06, ztop - 0.12)], 0.022, METAL, kind="NURBS")
for f in (0.38, 0.72):
    z_ = RZ0 + 0.06 + (ztop - 0.12 - RZ0 - 0.06) * f
    y_ = (yR - 0.16) + ((YBACK - 0.06) - (yR - 0.16)) * f
    tube("SK_LadderRung", [(X0 - LX, y_, z_), (X0 + LX, y_, z_)], 0.018, METAL)

# teak cap rail across the transom top, joining the toe rails
for sg in (-1, 1):
    cap = [(X0 + sg * x_, Y(1.0) - 0.01, camber(x_, 1.0) + 0.02) for x_ in [hb(1.0) - 0.05 - (hb(1.0) - 0.05 - RW / 2 - 0.04) * k / 6 for k in range(7)]]
    tube("SK_TransomCap", cap, 0.05, TEAK2)

# name and home port in navy serif letters (placeholder name: the livery sets it in game)
for txt, xx, zz, sz in (("Halcyon", -0.42, 0.6, 0.16), ("Port Calder", 0.47, 0.62, 0.08)):
    td = bpy.data.curves.new("SK_Name", "FONT")
    td.body = txt; td.size = sz; td.align_x = "CENTER"; td.extrude = 0.004
    ob = bpy.data.objects.new("SK_Name", td)
    ob.location = (X0 + xx, y_tr(zz) + RD - 0.008, zz)
    ob.rotation_euler = (math.radians(90) - math.atan(0.3), 0, 0)
    ob.data.materials.append(NAVY)
    coll.objects.link(ob)

# small rounded portlights in the cockpit side walls (into the aft cabins)
for sx in (-1, 1):
    for yy in ((y0 + y1) / 2 - 0.35, (y0 + y1) / 2 + 0.45):
        pass

# no dodger or bimini (Yoeun, 2026-12-17)
