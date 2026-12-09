class_name PlotLayer
extends RefCounted
## Everything plotted on the chart with the chart tools (ticket 38): lines of position, course
## lines, fixes and the dead-reckoning track, drawn like pencil work on a paper chart. Use `draw`
## as a ChartView overlay (full chart only). World owns one; it is saved after the track.
## Positions are world x, z metres; bearings are magnetic degrees (what the navigator reads);
## times are Clock.sim_time (real seconds of play: DR runs on real elapsed time, spec section 2)
## with the game clock time kept for the labels.

const NM_M: float = 1852.0
const KN: float = 0.514444
const LOP_NM: float = 3.0  # a line of position is drawn this long from its landmark
const COURSE_NM: float = 3.0  # a plotter course line, from its point
const DR_TICK_S: float = 300.0  # a DR tick and time every 5 real minutes
const PENCIL := Color(0.16, 0.16, 0.17, 0.85)
const PENCIL_SOFT := Color(0.16, 0.16, 0.17, 0.55)
const PENCIL_PX: float = 1.5
const DASH_PX: float = 7.0
const LABEL_PX: int = 12
const LABEL_AT: float = 0.55  # where along a line its label sits
const FIX_R: float = 7.0
const TICK_PX: float = 6.0
const PAPER := Color(1.0, 1.0, 1.0, 0.6)  # the halo that keeps pencil text readable

## { "a": Vector2, "b": Vector2, "label": String, "kind": &"lop"|&"course"|&"dr" }
var lines: Array[Dictionary] = []
## { "p": Vector2, "sim_time": float, "label": "Fix 14:20", "game_time": float }
var fixes: Array[Dictionary] = []
## { "from": Vector2, "course_deg_m": float, "speed_kn": float, "start_sim_time": float,
##   "start_game_time": float }; empty = no DR track
var dr_track: Dictionary = {}
var bearings_taken: int = 0  # seeds each hand-bearing compass error (BearingTool)


func clear() -> void:
	lines.clear()
	fixes.clear()
	dr_track = {}


func is_empty() -> bool:
	return lines.is_empty() and fixes.is_empty() and dr_track.is_empty()


# --- geometry ---


## Unit vector (world x, z) of a true bearing in degrees: 0 = north (−Z), 90 = east (+X).
static func dir_true(true_deg: float) -> Vector2:
	var r: float = deg_to_rad(true_deg)
	return Vector2(sin(r), -cos(r))


## Magnetic degrees -> true degrees (magnetic = true − variation).
static func true_from_magnetic(mag_deg: float) -> float:
	return fposmod(mag_deg + NavUtil.variation_deg(), 360.0)


## The line of position for a bearing (magnetic) taken on a landmark: from the landmark along
## the reciprocal, LOP_NM long.
static func lop_points(landmark: Vector2, bearing_m: float) -> PackedVector2Array:
	var d: Vector2 = dir_true(true_from_magnetic(bearing_m))
	return PackedVector2Array([landmark, landmark - d * LOP_NM * NM_M])


## Where the lines through a1 along d1 and through a2 along d2 cross; Vector2.INF if parallel.
static func intersect(a1: Vector2, d1: Vector2, a2: Vector2, d2: Vector2) -> Vector2:
	var den: float = d1.cross(d2)
	if absf(den) < 1e-9:
		return Vector2.INF
	var t: float = (a2 - a1).cross(d2) / den
	return a1 + d1 * t


## The angle (degrees, 0..90) at which two bearings' lines cross.
static func crossing_deg(b1_deg: float, b2_deg: float) -> float:
	var d: float = absf(fposmod(b1_deg - b2_deg + 180.0, 360.0) - 180.0)
	return minf(d, 180.0 - d)


## "1.00 nm" (dividers: two decimals).
static func nm_text(m: float) -> String:
	return TranslationServer.translate("PLOT_NM2") % ("%.2f" % (m / NM_M))


## "047°M" from magnetic degrees.
static func deg_m_text(mag_deg: float) -> String:
	var m: int = roundi(mag_deg) % 360
	return TranslationServer.translate("NAV_DEG_M") % ("%03d" % m)


# --- adding ---


func add_lop(landmark: Vector2, bearing_m: float, game_time: float) -> Dictionary:
	var pts: PackedVector2Array = lop_points(landmark, bearing_m)
	var label: String = "%s %s" % [deg_m_text(bearing_m), NavUtil.format_clock(game_time)]
	var e: Dictionary = {"a": pts[0], "b": pts[1], "label": label, "kind": &"lop"}
	lines.append(e)
	return e


func add_course(from: Vector2, bearing_m: float) -> Dictionary:
	var d: Vector2 = dir_true(true_from_magnetic(bearing_m))
	var e: Dictionary = {
		"a": from,
		"b": from + d * COURSE_NM * NM_M,
		"label": deg_m_text(bearing_m),
		"kind": &"course"
	}
	lines.append(e)
	return e


## A fix where two lines of position cross; true_pos is where the boat really was when the
## second bearing was taken (Events.fix_plotted: the logbook rule).
func add_fix(p: Vector2, sim_time: float, game_time: float, true_pos: Vector2) -> Dictionary:
	var label: String = TranslationServer.translate("PLOT_FIX") % NavUtil.format_clock(game_time)
	var e: Dictionary = {"p": p, "sim_time": sim_time, "label": label, "game_time": game_time}
	fixes.append(e)
	Events.fix_plotted.emit(p, true_pos)
	return e


func last_fix() -> Dictionary:
	return fixes.back() if not fixes.is_empty() else {}


## Starts (or restarts) the DR track from fix at a course (magnetic) and speed, both rounded as
## the navigator reads them (1 degree, 0.1 kn).
func start_dr(fix: Dictionary, course_deg_m: float, speed_kn: float) -> void:
	dr_track = {
		"from": fix["p"],
		"course_deg_m": float(roundi(course_deg_m) % 360),
		"speed_kn": roundf(speed_kn * 10.0) / 10.0,
		"start_sim_time": float(fix["sim_time"]),
		"start_game_time": float(fix.get("game_time", Clock.game_time)),
	}


## The DR position at sim time t (the track's start before it).
func dr_position(t: float) -> Vector2:
	if dr_track.is_empty():
		return Vector2.INF
	var el: float = maxf(0.0, t - float(dr_track["start_sim_time"]))
	var d: Vector2 = dir_true(true_from_magnetic(float(dr_track["course_deg_m"])))
	return dr_track["from"] + d * float(dr_track["speed_kn"]) * KN * el


## The DR track's ticks up to sim time t: { p, game_time }, one every DR_TICK_S.
func dr_ticks(t: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if dr_track.is_empty():
		return out
	var t0: float = float(dr_track["start_sim_time"])
	var g0: float = float(dr_track["start_game_time"])
	var k: int = 1
	while t0 + k * DR_TICK_S <= t + 1e-6:
		var tt: float = t0 + k * DR_TICK_S
		out.append({"p": dr_position(tt), "game_time": g0 + k * DR_TICK_S * Clock.day_rate})
		k += 1
	return out


# --- save (ticket 25) ---


func to_dict() -> Dictionary:
	var ls: Array = []
	for e: Dictionary in lines:
		var a: Vector2 = e["a"]
		var b: Vector2 = e["b"]
		ls.append(
			{"a": [a.x, a.y], "b": [b.x, b.y], "label": e["label"], "kind": String(e["kind"])}
		)
	var fs: Array = []
	for f: Dictionary in fixes:
		var p: Vector2 = f["p"]
		(
			fs
			. append(
				{
					"p": [p.x, p.y],
					"sim_time": f["sim_time"],
					"label": f["label"],
					"game_time": f.get("game_time", 0.0),
				}
			)
		)
	var dr: Dictionary = {}
	if not dr_track.is_empty():
		dr = dr_track.duplicate()
		var fr: Vector2 = dr_track["from"]
		dr["from"] = [fr.x, fr.y]
	return {"lines": ls, "fixes": fs, "dr_track": dr, "bearings_taken": bearings_taken}


func from_dict(d: Dictionary) -> void:
	clear()
	for v: Variant in d.get("lines", []):
		var e: Dictionary = v
		(
			lines
			. append(
				{
					"a": _vec(e["a"]),
					"b": _vec(e["b"]),
					"label": str(e.get("label", "")),
					"kind": StringName(str(e.get("kind", "lop"))),
				}
			)
		)
	for v: Variant in d.get("fixes", []):
		var f: Dictionary = v
		(
			fixes
			. append(
				{
					"p": _vec(f["p"]),
					"sim_time": float(f.get("sim_time", 0.0)),
					"label": str(f.get("label", "")),
					"game_time": float(f.get("game_time", 0.0)),
				}
			)
		)
	var dr: Dictionary = d.get("dr_track", {})
	if not dr.is_empty():
		dr_track = {
			"from": _vec(dr["from"]),
			"course_deg_m": float(dr.get("course_deg_m", 0.0)),
			"speed_kn": float(dr.get("speed_kn", 0.0)),
			"start_sim_time": float(dr.get("start_sim_time", 0.0)),
			"start_game_time": float(dr.get("start_game_time", 0.0)),
		}
	bearings_taken = int(d.get("bearings_taken", 0))


static func _vec(v: Variant) -> Vector2:
	var a: Array = v
	return Vector2(float(a[0]), float(a[1]))


# --- drawing ---


## ChartView overlay: lines of position and course lines (solid pencil, label along the line),
## fixes (a circle with a dot and the time), the DR track (dashed, a tick and the time every 5
## minutes, a half circle at the DR position).
func draw(view: ChartView) -> void:
	var ci: Control = view.canvas()
	for e: Dictionary in lines:
		var a: Vector2 = view.world_to_view(e["a"])
		var b: Vector2 = view.world_to_view(e["b"])
		ci.draw_line(a, b, PENCIL, PENCIL_PX, true)
		_line_label(
			ci, a, b, String(e["label"]), Rect2(Vector2(0.0, 80.0), view.size - Vector2(0, 80))
		)
	_draw_dr(view, ci)
	for f: Dictionary in fixes:
		var q: Vector2 = view.world_to_view(f["p"])
		fix_symbol(ci, q)
		label(ci, q + Vector2(FIX_R + 4.0, -FIX_R - 2.0), String(f["label"]))


static func fix_symbol(ci: CanvasItem, q: Vector2) -> void:
	ci.draw_circle(q, FIX_R + 1.5, PAPER, false, 3.0, true)
	ci.draw_circle(q, FIX_R, PENCIL, false, PENCIL_PX, true)
	ci.draw_circle(q, 1.8, PENCIL, true, -1.0, true)


## Pencil text with a soft paper halo, left aligned at baseline-left `at`.
static func label(ci: CanvasItem, at: Vector2, s: String, col: Color = PENCIL) -> void:
	var f: Font = ChartStyle.italic()
	ci.draw_string_outline(f, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_PX, 3, PAPER)
	ci.draw_string(f, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_PX, col)


## A label written along the line a-b (reading left to right), just above it, LABEL_AT of the
## way from a (past a fix near the boat, away from the landmark's own symbol and light).
static func _line_label(ci: CanvasItem, a: Vector2, b: Vector2, s: String, vis: Rect2) -> void:
	var span: Vector2 = clip(a, b, vis.grow(-20.0))
	var px_len: float = a.distance_to(b)
	if s == "" or px_len < 40.0 or span.y <= span.x:
		return
	var d: Vector2 = (b - a).normalized()
	if d.x < 0.0:
		d = -d
	var f: Font = ChartStyle.italic()
	var w: float = f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_PX).x
	var half: float = (w * 0.5 + 4.0) / px_len  # the label's half length as a fraction
	if span.y - span.x < half * 2.0:
		return
	var mid: Vector2 = a.lerp(b, clampf(LABEL_AT, span.x + half, span.y - half))
	var n := Vector2(d.y, -d.x)  # screen "up" side of the line
	if n.y > 0.0:
		n = -n
	var at: Vector2 = mid - d * w * 0.5 + n * 4.0
	ci.draw_set_transform(at, d.angle())
	ci.draw_string_outline(f, Vector2.ZERO, s, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_PX, 3, PAPER)
	ci.draw_string(f, Vector2.ZERO, s, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_PX, PENCIL)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)


## The part of segment a-b inside r, as fractions (t0, t1) of the way from a; t1 < t0 = none.
static func clip(a: Vector2, b: Vector2, r: Rect2) -> Vector2:
	var t0: float = 0.0
	var t1: float = 1.0
	var d: Vector2 = b - a
	for axis: int in 2:
		var lo: float = r.position[axis]
		var hi: float = r.end[axis]
		if absf(d[axis]) < 1e-9:
			if a[axis] < lo or a[axis] > hi:
				return Vector2(1.0, 0.0)
			continue
		var ta: float = (lo - a[axis]) / d[axis]
		var tb: float = (hi - a[axis]) / d[axis]
		t0 = maxf(t0, minf(ta, tb))
		t1 = minf(t1, maxf(ta, tb))
	return Vector2(t0, t1)


func _draw_dr(view: ChartView, ci: Control) -> void:
	if dr_track.is_empty():
		return
	var now: float = Clock.sim_time
	var a: Vector2 = view.world_to_view(dr_track["from"])
	var b: Vector2 = view.world_to_view(dr_position(now))
	if a.distance_to(b) > 1.0:
		ci.draw_dashed_line(a, b, PENCIL, PENCIL_PX, DASH_PX, true, true)
	var d: Vector2 = (b - a).normalized() if a.distance_to(b) > 1.0 else Vector2.RIGHT
	var n := Vector2(-d.y, d.x)
	for tk: Dictionary in dr_ticks(now):
		var q: Vector2 = view.world_to_view(tk["p"])
		ci.draw_line(q - n * TICK_PX, q + n * TICK_PX, PENCIL, PENCIL_PX, true)
		var side: Vector2 = n if n.y >= 0.0 else -n
		var s: String = NavUtil.format_clock(float(tk["game_time"]))
		label(ci, q + side * (TICK_PX + 4.0) + Vector2(-12.0, LABEL_PX * 0.8), s, PENCIL_SOFT)
	# DR position: a half circle across the track with a dot (the chart's DR symbol)
	var ang: float = d.angle()
	ci.draw_arc(b, FIX_R, ang - PI * 0.5, ang + PI * 0.5, 16, PENCIL, PENCIL_PX, true)
	ci.draw_line(b - n * FIX_R, b + n * FIX_R, PENCIL, PENCIL_PX, true)
	ci.draw_circle(b, 1.8, PENCIL, true, -1.0, true)
	var txt: String = (
		TranslationServer.translate("PLOT_DR_LABEL")
		% [deg_m_text(float(dr_track["course_deg_m"])), float(dr_track["speed_kn"])]
	)
	label(ci, b + Vector2(FIX_R + 4.0, FIX_R + LABEL_PX), txt)
