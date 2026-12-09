extends RoadBot
## C12 Rules of the road: day, night, fog (ticket 64): sail the whole lesson, give way at once
## when the rules say so, stand on otherwise; name every vessel by its lights; in the fog roll
## the jib away, keep under 4 kn and sound one prolonged and two short every 115 s. After
## the day's three it gybes onto starboard tack (course 300) for the night. Faults:
## "lights" answers the first lights question wrong, "late" never sounds the fog signal,
## "fast" motors at 5 kn or more in the fog.

const SIGNAL_EVERY_S: float = 115.0
const NIGHT_COURSE_DEG: float = 300.0  # starboard tack, broad reach in the 075 wind
const FOG_MAX_KN: float = 3.3

var _last_signal_t: float = -INF
var _gybed_s: float = 0.0


func faults() -> Dictionary:
	return {
		&"lights": "LESSON_C12_FAIL_LIGHTS_POWER_AHEAD",
		&"late": "LEARN_FOG_FAIL_LATE",
		&"fast": "LEARN_FOG_FAIL_FAST",
	}


func quiz_answers() -> Array[bool]:
	if fault == &"lights":
		return [false]
	return [true, true, true]


func _drive() -> void:
	var rc := checker as RoadChecker
	var fogc: FogSignalChecker = (checker as Object).get(&"fog_checker") as FogSignalChecker
	var in_fog: bool = fogc != null and fogc.timing
	trim()
	if rc.index >= 3 and base_deg != NIGHT_COURSE_DEG:
		# Gybe onto starboard tack for the night: main in while the stern crosses the wind.
		main_to(0.2)
		helm(heading_for_twa(160.0), 0.6)
		_gybed_s = _gybed_s + DT if twa_deg() > 90.0 else 0.0
		if _gybed_s > 8.0:  # the boom is over and settled: back to trimming
			base_deg = NIGHT_COURSE_DEG
		log_every(
			2.0,
			(
				"gybe twa %.0f hd %.0f main %.2f boom %.0f"
				% [twa_deg(), rad_to_deg(p.heading), p.main_sheet, rad_to_deg(p.boom)]
			)
		)
		return
	if fogc != null:
		if p.jib_furl > 0.05 and queue_empty() and not controls.is_handling_sails():
			cmd("furl_tap")
		if fault == &"fast":
			engine(5)
		elif stw_kn() > FOG_MAX_KN:
			main_to(minf(1.0, main_target() + 0.35))  # spill wind: keep it slow
		if in_fog and fault != &"late" and t - _last_signal_t >= SIGNAL_EVERY_S:
			_last_signal_t = t
			horn(&"prolonged" if motor.state == Motor.State.RUNNING else &"one_prolonged_two_short")
	helm(road_heading())
	var j: EncounterJudge = judge()
	if j != null:
		log_every(
			10.0,
			(
				"i %d role %d tcpa %.0f d %.0f stw %.1f cfg %s"
				% [
					rc.index,
					j.role,
					j.tcpa_s,
					j.distance(p),
					stw_kn(),
					checker.get(&"light_config")
				]
			)
		)
	else:
		log_every(
			10.0,
			(
				"i %d wait stw %.1f fog %s h %.1f"
				% [rc.index, stw_kn(), in_fog, fposmod(Clock.game_time / 3600.0, 24.0)]
			)
		)
