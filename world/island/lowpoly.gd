@tool
class_name LowPoly
extends RefCounted
## Flat-shaded low poly mesh helpers for SurfaceTool (ported from the proof of concept).
## Every face takes an `out` hint (a direction pointing away from the solid), so callers
## never have to think about winding order. Colours go in as vertex colours.

const ICO_T: float = 1.618034
const ICO_V: Array[Vector3] = [
	Vector3(-1, ICO_T, 0),
	Vector3(1, ICO_T, 0),
	Vector3(-1, -ICO_T, 0),
	Vector3(1, -ICO_T, 0),
	Vector3(0, -1, ICO_T),
	Vector3(0, 1, ICO_T),
	Vector3(0, -1, -ICO_T),
	Vector3(0, 1, -ICO_T),
	Vector3(ICO_T, 0, -1),
	Vector3(ICO_T, 0, 1),
	Vector3(-ICO_T, 0, -1),
	Vector3(-ICO_T, 0, 1),
]
const ICO_F: Array[Vector3i] = [
	Vector3i(0, 11, 5),
	Vector3i(0, 5, 1),
	Vector3i(0, 1, 7),
	Vector3i(0, 7, 10),
	Vector3i(0, 10, 11),
	Vector3i(1, 5, 9),
	Vector3i(5, 11, 4),
	Vector3i(11, 10, 2),
	Vector3i(10, 7, 6),
	Vector3i(7, 1, 8),
	Vector3i(3, 9, 4),
	Vector3i(3, 4, 2),
	Vector3i(3, 2, 6),
	Vector3i(3, 6, 8),
	Vector3i(3, 8, 9),
	Vector3i(4, 9, 5),
	Vector3i(2, 4, 11),
	Vector3i(6, 2, 10),
	Vector3i(8, 6, 7),
	Vector3i(9, 8, 1),
]

## Edge bevel (m) for box() and prism() caps; 0 = sharp edges (the standard look). The clay
## look (world/clay_look.gd) sets it before the World builds, so it needs a restart to change.
## Each bevel is at most BEVEL_MAX_SHARE of the part's smallest size, so thin planks stay thin.
## Bevel strips take the normals of the faces they join (smooth across the strip), so every
## edge catches a soft highlight like a rounded clay edge.
const BEVEL_MAX_SHARE: float = 0.15

static var bevel_m: float = 0.0


static func new_st() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


## Vertex-coloured, flat shaded material for every island mesh.
static func material(double_sided: bool = false, roughness: float = 0.92) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = roughness
	if double_sided:
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


static func tri(
	st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color, out: Vector3 = Vector3.ZERO
) -> void:
	var n: Vector3 = (b - a).cross(c - a)
	if n.length_squared() < 1e-10:
		return
	n = n.normalized()
	if out != Vector3.ZERO and n.dot(out) < 0.0:
		n = -n
		var t: Vector3 = b
		b = c
		c = t
	# Godot treats clockwise triangles as front facing, so emit a, c, b.
	for p: Vector3 in [a, c, b]:
		st.set_color(col)
		st.set_normal(n)
		st.add_vertex(p)


## Triangle with its own normal at each corner (bevel strips), oriented by `out` like tri().
static func tri_n(
	st: SurfaceTool,
	p: PackedVector3Array,
	n: PackedVector3Array,
	col: Color,
	out: Vector3,
) -> void:
	var g: Vector3 = (p[1] - p[0]).cross(p[2] - p[0])
	if g.length_squared() < 1e-12:
		return
	var order := PackedInt32Array([0, 1, 2])
	if g.dot(out) >= 0.0:  # Godot treats clockwise triangles as front facing
		order = PackedInt32Array([0, 2, 1])
	for i: int in order:
		st.set_color(col)
		st.set_normal(n[i])
		st.add_vertex(p[i])


static func quad(
	st: SurfaceTool,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	d: Vector3,
	col: Color,
	out: Vector3 = Vector3.ZERO
) -> void:
	if out == Vector3.ZERO:
		out = (b - a).cross(c - a)
	tri(st, a, b, c, col, out)
	tri(st, a, c, d, col, out)


## Box of `size` centred on `xf.origin`, oriented by `xf.basis` (bevelled by bevel_m).
static func box(st: SurfaceTool, xf: Transform3D, size: Vector3, col: Color) -> void:
	var h: Vector3 = size * 0.5
	var bv: float = minf(bevel_m, BEVEL_MAX_SHARE * minf(size.x, minf(size.y, size.z)))
	if bv <= 1e-4:
		_box_sharp(st, xf, h, col)
		return
	var nb: Basis = xf.basis.inverse().transposed()  # normals under a scaled basis
	# A corner of face (axis, s): on the face plane, inset by bv along the other two axes.
	var corner := func(axis: int, s: float, sb: float, sc: float) -> Vector3:
		var p := Vector3.ZERO
		var b: int = (axis + 1) % 3
		var c: int = (axis + 2) % 3
		p[axis] = s * h[axis]
		p[b] = sb * (h[b] - bv)
		p[c] = sc * (h[c] - bv)
		return xf * p
	var fnorm := func(axis: int, s: float) -> Vector3:
		var n := Vector3.ZERO
		n[axis] = s
		return (nb * n).normalized()
	for axis: int in 3:
		var b: int = (axis + 1) % 3
		var c: int = (axis + 2) % 3
		for s: float in [-1.0, 1.0]:
			var n: Vector3 = fnorm.call(axis, s)
			quad(
				st,
				corner.call(axis, s, -1.0, -1.0),
				corner.call(axis, s, 1.0, -1.0),
				corner.call(axis, s, 1.0, 1.0),
				corner.call(axis, s, -1.0, 1.0),
				col,
				n
			)
			# Edge strips toward the next axis (b): each edge is drawn once, from the face of the
			# lower axis index to the face of axis b, along axis c.
			for t: float in [-1.0, 1.0]:
				var nt: Vector3 = fnorm.call(b, t)
				# corners of face (b, t) touching face (axis, s): face b's own axes are (c, axis)
				var a0: Vector3 = corner.call(axis, s, t, -1.0)
				var a1: Vector3 = corner.call(axis, s, t, 1.0)
				var b0: Vector3 = corner.call(b, t, -1.0, s)
				var b1: Vector3 = corner.call(b, t, 1.0, s)
				var out: Vector3 = n + nt
				tri_n(
					st, PackedVector3Array([a0, a1, b1]), PackedVector3Array([n, n, nt]), col, out
				)
				tri_n(
					st, PackedVector3Array([a0, b1, b0]), PackedVector3Array([n, nt, nt]), col, out
				)
	# Corner triangles: one per corner, joining the three faces' corner points.
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				var sg := Vector3(sx, sy, sz)
				var pts := PackedVector3Array()
				var ns := PackedVector3Array()
				for axis: int in 3:
					var b: int = (axis + 1) % 3
					var c: int = (axis + 2) % 3
					pts.append(corner.call(axis, sg[axis], sg[b], sg[c]))
					ns.append(fnorm.call(axis, sg[axis]))
				tri_n(st, pts, ns, col, nb * sg)


static func _box_sharp(st: SurfaceTool, xf: Transform3D, h: Vector3, col: Color) -> void:
	for axis: int in 3:
		var b: int = (axis + 1) % 3
		var c: int = (axis + 2) % 3
		for s: float in [-1.0, 1.0]:
			var pts := PackedVector3Array()
			for uv: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				var p := Vector3.ZERO
				p[axis] = s * h[axis]
				p[b] = uv.x * h[b]
				p[c] = uv.y * h[c]
				pts.append(xf * p)
			var n := Vector3.ZERO
			n[axis] = s
			quad(st, pts[0], pts[1], pts[2], pts[3], col, xf.basis * n)


## Tapered n-sided prism from p0 (radius r0) to p1 (radius r1).
static func prism(
	st: SurfaceTool,
	p0: Vector3,
	p1: Vector3,
	r0: float,
	r1: float,
	sides: int,
	col: Color,
	cap_top: bool = true,
	cap_bottom: bool = false,
	cap_col: Color = Color(0, 0, 0, 0)
) -> void:
	var axis: Vector3 = p1 - p0
	if axis.length_squared() < 1e-8:
		return
	var ax: Vector3 = axis.normalized()
	var ref: Vector3 = Vector3.UP if absf(ax.y) < 0.9 else Vector3.RIGHT
	var bx: Vector3 = ax.cross(ref).normalized()
	var bz: Vector3 = ax.cross(bx)
	var dirs := PackedVector3Array()
	for i: int in sides:
		var a: float = TAU * i / sides
		dirs.append(bx * cos(a) + bz * sin(a))
	var cc: Color = col if cap_col.a == 0.0 else cap_col
	# Bevelled caps (bevel_m): the side stops bv short of a capped end, a ring strip rounds the
	# rim over onto a cap shrunk by bv.
	var length: float = axis.length()
	var bv1: float = 0.0
	var bv0: float = 0.0
	if bevel_m > 0.0:
		if cap_top and r1 > 0.0:
			bv1 = minf(bevel_m, BEVEL_MAX_SHARE * minf(2.0 * r1, length))
		if cap_bottom and r0 > 0.0:
			bv0 = minf(bevel_m, BEVEL_MAX_SHARE * minf(2.0 * r0, length))
	var s0: Vector3 = p0 + ax * bv0
	var s1: Vector3 = p1 - ax * bv1
	var sr0: float = lerpf(r0, r1, bv0 / length)
	var sr1: float = lerpf(r1, r0, bv1 / length)
	for i: int in sides:
		var j: int = (i + 1) % sides
		quad(
			st,
			s0 + dirs[i] * sr0,
			s0 + dirs[j] * sr0,
			s1 + dirs[j] * sr1,
			s1 + dirs[i] * sr1,
			col,
			dirs[i] + dirs[j]
		)
		var fn: Vector3 = (dirs[i] + dirs[j]).normalized()
		if cap_top and r1 > 0.0:
			var cr: float = r1 - bv1
			if bv1 > 0.0:
				_ring(st, s1, dirs[i], dirs[j], sr1, p1, cr, fn, ax, col)
			tri(st, p1, p1 + dirs[i] * cr, p1 + dirs[j] * cr, cc, ax)
		if cap_bottom and r0 > 0.0:
			var cr0: float = r0 - bv0
			if bv0 > 0.0:
				_ring(st, s0, dirs[i], dirs[j], sr0, p0, cr0, fn, -ax, col)
			tri(st, p0, p0 + dirs[i] * cr0, p0 + dirs[j] * cr0, cc, -ax)


## One segment of a bevel ring: from the side's end (centre a, radius ra, normal fn) to the
## cap's rim (centre b, radius rb, normal cap_n), smooth between the two normals.
static func _ring(
	st: SurfaceTool,
	a: Vector3,
	di: Vector3,
	dj: Vector3,
	ra: float,
	b: Vector3,
	rb: float,
	fn: Vector3,
	cap_n: Vector3,
	col: Color
) -> void:
	var a0: Vector3 = a + di * ra
	var a1: Vector3 = a + dj * ra
	var b0: Vector3 = b + di * rb
	var b1: Vector3 = b + dj * rb
	var out: Vector3 = fn + cap_n
	tri_n(st, PackedVector3Array([a0, a1, b1]), PackedVector3Array([fn, fn, cap_n]), col, out)
	tri_n(st, PackedVector3Array([a0, b1, b0]), PackedVector3Array([fn, cap_n, cap_n]), col, out)


## Lumpy icosahedron: rocks, bushes, coconuts, canopies.
static func blob(
	st: SurfaceTool,
	center: Vector3,
	scale: Vector3,
	col: Color,
	rng: RandomNumberGenerator,
	jitter: float = 0.18,
	color_var: float = 0.05
) -> void:
	var verts := PackedVector3Array()
	for v: Vector3 in ICO_V:
		var p: Vector3 = v.normalized()
		p *= 1.0 + rng.randf_range(-jitter, jitter)
		verts.append(center + p * scale)
	for f: Vector3i in ICO_F:
		var a: Vector3 = verts[f.x]
		var b: Vector3 = verts[f.y]
		var c: Vector3 = verts[f.z]
		tri(st, a, b, c, vary(col, rng, color_var), (a + b + c) / 3.0 - center)


static func vary(col: Color, rng: RandomNumberGenerator, amount: float = 0.05) -> Color:
	var k: float = rng.randf_range(-amount, amount)
	return Color(
		clampf(col.r + k, 0, 1), clampf(col.g + k, 0, 1), clampf(col.b + k * 0.7, 0, 1), col.a
	)


## Triangle count of a mesh (all surfaces), 0 for null.
static func triangle_count(mesh: Mesh) -> int:
	if mesh == null:
		return 0
	return mesh.get_faces().size() / 3
