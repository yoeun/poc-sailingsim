class_name AutoClear
extends RefCounted
## Ticket 85: before auto-sail turns head to wind to hoist (after a cast off from a dock, a marina
## berth or a mooring, after raising the anchor, after a tow) it motors clear first. Clear means at
## least AutoConfig.clear_water_m from every ContactShape (docks, pontoons, breakwaters, moored
## boats), water under the keel deeper than the shallow alarm (Settings hud/shallow_alarm_m), at
## least clear_keel_m under the keel out to clear_deep_m all round (room to bear away once the main
## is up) and on every path and circle below, and the swept circle of the hoisting turn
## (clear_turn_radius_m, on the side the bow turns to the wind) free of shapes and shallows, and so
## is the run head to wind while the main goes up (clear_hoist_run_m). Until then the boat motors
## along the heading it had when the hoist began (the cast-off heading) while its next clear_ahead_m
## stay free; when they do not, it takes the heading (15 degree steps) with the longest free run,
## out to twice clear_ahead_m, the nearest one of those; heading up toward shallows or shapes that
## block the run to windward, it takes the one nearest downwind instead (Autopilot slows the engine
## while it turns more than 60 degrees and while the main goes up). Inside a marina's breakwater it
## motors out along its lane, through the gap to the entrance point first. After clear_max_s (a
## lagoon full of patch reefs) only the turn's circle and the run head to wind need to be free;
## after twice that it hoists anyway. With no destination it then holds open_course(). Probed every
## PROBE_S.

const PROBE_S: float = 0.5
const STEP_M: float = 5.0  # path and circle sample spacing
const LANE_A: float = 50.0  # marina (a): out of the walkway rows along the lane first
const GATE_IN_M: float = 20.0  # ... then this far inside the gap, then the entrance point
const LANE_HALF_M: float = 5.0  # free_run: depth also this far either side of the line
const OPEN_TWA_DEG: float = 60.0  # open_course: a close reach or further off
const OPEN_REACH_M: float = 200.0

var active: bool = false  # motoring clear: the hoist waits
var heading: float = 0.0  # compass rad to motor along
var t: float = 0.0  # s spent motoring clear
var _probe_t: float = 0.0
var _clear: bool = false  # the last probe's answer


## Starts motoring clear along heading h (the hoist's start).
func begin(h: float) -> void:
	active = true
	heading = h
	t = 0.0
	_probe_t = 0.0
	_clear = false


## True while the boat still has to motor clear (steer `heading`); false once clear to hoist.
func tick(p: BoatPhysics, wind_from: float, cfg: AutoConfig, dt: float) -> bool:
	if not active:
		return false
	t += dt
	_probe_t -= dt
	if _probe_t <= 0.0:
		_probe_t = PROBE_S
		_probe(p, wind_from, cfg)
	if _clear or t >= 2.0 * cfg.clear_max_s:
		active = false
	return active


func _probe(p: BoatPhysics, wind_from: float, cfg: AutoConfig) -> void:
	var gate: Variant = marina_waypoint(p.pos)
	if gate != null:
		_clear = false
		heading = AutoNav.bearing(p.pos, gate)
		return
	_clear = is_clear(p, wind_from, cfg, t >= cfg.clear_max_s)
	if _clear:
		return
	# Shallows or shapes up to windward: no room to hoist ahead of them, so get away downwind.
	var up: float = cfg.clear_hoist_run_m
	var to_wind: bool = absf(angle_difference(heading, wind_from)) < PI / 2.0
	if to_wind and free_run(p, wind_from, up, cfg) < up:
		heading = _free_heading(p, cfg, wind_from + PI)
	elif free_run(p, heading, cfg.clear_ahead_m, cfg) < cfg.clear_ahead_m:
		heading = _free_heading(p, cfg, heading)


## True when the boat may turn head to wind and hoist here.
## Relaxed: only the turn's circle and the run head to wind.
static func is_clear(
	p: BoatPhysics, wind_from: float, cfg: AutoConfig, relaxed: bool = false
) -> bool:
	if Seabed.has_region() and Seabed.depth(p.pos) < keel_limit_m() + p.cfg.draft_m:
		return false
	var limit: float = p.cfg.draft_m + cfg.clear_keel_m
	if not relaxed and not _deep_disc(p.pos, cfg.clear_deep_m, limit):
		return false
	if not relaxed and nearest_shape_m(p.pos, cfg.clear_water_m) < cfg.clear_water_m:
		return false
	# The turn's swept circle: on the side the bow swings toward the wind.
	var side: float = signf(angle_difference(p.heading, wind_from))
	var r: float = cfg.clear_turn_radius_m
	var c: Vector2 = p.pos + p.starboard() * side * r
	if nearest_shape_m(c, r + cfg.clear_path_half_m) < r + cfg.clear_path_half_m:
		return false
	if not _deep_disc(c, r, limit):
		return false
	# Head to wind under engine while the main goes up: that run stays free too.
	var up: float = cfg.clear_hoist_run_m
	return free_run(p, wind_from, up, cfg) >= up - 1e-3


## The marina waypoint to motor to while inside (or just outside) a marina's breakwater: along
## the lane out of the walkway rows, inside the gap, then the entrance point. Null elsewhere.
static func marina_waypoint(pos: Vector2) -> Variant:
	if Seabed.region == null:
		return null
	for isl: IslandData in Seabed.region.islands:
		if isl.type != IslandData.Type.MARINA:
			continue
		var m := IslandShapes.shape(isl) as IslandShapes.MarinaShape
		var q: Vector2 = DockPath.ab_of(m, pos)
		var e: Vector2 = m.ENTRANCE
		if not DockPath.in_basin(m, pos):
			var near_gap: bool = q.x >= e.x and q.x < e.x + m.ENTRANCE_OUT_M - STEP_M
			if near_gap and absf(q.y - e.y) < m.ENTRANCE_OUT_M:
				return m.world_ab(e.x + m.ENTRANCE_OUT_M, e.y)
			continue
		if q.x < LANE_A - STEP_M:
			return m.world_ab(LANE_A, q.y)
		if q.x < e.x - GATE_IN_M - STEP_M:
			return m.world_ab(e.x - GATE_IN_M, e.y)
		return m.world_ab(e.x + m.ENTRANCE_OUT_M, e.y)
	return null


## Distance (m) from pos to the nearest ContactShape within reach; INF when none.
static func nearest_shape_m(pos: Vector2, reach: float) -> float:
	var best: float = INF
	var box := Rect2(pos - Vector2(reach, reach), Vector2(reach, reach) * 2.0)
	for sh: ContactShape in ContactWorld.query(box):
		best = minf(best, DockPath.shape_distance(sh, pos))
	return best


## How far (m, at most reach) along h (and LANE_HALF_M either side) the water stays clear_keel_m
## under the keel and clear_path_half_m off every shape.
static func free_run(p: BoatPhysics, h: float, reach: float, cfg: AutoConfig) -> float:
	var dir: Vector2 = DockPath.heading_vec(h)
	var side := Vector2(-dir.y, dir.x) * LANE_HALF_M
	var limit: float = p.cfg.draft_m + cfg.clear_keel_m
	var d: float = STEP_M
	while d <= reach + 1e-3:
		var q: Vector2 = p.pos + dir * d
		if Seabed.has_region() and minf(Seabed.depth(q - side), Seabed.depth(q + side)) < limit:
			return d - STEP_M
		if Seabed.has_region() and Seabed.depth(q) < limit:
			return d - STEP_M
		if nearest_shape_m(q, cfg.clear_path_half_m) < cfg.clear_path_half_m:
			return d - STEP_M
		d += STEP_M
	return reach


## With no destination, the course to hold once the main is up: off the wind by at least
## OPEN_TWA_DEG, the longest free run (out to OPEN_REACH_M), the nearest to `keep` of those.
static func open_course(p: BoatPhysics, wind_from: float, keep: float, cfg: AutoConfig) -> float:
	var best: float = keep
	var best_run: float = -1.0
	for k: int in range(0, 13):
		for sgn: float in [1.0, -1.0]:
			var h: float = wrapf(keep + sgn * deg_to_rad(15.0 * k), 0.0, TAU)
			if absf(angle_difference(h, wind_from)) < deg_to_rad(OPEN_TWA_DEG):
				continue
			var run: float = free_run(p, h, OPEN_REACH_M, cfg)
			if run > best_run + 1e-3:
				best = h
				best_run = run
	return best


## Depth under the keel the shallow alarm sounds at (ticket 20's setting).
static func keel_limit_m() -> float:
	return float(
		Settings.get_value(
			ShallowAlarm.SETTING_SECTION, ShallowAlarm.SETTING_KEY, ShallowAlarm.DEFAULT_ALARM_M
		)
	)


## The heading with the longest free run (out to twice clear_ahead_m), nearest pref.
func _free_heading(p: BoatPhysics, cfg: AutoConfig, pref: float) -> float:
	var reach: float = 2.0 * cfg.clear_ahead_m
	var best: float = wrapf(pref, 0.0, TAU)
	var best_run: float = free_run(p, best, reach, cfg)
	for k: int in range(1, 13):
		for sgn: float in [1.0, -1.0]:
			var h: float = wrapf(pref + sgn * deg_to_rad(15.0 * k), 0.0, TAU)
			var run: float = free_run(p, h, reach, cfg)
			if run > best_run + 1e-3:
				best = h
				best_run = run
	return best


static func _deep_disc(c: Vector2, r: float, limit: float) -> bool:
	if not Seabed.has_region():
		return true
	var step: float = maxf(STEP_M, r / 5.0)
	var n: int = ceili(r / step)
	for i: int in range(-n, n + 1):
		for j: int in range(-n, n + 1):
			var q: Vector2 = c + Vector2(i, j) * step
			if q.distance_to(c) <= r and Seabed.depth(q) < limit:
				return false
	return true


func to_dict() -> Dictionary:
	return {"active": active, "heading": heading, "t": t, "probe_t": _probe_t, "clear": _clear}


func from_dict(d: Dictionary) -> void:
	active = bool(d.get("active", false))
	heading = float(d.get("heading", 0.0))
	t = float(d.get("t", 0.0))
	_probe_t = float(d.get("probe_t", 0.0))
	_clear = bool(d.get("clear", false))
