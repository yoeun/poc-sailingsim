class_name SailMesh
extends RefCounted
## Static helpers that add flat-shaded, vertex-coloured geometry to an open ImmediateMesh
## surface (triangles) or line surface. Used by SailRig, which rebuilds its meshes each frame.


static func tri(im: ImmediateMesh, a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	var n: Vector3 = (c - a).cross(b - a)
	if n.length_squared() < 1e-14:
		return
	n = n.normalized()
	for p: Vector3 in [a, b, c]:
		im.surface_set_normal(n)
		im.surface_set_color(color)
		im.surface_add_vertex(p)


static func quad(
	im: ImmediateMesh, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color
) -> void:
	tri(im, a, b, c, color)
	tri(im, a, c, d, color)


## A grid of (cols + 1) x (rows + 1) points, row-major (row 0 first).
static func grid(
	im: ImmediateMesh, pts: PackedVector3Array, cols: int, rows: int, color: Color
) -> void:
	var w: int = cols + 1
	for r in rows:
		for k in cols:
			var i: int = r * w + k
			quad(im, pts[i], pts[i + 1], pts[i + w + 1], pts[i + w], color)


## A low-poly cylinder from a to b.
static func cylinder(
	im: ImmediateMesh, a: Vector3, b: Vector3, radius: float, segments: int, color: Color
) -> void:
	var axis: Vector3 = b - a
	if axis.length_squared() < 1e-10 or radius <= 0.0:
		return
	var d: Vector3 = axis.normalized()
	var ref: Vector3 = Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT
	var e1: Vector3 = d.cross(ref).normalized() * radius
	var e2: Vector3 = d.cross(e1).normalized() * radius
	for i in segments:
		var t0: float = TAU * float(i) / float(segments)
		var t1: float = TAU * float(i + 1) / float(segments)
		var o0: Vector3 = e1 * cos(t0) + e2 * sin(t0)
		var o1: Vector3 = e1 * cos(t1) + e2 * sin(t1)
		quad(im, a + o0, a + o1, b + o1, b + o0, color)
		tri(im, a, a + o1, a + o0, color)
		tri(im, b, b + o0, b + o1, color)


## A thin flat strip through the points, `width` wide, facing roughly `face`.
static func ribbon(
	im: ImmediateMesh, pts: PackedVector3Array, width: float, face: Vector3, color: Color
) -> void:
	for i in pts.size() - 1:
		var d: Vector3 = pts[i + 1] - pts[i]
		var side: Vector3 = d.cross(face)
		if side.length_squared() < 1e-10:
			side = d.cross(Vector3.UP)
		if side.length_squared() < 1e-10:
			side = Vector3.RIGHT
		side = side.normalized() * (width * 0.5)
		quad(im, pts[i] - side, pts[i] + side, pts[i + 1] + side, pts[i + 1] - side, color)


## A small square dot centred at p on a surface with normal n.
static func dot(im: ImmediateMesh, p: Vector3, n: Vector3, size: float, color: Color) -> void:
	var ref: Vector3 = Vector3.UP if absf(n.normalized().y) < 0.9 else Vector3.RIGHT
	var a: Vector3 = n.cross(ref).normalized() * (size * 0.5)
	var b: Vector3 = n.cross(a).normalized() * (size * 0.5)
	quad(im, p - a - b, p + a - b, p + a + b, p - a + b, color)


## Line segments (a PRIMITIVE_LINES surface) through the points.
static func polyline(im: ImmediateMesh, pts: PackedVector3Array) -> void:
	for i in pts.size() - 1:
		im.surface_add_vertex(pts[i])
		im.surface_add_vertex(pts[i + 1])


## A rope from a to b sagging `sag` metres at mid-span, in `segments` straight pieces.
static func sagging(a: Vector3, b: Vector3, sag: float, segments: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in segments + 1:
		var t: float = float(i) / float(segments)
		out.append(a.lerp(b, t) + Vector3.DOWN * (sag * 4.0 * t * (1.0 - t)))
	return out
