class_name BirdMesh
extends RefCounted
## Low-poly seabird meshes built in code (#60, look ported from the proof of concept):
## a six-sided body with head, beak and tail fan, and two flat three-panel wings. Nose toward −Z,
## wings along ±X, centred on the body. 72 triangles each. Colours are vertex colours (stored
## linear); wing vertices carry UV.x = distance from the shoulder along the span and UV.y = the
## shoulder height, which shaders/bird_flap.gdshader uses to flap them.

enum Kind { GULL, BOOBY }

const SIDES: int = 6
## Body rings: [z as a fraction of the body length, radius as a fraction of the body radius,
## y offset as a fraction of the body radius]. A beak tip point comes before, a tail point after.
const RINGS: Array[Vector3] = [
	Vector3(-0.38, 0.22, 0.18),
	Vector3(-0.29, 0.6, 0.2),
	Vector3(-0.06, 1.0, 0.0),
	Vector3(0.2, 0.72, 0.02),
	Vector3(0.36, 0.3, 0.05),
]
const BEAK_TIP_Z: float = -0.5
const TAIL_Z: float = 0.44
const SHOULDER_Y: float = 0.35  # fraction of the body radius
const SHOULDER_Z: float = -0.06  # fraction of the body length (wing root centre)
const ELBOW_F: float = 0.4  # fraction of the wing length (shoulder to tip)
const WRIST_F: float = 0.72


## Shape and colours per kind: span (m), body length (m), body radius (m), colours. `scale` is
## the display scale (#99, SpeciesData.display_scale): the whole bird is drawn that much
## larger than life so it reads from the chase camera; 1.0 = true size.
static func params(kind: Kind, scale: float = 1.0) -> Dictionary:
	if kind == Kind.BOOBY:
		return {
			"span": 1.5 * scale,
			"length": 0.72 * scale,
			"radius": 0.085 * scale,
			"belly": Color(0.96, 0.96, 0.94),
			"back": Color(0.27, 0.2, 0.15),
			"head": Color(0.3, 0.22, 0.16),
			"wing": Color(0.27, 0.2, 0.15),
			"tip": Color(0.18, 0.13, 0.1),
			"tail": Color(0.22, 0.16, 0.12),
			"beak": Color(0.86, 0.84, 0.55),
		}
	return {
		"span": 1.2 * scale,
		"length": 0.48 * scale,
		"radius": 0.065 * scale,
		"belly": Color(0.96, 0.96, 0.94),
		"back": Color(0.64, 0.67, 0.71),
		"head": Color(0.96, 0.96, 0.94),
		"wing": Color(0.64, 0.67, 0.71),
		"tip": Color(0.07, 0.07, 0.08),
		"tail": Color(0.94, 0.94, 0.92),
		"beak": Color(0.95, 0.76, 0.2),
	}


## Shader uniforms that match the mesh geometry: wing_root, wing_elbow and
## body_length (m).
static func wing_uniforms(kind: Kind, scale: float = 1.0) -> Dictionary:
	var p: Dictionary = params(kind, scale)
	var w0: float = _shoulder_x(p)
	var reach: float = float(p["span"]) * 0.5 - w0
	return {"wing_root": w0, "wing_elbow": reach * ELBOW_F, "body_length": p["length"]}


static func build(kind: Kind, scale: float = 1.0) -> ArrayMesh:
	var p: Dictionary = params(kind, scale)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_body(st, p)
	_tail(st, p)
	_wing(st, p, -1.0)
	_wing(st, p, 1.0)
	return st.commit()


static func _shoulder_x(p: Dictionary) -> float:
	return float(p["radius"]) * 0.8


static func _ring(p: Dictionary, r: Vector3) -> Array[Vector3]:
	var length: float = p["length"]
	var rad: float = p["radius"]
	var out: Array[Vector3] = []
	for k: int in SIDES:
		var a: float = TAU * float(k) / float(SIDES) + PI * 0.5
		out.append(Vector3(cos(a) * rad * r.y * 0.9, sin(a) * rad * r.y + rad * r.z, r.x * length))
	return out


static func _body(st: SurfaceTool, p: Dictionary) -> void:
	var length: float = p["length"]
	var rad: float = p["radius"]
	var rings: Array = []
	for r: Vector3 in RINGS:
		rings.append(_ring(p, r))
	var tip := Vector3(0.0, rad * RINGS[0].z, BEAK_TIP_Z * length)
	var tail := Vector3(0.0, rad * RINGS[RINGS.size() - 1].z, TAIL_Z * length)
	var first: Array[Vector3] = rings[0]
	var last: Array[Vector3] = rings[rings.size() - 1]
	for k: int in SIDES:
		var k1: int = (k + 1) % SIDES
		_tri(st, tip, first[k], first[k1], p["beak"], Vector2.ZERO)
		_tri(st, tail, last[k1], last[k], _body_color(p, last[k], last[k1], 3), Vector2.ZERO)
	for i: int in rings.size() - 1:
		var a: Array[Vector3] = rings[i]
		var b: Array[Vector3] = rings[i + 1]
		for k: int in SIDES:
			var k1: int = (k + 1) % SIDES
			var col: Color = _body_color(p, a[k], a[k1], i)
			_tri(st, a[k], b[k], b[k1], col, Vector2.ZERO)
			_tri(st, a[k], b[k1], a[k1], col, Vector2.ZERO)


## Upper faces take the head colour forward of the chest and the back colour behind it.
static func _body_color(p: Dictionary, a: Vector3, b: Vector3, ring: int) -> Color:
	var up: float = (a.y + b.y) * 0.5 - float(p["radius"]) * 0.1
	if up > float(p["radius"]) * 0.3:
		return p["head"] if ring < 2 else p["back"]
	return p["belly"]


static func _tail(st: SurfaceTool, p: Dictionary) -> void:
	var length: float = p["length"]
	var rad: float = p["radius"]
	var y: float = rad * 0.1
	var a := Vector3(-rad * 0.45, y, 0.26 * length)
	var b := Vector3(rad * 0.45, y, 0.26 * length)
	var c := Vector3(rad * 1.2, y, 0.56 * length)
	var d := Vector3(-rad * 1.2, y, 0.56 * length)
	_tri(st, a, b, c, p["tail"], Vector2.ZERO)
	_tri(st, a, c, d, p["tail"], Vector2.ZERO)


## One flat wing: inner arm and hand panels in the wing colour, the pointed tip darker.
static func _wing(st: SurfaceTool, p: Dictionary, side: float) -> void:
	var length: float = p["length"]
	var w0: float = _shoulder_x(p)
	var reach: float = float(p["span"]) * 0.5 - w0
	var y0: float = float(p["radius"]) * SHOULDER_Y
	var zc: float = SHOULDER_Z * length
	var e: float = reach * ELBOW_F
	var w: float = reach * WRIST_F
	# [distance from the shoulder, z]
	var root_l := Vector2(0.0, zc - 0.12 * length)
	var root_t := Vector2(0.0, zc + 0.12 * length)
	var elbow_l := Vector2(e, zc - 0.13 * length)
	var elbow_t := Vector2(e, zc + 0.12 * length)
	var wrist_l := Vector2(w, zc - 0.09 * length)
	var wrist_t := Vector2(w, zc + 0.09 * length)
	var tip := Vector2(reach, zc + 0.14 * length)
	var pts: Array[Vector2] = [root_l, root_t, elbow_t, elbow_l, wrist_t, wrist_l, tip]
	var v: Array[Vector3] = []
	for q: Vector2 in pts:
		v.append(Vector3(side * (w0 + q.x), y0, q.y))
	var wing_c: Color = p["wing"]
	_wtri(st, v[0], v[1], v[2], wing_c, y0, w0)
	_wtri(st, v[0], v[2], v[3], wing_c, y0, w0)
	_wtri(st, v[3], v[2], v[4], wing_c, y0, w0)
	_wtri(st, v[3], v[4], v[5], wing_c, y0, w0)
	_wtri(st, v[5], v[4], v[6], p["tip"], y0, w0)


static func _wtri(
	st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color, y0: float, w0: float
) -> void:
	var lin: Color = col.srgb_to_linear()
	var n: Vector3 = Vector3.UP
	for q: Vector3 in [a, c, b]:
		st.set_color(lin)
		st.set_normal(n)
		st.set_uv(Vector2(absf(q.x) - w0, y0))
		st.add_vertex(q)


## Body triangle, wound to face away from the body axis (the shader shades both sides flat).
static func _tri(
	st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color, uv: Vector2
) -> void:
	var n: Vector3 = (b - a).cross(c - a)
	if n.length_squared() < 1e-14:
		return
	n = n.normalized()
	var centre: Vector3 = (a + b + c) / 3.0
	if n.dot(Vector3(centre.x, centre.y, 0.0)) < 0.0:
		n = -n
	var lin: Color = col.srgb_to_linear()
	for q: Vector3 in [a, c, b]:
		st.set_color(lin)
		st.set_normal(n)
		st.set_uv(uv)
		st.add_vertex(q)
