class_name SailRig
extends Node3D
## Main, jib, reef bundle and reef points, furled jib and drum, whisker pole, telltales,
## Windex and sheets, rebuilt each frame from the physics and the controls (the flag is
## boat/details/flag.gd, telltale rules boat/details/telltales.gd). Within CloseLod.RANGE_M of
## the camera (always in first person) the sails get 4x the triangles and the close-up sail
## shader (boat/close_lod/close_sails.gd), and the telltales are drawn larger.
## Geometry in the boat frame (x forward of CoG, y up from the waterline, w to starboard),
## mapped to the node's local space (starboard +X, up +Y, forward -Z). Ticket 86: the rig's
## sizes come from the boat type (BoatTypes.of).

const CLOTH := Color(0.957, 0.945, 0.918)  # #f4f1ea
const BUNDLE_SHADE := Color(0.92, 0.91, 0.893)  # folded cloth in the reef bundle (was 0.88, 0.86, 0.82)
const COVER_BELOW_HOIST: float = 0.02  # the main counts as stowed (cover on) below this hoist
const TIE := Color(0.2, 0.25, 0.45)
const REEF_DOT := Color(0.35, 0.35, 0.38)
const CRINGLE := Color(0.7, 0.7, 0.72)
const SPAR := Color(0.75, 0.76, 0.78)
const PORT_RED := Color(0.85, 0.12, 0.1)
const STBD_GREEN := Color(0.1, 0.7, 0.25)
const VANE := Color(0.12, 0.12, 0.14)
const WINDEX_FIN := Color(0.95, 0.55, 0.12)  # the vane and tabs (ticket 73: readable)
const WINDEX_SCALE: float = 2.2
const ROPE := Color(0.25, 0.22, 0.18)

const MAIN_COLS: int = 6
const MAIN_ROWS: int = 8
const CAMBER: float = 0.10  # of chord
const CAMBER_AT: float = 0.4  # of chord from the luff
const RIPPLE_M: float = 0.15
const RIPPLE_HZ: float = 6.0
const RIPPLE_WAVELENGTH_M: float = 1.4
const CRINGLE_STEP_M: float = 1.3
const REEF_POINT_STEP_M: float = 0.5
const BUNDLE_R: Array[float] = [0.0, 0.12, 0.18]
const BUNDLE_DOWN_R: float = 0.24
const FURL_R0: float = 0.03
const FURL_R1: float = 0.12
## The furled genoa's sacrificial UV strip (ticket 41): the rolled sail on the forestay shows
## navy, so a part-furled (storm) jib reads as a sliver of white beside its roll.
const UV_COVER := Color(0.16, 0.22, 0.38)
const DRUM_TURNS: float = 4.0
const TELLTALE_LEN: float = 0.25
const TELLTALE_BEHIND: float = 0.3
const TELLTALE_W: float = 0.035
const CLOSE_TELLTALE_LEN: float = 0.30
const CLOSE_TELLTALE_W: float = TELLTALE_W * 1.5
const THROUGH_CLOTH: float = 0.45  # close-up: telltale seen through the jib, blended to cloth
const CLOSE_DENSITY: int = 2  # rows and columns multiplier in close-up (4x the triangles)
const TELLTALE_V: Array[float] = [0.25, 0.5, 0.75]  # jib luff telltale heights
const LAZY_SAG: float = 0.4

## Jib luff telltale pair centres (local space) for TELLTALE_V, empty while furled.
var jib_telltales := PackedVector3Array()
## Ticket 87: the livery's sail cloth and sail cover (the stowed main's cover and the furled
## jib's UV strip); PlayerBoat.apply_livery sets them.
var cloth: Color = CLOTH
var cover: Color = UV_COVER
## Close-up level of detail; null = follow CloseLod.is_close, true / false = forced (tests).
var close_override: Variant = null
var close: bool = false

var _cloth := ImmediateMesh.new()
var _lines := ImmediateMesh.new()
var _line_mat: StandardMaterial3D
var _close: CloseSails
var _t: BoatType


func _ready() -> void:
	var a := MeshInstance3D.new()
	a.name = "Cloth"
	a.mesh = _cloth
	add_child(a)
	_line_mat = StandardMaterial3D.new()
	_line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_line_mat.albedo_color = ROPE
	var b := MeshInstance3D.new()
	b.name = "Sheets"
	b.mesh = _lines
	add_child(b)
	_close = CloseSails.new()
	_close.name = "CloseSails"
	add_child(_close)


## The boat type the rig is drawn for (found on first use).
func rig_type() -> BoatType:
	if _t == null:
		_t = BoatTypes.of(self)
	return _t


## Boat frame (forward, up, starboard) to local space.
static func bf(x: float, y: float, w: float) -> Vector3:
	return Vector3(w, y, -x)


static func bv(v: Vector3) -> Vector3:
	return Vector3(v.z, v.y, -v.x)


## Rebuilds the rig. boom and jib are the (interpolated) boom and jib angles in radians.
func update(p: BoatPhysics, c: BoatControls, boom: float, jib: float) -> void:
	var t: float = Clock.sim_time
	close = CloseLod.is_close(self) if close_override == null else bool(close_override)
	_close.begin(close, t)
	_cloth.clear_surfaces()
	_cloth.surface_begin(Mesh.PRIMITIVE_TRIANGLES, HullMesh.material())
	var lee: float = 1.0 if p.awa < 0.0 else -1.0  # side the wind pushes the sails to
	var main_info: Dictionary = _main(p, c, boom, lee, t)
	var jib_info: Dictionary = _jib(p, jib, lee, t)
	_windex(p)
	_cloth.surface_end()
	_close.end()

	_lines.clear_surfaces()
	_lines.surface_begin(Mesh.PRIMITIVE_LINES, _line_mat)
	var boom_end: Vector3 = main_info["boom_end"]
	var bt: BoatType = rig_type()
	SailMesh.polyline(_lines, PackedVector3Array([boom_end, bv(bt.traveller)]))
	var clew: Vector3 = jib_info["clew"]
	var work_side: float = signf(jib) if absf(jib) > 1e-3 else lee
	var wn: Vector3 = bt.winch
	var work: Vector3 = bv(Vector3(wn.x, wn.y, wn.z * work_side))
	var lazy: Vector3 = bv(Vector3(wn.x, wn.y, -wn.z * work_side))
	SailMesh.polyline(_lines, PackedVector3Array([clew, work]))
	SailMesh.polyline(_lines, SailMesh.sagging(clew, lazy, LAZY_SAG, 3))
	_lines.surface_end()


## Main sail, bundle, reef points and leech telltales. Returns {"boom_end": Vector3}.
func _main(p: BoatPhysics, c: BoatControls, boom: float, lee: float, t: float) -> Dictionary:
	var cfg: BoatConfig = p.cfg
	var bt: BoatType = rig_type()
	var full_luff: float = cfg.main_luff_m
	var boom_len: float = bt.boom_length
	var goose: Vector3 = bf(bt.mast_x(), bt.gooseneck_y(), 0.0)
	var bdir: Vector3 = bf(-cos(boom), 0.0, sin(boom))
	var perp: Vector3 = bf(sin(boom), 0.0, cos(boom)) * lee
	var out: Dictionary = {"boom_end": goose + bdir * boom_len + Vector3.DOWN * 0.05}
	var factors: Array[float] = cfg.reef_area_factor
	var r0: int = clampi(c.reef if c != null else p.reef, 0, factors.size() - 1)
	var r1: int = clampi(c.reef_target() if c != null else r0, 0, factors.size() - 1)
	var prog: float = c.reef_progress() if c != null else 0.0
	var luff_full: float = lerpf(
		full_luff * sqrt(factors[r0]), full_luff * sqrt(factors[r1]), smoothstep(0.0, 1.0, prog)
	)
	var hoist: float = clampf(p.main_hoist, 0.0, 1.0)
	var z0: float = full_luff - luff_full  # height on the full sail of the current foot
	var vis: float = luff_full * hoist
	var bundle_r: float = lerpf(lerpf(BUNDLE_R[r0], BUNDLE_R[r1], prog), BUNDLE_DOWN_R, 1.0 - hoist)

	# Sail.
	var luffing: bool = p.main_luffing or not p.main_lift_enabled or p.main_aoa < 0.0
	var cl: float = (
		SailCoeffs.cl_cd(p.main_aoa, cfg.main_cl_max, p.main_camber_deg).x / cfg.main_cl_max
	)
	var depth: float = clampf(absf(cl), 0.0, 1.0) * CAMBER
	if not p.main_lift_enabled:
		depth = 0.0
	var surf := func(v: float, u: float) -> Vector3:
		var z: float = z0 + (full_luff - z0) * v
		var chord: float = _chord(z)
		var off: float = depth * chord * _camber_shape(u)
		if luffing:
			off += RIPPLE_M * sin(u) * sin(TAU * (RIPPLE_HZ * t - u * chord / RIPPLE_WAVELENGTH_M))
		return goose + Vector3.UP * (v * vis) + bdir * (u * chord) + perp * off
	if vis > 0.05:
		var aoa_deg: float = rad_to_deg(p.main_aoa)
		var luff: float = 1.0 if not p.main_lift_enabled else CloseSails.luff_factor(p.main_aoa)
		_sail_grid(surf, CloseSails.MAIN, perp, luff, aoa_deg > 20.0 or luffing)
		# Reef points and cringles that are not tied in.
		for row in range(r1 + 1, factors.size()):
			var v: float = (float(row) * CRINGLE_STEP_M - z0) / maxf(full_luff - z0, 1e-3)
			if v > 0.0 and v < 1.0 and r1 == r0:
				var chord: float = _chord(float(row) * CRINGLE_STEP_M)
				var x: float = REEF_POINT_STEP_M
				while x < chord - 0.2:
					var q: Vector3 = surf.call(v, x / chord)
					SailMesh.dot(_cloth, q + perp * 0.02, perp, 0.06, REEF_DOT)
					SailMesh.dot(_cloth, q - perp * 0.02, perp, 0.06, REEF_DOT)
					x += REEF_POINT_STEP_M
				for u: float in [0.02, 0.98]:
					var q: Vector3 = surf.call(v, u)
					SailMesh.dot(_cloth, q + perp * 0.025, perp, 0.11, CRINGLE)
					SailMesh.dot(_cloth, q - perp * 0.025, perp, 0.11, CRINGLE)
		# Leech telltales at battens 2 and 3 of 4.
		for v: float in [0.5, 0.75]:
			var q: Vector3 = surf.call(v, 1.0)
			var d: Vector3
			if rad_to_deg(p.main_aoa) <= Telltales.STALL_ABOVE_DEG:
				var wig: float = 0.15 * sin(TAU * 3.0 * t + v * 7.0)
				d = (bdir + perp * wig).normalized()
			else:
				d = (perp * 0.6 - bdir * 0.4 + Vector3.DOWN * 0.5).normalized()
			_telltale(q, d, Vector3.ZERO, PORT_RED if lee > 0.0 else STBD_GREEN, bdir)

	# Bundle along the boom.
	if bundle_r > 0.01:
		var y: Vector3 = Vector3.UP * (0.07 + bundle_r)
		var a: Vector3 = goose + bdir * 0.15 + y
		var b: Vector3 = goose + bdir * (boom_len - 0.2) + y
		SailMesh.cylinder(_cloth, a, b, bundle_r, 6, bundle_color(hoist))
		var x: float = REEF_POINT_STEP_M
		while x < boom_len - 0.3:
			var m: Vector3 = goose + bdir * x + y
			SailMesh.cylinder(_cloth, m - bdir * 0.02, m + bdir * 0.02, bundle_r + 0.015, 6, TIE)
			x += REEF_POINT_STEP_M
	return out


## The bundle along the boom: the sail cover once the main is down, else the folded cloth.
func bundle_color(hoist: float) -> Color:
	if hoist <= COVER_BELOW_HOIST:
		return cover
	return cloth * BUNDLE_SHADE


## Chord of the full main at height z above its foot.
func _chord(z: float) -> float:
	var bt: BoatType = rig_type()
	var f: float = clampf(z / bt.physics.main_luff_m, 0.0, 1.0)
	return lerpf(bt.boom_length, bt.head_chord, f)


## 0 at luff and leech, 1 at CAMBER_AT.
static func _camber_shape(u: float) -> float:
	if u <= CAMBER_AT:
		var a: float = u / CAMBER_AT
		return a * (2.0 - a)
	var b: float = (u - CAMBER_AT) / (1.0 - CAMBER_AT)
	return 1.0 - b * b


## Jib, furled roll, drum, pole and luff telltales. Returns {"clew": Vector3}.
func _jib(p: BoatPhysics, ja: float, lee: float, t: float) -> Dictionary:
	var cfg: BoatConfig = p.cfg
	var furl: float = clampf(p.jib_furl, 0.0, 1.0)
	var bt: BoatType = rig_type()
	var tack: Vector3 = bt.jib_tack
	var top: Vector3 = bf(bt.mast_x(), bt.mast_top_y, 0.0)
	var head: Vector3 = tack + (top - tack).normalized() * bt.jib_head_along
	var fdir: Vector3 = bf(-cos(ja), 0.0, sin(ja))
	var perp: Vector3 = bf(sin(ja), 0.0, cos(ja)) * lee
	var clew: Vector3 = tack + fdir * (bt.jib_foot * furl) + Vector3.UP * (bt.jib_clew_rise * furl)
	var luffing: bool = p.jib_luffing
	var cl: float = SailCoeffs.cl_cd(p.jib_aoa, cfg.jib_cl_max, p.jib_camber_deg).x / cfg.jib_cl_max
	var depth: float = clampf(absf(cl), 0.0, 1.0) * CAMBER
	var surf := func(v: float, u: float) -> Vector3:
		var l: Vector3 = tack.lerp(head, v)
		var e: Vector3 = clew.lerp(head, v)
		var chord: float = l.distance_to(e)
		var off: float = depth * chord * _camber_shape(u)
		if luffing:
			off += RIPPLE_M * sin(u) * sin(TAU * (RIPPLE_HZ * t - u * chord / RIPPLE_WAVELENGTH_M))
		return l.lerp(e, u) + perp * off
	jib_telltales.clear()
	if furl > 0.02:
		var aoa_deg: float = rad_to_deg(p.jib_aoa)
		var luff: float = CloseSails.luff_factor(p.jib_aoa)
		_sail_grid(surf, CloseSails.JIB, perp, luff, aoa_deg > 20.0 or luffing)
		# Luff telltales: red on the port face, green on the starboard face.
		var aoa: float = rad_to_deg(p.jib_aoa)
		var tstate: Telltales.State = Telltales.state(aoa)
		var flut: float = Telltales.flutter(aoa)
		for v: float in TELLTALE_V:
			var l: Vector3 = tack.lerp(head, v)
			var e: Vector3 = clew.lerp(head, v)
			var chord: float = maxf(l.distance_to(e), 1e-3)
			var aft: Vector3 = (e - l) / chord
			var q: Vector3 = surf.call(v, minf(TELLTALE_BEHIND / chord, 0.9))
			jib_telltales.append(q)
			for face: float in [-1.0, 1.0]:  # -1 port, +1 starboard
				var n: Vector3 = bf(sin(ja), 0.0, cos(ja)) * face  # toward that face's side
				var windward: bool = face != lee
				var d: Vector3 = aft
				if windward and tstate == Telltales.State.WINDWARD_LIFTED:
					var fl: float = sin(TAU * 4.0 * t + v * 9.0 + face)
					d = (aft * 0.4 + Vector3.UP * 0.7 + n * (0.4 + 0.3 * fl)).normalized()
				elif not windward and tstate == Telltales.State.LEEWARD_STALLED:
					d = (Vector3.DOWN * 0.8 + aft * 0.2 + n * 0.2).normalized()
				else:
					d = (aft + n * 0.08 * flut * sin(TAU * 3.0 * t + v * 5.0)).normalized()
				var curl: Vector3 = Vector3.ZERO
				if not windward and tstate == Telltales.State.LEEWARD_STALLED:
					curl = -aft
				var col: Color = STBD_GREEN if face > 0.0 else PORT_RED
				_telltale(q + n * 0.03, d, curl, col, n)
				if close:
					# Seen through the cloth from the other side (the jib window): a faint
					# copy just off the opposite face, under that face's own telltale.
					_telltale(q - n * 0.015, d, curl, col.lerp(cloth, THROUGH_CLOTH), -n)
	# Furled sail on the forestay.
	var roll_col: Color = cloth if furl >= cfg.furl_full_out else cover
	SailMesh.cylinder(_cloth, tack, head, FURL_R0 + FURL_R1 * (1.0 - furl), 6, roll_col)
	# Furler drum with a mark that turns 4 times from out to in.
	var drum_b: Vector3 = tack + Vector3.DOWN * 0.12
	SailMesh.cylinder(_cloth, drum_b, tack, 0.08, 8, SPAR)
	var ang: float = TAU * DRUM_TURNS * (1.0 - furl)
	var mark: Vector3 = drum_b + Vector3.UP * 0.06 + Vector3(cos(ang), 0.0, sin(ang)) * 0.085
	SailMesh.dot(_cloth, mark, Vector3(cos(ang), 0.0, sin(ang)), 0.05, VANE)
	# Whisker pole.
	if p.jib_poled:
		SailMesh.cylinder(_cloth, bf(bt.mast_x(), bt.pole_y, 0.0), clew, 0.03, 5, SPAR)
	return {"clew": clew}


## One sail surface: the flat-shaded grid far away, or 4x the triangles with the close-up
## shader (luff curl by `luff`, leech flutter when `flutter`) near the camera.
func _sail_grid(surf: Callable, sail: int, perp: Vector3, luff: float, flutter: bool) -> void:
	var d: int = CLOSE_DENSITY if close else 1
	var cols: int = MAIN_COLS * d
	var rows: int = MAIN_ROWS * d
	var pts := PackedVector3Array()
	for i in rows + 1:
		for k in cols + 1:
			pts.append(surf.call(float(i) / rows, float(k) / cols))
	if close:
		_close.sail(sail, pts, cols, rows, cloth, perp, luff, 1.0 if flutter else 0.0)
	else:
		SailMesh.grid(_cloth, pts, cols, rows, cloth)


## The jib telltale pair centre i (0-2 for TELLTALE_V) on the unfurled jib sheeted to the
## centreline, in local space (used before the jib has been drawn); t null = the default type.
static func jib_telltale_default(i: int, t: BoatType = null) -> Vector3:
	if t == null:
		t = BoatTypes.default_type()
	var v: float = TELLTALE_V[clampi(i, 0, TELLTALE_V.size() - 1)]
	var tack: Vector3 = t.jib_tack
	var top: Vector3 = bf(t.mast_x(), t.mast_top_y, 0.0)
	var head: Vector3 = tack + (top - tack).normalized() * t.jib_head_along
	var clew: Vector3 = tack + bf(-1.0, 0.0, 0.0) * t.jib_foot + Vector3.UP * t.jib_clew_rise
	var l: Vector3 = tack.lerp(head, v)
	var e: Vector3 = clew.lerp(head, v)
	var chord: float = maxf(l.distance_to(e), 1e-3)
	return l.lerp(e, minf(TELLTALE_BEHIND / chord, 0.9))


## One ribbon from q along d, optionally curling toward `curl` at its end (1.5x as wide and
## 0.30 m long in close-up).
func _telltale(q: Vector3, d: Vector3, curl: Vector3, color: Color, face: Vector3) -> void:
	var half: float = (CLOSE_TELLTALE_LEN if close else TELLTALE_LEN) * 0.5
	var m: Vector3 = q + d * half
	var e: Vector3 = m + (d + curl * 1.2).normalized() * half
	var w: float = CLOSE_TELLTALE_W if close else TELLTALE_W
	SailMesh.ribbon(_cloth, PackedVector3Array([q, m, e]), w, face, color)


## Windex at the masthead: the arrow points into the apparent wind. Ticket 73: WINDEX_SCALE
## times the real size (about 0.8 m), with a light vane on a dark arrow, so the wind direction
## reads from the chase camera 15 m back.
func _windex(p: BoatPhysics) -> void:
	var k: float = WINDEX_SCALE
	var bt: BoatType = rig_type()
	var c: Vector3 = bf(bt.mast_x(), bt.mast_top_y + 0.15 * k, 0.0)
	var into: Vector3 = bf(cos(p.awa), 0.0, sin(p.awa))
	var side: Vector3 = into.cross(Vector3.UP).normalized()
	var tip: Vector3 = c + into * 0.45 * k
	var tail: Vector3 = c - into * 0.35 * k
	SailMesh.cylinder(_cloth, bf(bt.mast_x(), bt.mast_top_y, 0.0), c, 0.015 * k, 4, VANE)
	SailMesh.ribbon(
		_cloth, PackedVector3Array([tail, tip - into * 0.1 * k]), 0.03 * k, Vector3.UP, VANE
	)
	var head_l: float = 0.12 * k
	var head_w: float = 0.06 * k
	SailMesh.tri(
		_cloth, tip, tip - into * head_l + side * head_w, tip - into * head_l - side * head_w, VANE
	)
	SailMesh.quad(
		_cloth,
		tail,
		tail + into * 0.15 * k,
		tail + into * 0.12 * k + Vector3.UP * 0.12 * k,
		tail + Vector3.UP * 0.15 * k,
		WINDEX_FIN
	)
	# Fixed reference tabs 30 deg either side of dead aft.
	for s: float in [-1.0, 1.0]:
		var r: Vector3 = bf(-cos(deg_to_rad(30.0)), 0.0, s * sin(deg_to_rad(30.0)))
		SailMesh.ribbon(
			_cloth, PackedVector3Array([c, c + r * 0.3 * k]), 0.02 * k, Vector3.UP, WINDEX_FIN
		)
