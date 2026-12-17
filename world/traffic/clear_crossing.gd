class_name ClearCrossing
extends RefCounted
## Issue #17: the geometry of a `crossing_clear` encounter (Traffic.spawn_encounter): an AI boat
## that starts distance_m off the player's bow at angle_deg (positive: to starboard) and is aimed
## to cross ahead of the player with a closest point of approach of miss_m, if the player holds
## course and speed. Also run_clear, the check that its straight run stays in clear water.

const KN: float = 0.514444
const RUN_PAST_M: float = 1000.0  # the run goes on this far past the meet point
const SAMPLE_M: float = 10.0
const LAND_CLEAR_M: float = 20.0
const DEPTH_EXTRA_M: float = 1.0
const SLOOP_ITERATIONS: int = 6
const MIN_CLOSING_F: float = 1.3  # a boat too slow to reach the miss line goes this x faster


## The run for `own` (Traffic.player_vessel) and `relative` = {distance_m, angle_deg, speed_kn,
## miss_m, type (AiBoat.Type)}: {start, heading, kn, length_m, meet, type, cpa_m, tcpa_s}, or {}
## when no run fits. A sloop sails the polar for its heading (wind_kn and wind_from, rad, from
## `wind`, a Vector2 (kn, from)); a heading it cannot sail makes it a motorboat at speed_kn.
static func plan(own: Dictionary, relative: Dictionary, wind := Vector2(10.0, 0.0)) -> Dictionary:
	var p: Vector2 = own["pos"]
	var vp: Vector2 = own["vel"]
	var h: float = float(own["heading"])
	var fwd := Vector2(sin(h), -cos(h))
	var dist: float = float(relative.get("distance_m", 1000.0))
	var ang: float = deg_to_rad(float(relative.get("angle_deg", 50.0)))
	var miss: float = float(relative.get("miss_m", 250.0))
	var type: int = int(relative.get("type", AiBoat.Type.MOTORBOAT))
	var kn: float = float(relative.get("speed_kn", 8.0))
	var start: Vector2 = p + Vector2(sin(h + ang), -cos(h + ang)) * dist
	var out: Dictionary = {}
	if type == AiBoat.Type.SLOOP:
		var s_kn: float = kn
		for i: int in SLOOP_ITERATIONS:
			out = _aim(start, p, vp, fwd, miss, s_kn)
			if out.is_empty():
				break
			var off: float = absf(rad_to_deg(angle_difference(float(out["heading"]), wind.y)))
			s_kn = Polars.speed_kn(wind.x, off)
		if not out.is_empty():
			var off2: float = absf(rad_to_deg(angle_difference(float(out["heading"]), wind.y)))
			var beat: float = Polars.best_upwind_twa(wind.x)
			if off2 < beat + 2.0 or off2 > 148.0 or s_kn < 2.0:
				out = {}  # not a heading it can hold under sail
	if out.is_empty():
		type = AiBoat.Type.MOTORBOAT
		out = _aim(start, p, vp, fwd, miss, kn)
	if out.is_empty():
		return {}
	out["type"] = type
	out["start"] = start
	var meet: Variant = Geometry2D.line_intersects_line(start, out["vel"], p, fwd)
	var m: Vector2 = meet if meet != null else start + (out["vel"] as Vector2) * out["tcpa_s"]
	out["meet"] = m
	out["length_m"] = start.distance_to(m) + RUN_PAST_M
	return out


## Heading and speed so that the relative track passes `miss` from the player, ahead of it.
static func _aim(
	start: Vector2, p: Vector2, vp: Vector2, fwd: Vector2, miss: float, kn: float
) -> Dictionary:
	var r0: Vector2 = start - p
	var d: float = r0.length()
	if d <= miss + 1.0:
		return {}
	var alpha: float = asin(miss / d)
	var s: float = kn * KN
	var best: Dictionary = {}
	for sgn: float in [1.0, -1.0]:
		var u: Vector2 = (-r0 / d).rotated(sgn * alpha)
		var t_along: float = -r0.dot(u)  # metres of relative travel to the CPA
		var cpa_pt: Vector2 = r0 + u * t_along
		if cpa_pt.dot(fwd) <= 0.0:
			continue  # it would pass astern
		var lam: float = _closing(vp, u, s)
		if lam <= 0.0:
			lam = _closing(vp, u, maxf(s, vp.length() * MIN_CLOSING_F))
			if lam <= 0.0:
				continue
		var vo: Vector2 = vp + u * lam
		best = {
			"heading": fposmod(atan2(vo.x, -vo.y), TAU),
			"kn": vo.length() / KN,
			"vel": vo,
			"cpa_m": cpa_pt.length(),
			"tcpa_s": t_along / lam,
		}
		break
	return best


## lambda > 0 with |vp + u lambda| = s; -1 when there is none.
static func _closing(vp: Vector2, u: Vector2, s: float) -> float:
	var b: float = vp.dot(u)
	var disc: float = b * b - (vp.length_squared() - s * s)
	if disc < 0.0:
		return -1.0
	var lam: float = -b + sqrt(disc)
	return lam if lam > 0.1 else -1.0


## A straight run from `start` along compass heading `heading` (rad) for length_m is clear:
## depth at least draft_m + 1 m at chart datum, LAND_CLEAR_M clear of land and of contact shapes
## (docks, pilings), sampled every SAMPLE_M. Issue #18: and, with contact ice in `ice`, at least
## zone_pad_m outside the charted ice zone along the whole run.
static func run_clear(
	start: Vector2, heading: float, length_m: float, draft_m: float, ice: IceField = null
) -> bool:
	var dir := Vector2(sin(heading), -cos(heading))
	if ice != null and ice.contact_on:
		if ice.zone.line_within(start, dir, length_m, ice.config.zone_pad_m):
			return false
	var side := Vector2(-dir.y, dir.x)
	var n: int = maxi(1, ceili(length_m / SAMPLE_M))
	for k: int in n + 1:
		var q: Vector2 = start + dir * (length_m * k / n)
		if Seabed.has_region():
			if not Seabed.region.rect().has_point(q):
				return false
			if Seabed.depth_below_lat(q) < draft_m + DEPTH_EXTRA_M:
				return false
			for o: Vector2 in [side, -side, dir, -dir]:
				if Seabed.is_land(q + o * LAND_CLEAR_M):
					return false
		var box := Rect2(q - Vector2.ONE * LAND_CLEAR_M, Vector2.ONE * LAND_CLEAR_M * 2.0)
		if not ContactWorld.query(box).is_empty():
			return false
	return true
