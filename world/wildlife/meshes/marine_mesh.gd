class_name MarineMesh
extends RefCounted
## Low-poly marine animal meshes built in code (#61): reef fish (two colour variants),
## dolphin, sea turtle, manta, blacktip reef shark and humpback; #74 adds the harbour
## seal and the orca. #27 rebuilds the marine mammals (seal swimming and hauled out, orca
## male and female, humpback) with colour patterns per triangle and a far LOD each (build_far:
## the silhouette and colour blocks only). Bodies are lofted rings (nose
## toward −Z at z = −length / 2, tail at +length / 2, Y up), fins and wings are flat panels.
## Colours are vertex colours (stored linear); shaders/swim.gdshader shades the faces flat and
## bends the body. swim_uniforms() gives the matching shader uniforms per species.

enum Kind {
	FISH_SILVER, FISH_YELLOW, DOLPHIN, TURTLE, MANTA, SHARK, HUMPBACK, SEAL, ORCA, SEAL_HAULED
}

## Orca variants (#27): the adult male's tall straight fin, the females' and young's
## shorter curved one.
const VARIANT_MALE: int = 0
const VARIANT_FEMALE: int = 1

## Camera distance (m) where an animal switches from its near mesh to its far one (#27;
## beyond the telephoto stills' distances).
const LOD_SWITCH_M: Dictionary = {
	Kind.SEAL: 150.0,
	Kind.SEAL_HAULED: 400.0,
	Kind.ORCA: 450.0,
	Kind.HUMPBACK: 600.0,
}
## The LOD switch's fade margin, as a share of the switch distance.
const LOD_MARGIN: float = 0.05
## Triangle budgets per kind: [near max, far max] (#27).
const TRIANGLES: Dictionary = {
	Kind.SEAL: [300, 80],
	Kind.SEAL_HAULED: [300, 80],
	Kind.ORCA: [450, 130],
	Kind.HUMPBACK: [800, 220],
}

## Loft colour patterns: PLAIN = top to belly by height (#61), the others per triangle.
const PAT_PLAIN: int = 0
const PAT_ORCA: int = 1
const PAT_HUMPBACK: int = 2
const PAT_SEAL: int = 3

## Swim modes of shaders/swim.gdshader.
const MODE_LATERAL: int = 0
const MODE_VERTICAL: int = 1
const MODE_FLAP: int = 2

## Dolphin body rings: (z as a fraction of the length from the nose, half width, half height,
## y offset), widths and heights as fractions of the length.
const DOLPHIN_RINGS: Array[Vector4] = [
	Vector4(0.04, 0.018, 0.018, -0.005),
	Vector4(0.1, 0.035, 0.04, 0.0),
	Vector4(0.16, 0.06, 0.07, 0.01),
	Vector4(0.28, 0.08, 0.09, 0.01),
	Vector4(0.42, 0.08, 0.088, 0.008),
	Vector4(0.58, 0.065, 0.07, 0.005),
	Vector4(0.72, 0.045, 0.048, 0.0),
	Vector4(0.84, 0.025, 0.03, 0.0),
	Vector4(0.92, 0.014, 0.018, 0.0),
]
const SHARK_RINGS: Array[Vector4] = [
	Vector4(0.05, 0.03, 0.022, 0.0),
	Vector4(0.15, 0.06, 0.05, 0.004),
	Vector4(0.3, 0.075, 0.07, 0.006),
	Vector4(0.45, 0.07, 0.066, 0.004),
	Vector4(0.6, 0.055, 0.05, 0.002),
	Vector4(0.74, 0.035, 0.032, 0.0),
	Vector4(0.84, 0.02, 0.02, 0.0),
	Vector4(0.9, 0.012, 0.014, 0.0),
]
## Humpback (#27): a fuller, rounder body, the head flattish on top, the tail stock
## narrow and deep.
const WHALE_RINGS: Array[Vector4] = [
	Vector4(0.01, 0.03, 0.015, -0.02),
	Vector4(0.05, 0.065, 0.035, -0.02),
	Vector4(0.1, 0.09, 0.06, -0.02),
	Vector4(0.16, 0.11, 0.085, -0.015),
	Vector4(0.23, 0.125, 0.105, -0.01),
	Vector4(0.31, 0.13, 0.115, -0.005),
	Vector4(0.4, 0.125, 0.11, 0.0),
	Vector4(0.49, 0.11, 0.1, 0.004),
	Vector4(0.58, 0.09, 0.085, 0.006),
	Vector4(0.67, 0.068, 0.07, 0.008),
	Vector4(0.75, 0.048, 0.056, 0.008),
	Vector4(0.82, 0.032, 0.042, 0.006),
	Vector4(0.88, 0.02, 0.028, 0.003),
	Vector4(0.93, 0.013, 0.018, 0.0),
]
const WHALE_FAR_RINGS: Array[Vector4] = [
	Vector4(0.02, 0.05, 0.025, -0.02),
	Vector4(0.1, 0.09, 0.06, -0.02),
	Vector4(0.23, 0.125, 0.105, -0.01),
	Vector4(0.4, 0.125, 0.11, 0.0),
	Vector4(0.58, 0.09, 0.085, 0.006),
	Vector4(0.75, 0.048, 0.056, 0.008),
	Vector4(0.88, 0.02, 0.028, 0.003),
]
## Orca (#27): a blunt rounded head (no beak), a robust body, a deep narrow tail stock.
const ORCA_RINGS: Array[Vector4] = [
	Vector4(0.02, 0.03, 0.026, -0.004),
	Vector4(0.06, 0.058, 0.054, 0.0),
	Vector4(0.11, 0.083, 0.078, 0.004),
	Vector4(0.16, 0.098, 0.094, 0.008),
	Vector4(0.22, 0.108, 0.104, 0.01),
	Vector4(0.3, 0.115, 0.11, 0.01),
	Vector4(0.39, 0.115, 0.11, 0.01),
	Vector4(0.49, 0.105, 0.102, 0.008),
	Vector4(0.59, 0.086, 0.088, 0.006),
	Vector4(0.69, 0.062, 0.072, 0.004),
	Vector4(0.79, 0.038, 0.056, 0.0),
	Vector4(0.87, 0.022, 0.038, 0.0),
	Vector4(0.93, 0.013, 0.022, 0.0),
]
const ORCA_FAR_RINGS: Array[Vector4] = [
	Vector4(0.03, 0.04, 0.035, -0.002),
	Vector4(0.16, 0.098, 0.094, 0.008),
	Vector4(0.34, 0.115, 0.11, 0.01),
	Vector4(0.55, 0.095, 0.095, 0.007),
	Vector4(0.74, 0.05, 0.064, 0.002),
	Vector4(0.9, 0.018, 0.03, 0.0),
]
## Harbour seal swimming (#27): a round head with a short muzzle, a neck, a plump body.
const SEAL_RINGS: Array[Vector4] = [
	Vector4(0.02, 0.025, 0.022, 0.02),
	Vector4(0.05, 0.04, 0.036, 0.022),
	Vector4(0.08, 0.056, 0.055, 0.03),
	Vector4(0.12, 0.07, 0.068, 0.03),
	Vector4(0.17, 0.066, 0.064, 0.025),
	Vector4(0.22, 0.06, 0.062, 0.02),
	Vector4(0.32, 0.1, 0.098, 0.01),
	Vector4(0.45, 0.13, 0.12, 0.0),
	Vector4(0.6, 0.125, 0.11, 0.0),
	Vector4(0.73, 0.09, 0.075, 0.0),
	Vector4(0.82, 0.055, 0.048, 0.0),
	Vector4(0.88, 0.035, 0.032, 0.0),
	Vector4(0.92, 0.022, 0.022, 0.0),
]
const SEAL_FAR_RINGS: Array[Vector4] = [
	Vector4(0.04, 0.036, 0.032, 0.022),
	Vector4(0.12, 0.07, 0.068, 0.03),
	Vector4(0.22, 0.06, 0.062, 0.02),
	Vector4(0.45, 0.13, 0.12, 0.0),
	Vector4(0.73, 0.09, 0.075, 0.0),
	Vector4(0.9, 0.03, 0.028, 0.0),
]
## Harbour seal hauled out (#27): the banana pose, the belly on the rock (y = 0 at the
## lowest point) and the head and hind flippers raised.
const HAULED_RINGS: Array[Vector4] = [
	Vector4(0.02, 0.022, 0.02, 0.27),
	Vector4(0.05, 0.038, 0.034, 0.265),
	Vector4(0.08, 0.054, 0.052, 0.255),
	Vector4(0.12, 0.068, 0.066, 0.24),
	Vector4(0.17, 0.064, 0.064, 0.21),
	Vector4(0.23, 0.07, 0.072, 0.16),
	Vector4(0.32, 0.11, 0.1, 0.105),
	Vector4(0.45, 0.14, 0.11, 0.11),
	Vector4(0.6, 0.135, 0.1, 0.1),
	Vector4(0.73, 0.095, 0.072, 0.09),
	Vector4(0.82, 0.06, 0.05, 0.095),
	Vector4(0.88, 0.035, 0.032, 0.11),
	Vector4(0.92, 0.022, 0.022, 0.125),
]
const HAULED_FAR_RINGS: Array[Vector4] = [
	Vector4(0.04, 0.034, 0.03, 0.267),
	Vector4(0.12, 0.068, 0.066, 0.24),
	Vector4(0.23, 0.07, 0.072, 0.16),
	Vector4(0.45, 0.14, 0.11, 0.11),
	Vector4(0.73, 0.095, 0.072, 0.09),
	Vector4(0.9, 0.03, 0.028, 0.115),
]
const SHELL_RINGS: Array[Vector4] = [
	Vector4(0.12, 0.12, 0.05, 0.02),
	Vector4(0.22, 0.25, 0.09, 0.03),
	Vector4(0.4, 0.3, 0.11, 0.035),
	Vector4(0.6, 0.28, 0.1, 0.03),
	Vector4(0.78, 0.18, 0.07, 0.02),
	Vector4(0.88, 0.08, 0.04, 0.015),
]


## Length (m), colours and swim shape of each kind. `scale` is SpeciesData.display_scale.
static func params(kind: Kind, scale: float = 1.0) -> Dictionary:
	match kind:
		Kind.FISH_SILVER:
			return {
				"length": 0.12 * scale,
				"top": Color(0.12, 0.2, 0.36),
				"belly": Color(0.86, 0.9, 0.94),
				"fin": Color(0.35, 0.47, 0.62),
			}
		Kind.FISH_YELLOW:
			return {
				"length": 0.12 * scale,
				"top": Color(1.0, 0.82, 0.05),
				"belly": Color(1.0, 0.95, 0.6),
				"fin": Color(1.0, 0.72, 0.1),
			}
		Kind.DOLPHIN:
			return {
				"length": 2.5 * scale,
				"top": Color(0.42, 0.46, 0.53),
				"belly": Color(0.82, 0.84, 0.86),
				"fin": Color(0.34, 0.38, 0.44),
			}
		Kind.TURTLE:
			return {
				"length": 1.0 * scale,
				"top": Color(0.4, 0.33, 0.18),
				"belly": Color(0.85, 0.78, 0.55),
				"fin": Color(0.45, 0.47, 0.3),
				"skin": Color(0.52, 0.52, 0.36),
			}
		Kind.MANTA:
			return {
				"length": 4.0 * scale,  # wingspan
				"top": Color(0.07, 0.07, 0.09),
				"belly": Color(0.93, 0.93, 0.9),
				"fin": Color(0.1, 0.1, 0.12),
			}
		Kind.SEAL, Kind.SEAL_HAULED:
			return {
				"length": 1.6 * scale,
				"top": Color(0.33, 0.33, 0.31),  # mottled grey ...
				"brown": Color(0.33, 0.29, 0.24),  # ... and grey-brown
				"back": Color(0.2, 0.2, 0.19),
				"side": Color(0.42, 0.41, 0.38),
				"belly": Color(0.7, 0.68, 0.62),
				"muzzle": Color(0.42, 0.4, 0.37),
				"spot": Color(0.14, 0.14, 0.14),
				"eye": Color(0.03, 0.03, 0.03),
				"fin": Color(0.3, 0.29, 0.27),
				"fin_edge": Color(0.12, 0.12, 0.12),
			}
		Kind.ORCA:
			return {
				"length": 7.0 * scale,
				"top": Color(0.025, 0.025, 0.03),
				"belly": Color(0.95, 0.95, 0.94),
				"fin": Color(0.025, 0.025, 0.03),
				"saddle": Color(0.52, 0.54, 0.57),
			}
		Kind.SHARK:
			return {
				"length": 1.6 * scale,
				"top": Color(0.52, 0.53, 0.52),
				"belly": Color(0.9, 0.9, 0.88),
				"fin": Color(0.5, 0.51, 0.5),
				"tip": Color(0.05, 0.05, 0.06),
			}
	return {
		"length": 13.0 * scale,
		"top": Color(0.11, 0.12, 0.13),
		"flank": Color(0.23, 0.24, 0.27),
		"belly": Color(0.32, 0.33, 0.35),
		"fin": Color(0.92, 0.92, 0.9),
		"knob": Color(0.06, 0.06, 0.07),
		"fluke_under": Color(0.94, 0.94, 0.92),
	}


## shaders/swim.gdshader uniforms matching the mesh: mode, body_len, amp, waves, half_span,
## flap_start.
static func swim_uniforms(kind: Kind, scale: float = 1.0) -> Dictionary:
	var length: float = float(params(kind, scale)["length"])
	match kind:
		Kind.FISH_SILVER, Kind.FISH_YELLOW:
			return _u(MODE_LATERAL, length, 0.12, 0.9, 0.0, 0.0)
		Kind.DOLPHIN:
			return _u(MODE_VERTICAL, length, 0.06, 0.6, 0.0, 0.0)
		Kind.TURTLE:
			return _u(MODE_FLAP, length, 0.5, 0.6, length * 0.75, length * 0.27)
		Kind.MANTA:
			return _u(MODE_FLAP, length, 0.22, 0.8, length * 0.5, length * 0.07)
		Kind.SHARK:
			return _u(MODE_LATERAL, length, 0.09, 0.8, 0.0, 0.0)
		Kind.SEAL, Kind.SEAL_HAULED:
			return _u(MODE_LATERAL, length, 0.07, 0.6, 0.0, 0.0)
		Kind.ORCA:
			return _u(MODE_VERTICAL, length, 0.05, 0.6, 0.0, 0.0)
	return _u(MODE_VERTICAL, length, 0.05, 0.5, 0.0, 0.0)


static func _u(
	mode: int, length: float, amp: float, waves: float, span: float, start: float
) -> Dictionary:
	return {
		"mode": mode,
		"body_len": length,
		"amp": amp,
		"waves": waves,
		"half_span": maxf(span, 0.001),
		"flap_start": start,
	}


## The near mesh. variant: VARIANT_MALE or VARIANT_FEMALE (orcas only).
static func build(kind: Kind, scale: float = 1.0, variant: int = VARIANT_MALE) -> ArrayMesh:
	return _build(kind, scale, variant, false)


## The far LOD (#27): the silhouette and colour blocks only, at most about 30% of the near
## mesh's triangles, the same bounding box. Kinds without one get their near mesh.
static func build_far(kind: Kind, scale: float = 1.0, variant: int = VARIANT_MALE) -> ArrayMesh:
	return _build(kind, scale, variant, LOD_SWITCH_M.has(kind))


static func _build(kind: Kind, scale: float, variant: int, far: bool) -> ArrayMesh:
	var p: Dictionary = params(kind, scale)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	match kind:
		Kind.FISH_SILVER, Kind.FISH_YELLOW:
			_fish(st, p)
		Kind.DOLPHIN:
			_dolphin(st, p)
		Kind.TURTLE:
			_turtle(st, p)
		Kind.MANTA:
			_manta(st, p)
		Kind.SHARK:
			_shark(st, p)
		Kind.SEAL:
			_seal(st, p, far)
		Kind.SEAL_HAULED:
			_seal_hauled(st, p, far)
		Kind.ORCA:
			_orca(st, p, variant, far)
		_:
			_humpback(st, p, far)
	return st.commit()


## Draws `near` up to switch_m (camera distance) and `far` beyond it (to far_end_m, 0 = no end),
## fading over a short margin (#27).
static func set_lod(
	near: GeometryInstance3D, far: GeometryInstance3D, switch_m: float, far_end_m: float = 0.0
) -> void:
	var margin: float = switch_m * LOD_MARGIN
	near.visibility_range_end = switch_m
	near.visibility_range_end_margin = margin
	near.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	far.visibility_range_begin = switch_m
	far.visibility_range_begin_margin = margin
	far.visibility_range_end = far_end_m
	far.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF


static func triangle_count(mesh: ArrayMesh) -> int:
	var arr: Array = mesh.surface_get_arrays(0)
	return (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3


# ---------------------------------------------------------------- species


static func _fish(st: SurfaceTool, p: Dictionary) -> void:
	var length: float = p["length"]
	var rings: Array[Vector4] = [
		Vector4(0.3, 0.09, 0.15, 0.0),
		Vector4(0.62, 0.065, 0.1, 0.0),
	]
	_loft(st, p, rings, 4, 0.0, 0.82)
	var z0: float = length * (0.82 - 0.5)
	var z1: float = length * 0.5
	var fin: Color = p["fin"]
	_tri(
		st,
		Vector3(0.0, 0.0, z0),
		Vector3(0.0, length * 0.13, z1),
		Vector3(0.0, 0.0, z1 - length * 0.05),
		fin
	)
	_tri(
		st,
		Vector3(0.0, 0.0, z0),
		Vector3(0.0, 0.0, z1 - length * 0.05),
		Vector3(0.0, -length * 0.13, z1),
		fin
	)
	var zd: float = length * (0.35 - 0.5)
	_tri(
		st,
		Vector3(0.0, length * 0.13, zd),
		Vector3(0.0, length * 0.2, zd + length * 0.12),
		Vector3(0.0, length * 0.1, zd + length * 0.3),
		fin
	)
	_tri(
		st,
		Vector3(0.0, -length * 0.13, zd + length * 0.1),
		Vector3(0.0, -length * 0.17, zd + length * 0.2),
		Vector3(0.0, -length * 0.09, zd + length * 0.3),
		fin
	)


static func _dolphin(st: SurfaceTool, p: Dictionary) -> void:
	var length: float = p["length"]
	_loft(st, p, DOLPHIN_RINGS, 10, 0.0, 0.97)
	var fin: Color = p["fin"]
	# Dorsal fin, swept back.
	_quad(
		st,
		_at(length, 0.0, 0.08, 0.4),
		_at(length, 0.0, 0.2, 0.55),
		_at(length, 0.0, 0.18, 0.58),
		_at(length, 0.0, 0.07, 0.56),
		fin
	)
	# Pectoral fins, down and back.
	for s: float in [-1.0, 1.0]:
		_quad(
			st,
			_at(length, s * 0.06, -0.04, 0.24),
			_at(length, s * 0.15, -0.09, 0.34),
			_at(length, s * 0.14, -0.09, 0.37),
			_at(length, s * 0.06, -0.05, 0.31),
			fin
		)
	# Flukes, horizontal.
	for s: float in [-1.0, 1.0]:
		_tri(
			st,
			_at(length, 0.0, 0.0, 0.9),
			_at(length, s * 0.16, 0.0, 1.02),
			_at(length, s * 0.12, 0.0, 1.05),
			fin
		)
		_tri(
			st,
			_at(length, 0.0, 0.0, 0.9),
			_at(length, s * 0.12, 0.0, 1.05),
			_at(length, s * 0.03, 0.0, 1.0),
			fin
		)
		_tri(
			st,
			_at(length, 0.0, 0.0, 0.9),
			_at(length, s * 0.03, 0.0, 1.0),
			_at(length, 0.0, 0.0, 0.99),
			fin
		)


static func _shark(st: SurfaceTool, p: Dictionary) -> void:
	var length: float = p["length"]
	_loft(st, p, SHARK_RINGS, 8, 0.0, 0.94)
	var fin: Color = p["fin"]
	var tip: Color = p["tip"]
	# First dorsal fin (tall, black tip), second dorsal.
	_tri3(
		st,
		_at(length, 0.0, 0.06, 0.32),
		_at(length, 0.0, 0.2, 0.47),
		_at(length, 0.0, 0.06, 0.5),
		fin,
		tip,
		fin
	)
	_tri3(
		st,
		_at(length, 0.0, 0.06, 0.32),
		_at(length, 0.0, 0.17, 0.44),
		_at(length, 0.0, 0.2, 0.47),
		fin,
		fin,
		tip
	)
	_tri(
		st,
		_at(length, 0.0, 0.03, 0.72),
		_at(length, 0.0, 0.07, 0.77),
		_at(length, 0.0, 0.03, 0.8),
		fin
	)
	# Pectoral fins with black tips.
	for s: float in [-1.0, 1.0]:
		_tri3(
			st,
			_at(length, s * 0.06, -0.03, 0.26),
			_at(length, s * 0.22, -0.08, 0.42),
			_at(length, s * 0.06, -0.04, 0.38),
			fin,
			tip,
			fin
		)
	# Tail: the upper lobe longer (heterocercal), black-tipped.
	_tri3(
		st,
		_at(length, 0.0, 0.01, 0.86),
		_at(length, 0.0, 0.17, 1.04),
		_at(length, 0.0, 0.0, 0.95),
		fin,
		tip,
		fin
	)
	_tri3(
		st,
		_at(length, 0.0, -0.01, 0.88),
		_at(length, 0.0, 0.0, 0.95),
		_at(length, 0.0, -0.1, 0.99),
		fin,
		fin,
		tip
	)
	_tri(
		st,
		_at(length, 0.0, 0.17, 1.04),
		_at(length, 0.0, 0.1, 1.04),
		_at(length, 0.0, 0.0, 0.95),
		tip
	)


## Humpback (#27): a full rounded body, a flattish head with tubercles, a small dorsal
## hump on a low ridge toward the tail, long white flippers with a scalloped edge, flukes dark on
## top and white, patterned, underneath.
static func _humpback(st: SurfaceTool, p: Dictionary, far: bool) -> void:
	var length: float = p["length"]
	var rings: Array[Vector4] = WHALE_FAR_RINGS if far else WHALE_RINGS
	_loft(st, p, rings, 10 if far else 18, 0.0, 0.98, true, PAT_HUMPBACK)
	var fin: Color = p["fin"]
	var top: Color = p["top"]
	# The dorsal hump and its small fin.
	var hump: Array[Vector3] = [
		_at(length, 0.0, 0.07, 0.61),
		_at(length, 0.0, 0.068, 0.71),
		_at(length, 0.0, 0.102, 0.685),
		_at(length, 0.0, 0.102, 0.685),
	]
	_fin(st, hump, Vector3.RIGHT, 0.0 if far else 0.012 * length, top)
	if not far:
		# The knuckles along the tail stock's ridge.
		for z: float in [0.76, 0.81, 0.86]:
			var y: float = _ring_top(rings, z, 0.0)
			_tri(
				st,
				_at(length, 0.0, y - 0.002, z - 0.018),
				_at(length, 0.0, y + 0.01, z),
				_at(length, 0.0, y - 0.002, z + 0.012),
				top
			)
		# Tubercles (knobs) on the head.
		var knob: Color = p["knob"]
		var knobs: Array[Vector2] = [
			Vector2(0.0, 0.03),
			Vector2(0.012, 0.06),
			Vector2(-0.012, 0.06),
			Vector2(0.026, 0.1),
			Vector2(-0.026, 0.1),
			Vector2(0.0, 0.12),
			Vector2(0.03, 0.15),
			Vector2(-0.03, 0.15),
		]
		for k: Vector2 in knobs:
			var y: float = _ring_top(rings, k.y, k.x)
			var apex: Vector3 = _at(length, k.x, y + 0.008, k.y)
			var base: Array[Vector3] = []
			for j: int in 3:
				var a: float = TAU * float(j) / 3.0
				base.append(_at(length, k.x + 0.009 * cos(a), y - 0.002, k.y + 0.009 * sin(a)))
			for j: int in 3:
				_tri(st, base[j], base[(j + 1) % 3], apex, knob)
	# Long pectoral fins (a third of the body), white, angled down and back, scalloped edge.
	for s: float in [-1.0, 1.0]:
		var prev_a: Vector3 = _at(length, s * 0.1, -0.05, 0.22)
		var prev_b: Vector3 = _at(length, s * 0.1, -0.05, 0.3)
		var n: int = 1 if far else 5
		for k: int in n:
			var f: float = float(k + 1) / float(n)
			var chord: float = lerpf(0.08, 0.02, f) * (1.0 if k % 2 == 0 else 0.85)
			var a: Vector3 = _at(length, s * (0.1 + 0.3 * f), -0.05 - 0.12 * f, 0.22 + 0.16 * f)
			var b: Vector3 = a + Vector3(0.0, 0.0, chord * length)
			_quad(st, prev_a, a, b, prev_b, fin)
			prev_a = a
			prev_b = b
	# Flukes: wide, notched, a serrated trailing edge; a dark top layer and a white underside
	# (dark at the tips and in a patch).
	var under: Color = p["fluke_under"]
	var e: Vector3 = Vector3.UP * 0.004 * length
	for s: float in [-1.0, 1.0]:
		var c: Vector3 = _at(length, 0.0, 0.0, 0.92)
		var lead1: Vector3 = _at(length, s * 0.08, 0.0, 0.935)
		var lead2: Vector3 = _at(length, s * 0.18, 0.0, 0.97)
		var tip_pt: Vector3 = _at(length, s * 0.25, 0.0, 1.02)
		var trail2: Vector3 = _at(length, s * 0.18, 0.0, 1.035)
		var trail1: Vector3 = _at(length, s * 0.08, 0.0, 1.03)
		var notch: Vector3 = _at(length, 0.0, 0.0, 1.0)
		var tris: Array = (
			[[c, lead2, tip_pt, under], [c, tip_pt, trail2, top], [c, trail2, notch, under]]
			if far
			else [
				[c, lead1, trail1, under],
				[lead1, lead2, trail2, under],
				[lead1, trail2, trail1, top],
				[lead2, tip_pt, trail2, top],
				[c, trail1, notch, under],
			]
		)
		for t: Array in tris:
			_tri_facing(st, t[0] + e, t[1] + e, t[2] + e, top, true)
			_tri_facing(st, t[0] - e, t[1] - e, t[2] - e, t[3], false)


## Harbour seal swimming (#27): a round head with a short muzzle, dark eyes and nostrils,
## no ears, a neck, a plump mottled body, fore flippers with a dark edge, the hind flippers.
static func _seal(st: SurfaceTool, p: Dictionary, far: bool) -> void:
	_loft(st, p, SEAL_FAR_RINGS if far else SEAL_RINGS, 6 if far else 10, 0.0, 0.94, true, PAT_SEAL)
	_seal_flippers(st, p, 0.0, far)


## Harbour seal hauled out (#27): the banana pose, the belly on the rock (y = 0), the head
## and the hind flippers raised.
static func _seal_hauled(st: SurfaceTool, p: Dictionary, far: bool) -> void:
	var rings: Array[Vector4] = HAULED_FAR_RINGS if far else HAULED_RINGS
	_loft(st, p, rings, 6 if far else 10, 0.0, 0.94, true, PAT_SEAL)
	_seal_flippers(st, p, 1.0, far)


## Fore flippers (down and back swimming, resting on the rock hauled out) and the hind flippers
## (a fan pointing back, raised hauled out).
static func _seal_flippers(st: SurfaceTool, p: Dictionary, hauled: float, far: bool) -> void:
	var length: float = p["length"]
	var fin: Color = p["fin"]
	var edge: Color = p["fin_edge"]
	var y0: float = lerpf(0.0, 0.11, hauled)
	var y1: float = lerpf(0.0, 0.2, hauled)
	for s: float in [-1.0, 1.0]:
		_tri3(
			st,
			_at(length, s * 0.09, lerpf(-0.07, 0.03, hauled), 0.3),
			_at(length, s * lerpf(0.12, 0.19, hauled), lerpf(-0.1, 0.0, hauled), 0.44),
			_at(length, s * 0.09, lerpf(-0.08, 0.02, hauled), 0.4),
			fin,
			edge,
			fin
		)
		var base: Vector3 = _at(length, s * 0.015, y0, 0.88)
		var mid: Vector3 = _at(length, s * 0.1, lerpf(y0, y1, 0.85), 0.985)
		_tri3(st, base, _at(length, s * 0.02, y1, 1.0), mid, fin, edge, edge)
		if not far:
			_tri3(st, base, mid, _at(length, s * 0.12, lerpf(y0, y1, 0.6), 0.95), fin, edge, edge)


## Orca (#27): a glossy black body with a blunt rounded head, the white eye patch, chin,
## belly and flank lobe and the grey saddle in their places (the PAT_ORCA loft), black paddle
## flippers and flukes. The male's dorsal fin is tall (1.8 m of 7 m) and straight, the female's
## and young's half that and curved back.
static func _orca(st: SurfaceTool, p: Dictionary, variant: int, far: bool) -> void:
	var length: float = p["length"]
	_loft(st, p, ORCA_FAR_RINGS if far else ORCA_RINGS, 8 if far else 14, 0.0, 0.97, true, PAT_ORCA)
	var fin: Color = p["fin"]
	var dorsal: Array[Vector3] = []
	if variant == VARIANT_MALE:
		dorsal = [
			_at(length, 0.0, 0.1, 0.37),
			_at(length, 0.0, 0.1, 0.53),
			_at(length, 0.0, 0.357, 0.47),
			_at(length, 0.0, 0.357, 0.47),
		]
	else:
		dorsal = [_at(length, 0.0, 0.1, 0.4), _at(length, 0.0, 0.1, 0.51)]
		if not far:
			dorsal.append_array([_at(length, 0.0, 0.145, 0.435), _at(length, 0.0, 0.14, 0.505)])
		dorsal.append_array([_at(length, 0.0, 0.19, 0.48), _at(length, 0.0, 0.18, 0.51)])
		dorsal.append_array([_at(length, 0.0, 0.225, 0.535), _at(length, 0.0, 0.225, 0.535)])
	_fin(st, dorsal, Vector3.RIGHT, 0.0 if far else 0.025 * length, fin)
	for s: float in [-1.0, 1.0]:
		var pec: Array[Vector3] = [
			_at(length, s * 0.08, -0.06, 0.2), _at(length, s * 0.08, -0.06, 0.27)
		]
		if not far:
			pec.append_array([_at(length, s * 0.15, -0.1, 0.24), _at(length, s * 0.15, -0.1, 0.31)])
		pec.append_array([_at(length, s * 0.2, -0.12, 0.29), _at(length, s * 0.19, -0.12, 0.32)])
		_fin(st, pec, Vector3.UP, 0.0, fin)
		var c: Vector3 = _at(length, 0.0, 0.0, 0.9)
		var lead: Vector3 = _at(length, s * 0.1, 0.0, 0.93)
		var tip_pt: Vector3 = _at(length, s * 0.17, 0.0, 1.0)
		var trail: Vector3 = _at(length, s * 0.1, 0.0, 1.01)
		_tri(st, c, lead, tip_pt, fin)
		_tri(st, c, tip_pt, trail, fin)
		if not far:
			_tri(st, c, trail, _at(length, 0.0, 0.0, 0.985), fin)


static func _turtle(st: SurfaceTool, p: Dictionary) -> void:
	var length: float = p["length"]
	# Shell: a flattened dome (the loft's lower half is the plastron).
	_loft(st, p, SHELL_RINGS, 8, 0.05, 0.95)
	var skin: Color = p["skin"]
	var fin: Color = p["fin"]
	# Head and neck: a small loft in front of the shell.
	var head: Dictionary = {"length": length, "top": skin, "belly": p["belly"]}
	var head_rings: Array[Vector4] = [
		Vector4(-0.1, 0.035, 0.03, 0.03),
		Vector4(-0.02, 0.06, 0.045, 0.03),
		Vector4(0.08, 0.05, 0.04, 0.025),
	]
	_loft(st, head, head_rings, 6, -0.16, 1.0, false)
	# Front flippers: long, swept back; rear flippers: small paddles.
	for s: float in [-1.0, 1.0]:
		_quad(
			st,
			_at(length, s * 0.24, 0.0, 0.2),
			_at(length, s * 0.52, -0.01, 0.38),
			_at(length, s * 0.56, -0.01, 0.48),
			_at(length, s * 0.26, 0.0, 0.34),
			fin
		)
		_tri(
			st,
			_at(length, s * 0.24, 0.0, 0.2),
			_at(length, s * 0.4, 0.0, 0.24),
			_at(length, s * 0.52, -0.01, 0.38),
			fin
		)
		_quad(
			st,
			_at(length, s * 0.16, -0.01, 0.78),
			_at(length, s * 0.28, -0.02, 0.86),
			_at(length, s * 0.24, -0.02, 0.94),
			_at(length, s * 0.12, -0.01, 0.88),
			fin
		)
	_tri(
		st,
		_at(length, -0.03, 0.0, 0.92),
		_at(length, 0.0, 0.0, 1.02),
		_at(length, 0.03, 0.0, 0.92),
		skin
	)


## Manta: a planform with a top (black) and an underside (white) surface meeting at the
## leading and trailing edges; thin, so the wings flap as plates. length = wingspan.
static func _manta(st: SurfaceTool, p: Dictionary) -> void:
	var span: float = p["length"]
	var half: float = span * 0.5
	var top: Color = p["top"]
	var belly: Color = p["belly"]
	var fin: Color = p["fin"]
	const N: int = 7
	for s: float in [-1.0, 1.0]:
		var prev: Array[Vector3] = _manta_station(0.0, span)
		for k: int in N:
			var f: float = float(k + 1) / float(N)
			var cur: Array[Vector3] = _manta_station(s * half * f, span)
			# top: le, mid_top, te; bottom: le, mid_bottom, te
			_quad(st, prev[0], cur[0], cur[1], prev[1], top)
			_quad(st, prev[1], cur[1], cur[2], prev[2], top)
			_quad(st, prev[0], prev[3], cur[3], cur[0], belly)
			_quad(st, prev[3], prev[2], cur[2], cur[3], belly)
			prev = cur
		# Cephalic fins, curled forward.
		var cx: float = s * span * 0.07
		_quad(
			st,
			Vector3(cx, 0.0, -span * 0.16),
			Vector3(cx + s * span * 0.03, 0.0, -span * 0.16),
			Vector3(cx + s * span * 0.025, -span * 0.02, -span * 0.25),
			Vector3(cx, -span * 0.02, -span * 0.24),
			fin
		)
	# Whip tail.
	_tri(
		st,
		Vector3(-span * 0.015, 0.0, span * 0.2),
		Vector3(span * 0.015, 0.0, span * 0.2),
		Vector3(0.0, 0.0, span * 0.55),
		fin
	)
	_tri(
		st,
		Vector3(0.0, span * 0.01, span * 0.2),
		Vector3(0.0, -span * 0.01, span * 0.2),
		Vector3(0.0, 0.0, span * 0.55),
		fin
	)


## [leading edge, top mid, trailing edge, bottom mid] at span position x (m).
static func _manta_station(x: float, span: float) -> Array[Vector3]:
	var f: float = absf(x) / (span * 0.5)
	var le_z: float = lerpf(-0.17, 0.05, pow(f, 0.8)) * span
	var te_z: float = lerpf(0.2, 0.08, pow(f, 1.4)) * span
	var thick: float = lerpf(0.06, 0.004, pow(f, 0.6)) * span
	var mid_z: float = lerpf(le_z, te_z, 0.4)
	return [
		Vector3(x, 0.0, le_z),
		Vector3(x, thick * 0.6, mid_z),
		Vector3(x, 0.0, te_z),
		Vector3(x, -thick * 0.4, mid_z),
	]


# ---------------------------------------------------------------- builders


## Lofts elliptical rings along the body: a nose point at z_nose (fraction of the length), the
## rings, a tail point at z_tail (no tail point when `tail` is false). PAT_PLAIN: faces on the
## upper half take the top colour, the lower half the belly colour; the other patterns colour each
## triangle (#27).
static func _loft(
	st: SurfaceTool,
	p: Dictionary,
	rings: Array[Vector4],
	sides: int,
	z_nose: float,
	z_tail: float,
	tail: bool = true,
	pattern: int = PAT_PLAIN
) -> void:
	var length: float = p["length"]
	var vs: PackedFloat32Array = []
	for k: int in sides:
		vs.append(sin(TAU * float(k) / float(sides) + PI * 0.5))
	var pts: Array = []
	for r: Vector4 in rings:
		var ring: Array[Vector3] = []
		for k: int in sides:
			var a: float = TAU * float(k) / float(sides) + PI * 0.5
			ring.append(Vector3(cos(a) * r.y, sin(a) * r.z + r.w, r.x - 0.5) * length)
		pts.append(ring)
	var first: Vector4 = rings[0]
	var last: Vector4 = rings[rings.size() - 1]
	var nose := Vector3(0.0, first.w, z_nose - 0.5) * length
	var tail_pt := Vector3(0.0, last.w, z_tail - 0.5) * length
	var r0: Array[Vector3] = pts[0]
	var rn: Array[Vector3] = pts[pts.size() - 1]
	for k: int in sides:
		var k1: int = (k + 1) % sides
		if pattern != PAT_PLAIN:
			var vc: float = (vs[k] + vs[k1]) * 0.5
			_ptri(st, p, pattern, nose, r0[k1], r0[k], vc)
			if tail:
				_ptri(st, p, pattern, tail_pt, rn[k], rn[k1], vc)
			continue
		_tri(st, nose, r0[k1], r0[k], _side_color(p, r0[k], r0[k1], first.w * length))
		if tail:
			_tri(st, tail_pt, rn[k], rn[k1], _side_color(p, rn[k], rn[k1], last.w * length))
	for i: int in pts.size() - 1:
		var a: Array[Vector3] = pts[i]
		var b: Array[Vector3] = pts[i + 1]
		var yc: float = (rings[i].w + rings[i + 1].w) * 0.5 * length
		for k: int in sides:
			var k1: int = (k + 1) % sides
			if pattern != PAT_PLAIN:
				_ptri(st, p, pattern, a[k], a[k1], b[k1], (vs[k] + 2.0 * vs[k1]) / 3.0)
				_ptri(st, p, pattern, a[k], b[k1], b[k], (2.0 * vs[k] + vs[k1]) / 3.0)
				continue
			var col: Color = _side_color(p, a[k], a[k1], yc)
			_tri(st, a[k], a[k1], b[k1], col)
			_tri(st, a[k], b[k1], b[k], col)


static func _side_color(p: Dictionary, a: Vector3, b: Vector3, yc: float) -> Color:
	var up: float = (a.y + b.y) * 0.5 - yc
	var top: Color = p["top"]
	var belly: Color = p["belly"]
	var half_h: float = maxf(absf(a.y - yc), absf(b.y - yc)) + 1e-6
	return top.lerp(belly, smoothstep(0.1, -0.5, up / half_h))


static func _quad(
	st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color
) -> void:
	_tri(st, a, b, c, col)
	_tri(st, a, c, d, col)


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	_tri3(st, a, b, c, col, col, col)


## One triangle with a colour per corner (the shader shades it flat, both sides).
static func _tri3(
	st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, ca: Color, cb: Color, cc: Color
) -> void:
	var n: Vector3 = (b - a).cross(c - a)
	if n.length_squared() < 1e-16:
		return
	n = n.normalized()
	var cols: Array[Color] = [ca, cb, cc]
	var vs: Array[Vector3] = [a, b, c]
	for i: int in 3:
		st.set_color(cols[i].srgb_to_linear())
		st.set_normal(n)
		st.add_vertex(vs[i])


## A point given as fractions of the body length: x, y, and z from the nose (0) to the tail (1).
static func _at(length: float, x: float, y: float, zf: float) -> Vector3:
	return Vector3(x, y, zf - 0.5) * length


## A fin from its root to its tip: `edge` holds [leading, trailing] point pairs from the root out
## (the tip pair may coincide). t = 0: a flat panel; t > 0: a thin solid t m thick at the root
## (across `side`), tapering to an edge at the tip.
static func _fin(
	st: SurfaceTool, edge: Array[Vector3], side: Vector3, t: float, col: Color
) -> void:
	var n: int = edge.size() / 2
	for i: int in n - 1:
		var l0: Vector3 = edge[2 * i]
		var t0: Vector3 = edge[2 * i + 1]
		var l1: Vector3 = edge[2 * i + 2]
		var t1: Vector3 = edge[2 * i + 3]
		if t <= 0.0:
			_quad(st, l0, l1, t1, t0, col)
			continue
		var o0: Vector3 = side * t * (1.0 - float(i) / float(n - 1))
		var o1: Vector3 = side * t * (1.0 - float(i + 1) / float(n - 1))
		_quad(st, l0 + o0, l1 + o1, t1 + o1, t0 + o0, col)
		_quad(st, l0 - o0, t0 - o0, t1 - o1, l1 - o1, col)
		_quad(st, l0 + o0, l0 - o0, l1 - o1, l1 + o1, col)
		_quad(st, t0 + o0, t1 + o1, t1 - o1, t0 - o0, col)


## The body's surface height (fraction of the length) at zf, x on the top of the loft's rings.
static func _ring_top(rings: Array[Vector4], zf: float, x: float) -> float:
	var r: Vector4 = rings[0]
	if zf >= rings[rings.size() - 1].x:
		r = rings[rings.size() - 1]
	else:
		for i: int in rings.size() - 1:
			if zf >= rings[i].x and zf <= rings[i + 1].x:
				r = rings[i].lerp(rings[i + 1], (zf - rings[i].x) / (rings[i + 1].x - rings[i].x))
				break
	return r.w + r.z * sqrt(maxf(0.0, 1.0 - pow(x / maxf(r.y, 1e-4), 2.0)))


## One triangle wound so its normal points up (or down).
static func _tri_facing(
	st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color, up: bool
) -> void:
	if ((b - a).cross(c - a).y > 0.0) == up:
		_tri(st, a, b, c, col)
	else:
		_tri(st, a, c, b, col)


## One loft triangle coloured by its pattern: m = its centre in fractions of the length (x, y, z
## from the nose), v = its height on the ring (-1 bottom .. 1 top).
static func _ptri(
	st: SurfaceTool, p: Dictionary, pattern: int, a: Vector3, b: Vector3, c: Vector3, v: float
) -> void:
	var m: Vector3 = (a + b + c) / (3.0 * float(p["length"])) + Vector3(0.0, 0.0, 0.5)
	var col: Color = p["top"]
	match pattern:
		PAT_ORCA:
			col = _orca_colour(p, m, v)
		PAT_HUMPBACK:
			col = _humpback_colour(p, m, v)
		PAT_SEAL:
			col = _seal_colour(p, m, v)
	_tri(st, a, b, c, col)


## Black, with the white eye patch (behind and above the eye), chin and throat, belly and the
## flank lobe sweeping up behind the dorsal fin; the grey saddle just behind the fin.
static func _orca_colour(p: Dictionary, m: Vector3, v: float) -> Color:
	var z: float = m.z
	var white: Color = p["belly"]
	if absf(m.x) > 0.01 and pow((z - 0.19) / 0.06, 2.0) + pow((v - 0.45) / 0.32, 2.0) < 1.0:
		return white
	if v < -0.35 and z > 0.02 and z < 0.34:
		return white
	if v < -0.6 and z < 0.62:
		return white
	if z > 0.5 and z < 0.74 and v < -0.55 + 0.8 * sin(PI * (z - 0.5) / 0.24):
		return white
	if v > 0.85 and z > 0.47 and z < 0.62:
		return p["saddle"]
	return p["top"]


## Dark slate on the back to a little lighter on the flanks and belly, a few paler mottles.
static func _humpback_colour(p: Dictionary, m: Vector3, v: float) -> Color:
	var top: Color = p["top"]
	var c: Color = top.lerp(p["flank"], smoothstep(0.7, -0.1, v))
	c = c.lerp(p["belly"], smoothstep(-0.4, -0.9, v) * (1.0 if m.z < 0.6 else 0.5))
	if v < 0.3 and v > -0.6 and _hash(m) < 0.12:
		c = c.lerp(p["belly"], 0.35)
	return c


## Mottled grey and grey-brown with dark spots, a darker back, a pale belly; dark eyes and
## nostrils on the head, a paler muzzle.
static func _seal_colour(p: Dictionary, m: Vector3, v: float) -> Color:
	var z: float = m.z
	var side: bool = absf(m.x) > 0.002
	if z < 0.035 and v > 0.3 and v < 0.8 and side:
		return p["eye"]  # nostrils
	if z > 0.085 and z < 0.125 and v > 0.35 and v < 0.8 and side:
		return p["eye"]
	if z < 0.085:
		return p["muzzle"] if v > -0.3 else p["belly"]
	if v < -0.45:
		return p["belly"]
	if z > 0.2 and z < 0.9 and _hash(m * 1.7 + Vector3(0.3, 0.1, 0.7)) < 0.2:
		return p["spot"]
	if v > 0.8:
		return p["back"]
	if v < 0.0:
		return p["side"]
	return p["top"] if _hash(m) < 0.5 else p["brown"]


## A stable pseudo-random 0..1 from a point.
static func _hash(m: Vector3) -> float:
	var h: float = sin(m.dot(Vector3(129.898, 782.33, 377.19))) * 43758.5453
	return h - floorf(h)
