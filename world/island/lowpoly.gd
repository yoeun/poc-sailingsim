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


## Box of `size` centred on `xf.origin`, oriented by `xf.basis`.
static func box(st: SurfaceTool, xf: Transform3D, size: Vector3, col: Color) -> void:
	var h: Vector3 = size * 0.5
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
	for i: int in sides:
		var j: int = (i + 1) % sides
		quad(
			st,
			p0 + dirs[i] * r0,
			p0 + dirs[j] * r0,
			p1 + dirs[j] * r1,
			p1 + dirs[i] * r1,
			col,
			dirs[i] + dirs[j]
		)
		if cap_top and r1 > 0.0:
			tri(st, p1, p1 + dirs[i] * r1, p1 + dirs[j] * r1, cc, ax)
		if cap_bottom and r0 > 0.0:
			tri(st, p0, p0 + dirs[i] * r0, p0 + dirs[j] * r0, cc, -ax)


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
