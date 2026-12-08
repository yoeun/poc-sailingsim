@tool
class_name BoatMeshes
extends RefCounted
## Low poly moored boat meshes (ported from the proof of concept). Local space: −Z = bow,
## y = 0 = waterline.

const WHITE := Color(0.95, 0.95, 0.93)
const NAVY := Color(0.12, 0.18, 0.36)
const TEAK := Color(0.78, 0.66, 0.48)
const SPAR := Color(0.80, 0.80, 0.82)
const GLASS := Color(0.10, 0.12, 0.15)
const ANTIFOUL := Color(0.55, 0.15, 0.12)
const STATIONS: int = 8


static func material() -> StandardMaterial3D:
	return LowPoly.material(false, 0.6)


## Lofted hull. `dims` = (length, beam, freeboard, sheer), `depth` = hull depth below the
## waterline. Returns the station profiles (stern to bow) so callers can add a deck.
static func _hull(
	st: SurfaceTool,
	dims: Vector4,
	depth: float,
	hull_col: Color,
	bottom_col: Color,
	transom: float = 0.707
) -> Array[PackedVector3Array]:
	var length: float = dims.x
	var beam: float = dims.y
	var freeboard: float = dims.z
	var sheer: float = dims.w
	var profiles: Array[PackedVector3Array] = []
	var t0: float = asin(transom) / PI
	for i: int in STATIONS + 1:
		var t: float = float(i) / STATIONS  # 0 = stern, 1 = bow
		var z: float = length * 0.5 - length * t
		var b: float = beam * 0.5 * sin(PI * (t0 + (1.0 - t0) * t))
		var yd: float = freeboard + sheer * t * t
		var yb: float = -depth * sin(PI * (0.1 + 0.9 * t))
		profiles.append(
			PackedVector3Array(
				[
					Vector3(-b, yd, z),
					Vector3(-0.95 * b, 0.12, z),
					Vector3(-0.55 * b, yb * 0.8, z),
					Vector3(0, yb, z),
					Vector3(0.55 * b, yb * 0.8, z),
					Vector3(0.95 * b, 0.12, z),
					Vector3(b, yd, z)
				]
			)
		)
	for i: int in STATIONS:
		var a: PackedVector3Array = profiles[i]
		var c: PackedVector3Array = profiles[i + 1]
		for k: int in 6:
			var mid: Vector3 = (a[k] + a[k + 1] + c[k] + c[k + 1]) * 0.25
			var col: Color = bottom_col if mid.y < 0.08 else hull_col
			LowPoly.quad(st, a[k], a[k + 1], c[k + 1], c[k], col, Vector3(mid.x, mid.y - 0.3, 0))
	var tr: PackedVector3Array = profiles[0]
	var tc := Vector3(0, freeboard * 0.4, length * 0.5)
	for k: int in 6:
		LowPoly.tri(st, tc, tr[k], tr[k + 1], hull_col, Vector3.BACK)
	return profiles


static func _deck(st: SurfaceTool, profiles: Array[PackedVector3Array], col: Color) -> void:
	for i: int in profiles.size() - 1:
		var a: PackedVector3Array = profiles[i]
		var c: PackedVector3Array = profiles[i + 1]
		LowPoly.quad(st, a[0], a[6], c[6], c[0], col, Vector3.UP)


static func _b(st: SurfaceTool, pos: Vector3, size: Vector3, col: Color) -> void:
	LowPoly.box(st, Transform3D(Basis(), pos), size, col)


## Sloop, 9.75 m (32 ft): 3.3 m beam, 13.5 m mast, sail on the boom under a cover.
static func sloop_mesh(
	hull_col: Color = WHITE, sail_cover: Color = Color(0.20, 0.35, 0.55)
) -> ArrayMesh:
	var st: SurfaceTool = LowPoly.new_st()
	var length: float = 9.75
	var prof: Array[PackedVector3Array] = _hull(
		st, Vector4(length, 3.3, 0.85, 0.35), 0.55, hull_col, NAVY
	)
	_deck(st, prof, TEAK)
	_b(st, Vector3(0, -1.1, 0.3), Vector3(0.25, 1.3, 1.6), NAVY)
	_b(st, Vector3(0, -0.6, length * 0.5 - 0.7), Vector3(0.1, 1.0, 0.6), NAVY)
	_b(st, Vector3(0, 1.15, -0.4), Vector3(2.0, 0.6, 3.4), WHITE)
	for x: float in [-1.01, 1.01]:
		_b(st, Vector3(x, 1.2, -0.4), Vector3(0.03, 0.2, 2.4), GLASS)
	var mast := Vector3(0, 1.0, -1.6)
	LowPoly.prism(st, mast, mast + Vector3.UP * 13.5, 0.09, 0.07, 6, SPAR)
	LowPoly.prism(st, mast + Vector3(0, 1.3, 0), Vector3(0, 2.35, 3.4), 0.07, 0.07, 6, SPAR)
	LowPoly.prism(st, mast + Vector3(0, 1.5, 0.1), Vector3(0, 2.55, 3.2), 0.17, 0.12, 6, sail_cover)
	LowPoly.prism(
		st,
		mast + Vector3.UP * 13.4,
		Vector3(0, 1.2, -length * 0.5),
		0.015,
		0.015,
		4,
		Color(0.3, 0.3, 0.3)
	)
	return st.commit()


## Motor cruiser, about 10 m.
static func motorboat_mesh(hull_col: Color = WHITE, stripe: Color = NAVY) -> ArrayMesh:
	var st: SurfaceTool = LowPoly.new_st()
	var length: float = 10.0
	var prof: Array[PackedVector3Array] = _hull(
		st, Vector4(length, 3.4, 1.2, 0.3), 0.45, hull_col, ANTIFOUL, 0.85
	)
	_deck(st, prof, WHITE)
	_b(st, Vector3(0, 0.75, 0), Vector3(3.35, 0.15, length * 0.75), stripe)
	_b(st, Vector3(0, 1.75, 0.3), Vector3(2.6, 1.1, 4.5), WHITE)
	_b(st, Vector3(0, 1.8, -1.98), Vector3(2.4, 0.6, 0.08), GLASS)
	for x: float in [-1.31, 1.31]:
		_b(st, Vector3(x, 1.85, 0.4), Vector3(0.04, 0.5, 3.6), GLASS)
	_b(st, Vector3(0, 2.4, 1.0), Vector3(2.4, 0.12, 3.0), WHITE)  # flybridge
	LowPoly.prism(st, Vector3(0, 2.4, 1.6), Vector3(0, 3.8, 1.8), 0.05, 0.04, 5, SPAR)
	return st.commit()


## Mooring buoy: a white ball with an orange band.
static func mooring_buoy_mesh() -> ArrayMesh:
	var st: SurfaceTool = LowPoly.new_st()
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	LowPoly.blob(st, Vector3.UP * 0.1, Vector3(0.45, 0.4, 0.45), WHITE, rng, 0.05, 0.0)
	LowPoly.prism(st, Vector3.UP * 0.05, Vector3.UP * 0.2, 0.47, 0.47, 8, Color(0.95, 0.45, 0.15))
	return st.commit()


## Small coastal cargo ship (PoC), about 34 m: red hull, white superstructure aft, two green
## hatch covers and a yellow derrick.
static func freighter_mesh(hull_col: Color = Color(0.62, 0.16, 0.13)) -> ArrayMesh:
	var st: SurfaceTool = LowPoly.new_st()
	var prof: Array[PackedVector3Array] = _hull(
		st, Vector4(34.0, 8.0, 3.0, 0.8), 2.6, hull_col, Color(0.15, 0.15, 0.17), 0.95
	)
	_deck(st, prof, Color(0.40, 0.42, 0.40))
	_b(st, Vector3(0, 6.0, 12.0), Vector3(7.0, 6.0, 6.0), WHITE)  # superstructure
	_b(st, Vector3(0, 8.4, 9.02), Vector3(6.6, 0.8, 0.05), GLASS)
	_b(st, Vector3(0, 9.6, 12.5), Vector3(1.6, 1.8, 1.6), Color(0.15, 0.15, 0.17))  # funnel
	for z: float in [-9.0, -1.5]:  # hatch covers
		_b(st, Vector3(0, 3.6, z), Vector3(6.0, 0.8, 6.5), Color(0.25, 0.45, 0.30))
	var derrick := Color(0.95, 0.75, 0.15)
	LowPoly.prism(st, Vector3(0, 3.2, 3.0), Vector3(0, 14.0, 3.0), 0.25, 0.18, 6, derrick)
	LowPoly.prism(st, Vector3(0, 4.0, 3.0), Vector3(0, 11.0, -8.0), 0.15, 0.1, 6, derrick)
	return st.commit()
