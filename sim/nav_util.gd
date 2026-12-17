class_name NavUtil
extends RefCounted
## Navigation helpers (#53): true and magnetic bearings, distances in nautical miles, VMG
## toward a point, ETA in real seconds and the game clock time of arrival, and the display
## names of destinations. Code stays in true radians; magnetic degrees are for display only.

const NM_M: float = 1852.0
const MIN_VMG: float = 0.1  # m/s; slower than this toward the target = no ETA
const DEFAULT_VARIATION_DEG: float = -12.0  # with no region loaded (Calder Islands: 12° W)
const METRES_BELOW_NM: float = 0.2  # distances under this many nm are given in metres


## Bearing in degrees 0..360 from `from` to `to`: 0 = north (−Z), 90 = east (+X).
static func bearing_true_deg(from: Vector2, to: Vector2) -> float:
	var d: Vector2 = to - from
	return fposmod(rad_to_deg(atan2(d.x, -d.y)), 360.0)


## The loaded region's magnetic variation in degrees (west negative).
static func variation_deg() -> float:
	if Seabed.region != null:
		return Seabed.region.magnetic_variation_deg
	return DEFAULT_VARIATION_DEG


## Magnetic = true − variation (variation W is negative): with 12° W, 254°T -> 266°M.
static func to_magnetic_deg(true_deg: float) -> float:
	return fposmod(true_deg - variation_deg(), 360.0)


## "266°M": a true bearing in radians shown as whole magnetic degrees.
static func magnetic_text(true_rad: float) -> String:
	var m: int = roundi(to_magnetic_deg(rad_to_deg(true_rad))) % 360
	return TranslationServer.translate("NAV_DEG_M") % ("%03d" % m)


static func distance_nm(a: Vector2, b: Vector2) -> float:
	return a.distance_to(b) / NM_M


## Velocity made good toward dest (m/s), from pos moving at vel.
static func vmg_to(pos: Vector2, vel: Vector2, dest: Vector2) -> float:
	var d: Vector2 = dest - pos
	if d.length_squared() < 1e-9:
		return 0.0
	return vel.dot(d.normalized())


## Real seconds to cover dist_m at vmg; INF when vmg < 0.1 m/s.
static func eta_real_s(dist_m: float, vmg: float) -> float:
	if vmg < MIN_VMG:
		return INF
	return dist_m / vmg


## Game clock time of arrival: game_time + eta_real_s × day_rate.
static func eta_game_time(eta_real: float) -> float:
	return Clock.game_time + eta_real * Clock.day_rate


## "15:40", or "Day 3, 15:40" when game_time is not today.
static func format_clock(game_time: float) -> String:
	var m: int = int(floorf(fposmod(game_time / 60.0, 1440.0) + 1e-6))
	var hhmm: String = "%02d:%02d" % [floori(m / 60.0) % 24, m % 60]
	var day: int = int(game_time / 86400.0) + 1
	if day == Clock.day():
		return hhmm
	return TranslationServer.translate("NAV_DAY_TIME") % [day, hhmm]


## "1.8 nm" (one decimal), or "340 m" (nearest 10 m) under 0.2 nm.
static func format_distance(m: float) -> String:
	if m < METRES_BELOW_NM * NM_M:
		return TranslationServer.translate("NAV_M") % (roundi(m / 10.0) * 10)
	return TranslationServer.translate("NAV_NM") % ("%.1f" % (m / NM_M))


## Whole real minutes for an ETA (ceil), -1 for none. eta_real is sim seconds; during a passage
## (#80) or time warp (#16) a real minute holds Clock.steps_per_frame() of them.
static func eta_minutes(eta_real: float) -> int:
	if is_inf(eta_real) or is_nan(eta_real):
		return -1
	return ceili(eta_real / 60.0 / float(Clock.steps_per_frame()))


## The name a destination is shown with: docks by their island ("Palm Cay"; with_dock adds
## "dock"), anchorages by name, marks by kind and number ("Red nun 4"), points as "Waypoint".
static func place_name(kind: StringName, id: StringName, with_dock: bool = false) -> String:
	var r: RegionData = Seabed.region
	match kind:
		&"dock":
			var isl_name: String = String(id)
			if r != null:
				for d: DockData in r.docks:
					if d.id == id:
						var isl: IslandData = r.island(d.island_id)
						if isl != null:
							isl_name = isl.display_name
			return TranslationServer.translate("NAV_DOCK") % isl_name if with_dock else isl_name
		&"anchorage":
			var a: AnchorageData = r.anchorage(id) if r != null else null
			return a.display_name if a != null else String(id)
		&"mark":
			if r != null:
				for m: MarkData in r.marks:
					if m.id == id or (m.id == &"" and StringName(m.label) == id):
						return mark_name(m.kind, m.label)
			return String(id)
	return TranslationServer.translate("NAV_POINT")


## "Red nun 4", "Lighthouse": the mark kind's name, then its number when it has one.
static func mark_name(kind: MarkData.Kind, label: String) -> String:
	var key: String = "MARK_" + String(MarkData.Kind.keys()[kind])
	var t: String = TranslationServer.translate(key)
	return "%s %s" % [t, label] if label.is_valid_int() else t
