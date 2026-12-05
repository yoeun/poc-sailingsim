class_name SunCalc
extends RefCounted
## Sun and moon for the region (ticket 14): NOAA general solar position at
## GeoUtil.origin_lat_deg / origin_lon_deg. Game hours are local mean time of the region's time
## zone, tz = round(lon / 15) hours. game_time 0 = day 1 00:00 (Clock); day 1 is
## TimeConfig.start_day_of_year. Directions use world axes: y up, north = -Z, east = +X.

const DAY_S: float = 86400.0
const ZENITH_RISE_DEG: float = 90.833  # sunrise, sunset (refraction and the sun's radius)
const ZENITH_DUSK_DEG: float = 96.0  # dawn, nightfall (civil twilight)
const MOON_CYCLE_DAYS: float = 29.5
const SUN_FULL_ELEV_DEG: float = 30.0  # sun energy is full from here up
const SUN_DARK_ELEV_DEG: float = -6.0  # ... and 0 from here down
const SUN_MAX_ENERGY: float = 1.2
const MOON_MAX_ENERGY: float = 0.12  # full moon overhead
const MOON_FADE_DEG: float = 5.0  # the moon fades in over its first degrees above the horizon
const NIGHT_FLOOR: float = 0.04  # ambient floor: night is never fully black
const SUN_DARKNESS_DIM: float = 0.7  # sun energy x (1 - this x Weather.darkness)
const SUN_OVERCAST_DIM: float = 0.5  # ... x (1 - this x Weather.overcast)
const MOON_OVERCAST_DIM: float = 0.8
const DEFAULT_START_DAY: int = 60
const DEFAULT_MOON_DAY1: float = 0.25


## Day of the year (1..365) of game day `day` (1 = the first game day).
static func day_of_year(day: int) -> int:
	var start: int = Clock.config.start_day_of_year if Clock.config != null else DEFAULT_START_DAY
	return posmod(start + day - 1 - 1, 365) + 1


## Time zone of the region (hours from UTC).
static func tz_hours() -> float:
	return roundf(GeoUtil.origin_lon_deg / 15.0)


## Unit vector toward the sun.
static func sun_dir(game_time: float) -> Vector3:
	var p: Vector2 = _sun_elev_az(game_time)
	return dir_from(p.x, p.y)


static func elevation_deg(game_time: float) -> float:
	return _sun_elev_az(game_time).x


## Compass azimuth (degrees, 0 = north, clockwise).
static func azimuth_deg(game_time: float) -> float:
	return _sun_elev_az(game_time).y


## Local game hour of an event on game day `day`: &"sunrise", &"sunset", &"midday",
## &"nightfall" (sun 6 degrees below the horizon in the evening), &"dawn" (in the morning).
static func event_hour(day: int, kind: StringName) -> float:
	var n: int = day_of_year(day)
	var h: float = 12.0
	# The declination and equation of time are taken at the event's own hour (two passes).
	for i in 2:
		h = _event_minutes(n, h, kind) / 60.0
	return h


## Game time of the next event of this kind after `now`.
static func next_event_game_time(now: float, kind: StringName) -> float:
	var day: int = int(floorf(now / DAY_S)) + 1
	for i in 3:
		var t: float = float(day - 1 + i) * DAY_S + event_hour(day + i, kind) * 3600.0
		if t > now + 1e-3:
			return t
	return now + DAY_S


## 0 new ... 0.5 full ... 1 new.
static func moon_phase(game_time: float) -> float:
	var p0: float = Clock.config.moon_phase_day1 if Clock.config != null else DEFAULT_MOON_DAY1
	var p: float = p0 + (game_time / DAY_S) / MOON_CYCLE_DAYS
	return p - floorf(p)


## Unit vector toward the moon: the sun's declination, its hour angle less phase x 360 degrees
## (a waxing moon trails the sun across the sky: first quarter transits at about 18:00).
static func moon_dir(game_time: float) -> Vector3:
	var s: Dictionary = _solar(game_time)
	var ha: float = float(s["ha"]) - moon_phase(game_time) * 360.0
	var p: Vector2 = _elev_az(float(s["decl"]), ha)
	return dir_from(p.x, p.y)


## Sun light energy before the weather: 1.2 at 30 degrees and up, 0 at -6 and below.
static func sun_energy_clear(game_time: float) -> float:
	var e: float = elevation_deg(game_time)
	return (
		SUN_MAX_ENERGY
		* clampf((e - SUN_DARK_ELEV_DEG) / (SUN_FULL_ELEV_DEG - SUN_DARK_ELEV_DEG), 0.0, 1.0)
	)


static func sun_energy(game_time: float, darkness: float, overcast: float = 0.0) -> float:
	return (
		sun_energy_clear(game_time)
		* (1.0 - SUN_DARKNESS_DIM * darkness)
		* (1.0 - SUN_OVERCAST_DIM * overcast)
	)


## Moonlight: 0.12 x (1 - cos(2 pi phase)) / 2 while the moon is up (faded in over its first
## 5 degrees, so moonrise is not a jump), x (1 - 0.8 overcast).
static func moon_energy(game_time: float, overcast: float = 0.0) -> float:
	var ph: float = moon_phase(game_time)
	var elev: float = rad_to_deg(asin(clampf(moon_dir(game_time).y, -1.0, 1.0)))
	var up: float = clampf(elev / MOON_FADE_DEG, 0.0, 1.0)
	return MOON_MAX_ENERGY * (1.0 - cos(TAU * ph)) * 0.5 * up * (1.0 - MOON_OVERCAST_DIM * overcast)


## 0..1 for telemetry and tests: sun energy / 1.2 + moon energy + the 0.04 floor.
static func light_level(game_time: float, darkness: float, overcast: float = 0.0) -> float:
	return clampf(
		(
			sun_energy(game_time, darkness, overcast) / SUN_MAX_ENERGY
			+ moon_energy(game_time, overcast)
			+ NIGHT_FLOOR
		),
		0.0,
		1.0
	)


## World direction from elevation and compass azimuth (degrees).
static func dir_from(elev_deg: float, az_deg: float) -> Vector3:
	var e: float = deg_to_rad(elev_deg)
	var a: float = deg_to_rad(az_deg)
	return Vector3(sin(a) * cos(e), sin(e), -cos(a) * cos(e))


# --- internals ---


## Fractional year (rad) for day of year n at local hour h.
static func _gamma(n: int, h: float) -> float:
	return TAU / 365.0 * (float(n - 1) + (h - tz_hours() - 12.0) / 24.0)


## Equation of time (minutes).
static func _eqt(g: float) -> float:
	return (
		229.18
		* (
			0.000075
			+ 0.001868 * cos(g)
			- 0.032077 * sin(g)
			- 0.014615 * cos(2.0 * g)
			- 0.040849 * sin(2.0 * g)
		)
	)


## Declination (rad).
static func _decl(g: float) -> float:
	return (
		0.006918
		- 0.399912 * cos(g)
		+ 0.070257 * sin(g)
		- 0.006758 * cos(2.0 * g)
		+ 0.000907 * sin(2.0 * g)
		- 0.002697 * cos(3.0 * g)
		+ 0.00148 * sin(3.0 * g)
	)


## { decl: rad, ha: degrees } of the sun at this game time.
static func _solar(game_time: float) -> Dictionary:
	var day: int = int(floorf(game_time / DAY_S)) + 1
	var h: float = (game_time - float(day - 1) * DAY_S) / 3600.0
	var g: float = _gamma(day_of_year(day), h)
	var offset: float = _eqt(g) + 4.0 * GeoUtil.origin_lon_deg - 60.0 * tz_hours()
	var tst: float = h * 60.0 + offset
	return {"decl": _decl(g), "ha": tst / 4.0 - 180.0}


static func _sun_elev_az(game_time: float) -> Vector2:
	var s: Dictionary = _solar(game_time)
	return _elev_az(float(s["decl"]), float(s["ha"]))


## (elevation, compass azimuth) in degrees of a body at declination decl (rad) and hour angle
## ha (degrees, + = west of the meridian).
static func _elev_az(decl: float, ha_deg: float) -> Vector2:
	var lat: float = deg_to_rad(GeoUtil.origin_lat_deg)
	var ha: float = deg_to_rad(wrapf(ha_deg, -180.0, 180.0))
	var cz: float = clampf(sin(lat) * sin(decl) + cos(lat) * cos(decl) * cos(ha), -1.0, 1.0)
	var zen: float = acos(cz)
	var sz: float = maxf(sin(zen), 1e-9)
	var ca: float = clampf((sin(decl) - sin(lat) * cz) / (cos(lat) * sz), -1.0, 1.0)
	var az: float = rad_to_deg(acos(ca))
	if ha > 0.0:
		az = 360.0 - az
	return Vector2(90.0 - rad_to_deg(zen), az)


## Minutes after local midnight of the event on day of year n, the sun's values taken at
## local hour h.
static func _event_minutes(n: int, h: float, kind: StringName) -> float:
	var g: float = _gamma(n, h)
	var eqt: float = _eqt(g)
	var tz: float = tz_hours()
	var lon: float = GeoUtil.origin_lon_deg
	if kind == &"midday":
		return 720.0 - 4.0 * lon - eqt + 60.0 * tz
	var z: float = ZENITH_DUSK_DEG if kind == &"dawn" or kind == &"nightfall" else ZENITH_RISE_DEG
	var lat: float = deg_to_rad(GeoUtil.origin_lat_deg)
	var decl: float = _decl(g)
	var x: float = cos(deg_to_rad(z)) / (cos(lat) * cos(decl)) - tan(lat) * tan(decl)
	var ha0: float = rad_to_deg(acos(clampf(x, -1.0, 1.0)))
	if kind == &"sunrise" or kind == &"dawn":
		return 720.0 - 4.0 * (lon + ha0) - eqt + 60.0 * tz
	return 720.0 - 4.0 * (lon - ha0) - eqt + 60.0 * tz
