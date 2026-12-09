class_name AutoNav
extends RefCounted
## Auto-sail's chart work (ticket 08): bearings, the depth probe for hazard avoidance and the
## choice of an anchoring spot. Static and headless; reads Seabed only.

## The Autopilot members saved by name (bool, int, enum and float members).
const PILOT_SAVE_KEYS: Array[String] = [
	"enabled",
	"assist_helm",
	"assist_trim",
	"assist_reef",
	"auto_anchor",
	"course",
	"route_loop",
	"route_index",
	"phase",
	"mode",
	"_side",
	"_leg_t",
	"_turn",
	"_target_side",
	"_leeway",
	"_have_wind",
	"_sample_t",
	"_since_reef",
	"_below_t",
	"_jib_storm",
	"_engine_goal",
	"_engine_stop",
	"_engine_ours",
	"_engine_off_when_sailing",
	"_irons_t",
	"_irons_side",
	"_irons_prev_step",
	"_retry_t",
	"_hoist_sent",
	"_a_step",
	"_check_t",
	"_raise_far",
	"_helm_i",
	"_via_motor",
]

const PROBE_STEP_M: float = 10.0


## Compass bearing from a to b (x, z), radians.
static func bearing(a: Vector2, b: Vector2) -> float:
	var d: Vector2 = b - a
	return wrapf(atan2(d.x, -d.y), 0.0, TAU)


## Distance of the first sample (every 10 m from 10 m) under min_depth along heading h from
## pos out to dist; INF when none.
static func shallow_at(pos: Vector2, h: float, dist: float, min_depth: float) -> float:
	var dir: Vector2 = Vector2(sin(h), -cos(h))
	var d: float = PROBE_STEP_M
	while d <= dist + 1e-3:
		if Seabed.depth(pos + dir * d) < min_depth:
			return d
		d += PROBE_STEP_M
	return INF


## The grid point nearest the anchorage centre that is sand, within the depth band, and whose
## swing circle has no water under swing_min_depth_m; spots in `tried` are skipped. Null when
## none.
static func pick_spot(centre: Vector2, cfg: AutoConfig, tried: Array[Vector2]) -> Variant:
	var r: float = cfg.anchor_search_m
	var g: float = cfg.anchor_grid_m
	var n: int = floori(r / g)
	var best: Variant = null
	var best_d: float = INF
	for i in range(-n, n + 1):
		for j in range(-n, n + 1):
			var p: Vector2 = centre + Vector2(i * g, j * g)
			var d: float = p.distance_to(centre)
			if d > r or d >= best_d or _near_any(p, tried, g * 0.5):
				continue
			if Seabed.bottom(p) != Seabed.Bottom.SAND:
				continue
			var depth: float = Seabed.depth(p)
			if depth < cfg.anchor_depth_min_m or depth > cfg.anchor_depth_max_m:
				continue
			var swing: float = cfg.swing_per_depth * depth + cfg.swing_extra_m
			if not swing_clear(p, swing, g, cfg.swing_min_depth_m):
				continue
			best = p
			best_d = d
	return best


## True when no grid sample within radius of p is shallower than min_depth.
static func swing_clear(p: Vector2, radius: float, grid: float, min_depth: float) -> bool:
	var n: int = ceili(radius / grid)
	for i in range(-n, n + 1):
		for j in range(-n, n + 1):
			var q: Vector2 = p + Vector2(i * grid, j * grid)
			if q.distance_to(p) <= radius and Seabed.depth(q) < min_depth:
				return false
	return true


static func _near_any(p: Vector2, points: Array[Vector2], dist: float) -> bool:
	for t: Vector2 in points:
		if t.distance_to(p) < dist:
			return true
	return false


## [x, z] (a save file's array) as a Vector2; zero when malformed (Autopilot.from_dict).
static func vec(v: Variant) -> Vector2:
	var a: Array = v as Array
	if a == null or a.size() < 2:
		return Vector2.ZERO
	return Vector2(float(a[0]), float(a[1]))


## Appends v to buf and keeps the last n_samples (at least 1).
static func push(buf: PackedFloat32Array, v: float, n_samples: float) -> void:
	buf.append(v)
	var n: int = maxi(1, roundi(n_samples))
	while buf.size() > n:
		buf.remove_at(0)


static func mean(buf: PackedFloat32Array) -> float:
	if buf.is_empty():
		return 0.0
	var s: float = 0.0
	for v in buf:
		s += v
	return s / float(buf.size())
