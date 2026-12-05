extends RefCounted
## Flat-shaded low poly mesh helpers for SurfaceTool.
## Every face takes an `out` hint (a direction pointing away from the solid), so callers
## never have to think about winding order. Colors go in as vertex colors.


static func tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color, out := Vector3.ZERO) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-10:
		return
	n = n.normalized()
	if out != Vector3.ZERO and n.dot(out) < 0.0:
		n = -n
		var t := b
		b = c
		c = t
	# Godot treats clockwise triangles as front facing, so emit a, c, b.
	for p in [a, c, b]:
		st.set_color(col)
		st.set_normal(n)
		st.add_vertex(p)


static func quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, out := Vector3.ZERO) -> void:
	if out == Vector3.ZERO:
		out = (b - a).cross(c - a)
	tri(st, a, b, c, col, out)
	tri(st, a, c, d, col, out)


## Box of `size` centered on `xf.origin`, oriented by `xf.basis`.
static func box(st: SurfaceTool, xf: Transform3D, size: Vector3, col: Color) -> void:
	var h := size * 0.5
	for axis in 3:
		var b := (axis + 1) % 3
		var c := (axis + 2) % 3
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
static func prism(st: SurfaceTool, p0: Vector3, p1: Vector3, r0: float, r1: float, sides: int, col: Color,
		cap_top := true, cap_bottom := false, cap_col := Color(0, 0, 0, 0)) -> void:
	var axis := p1 - p0
	if axis.length_squared() < 1e-8:
		return
	var ax := axis.normalized()
	var ref := Vector3.UP if absf(ax.y) < 0.9 else Vector3.RIGHT
	var bx := ax.cross(ref).normalized()
	var bz := ax.cross(bx)
	var dirs := PackedVector3Array()
	for i in sides:
		var a := TAU * i / sides
		dirs.append(bx * cos(a) + bz * sin(a))
	var cc := col if cap_col.a == 0.0 else cap_col
	for i in sides:
		var j := (i + 1) % sides
		quad(st, p0 + dirs[i] * r0, p0 + dirs[j] * r0, p1 + dirs[j] * r1, p1 + dirs[i] * r1, col, dirs[i] + dirs[j])
		if cap_top and r1 > 0.0:
			tri(st, p1, p1 + dirs[i] * r1, p1 + dirs[j] * r1, cc, ax)
		if cap_bottom and r0 > 0.0:
			tri(st, p0, p0 + dirs[i] * r0, p0 + dirs[j] * r0, cc, -ax)


const _ICO_T := 1.618034
const _ICO_V := [
	Vector3(-1, _ICO_T, 0), Vector3(1, _ICO_T, 0), Vector3(-1, -_ICO_T, 0), Vector3(1, -_ICO_T, 0),
	Vector3(0, -1, _ICO_T), Vector3(0, 1, _ICO_T), Vector3(0, -1, -_ICO_T), Vector3(0, 1, -_ICO_T),
	Vector3(_ICO_T, 0, -1), Vector3(_ICO_T, 0, 1), Vector3(-_ICO_T, 0, -1), Vector3(-_ICO_T, 0, 1),
]
const _ICO_F := [
	[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2],
	[10, 7, 6], [7, 1, 8], [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5],
	[2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1],
]


## Lumpy icosahedron: rocks, bushes, coconuts, canopies.
static func blob(st: SurfaceTool, center: Vector3, scale: Vector3, col: Color, rng: RandomNumberGenerator,
		jitter := 0.18, color_var := 0.05) -> void:
	var verts := PackedVector3Array()
	for v in _ICO_V:
		var p: Vector3 = (v as Vector3).normalized()
		p *= 1.0 + rng.randf_range(-jitter, jitter)
		verts.append(center + p * scale)
	for f in _ICO_F:
		var a := verts[f[0]]
		var b := verts[f[1]]
		var c := verts[f[2]]
		tri(st, a, b, c, vary(col, rng, color_var), (a + b + c) / 3.0 - center)


static func vary(col: Color, rng: RandomNumberGenerator, amount := 0.05) -> Color:
	var k := rng.randf_range(-amount, amount)
	return Color(clampf(col.r + k, 0, 1), clampf(col.g + k, 0, 1), clampf(col.b + k * 0.7, 0, 1), col.a)
