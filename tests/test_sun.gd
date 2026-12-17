extends GutTest
## Issue #46: SunCalc (sun position and event hours at 15 N, -61 E), the moon, light_level, and
## the World's sun and moon lights and clock pill.

const DAY_S: float = 86400.0
const LAT: float = 15.0
const LON: float = -61.0
const TZ: float = -4.0
const WORLD_SCENE: String = "res://world/world.tscn"

var _clock: Dictionary
var _rate: float


func before_each() -> void:
	_clock = Clock.to_dict()
	_rate = Clock.day_rate
	GeoUtil.origin_lat_deg = LAT
	GeoUtil.origin_lon_deg = LON


func after_each() -> void:
	Clock.from_dict(_clock)
	Clock.day_rate = _rate


## Reference event time (local minutes) straight from the NOAA formulas, written apart from
## SunCalc: the fractional year taken at local noon of the day.
static func _ref_event_min(doy: int, rise: bool) -> float:
	var g: float = TAU / 365.0 * (float(doy - 1) + (12.0 - TZ - 12.0) / 24.0)
	var eqt: float = (
		229.18
		* (
			0.000075
			+ 0.001868 * cos(g)
			- 0.032077 * sin(g)
			- 0.014615 * cos(2.0 * g)
			- 0.040849 * sin(2.0 * g)
		)
	)
	var d: float = (
		0.006918
		- 0.399912 * cos(g)
		+ 0.070257 * sin(g)
		- 0.006758 * cos(2.0 * g)
		+ 0.000907 * sin(2.0 * g)
		- 0.002697 * cos(3.0 * g)
		+ 0.00148 * sin(3.0 * g)
	)
	var lat: float = deg_to_rad(LAT)
	var ha: float = rad_to_deg(
		acos(cos(deg_to_rad(90.833)) / (cos(lat) * cos(d)) - tan(lat) * tan(d))
	)
	if rise:
		return 720.0 - 4.0 * (LON + ha) - eqt + 60.0 * TZ
	return 720.0 - 4.0 * (LON - ha) - eqt + 60.0 * TZ


func test_day_of_year_and_time_zone() -> void:
	assert_eq(SunCalc.day_of_year(1), Clock.config.start_day_of_year)
	assert_eq(SunCalc.day_of_year(1), 60)
	assert_eq(SunCalc.day_of_year(307), 1, "wraps after day 365")
	assert_eq(SunCalc.tz_hours(), TZ)


func test_sunrise_and_sunset_match_the_formula() -> void:
	var rise_h: float = SunCalc.event_hour(1, &"sunrise")
	var set_h: float = SunCalc.event_hour(1, &"sunset")
	assert_almost_eq(rise_h * 60.0, _ref_event_min(60, true), 1.0, "sunrise within 1 game min")
	assert_almost_eq(set_h * 60.0, _ref_event_min(60, false), 1.0, "sunset within 1 game min")
	assert_between(rise_h, 6.0, 6.6)
	assert_between(set_h, 17.9, 18.4)
	var mid: float = SunCalc.event_hour(1, &"midday")
	assert_almost_eq(mid, (rise_h + set_h) * 0.5, 0.02)
	assert_gt(SunCalc.event_hour(1, &"nightfall"), set_h + 0.3)
	assert_lt(SunCalc.event_hour(1, &"dawn"), rise_h - 0.3)
	(
		gut
		. p(
			(
				"day 60: dawn %s, sunrise %s, midday %s, sunset %s, nightfall %s"
				% [
					ClockPill.hhmm(SunCalc.event_hour(1, &"dawn")),
					ClockPill.hhmm(rise_h),
					ClockPill.hhmm(mid),
					ClockPill.hhmm(set_h),
					ClockPill.hhmm(SunCalc.event_hour(1, &"nightfall")),
				]
			)
		)
	)


func test_sunrise_to_sunrise_takes_one_real_hour() -> void:
	var t1: float = SunCalc.next_event_game_time(0.0, &"sunrise")
	var t2: float = SunCalc.next_event_game_time(t1, &"sunrise")
	assert_almost_eq(t1, SunCalc.event_hour(1, &"sunrise") * 3600.0, 1e-6)
	var real_s: float = (t2 - t1) / Clock.config.cruise_day_rate
	assert_almost_eq(real_s, 3600.0, 36.0, "3,600 real seconds +-1% at day rate 24 (#16)")


func test_noon_elevation_at_the_equinox() -> void:
	# Day 80 is game day 21 (day 1 = day 60).
	var day: int = 80 - Clock.config.start_day_of_year + 1
	var noon: float = float(day - 1) * DAY_S + SunCalc.event_hour(day, &"midday") * 3600.0
	assert_almost_eq(SunCalc.elevation_deg(noon), 75.0, 1.0)
	assert_between(SunCalc.azimuth_deg(noon), 150.0, 210.0, "the noon sun is to the south")


func test_sun_dir_at_sunrise() -> void:
	var t: float = SunCalc.event_hour(1, &"sunrise") * 3600.0
	assert_almost_eq(SunCalc.elevation_deg(t), -0.833, 0.1)
	var az: float = SunCalc.azimuth_deg(t)
	assert_between(az, 60.0, 120.0)
	assert_gt(az, 90.0, "1 March: the sun rises south of east")
	var d: Vector3 = SunCalc.sun_dir(t)
	assert_almost_eq(d.length(), 1.0, 1e-6)
	assert_gt(d.x, 0.9, "east is +X")
	var t_set: float = SunCalc.event_hour(1, &"sunset") * 3600.0
	assert_lt(SunCalc.sun_dir(t_set).x, -0.9, "sets in the west")
	assert_between(SunCalc.azimuth_deg(t_set), 240.0, 300.0)


func test_moon_phase_and_energy() -> void:
	assert_almost_eq(SunCalc.moon_phase(0.0), 0.25, 1e-9)
	assert_almost_eq(SunCalc.moon_phase(7.375 * DAY_S), 0.5, 1e-6, "full 7.4 days later")
	# Full moon: opposite the sun, so at local midnight it transits high in the sky (67.5 deg
	# at 15 N with the sun's -7.5 deg declination). A config whose day 1 starts full:
	var p0: float = Clock.config.moon_phase_day1
	Clock.config.moon_phase_day1 = 0.5
	var md: Vector3 = SunCalc.moon_dir(0.0)
	var e_full: float = SunCalc.moon_energy(0.0)
	Clock.config.moon_phase_day1 = p0
	assert_gt(md.y, 0.9, "full moon high at midnight")
	assert_lt(absf(md.x), 0.1, "on the meridian")
	assert_gt(md.z, 0.0, "south of the zenith (+Z): its declination is the sun's, -7.5 deg")
	assert_almost_eq(e_full, 0.12, 1e-6, "0.12 at full overhead")
	var new_t: float = 22.125 * DAY_S
	assert_almost_eq(SunCalc.moon_phase(new_t), 0.0, 1e-6)
	assert_almost_eq(SunCalc.moon_energy(new_t), 0.0, 1e-9, "0 at new")
	# First quarter trails the sun by 90 degrees: highest at about 18:00.
	var fq: float = 18.0 * 3600.0
	assert_gt(SunCalc.moon_dir(fq).y, 0.8, "first quarter high at dusk")
	assert_lt(SunCalc.moon_dir(6.0 * 3600.0).y, 0.0, "and down at dawn")


func test_light_level_never_under_the_floor() -> void:
	var lo: float = 1.0
	for i in 24 * 30 * 4:  # a month, every 15 game minutes, with the darkest weather
		var t: float = float(i) * 900.0
		lo = minf(lo, SunCalc.light_level(t, 1.0, 1.0))
		lo = minf(lo, SunCalc.light_level(t, 0.0))
	assert_almost_eq(lo, 0.04, 1e-6, "never under 0.04")
	assert_almost_eq(SunCalc.light_level(12.0 * 3600.0, 0.0), 1.0, 1e-6, "full day")


func test_world_sun_moon_and_clock_pill() -> void:
	Clock.paused = true
	Clock.game_time = 12.0 * 3600.0 + 20.0 * 60.0
	var world: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	world.set("region_path", "")
	add_child_autofree(world)
	await wait_process_frames(2)
	var cel: Celestial = world.get("celestial")
	assert_not_null(cel)
	assert_eq(Celestial.main, cel)
	assert_almost_eq(cel.sun.light_energy, 1.2, 1e-3, "noon, sunny: full sun")
	assert_true(cel.sun.shadow_enabled)
	var fwd: Vector3 = -cel.sun.global_transform.basis.z
	assert_almost_eq(fwd.dot(-SunCalc.sun_dir(Clock.game_time)), 1.0, 1e-3, "shines from the sun")
	var hud: Hud = world.call("hud")
	assert_true(hud.clock_pill.visible)
	assert_eq(hud.clock_pill.time_text, "12:20")
	assert_eq(hud.clock_pill.day_text, tr("HUD_DAY") % 1)
	assert_lt(hud.clock_pill.get_index(), hud.weather_pill.get_index(), "left of the weather pill")
	assert_false(hud.weather_pill.is_ancestor_of(hud.clock_pill))
	# 21:00 on day 1: night, the waxing moon up.
	Clock.game_time = 21.0 * 3600.0
	cel.update(Clock.game_time)
	assert_eq(cel.sun.light_energy, 0.0)
	assert_false(cel.sun.shadow_enabled)
	assert_gt(cel.moon.light_energy, 0.03, "moonlight")
	var env: Environment = (world.get_node("WorldEnvironment") as WorldEnvironment).environment
	(world.get("weather") as Weather).tick(0.0)
	assert_gt(env.ambient_light_energy, 0.0, "never fully black")
	assert_lt(env.background_color.get_luminance(), 0.2, "dark sky")
	# Weather dims the sun: stormy darkness 0.7 x overcast.
	Clock.game_time = 12.0 * 3600.0
	var w: Weather = world.get("weather")
	w.set_kind_now(&"stormy")
	cel.update(Clock.game_time)
	var k: WeatherKind = w.kind(&"stormy")
	assert_almost_eq(
		cel.sun.light_energy, 1.2 * (1.0 - 0.7 * k.darkness) * (1.0 - 0.5 * k.overcast), 1e-3
	)
	assert_true(
		world.get_node("Birds").get("sun_elevation_source").call() > 0.5, "birds see the sun"
	)
	Clock.paused = false
