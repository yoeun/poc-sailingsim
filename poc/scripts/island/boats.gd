extends RefCounted
## Low poly boat meshes (local space: -Z = bow, y = 0 = waterline). Build once, then place many
## copies with MultiMeshInstance3D or MeshInstance3D.

const LP := preload("res://scripts/island/lowpoly.gd")

const WHITE := Color(0.95, 0.95, 0.93)
const NAVY := Color(0.12, 0.18, 0.36)
const TEAK := Color(0.78, 0.66, 0.48)
const SPAR := Color(0.80, 0.80, 0.82)
const GLASS := Color(0.10, 0.12, 0.15)


static func material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.6
	return mat


## Lofted hull. Returns the station profiles (stern to bow) so callers can add a deck.
static func _hull(st: SurfaceTool, L: float, B: float, freeboard: float, sheer: float, depth: float,
		hull_col: Color, bottom_col: Color, transom := 0.707) -> Array[PackedVector3Array]:
	var stations := 8
	var profiles: Array[PackedVector3Array] = []
	var t0 := asin(transom) / PI
	for i in stations + 1:
		var t := float(i) / stations  # 0 = stern, 1 = bow
		var z := L * 0.5 - L * t
		var b := B * 0.5 * sin(PI * (t0 + (1.0 - t0) * t))
		var yd := freeboard + sheer * t * t
		var yb := -depth * sin(PI * (0.1 + 0.9 * t))
		profiles.append(PackedVector3Array([
			Vector3(-b, yd, z), Vector3(-0.95 * b, 0.12, z), Vector3(-0.55 * b, yb * 0.8, z), Vector3(0, yb, z),
			Vector3(0.55 * b, yb * 0.8, z), Vector3(0.95 * b, 0.12, z), Vector3(b, yd, z)]))
	for i in stations:
		var a := profiles[i]
		var c := profiles[i + 1]
		for k in 6:
			var mid := (a[k] + a[k + 1] + c[k] + c[k + 1]) * 0.25
			LP.quad(st, a[k], a[k + 1], c[k + 1], c[k], bottom_col if mid.y < 0.08 else hull_col, Vector3(mid.x, mid.y - 0.3, 0))
	var tr := profiles[0]
	var tc := Vector3(0, freeboard * 0.4, L * 0.5)
	for k in 6:
		LP.tri(st, tc, tr[k], tr[k + 1], hull_col, Vector3.BACK)
	return profiles


static func _deck(st: SurfaceTool, profiles: Array[PackedVector3Array], col: Color) -> void:
	for i in profiles.size() - 1:
		var a := profiles[i]
		var c := profiles[i + 1]
		LP.quad(st, a[0], a[6], c[6], c[0], col, Vector3.UP)


## Sloop. 9.75 m (32 ft) at scale 1: 3.3 m beam, 1.7 m draft, 13.5 m mast.
static func sloop_mesh(hull_col := WHITE, sail_cover := Color(0.20, 0.35, 0.55)) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var L := 9.75
	var prof := _hull(st, L, 3.3, 0.85, 0.35, 0.55, hull_col, NAVY)
	_deck(st, prof, TEAK)
	LP.box(st, Transform3D(Basis(), Vector3(0, -1.1, 0.3)), Vector3(0.25, 1.3, 1.6), NAVY)
	LP.box(st, Transform3D(Basis(), Vector3(0, -0.6, L * 0.5 - 0.7)), Vector3(0.1, 1.0, 0.6), NAVY)
	LP.box(st, Transform3D(Basis(), Vector3(0, 1.15, -0.4)), Vector3(2.0, 0.6, 3.4), WHITE)
	for x: float in [-1.01, 1.01]:
		LP.box(st, Transform3D(Basis(), Vector3(x, 1.2, -0.4)), Vector3(0.03, 0.2, 2.4), GLASS)
	var mast := Vector3(0, 1.0, -1.6)
	LP.prism(st, mast, mast + Vector3.UP * 13.5, 0.09, 0.07, 6, SPAR)
	LP.prism(st, mast + Vector3(0, 1.3, 0), Vector3(0, 2.35, 3.4), 0.07, 0.07, 6, SPAR)
	LP.prism(st, mast + Vector3(0, 1.5, 0.1), Vector3(0, 2.55, 3.2), 0.17, 0.12, 6, sail_cover)
	LP.prism(st, mast + Vector3.UP * 13.4, Vector3(0, 1.2, -L * 0.5), 0.015, 0.015, 4, Color(0.3, 0.3, 0.3))
	return st.commit()


## Motor cruiser, about 10 m at scale 1.
static func motorboat_mesh(hull_col := WHITE, stripe := NAVY) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var L := 10.0
	var prof := _hull(st, L, 3.4, 1.2, 0.3, 0.45, hull_col, Color(0.55, 0.15, 0.12), 0.85)
	_deck(st, prof, WHITE)
	LP.box(st, Transform3D(Basis(), Vector3(0, 0.75, 0)), Vector3(3.35, 0.15, L * 0.75), stripe)
	LP.box(st, Transform3D(Basis(), Vector3(0, 1.75, 0.3)), Vector3(2.6, 1.1, 4.5), WHITE)
	LP.box(st, Transform3D(Basis(), Vector3(0, 1.8, -1.98)), Vector3(2.4, 0.6, 0.08), GLASS)
	for x: float in [-1.31, 1.31]:
		LP.box(st, Transform3D(Basis(), Vector3(x, 1.85, 0.4)), Vector3(0.04, 0.5, 3.6), GLASS)
	LP.box(st, Transform3D(Basis(), Vector3(0, 2.4, 1.0)), Vector3(2.4, 0.12, 3.0), WHITE)  # flybridge
	LP.prism(st, Vector3(0, 2.4, 1.6), Vector3(0, 3.8, 1.8), 0.05, 0.04, 5, SPAR)
	return st.commit()


## Small coastal cargo ship (the kind that would carry island cargo), about 34 m.
static func freighter_mesh(hull_col := Color(0.62, 0.16, 0.13)) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var L := 34.0
	var prof := _hull(st, L, 8.0, 3.0, 0.8, 2.6, hull_col, Color(0.15, 0.15, 0.17), 0.95)
	_deck(st, prof, Color(0.40, 0.42, 0.40))
	LP.box(st, Transform3D(Basis(), Vector3(0, 6.0, 12.0)), Vector3(7.0, 6.0, 6.0), WHITE)  # superstructure
	LP.box(st, Transform3D(Basis(), Vector3(0, 8.4, 9.02)), Vector3(6.6, 0.8, 0.05), GLASS)
	LP.box(st, Transform3D(Basis(), Vector3(0, 9.6, 12.5)), Vector3(1.6, 1.8, 1.6), Color(0.15, 0.15, 0.17))  # funnel
	for z: float in [-9.0, -1.5]:  # hatch covers
		LP.box(st, Transform3D(Basis(), Vector3(0, 3.6, z)), Vector3(6.0, 0.8, 6.5), Color(0.25, 0.45, 0.30))
	LP.prism(st, Vector3(0, 3.2, 3.0), Vector3(0, 14.0, 3.0), 0.25, 0.18, 6, Color(0.95, 0.75, 0.15))  # derrick post
	LP.prism(st, Vector3(0, 4.0, 3.0), Vector3(0, 11.0, -8.0), 0.15, 0.1, 6, Color(0.95, 0.75, 0.15))
	return st.commit()
