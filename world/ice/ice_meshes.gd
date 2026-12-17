class_name IceMeshes
extends RefCounted
## The meshes and materials of floating ice (#18), low poly like LowPoly's: flat-shaded faces, no
## textures. Every kind and level of detail is one lathe of rings, built once:
##
##   bergy bit, near: 12 sides, a blocky body with a melt notch at the waterline and a flat top
##   (168 triangles; limit 200);  far: 6 sides, a cone under the water and a prism above (24).
##   growler, near: 8 sides, rounded and white, mostly under the water (80; limit 80);  far: 6
##   sides, two cones (12).
##   brash: a flat six-sided chunk (18).
##
## The mesh's y runs from -1 (the draft) to +1 (the freeboard) and its waterline radius is 1: the
## instance carries the real sizes (IceVisuals). The variants of a kind share its mesh: the
## shader (shaders/ice.gdshader) reshapes the lathe per instance from the tables below (the
## top's width, a jitter of every vertex, the waterline notch, a stretch and a lean), which is how
## six bergy variants fit in one MultiMesh. The colours are vertex colours (sRGB): white with
## blue seams above the water, blue-green below it (the water's clarity of 6 m shows it).

const SHADER_PATH: String = "res://shaders/ice.gdshader"
## Rows of the shader's variant tables; a kind with fewer variants repeats its first row.
const TABLE_ROWS: int = 6
const NEAR_BERGY_SIDES: int = 12
const FAR_BERGY_SIDES: int = 6
const NEAR_GROWLER_SIDES: int = 8
const FAR_GROWLER_SIDES: int = 6
const BRASH_SIDES: int = 6

## A lathe ring is (y, radius, role): role 1 = the waterline notch, 2 = the top ring, 3 = the
## step ring below it (the shader's per-variant top scale, notch depth and step act on those).
const BERGY_NEAR_RINGS: Array[Vector3] = [
	Vector3(-0.55, 0.62, 0.0),
	Vector3(-0.14, 0.92, 0.0),
	Vector3(0.0, 0.95, 1.0),
	Vector3(0.1, 0.98, 0.0),
	Vector3(0.6, 0.93, 0.0),
	Vector3(0.72, 0.9, 3.0),
	Vector3(1.0, 0.7, 2.0),
]
const BERGY_FAR_RINGS: Array[Vector3] = [Vector3(0.0, 1.0, 0.0), Vector3(1.0, 0.75, 2.0)]
const GROWLER_NEAR_RINGS: Array[Vector3] = [
	Vector3(-0.6, 0.62, 0.0),
	Vector3(0.0, 1.0, 0.0),
	Vector3(0.3, 0.93, 0.0),
	Vector3(0.62, 0.74, 0.0),
	Vector3(0.86, 0.55, 2.0),
]
const GROWLER_FAR_RINGS: Array[Vector3] = [Vector3(0.0, 1.0, 0.0)]
const BRASH_RINGS: Array[Vector3] = [Vector3(-1.0, 0.9, 0.0), Vector3(1.0, 0.8, 2.0)]

## Colours (sRGB). Faces above the water; seams; the top; under the water (shallow, deep).
const C_BERGY := Color(0.90, 0.95, 0.99)
const C_BERGY_TOP := Color(0.97, 0.99, 1.0)
const C_BERGY_SEAM := Color(0.58, 0.79, 0.94)
const C_GROWLER := Color(0.60, 0.70, 0.74)  # white like a bergy bit, a little wetter
const C_GROWLER_TOP := Color(0.68, 0.77, 0.80)
const C_GROWLER_SEAM := Color(0.44, 0.60, 0.74)
const C_BRASH := Color(0.93, 0.97, 0.99)
const C_BRASH_TOP := Color(0.99, 1.0, 1.0)
const C_BRASH_SEAM := Color(0.68, 0.84, 0.95)
const C_UNDER_SHALLOW := Color(0.36, 0.72, 0.74)
const C_UNDER_DEEP := Color(0.13, 0.40, 0.50)
const SEAM_SHARE: float = 0.22  # faces that take the seam colour

## Per variant: (top ring scale, vertex jitter, notch depth, blue tint) and (stretch x, stretch z,
## lean x, lean z). Six blocky bergy variants: a cube, a tower, a slab, a wedge, a lumpy arch, a
## ramp. Growlers: a round, an elongated, a lumpy, a flat one. Brash: four flat chunks.
const BERGY_A: Array[Vector4] = [
	Vector4(0.85, 0.10, 0.22, 0.0),
	Vector4(0.55, 0.12, 0.30, 0.3),
	Vector4(0.95, 0.08, 0.18, 0.1),
	Vector4(0.50, 0.15, 0.25, 0.5),
	Vector4(0.75, 0.22, 0.38, 0.2),
	Vector4(0.65, 0.14, 0.20, 0.6),
]
const BERGY_B: Array[Vector4] = [
	Vector4(1.0, 1.0, 0.0, 0.0),
	Vector4(0.75, 0.8, 0.1, 0.0),
	Vector4(1.25, 0.9, 0.0, 0.0),
	Vector4(1.1, 0.85, 0.35, 0.1),
	Vector4(1.0, 1.15, -0.15, 0.2),
	Vector4(1.15, 0.95, 0.1, -0.3),
]
const GROWLER_A: Array[Vector4] = [
	Vector4(0.9, 0.16, 0.0, 0.0),  # a rounded lump, high point off to one side
	Vector4(0.6, 0.20, 0.0, 0.2),  # a long loaf
	Vector4(1.0, 0.32, 0.0, 0.1),  # lumpy, the outline all corners
	Vector4(0.5, 0.18, 0.0, 0.3),  # a steep-sided knob on a wide foot
]
const GROWLER_B: Array[Vector4] = [
	Vector4(1.0, 0.95, 0.14, 0.06),
	Vector4(1.5, 0.65, 0.08, 0.0),
	Vector4(0.95, 1.05, -0.12, 0.14),
	Vector4(0.85, 1.2, 0.18, -0.1),
]
## Per variant: (height jitter, step ring scale, step ring height shift, flare of the faces).
const BERGY_C: Array[Vector4] = [
	Vector4(0.12, 0.88, 0.0, 0.0),
	Vector4(0.22, 0.62, 0.06, -0.16),
	Vector4(0.15, 0.72, -0.10, 0.18),
	Vector4(0.30, 0.50, 0.10, -0.26),
	Vector4(0.38, 0.66, 0.0, 0.14),
	Vector4(0.32, 0.46, -0.12, -0.10),
]
const GROWLER_C: Array[Vector4] = [
	Vector4(0.30, 1.0, 0.0, 0.0),
	Vector4(0.22, 1.0, 0.0, 0.0),
	Vector4(0.40, 1.0, 0.0, 0.0),
	Vector4(0.25, 1.0, 0.0, 0.0),
]
const BRASH_C: Array[Vector4] = [
	Vector4(0.5, 1.0, 0.0, 0.0),
	Vector4(0.2, 1.0, 0.0, 0.0),
	Vector4(0.7, 1.0, 0.0, 0.0),
	Vector4(0.35, 1.0, 0.0, 0.0),
]
const BRASH_A: Array[Vector4] = [
	Vector4(0.8, 0.38, 0.0, 0.0),
	Vector4(0.6, 0.45, 0.0, 0.5),
	Vector4(0.9, 0.30, 0.0, 0.9),
	Vector4(0.5, 0.42, 0.0, 0.25),
]
const BRASH_B: Array[Vector4] = [
	Vector4(1.0, 1.0, 0.0, 0.0),
	Vector4(1.7, 0.6, 0.2, 0.0),
	Vector4(0.7, 1.5, 0.0, 0.2),
	Vector4(1.2, 0.8, -0.2, 0.1),
]

static var _meshes: Dictionary = {}
static var _materials: Dictionary = {}


## The bergy bit mesh: near (up to 200 triangles) or far (up to 24).
static func bergy(far: bool) -> ArrayMesh:
	var key: String = "bergy_far" if far else "bergy_near"
	if not _meshes.has(key):
		_meshes[key] = (_lathe(
			BERGY_FAR_RINGS if far else BERGY_NEAR_RINGS,
			FAR_BERGY_SIDES if far else NEAR_BERGY_SIDES,
			true,
			[C_BERGY, C_BERGY_TOP, C_BERGY_SEAM],
		))
	return _meshes[key]


## The growler mesh: near (up to 80 triangles) or far (up to 12).
static func growler(far: bool) -> ArrayMesh:
	var key: String = "growler_far" if far else "growler_near"
	if not _meshes.has(key):
		_meshes[key] = (_lathe(
			GROWLER_FAR_RINGS if far else GROWLER_NEAR_RINGS,
			FAR_GROWLER_SIDES if far else NEAR_GROWLER_SIDES,
			true,
			[C_GROWLER, C_GROWLER_TOP, C_GROWLER_SEAM],
		))
	return _meshes[key]


## The brash mesh: a flat chunk.
static func brash() -> ArrayMesh:
	if not _meshes.has("brash"):
		_meshes["brash"] = _lathe(
			BRASH_RINGS, BRASH_SIDES, false, [C_BRASH, C_BRASH_TOP, C_BRASH_SEAM]
		)
	return _meshes["brash"]


static func variant_count(kind: IcePiece.Kind) -> int:
	return IcePiece.VARIANTS[kind]


## The shader's tables of a kind: TABLE_ROWS rows of shape_a, then TABLE_ROWS rows of shape_b.
static func shape_table(kind: IcePiece.Kind) -> PackedVector4Array:
	var a: Array[Vector4] = BERGY_A
	var b: Array[Vector4] = BERGY_B
	if kind == IcePiece.Kind.GROWLER:
		a = GROWLER_A
		b = GROWLER_B
	elif kind == IcePiece.Kind.BRASH:
		a = BRASH_A
		b = BRASH_B
	var out := PackedVector4Array()
	for rows: Array[Vector4] in [a, b]:
		for i: int in TABLE_ROWS:
			out.append(rows[i] if i < rows.size() else rows[0])
	return out


## The shader's third table of a kind: TABLE_ROWS rows (height jitter, step scale, step height,
## flare).
static func shape_c_table(kind: IcePiece.Kind) -> PackedVector4Array:
	var c: Array[Vector4] = BERGY_C
	if kind == IcePiece.Kind.GROWLER:
		c = GROWLER_C
	elif kind == IcePiece.Kind.BRASH:
		c = BRASH_C
	var out := PackedVector4Array()
	for i: int in TABLE_ROWS:
		out.append(c[i] if i < c.size() else c[0])
	return out


## The material of a kind (one per kind, shared by its LODs).
static func material(kind: IcePiece.Kind) -> ShaderMaterial:
	if _materials.has(kind):
		return _materials[kind]
	var m := ShaderMaterial.new()
	m.shader = load(SHADER_PATH) as Shader
	var t: PackedVector4Array = shape_table(kind)
	m.set_shader_parameter("shape_a", t.slice(0, TABLE_ROWS))
	m.set_shader_parameter("shape_b", t.slice(TABLE_ROWS, TABLE_ROWS * 2))
	m.set_shader_parameter("shape_c", shape_c_table(kind))
	match kind:
		IcePiece.Kind.BERGY:
			m.set_shader_parameter("roughness_above", 0.45)
			m.set_shader_parameter("specular_above", 0.45)
			m.set_shader_parameter("glass", 0.0)
		IcePiece.Kind.GROWLER:
			m.set_shader_parameter("glass", 1.0)
		_:
			m.set_shader_parameter("roughness_above", 0.5)
			m.set_shader_parameter("specular_above", 0.4)
			m.set_shader_parameter("glass", 0.0)
	_materials[kind] = m
	return m


## A lathe of `sides` sides through `rings` (y, radius, role), with a point at the bottom (a cone)
## when `point_bottom`, and a flat top fan at y = 1. `cols` = above, top, seam. Vertices carry
## UV = (side, ring) for the shader's per-vertex jitter and UV2.x = the ring's role.
static func _lathe(
	rings: Array[Vector3], sides: int, point_bottom: bool, cols: Array[Color]
) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts: Array[PackedVector3Array] = []
	for r: Vector3 in rings:
		var ring := PackedVector3Array()
		for i: int in sides:
			var a: float = TAU * float(i) / float(sides)
			ring.append(Vector3(cos(a) * r.y, r.x, sin(a) * r.y))
		pts.append(ring)
	var roles := PackedFloat32Array()
	for r: Vector3 in rings:
		roles.append(r.z)
	var bottom := Vector3(0.0, -1.0, 0.0)
	var top := Vector3(0.0, 1.0, 0.0)
	var n: int = rings.size()
	if point_bottom:
		for i: int in sides:
			var j: int = (i + 1) % sides
			_tri(
				st,
				[bottom, pts[0][j], pts[0][i]],
				[Vector3(0.0, -1.0, 0.0), Vector3(j, 0.0, roles[0]), Vector3(i, 0.0, roles[0])],
				_face_col(cols, -0.9, i, 0),
				(bottom + pts[0][i] + pts[0][j]) / 3.0
			)
	for k: int in range(n - 1):
		for i: int in sides:
			var j: int = (i + 1) % sides
			var a0: Vector3 = pts[k][i]
			var b0: Vector3 = pts[k][j]
			var a1: Vector3 = pts[k + 1][i]
			var b1: Vector3 = pts[k + 1][j]
			var mid_y: float = (rings[k].x + rings[k + 1].x) * 0.5
			var ua := Vector3(i, k, roles[k])
			var ub := Vector3(j, k, roles[k])
			var uc := Vector3(i, k + 1, roles[k + 1])
			var ud := Vector3(j, k + 1, roles[k + 1])
			var c: Color = _face_col(cols, mid_y, i, k)
			var out: Vector3 = (a0 + b0 + a1 + b1) * 0.25
			_tri(st, [a0, b0, b1], [ua, ub, ud], c, out)
			_tri(st, [a0, b1, a1], [ua, ud, uc], _face_col(cols, mid_y, i, k + 40), out)
	for i: int in sides:
		var j: int = (i + 1) % sides
		_tri(
			st,
			[top, pts[n - 1][i], pts[n - 1][j]],
			[
				Vector3(0.0, n, 0.0),
				Vector3(i, n - 1, roles[n - 1]),
				Vector3(j, n - 1, roles[n - 1])
			],
			cols[1],
			Vector3.UP
		)
	return st.commit()


## The colour of a face: seam blue (a fixed share of the faces, by a hash), white, or the
## blue-green of the part under the water (darker the deeper; `cols` may carry its own two).
static func _face_col(cols: Array[Color], y: float, side: int, ring: int) -> Color:
	if y < 0.0:
		var shallow: Color = cols[3] if cols.size() > 4 else C_UNDER_SHALLOW
		var deep: Color = cols[4] if cols.size() > 4 else C_UNDER_DEEP
		return shallow.lerp(deep, clampf(-y, 0.0, 1.0))
	var h: float = fposmod(sin(float(side) * 12.9898 + float(ring) * 78.233) * 43758.5453, 1.0)
	return cols[2] if h < SEAM_SHARE else cols[0]


## One triangle; `out` points away from the solid (the winding follows, as LowPoly.tri's).
## uvs = (side, ring, role) per vertex.
static func _tri(
	st: SurfaceTool, v: Array[Vector3], uvs: Array[Vector3], col: Color, out: Vector3
) -> void:
	var a: Vector3 = v[0]
	var b: Vector3 = v[1]
	var c: Vector3 = v[2]
	var ua: Vector3 = uvs[0]
	var ub: Vector3 = uvs[1]
	var uc: Vector3 = uvs[2]
	var n: Vector3 = (b - a).cross(c - a)
	if n.length_squared() < 1e-12:
		return
	if n.dot(out) < 0.0:
		var t: Vector3 = b
		b = c
		c = t
		var tu: Vector3 = ub
		ub = uc
		uc = tu
	# Godot treats clockwise triangles as front facing, so a, c, b.
	for pair: Array in [[a, ua], [c, uc], [b, ub]]:
		var u: Vector3 = pair[1]
		st.set_color(col)
		st.set_uv(Vector2(u.x, u.y))
		st.set_uv2(Vector2(u.z, 0.0))
		st.add_vertex(pair[0])
