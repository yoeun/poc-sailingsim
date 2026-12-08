class_name MarineMesh
extends RefCounted
## Low-poly marine animal meshes built in code (ticket 29): reef fish (two colour variants),
## dolphin, sea turtle, manta, blacktip reef shark and humpback; ticket 44 adds the harbour
## seal and the orca. Bodies are lofted rings (nose
## toward −Z at z = −length / 2, tail at +length / 2, Y up), fins and wings are flat panels.
## Colours are vertex colours (stored linear); shaders/swim.gdshader shades the faces flat and
## bends the body. swim_uniforms() gives the matching shader uniforms per species.

enum Kind { FISH_SILVER, FISH_YELLOW, DOLPHIN, TURTLE, MANTA, SHARK, HUMPBACK, SEAL, ORCA }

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
const WHALE_RINGS: Array[Vector4] = [
	Vector4(0.02, 0.04, 0.025, -0.01),
	Vector4(0.07, 0.075, 0.05, -0.005),
	Vector4(0.14, 0.1, 0.08, 0.0),
	Vector4(0.22, 0.12, 0.1, -0.005),
	Vector4(0.31, 0.125, 0.105, -0.005),
	Vector4(0.4, 0.12, 0.1, 0.0),
	Vector4(0.5, 0.105, 0.09, 0.005),
	Vector4(0.6, 0.085, 0.075, 0.008),
	Vector4(0.7, 0.06, 0.055, 0.008),
	Vector4(0.79, 0.04, 0.038, 0.005),
	Vector4(0.87, 0.025, 0.024, 0.002),
	Vector4(0.93, 0.016, 0.014, 0.0),
]
const SEAL_RINGS: Array[Vector4] = [
	Vector4(0.05, 0.06, 0.06, 0.02),
	Vector4(0.14, 0.09, 0.09, 0.02),
	Vector4(0.24, 0.1, 0.1, 0.01),
	Vector4(0.4, 0.14, 0.13, 0.0),
	Vector4(0.58, 0.14, 0.12, 0.0),
	Vector4(0.74, 0.1, 0.08, 0.0),
	Vector4(0.86, 0.06, 0.05, 0.0),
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
		Kind.SEAL:
			return {
				"length": 1.6 * scale,
				"top": Color(0.42, 0.42, 0.4),
				"belly": Color(0.62, 0.6, 0.55),
				"fin": Color(0.3, 0.3, 0.29),
			}
		Kind.ORCA:
			return {
				"length": 7.0 * scale,
				"top": Color(0.05, 0.05, 0.06),
				"belly": Color(0.93, 0.93, 0.92),
				"fin": Color(0.05, 0.05, 0.06),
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
		"top": Color(0.16, 0.17, 0.2),
		"belly": Color(0.78, 0.79, 0.8),
		"fin": Color(0.88, 0.88, 0.88),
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
		Kind.SEAL:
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


static func build(kind: Kind, scale: float = 1.0) -> ArrayMesh:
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
			_seal(st, p)
		Kind.ORCA:
			_orca(st, p)
		_:
			_humpback(st, p)
	return st.commit()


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


static func _humpback(st: SurfaceTool, p: Dictionary) -> void:
	var length: float = p["length"]
	_loft(st, p, WHALE_RINGS, 12, 0.0, 0.98)
	var fin: Color = p["fin"]
	var top: Color = p["top"]
	# Small dorsal hump.
	_quad(
		st,
		_at(length, 0.0, 0.07, 0.6),
		_at(length, 0.0, 0.1, 0.65),
		_at(length, 0.0, 0.09, 0.67),
		_at(length, 0.0, 0.06, 0.68),
		top
	)
	# Long pectoral fins (a third of the body), white, angled down and back, scalloped edge.
	for s: float in [-1.0, 1.0]:
		var root_a: Vector3 = _at(length, s * 0.1, -0.05, 0.22)
		var root_b: Vector3 = _at(length, s * 0.1, -0.05, 0.3)
		var prev_a: Vector3 = root_a
		var prev_b: Vector3 = root_b
		for k: int in 5:
			var f: float = float(k + 1) / 5.0
			var chord: float = lerpf(0.08, 0.02, f) * (1.0 if k % 2 == 0 else 0.85)
			var a: Vector3 = _at(length, s * (0.1 + 0.3 * f), -0.05 - 0.12 * f, 0.22 + 0.16 * f)
			var b: Vector3 = a + Vector3(0.0, 0.0, chord * length)
			_quad(st, prev_a, a, b, prev_b, fin)
			prev_a = a
			prev_b = b
	# Flukes: wide, with a notch, dark on top.
	for s: float in [-1.0, 1.0]:
		var c: Vector3 = _at(length, 0.0, 0.0, 0.93)
		var lead1: Vector3 = _at(length, s * 0.1, 0.0, 0.94)
		var lead2: Vector3 = _at(length, s * 0.2, 0.0, 0.98)
		var tip_pt: Vector3 = _at(length, s * 0.26, 0.0, 1.03)
		var trail2: Vector3 = _at(length, s * 0.18, 0.0, 1.04)
		var trail1: Vector3 = _at(length, s * 0.08, 0.0, 1.03)
		var notch: Vector3 = _at(length, 0.0, 0.0, 1.0)
		_tri(st, c, lead1, trail1, top)
		_tri(st, lead1, lead2, trail2, top)
		_tri(st, lead1, trail2, trail1, top)
		_tri(st, lead2, tip_pt, trail2, top)
		_tri(st, c, trail1, notch, top)


## Harbour seal (ticket 44): a plump spindle, fore flippers, the hind flippers as a fan.
static func _seal(st: SurfaceTool, p: Dictionary) -> void:
	var length: float = p["length"]
	_loft(st, p, SEAL_RINGS, 8, 0.0, 0.9)
	var fin: Color = p["fin"]
	for s: float in [-1.0, 1.0]:
		_tri(
			st,
			_at(length, s * 0.1, -0.06, 0.3),
			_at(length, s * 0.2, -0.1, 0.38),
			_at(length, s * 0.1, -0.07, 0.4),
			fin
		)
		_tri(
			st,
			_at(length, 0.0, 0.0, 0.86),
			_at(length, s * 0.12, 0.0, 1.0),
			_at(length, s * 0.02, 0.0, 0.98),
			fin
		)


## Orca (ticket 44): the dolphin's body, black above and white below, a tall dorsal fin.
static func _orca(st: SurfaceTool, p: Dictionary) -> void:
	var length: float = p["length"]
	_loft(st, p, DOLPHIN_RINGS, 10, 0.0, 0.97)
	var fin: Color = p["fin"]
	_tri(
		st,
		_at(length, 0.0, 0.08, 0.36),
		_at(length, 0.0, 0.32, 0.46),
		_at(length, 0.0, 0.08, 0.52),
		fin
	)
	for s: float in [-1.0, 1.0]:
		_quad(
			st,
			_at(length, s * 0.06, -0.04, 0.22),
			_at(length, s * 0.17, -0.1, 0.3),
			_at(length, s * 0.15, -0.1, 0.35),
			_at(length, s * 0.06, -0.05, 0.3),
			fin
		)
		_tri(
			st,
			_at(length, 0.0, 0.0, 0.9),
			_at(length, s * 0.16, 0.0, 1.03),
			_at(length, s * 0.03, 0.0, 1.0),
			fin
		)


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
## rings, a tail point at z_tail (no tail point when `tail` is false). Faces on the upper half take
## the top colour, the lower half the belly colour.
static func _loft(
	st: SurfaceTool,
	p: Dictionary,
	rings: Array[Vector4],
	sides: int,
	z_nose: float,
	z_tail: float,
	tail: bool = true
) -> void:
	var length: float = p["length"]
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
		_tri(st, nose, r0[k1], r0[k], _side_color(p, r0[k], r0[k1], first.w * length))
		if tail:
			_tri(st, tail_pt, rn[k], rn[k1], _side_color(p, rn[k], rn[k1], last.w * length))
	for i: int in pts.size() - 1:
		var a: Array[Vector3] = pts[i]
		var b: Array[Vector3] = pts[i + 1]
		var yc: float = (rings[i].w + rings[i + 1].w) * 0.5 * length
		for k: int in sides:
			var k1: int = (k + 1) % sides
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
