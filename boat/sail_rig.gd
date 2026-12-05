class_name SailRig
extends Node3D
## Main, jib, reef bundle and reef points, furled jib and drum, whisker pole, telltales,
## Windex, stern flag and sheets, rebuilt each frame from the physics and the controls.
## Geometry in the boat frame (x forward of CoG, y up from the waterline, w to starboard),
## mapped to the node's local space (starboard +X, up +Y, forward -Z).

const CLOTH := Color(0.957, 0.945, 0.918)  # #f4f1ea
const BUNDLE := Color(0.88, 0.86, 0.82)
const TIE := Color(0.2, 0.25, 0.45)
const REEF_DOT := Color(0.35, 0.35, 0.38)
const CRINGLE := Color(0.7, 0.7, 0.72)
const SPAR := Color(0.75, 0.76, 0.78)
const PORT_RED := Color(0.85, 0.12, 0.1)
const STBD_GREEN := Color(0.1, 0.7, 0.25)
const FLAG := Color(0.8, 0.1, 0.12)
const VANE := Color(0.12, 0.12, 0.14)
const ROPE := Color(0.25, 0.22, 0.18)

const MAST_X: float = 0.9
const MAST_TOP: float = 14.2
const GOOSENECK_Y: float = 2.0
const BOOM_LEN: float = 4.2
const FULL_LUFF: float = 11.0
const HEAD_CHORD: float = 0.2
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
const TACK := Vector3(4.6, 1.2, 0.0)  # boat frame (x, y, w)
const JIB_HEAD_ALONG: float = 12.8
const JIB_FOOT: float = 5.2
const JIB_CLEW_RISE: float = 0.4
const FURL_R0: float = 0.03
const FURL_R1: float = 0.08
const DRUM_TURNS: float = 4.0
const POLE_Y: float = 2.2
const TELLTALE_LEN: float = 0.25
const TELLTALE_BEHIND: float = 0.3
const TELLTALE_W: float = 0.035
const AOA_LIFT_DEG: float = 8.0
const AOA_STALL_DEG: float = 20.0
const FLAG_STAFF := Vector3(-4.85, 0.95, 0.0)
const FLAG_STAFF_H: float = 1.4
const FLAG_W: float = 0.6
const FLAG_H: float = 0.4
const TRAVELLER := Vector3(-2.5, 1.3, 0.0)
const WINCH := Vector3(-1.8, 1.5, 1.4)
const LAZY_SAG: float = 0.4

var _cloth := ImmediateMesh.new()
var _lines := ImmediateMesh.new()
var _line_mat: StandardMaterial3D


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


## Boat frame (forward, up, starboard) to local space.
static func bf(x: float, y: float, w: float) -> Vector3:
	return Vector3(w, y, -x)


static func bv(v: Vector3) -> Vector3:
	return Vector3(v.z, v.y, -v.x)


## Rebuilds the rig. boom and jib are the (interpolated) boom and jib angles in radians.
func update(p: BoatPhysics, c: BoatControls, boom: float, jib: float) -> void:
	var t: float = Clock.sim_time
	_cloth.clear_surfaces()
	_cloth.surface_begin(Mesh.PRIMITIVE_TRIANGLES, HullMesh.material())
	var lee: float = 1.0 if p.awa < 0.0 else -1.0  # side the wind pushes the sails to
	var main_info: Dictionary = _main(p, c, boom, lee, t)
	var jib_info: Dictionary = _jib(p, jib, lee, t)
	_windex(p)
	_flag(p, t)
	_cloth.surface_end()

	_lines.clear_surfaces()
	_lines.surface_begin(Mesh.PRIMITIVE_LINES, _line_mat)
	var boom_end: Vector3 = main_info["boom_end"]
	SailMesh.polyline(_lines, PackedVector3Array([boom_end, bv(TRAVELLER)]))
	var clew: Vector3 = jib_info["clew"]
	var work_side: float = signf(jib) if absf(jib) > 1e-3 else lee
	var work: Vector3 = bv(Vector3(WINCH.x, WINCH.y, WINCH.z * work_side))
	var lazy: Vector3 = bv(Vector3(WINCH.x, WINCH.y, -WINCH.z * work_side))
	SailMesh.polyline(_lines, PackedVector3Array([clew, work]))
	SailMesh.polyline(_lines, SailMesh.sagging(clew, lazy, LAZY_SAG, 3))
	_lines.surface_end()


## Main sail, bundle, reef points and leech telltales. Returns {"boom_end": Vector3}.
func _main(p: BoatPhysics, c: BoatControls, boom: float, lee: float, t: float) -> Dictionary:
	var cfg: BoatConfig = p.cfg
	var goose: Vector3 = bf(MAST_X, GOOSENECK_Y, 0.0)
	var bdir: Vector3 = bf(-cos(boom), 0.0, sin(boom))
	var perp: Vector3 = bf(sin(boom), 0.0, cos(boom)) * lee
	var out: Dictionary = {"boom_end": goose + bdir * BOOM_LEN + Vector3.DOWN * 0.05}
	var factors: Array[float] = cfg.reef_area_factor
	var r0: int = clampi(c.reef if c != null else p.reef, 0, factors.size() - 1)
	var r1: int = clampi(c.reef_target() if c != null else r0, 0, factors.size() - 1)
	var prog: float = c.reef_progress() if c != null else 0.0
	var luff_full: float = lerpf(
		FULL_LUFF * sqrt(factors[r0]), FULL_LUFF * sqrt(factors[r1]), smoothstep(0.0, 1.0, prog)
	)
	var hoist: float = clampf(p.main_hoist, 0.0, 1.0)
	var z0: float = FULL_LUFF - luff_full  # height on the full sail of the current foot
	var vis: float = luff_full * hoist
	var bundle_r: float = lerpf(lerpf(BUNDLE_R[r0], BUNDLE_R[r1], prog), BUNDLE_DOWN_R, 1.0 - hoist)

	# Sail.
	var luffing: bool = p.main_luffing or not p.main_lift_enabled or p.main_aoa < 0.0
	var cl: float = SailCoeffs.cl_cd(p.main_aoa, cfg.main_cl_max).x / cfg.main_cl_max
	var depth: float = clampf(absf(cl), 0.0, 1.0) * CAMBER
	if not p.main_lift_enabled:
		depth = 0.0
	var surf := func(v: float, u: float) -> Vector3:
		var z: float = z0 + (FULL_LUFF - z0) * v
		var chord: float = _chord(z)
		var off: float = depth * chord * _camber_shape(u)
		if luffing:
			off += RIPPLE_M * sin(u) * sin(TAU * (RIPPLE_HZ * t - u * chord / RIPPLE_WAVELENGTH_M))
		return goose + Vector3.UP * (v * vis) + bdir * (u * chord) + perp * off
	if vis > 0.05:
		var pts := PackedVector3Array()
		for i in MAIN_ROWS + 1:
			for k in MAIN_COLS + 1:
				pts.append(surf.call(float(i) / MAIN_ROWS, float(k) / MAIN_COLS))
		SailMesh.grid(_cloth, pts, MAIN_COLS, MAIN_ROWS, CLOTH)
		# Reef points and cringles that are not tied in.
		for row in range(r1 + 1, factors.size()):
			var v: float = (float(row) * CRINGLE_STEP_M - z0) / maxf(FULL_LUFF - z0, 1e-3)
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
			if rad_to_deg(p.main_aoa) <= AOA_STALL_DEG:
				var wig: float = 0.15 * sin(TAU * 3.0 * t + v * 7.0)
				d = (bdir + perp * wig).normalized()
			else:
				d = (perp * 0.6 - bdir * 0.4 + Vector3.DOWN * 0.5).normalized()
			_telltale(q, d, Vector3.ZERO, PORT_RED if lee > 0.0 else STBD_GREEN, bdir)

	# Bundle along the boom.
	if bundle_r > 0.01:
		var y: Vector3 = Vector3.UP * (0.07 + bundle_r)
		var a: Vector3 = goose + bdir * 0.15 + y
		var b: Vector3 = goose + bdir * (BOOM_LEN - 0.2) + y
		SailMesh.cylinder(_cloth, a, b, bundle_r, 6, BUNDLE)
		var x: float = REEF_POINT_STEP_M
		while x < BOOM_LEN - 0.3:
			var m: Vector3 = goose + bdir * x + y
			SailMesh.cylinder(_cloth, m - bdir * 0.02, m + bdir * 0.02, bundle_r + 0.015, 6, TIE)
			x += REEF_POINT_STEP_M
	return out


## Chord of the full main at height z above its foot.
static func _chord(z: float) -> float:
	var f: float = clampf(z / FULL_LUFF, 0.0, 1.0)
	return lerpf(BOOM_LEN, HEAD_CHORD, f)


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
	var tack: Vector3 = bv(TACK)
	var top: Vector3 = bf(MAST_X, MAST_TOP, 0.0)
	var head: Vector3 = tack + (top - tack).normalized() * JIB_HEAD_ALONG
	var fdir: Vector3 = bf(-cos(ja), 0.0, sin(ja))
	var perp: Vector3 = bf(sin(ja), 0.0, cos(ja)) * lee
	var clew: Vector3 = tack + fdir * (JIB_FOOT * furl) + Vector3.UP * (JIB_CLEW_RISE * furl)
	var luffing: bool = p.jib_luffing
	var cl: float = SailCoeffs.cl_cd(p.jib_aoa, cfg.jib_cl_max).x / cfg.jib_cl_max
	var depth: float = clampf(absf(cl), 0.0, 1.0) * CAMBER
	var surf := func(v: float, u: float) -> Vector3:
		var l: Vector3 = tack.lerp(head, v)
		var e: Vector3 = clew.lerp(head, v)
		var chord: float = l.distance_to(e)
		var off: float = depth * chord * _camber_shape(u)
		if luffing:
			off += RIPPLE_M * sin(u) * sin(TAU * (RIPPLE_HZ * t - u * chord / RIPPLE_WAVELENGTH_M))
		return l.lerp(e, u) + perp * off
	if furl > 0.02:
		var pts := PackedVector3Array()
		for i in MAIN_ROWS + 1:
			for k in MAIN_COLS + 1:
				pts.append(surf.call(float(i) / MAIN_ROWS, float(k) / MAIN_COLS))
		SailMesh.grid(_cloth, pts, MAIN_COLS, MAIN_ROWS, CLOTH)
		# Luff telltales: red on the port face, green on the starboard face.
		var aoa: float = rad_to_deg(p.jib_aoa)
		for v: float in [0.25, 0.5, 0.75]:
			var l: Vector3 = tack.lerp(head, v)
			var e: Vector3 = clew.lerp(head, v)
			var chord: float = maxf(l.distance_to(e), 1e-3)
			var aft: Vector3 = (e - l) / chord
			var q: Vector3 = surf.call(v, minf(TELLTALE_BEHIND / chord, 0.9))
			for face: float in [-1.0, 1.0]:  # -1 port, +1 starboard
				var n: Vector3 = bf(sin(ja), 0.0, cos(ja)) * face  # toward that face's side
				var windward: bool = face != lee
				var d: Vector3 = aft
				if windward and aoa < AOA_LIFT_DEG:
					var fl: float = sin(TAU * 4.0 * t + v * 9.0 + face)
					d = (aft * 0.4 + Vector3.UP * 0.7 + n * (0.4 + 0.3 * fl)).normalized()
				elif not windward and aoa > AOA_STALL_DEG:
					d = (Vector3.DOWN * 0.8 + aft * 0.2 + n * 0.2).normalized()
				else:
					d = (aft + n * 0.08 * sin(TAU * 3.0 * t + v * 5.0)).normalized()
				var curl: Vector3 = Vector3.ZERO
				if not windward and aoa > AOA_STALL_DEG:
					curl = -aft
				_telltale(q + n * 0.03, d, curl, STBD_GREEN if face > 0.0 else PORT_RED, n)
	# Furled sail on the forestay.
	SailMesh.cylinder(_cloth, tack, head, FURL_R0 + FURL_R1 * (1.0 - furl), 6, CLOTH)
	# Furler drum with a mark that turns 4 times from out to in.
	var drum_b: Vector3 = tack + Vector3.DOWN * 0.12
	SailMesh.cylinder(_cloth, drum_b, tack, 0.08, 8, SPAR)
	var ang: float = TAU * DRUM_TURNS * (1.0 - furl)
	var mark: Vector3 = drum_b + Vector3.UP * 0.06 + Vector3(cos(ang), 0.0, sin(ang)) * 0.085
	SailMesh.dot(_cloth, mark, Vector3(cos(ang), 0.0, sin(ang)), 0.05, VANE)
	# Whisker pole.
	if p.jib_poled:
		SailMesh.cylinder(_cloth, bf(MAST_X, POLE_Y, 0.0), clew, 0.03, 5, SPAR)
	return {"clew": clew}


## One ribbon from q along d, optionally curling toward `curl` at its end.
func _telltale(q: Vector3, d: Vector3, curl: Vector3, color: Color, face: Vector3) -> void:
	var half: float = TELLTALE_LEN * 0.5
	var m: Vector3 = q + d * half
	var e: Vector3 = m + (d + curl * 1.2).normalized() * half
	SailMesh.ribbon(_cloth, PackedVector3Array([q, m, e]), TELLTALE_W, face, color)


## Windex at the masthead: the arrow points into the apparent wind.
func _windex(p: BoatPhysics) -> void:
	var c: Vector3 = bf(MAST_X, MAST_TOP + 0.15, 0.0)
	var into: Vector3 = bf(cos(p.awa), 0.0, sin(p.awa))
	var side: Vector3 = into.cross(Vector3.UP).normalized()
	var tip: Vector3 = c + into * 0.45
	var tail: Vector3 = c - into * 0.35
	SailMesh.cylinder(_cloth, bf(MAST_X, MAST_TOP, 0.0), c, 0.015, 4, VANE)
	SailMesh.ribbon(_cloth, PackedVector3Array([tail, tip - into * 0.1]), 0.03, Vector3.UP, VANE)
	SailMesh.tri(
		_cloth, tip, tip - into * 0.12 + side * 0.06, tip - into * 0.12 - side * 0.06, VANE
	)
	SailMesh.quad(
		_cloth,
		tail,
		tail + into * 0.15,
		tail + into * 0.12 + Vector3.UP * 0.12,
		tail + Vector3.UP * 0.15,
		VANE
	)
	# Fixed reference tabs 30 deg either side of dead aft.
	for s: float in [-1.0, 1.0]:
		var r: Vector3 = bf(-cos(deg_to_rad(30.0)), 0.0, s * sin(deg_to_rad(30.0)))
		SailMesh.ribbon(_cloth, PackedVector3Array([c, c + r * 0.3]), 0.02, Vector3.UP, VANE)


## Stern flag on its staff, streaming downwind and flapping faster in more wind.
func _flag(p: BoatPhysics, t: float) -> void:
	var foot: Vector3 = bv(FLAG_STAFF)
	var top: Vector3 = foot + Vector3.UP * FLAG_STAFF_H
	SailMesh.cylinder(_cloth, foot, top, 0.02, 4, SPAR)
	var lift: float = clampf(p.aws / 3.0, 0.0, 1.0)
	var down_wind: Vector3 = bf(-cos(p.awa), 0.0, -sin(p.awa))
	var fly: Vector3 = (
		(down_wind * lift + Vector3.DOWN * (1.0 - lift) + down_wind * 0.05).normalized()
	)
	var across: Vector3 = fly.cross(Vector3.UP)
	if across.length_squared() < 1e-6:
		across = down_wind.cross(Vector3.UP)
	across = across.normalized()
	var drop: Vector3 = across.cross(fly).normalized()
	if drop.y > 0.0:
		drop = -drop
	var hz: float = 0.5 + 0.25 * p.aws
	var cols: int = 4
	var pts := PackedVector3Array()
	for i in 3:
		for k in cols + 1:
			var u: float = float(k) / float(cols)
			var wave: float = 0.1 * u * sin(TAU * hz * t - 4.0 * u)
			pts.append(top + fly * (u * FLAG_W) + drop * (FLAG_H * float(i) / 2.0) + across * wave)
	SailMesh.grid(_cloth, pts, cols, 2, FLAG)
