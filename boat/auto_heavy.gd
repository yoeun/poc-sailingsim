class_name AutoHeavy
extends RefCounted
## Auto-sail in heavy weather (#71): with reef 2 in, the jib goes to the storm jib
## (AutoConfig.storm_jib_furl, 0.25) when the 30 s mean TWS tops storm_jib_kn and back to
## jib_half_furl_at_reef2 once it falls under storm_jib_off_kn (the jib already at storm size is
## the hysteresis state, so nothing extra is saved). Fully furled above jib_furl_kn stays the
## autopilot's own rule (#40). And a storm reaches reef 2 without waiting out the reef
## interval after reef 1 (reef2_due).
##
## #10, holding a beat in a storm: with reef 2 in the reefed rig has little power and the boat
## loses way in every pinch and every tack, then stalls in irons. So the beat is sailed at
## storm_beat_twa_deg (a wide, fast angle; the polar's best angle only when it is wider), the
## helm bears away to storm_build_twa_deg whenever the boat slows under storm_low_kn (back to
## the beat once it is over storm_ok_kn), and a tack waits for storm_tack_min_kn so the boat
## carries enough way through the wind. One instance per Autopilot (the slow-down state).

const KN: float = 0.514444
var _low: bool = false  # slowed under storm_low_kn: bearing away to build speed
var _astern: bool = false  # the helm works backwards (the boat moves astern)
var _stw: float = 0.0  # smoothed water speed, m/s


## Reef 2 is in: the storm rules apply.
static func is_storm(ap: Autopilot) -> bool:
	return ap.controls.reef >= 2


## The beat angle (deg TWA) auto-sail steers: the polar's best upwind angle, or the storm rules'.
func beat_twa(ap: Autopilot) -> float:
	var best: float = ap.polar.best_upwind_twa(ap.tws_avg_kn())
	if not is_storm(ap):
		_low = false
		return best
	var stw_kn: float = _stw / KN
	if _low:
		_low = stw_kn < ap.cfg.storm_ok_kn
	else:
		_low = stw_kn < ap.cfg.storm_low_kn
	return ap.cfg.storm_build_twa_deg if _low else maxf(best, ap.cfg.storm_beat_twa_deg)


## The water speed (m/s) a tack needs: `normal`, or in a storm at least storm_tack_min_kn.
static func tack_min_stw(ap: Autopilot, normal: float) -> float:
	if not is_storm(ap):
		return normal
	return maxf(normal, ap.cfg.storm_tack_min_kn * KN)


## The close reach (deg TWA) to build speed on before a tack.
static func build_twa(ap: Autopilot) -> float:
	if is_storm(ap):
		return maxf(ap.cfg.build_speed_twa_deg, ap.cfg.storm_build_twa_deg)
	return ap.cfg.build_speed_twa_deg


## The jib furl (1 = fully out) the reef rules want, before the full-furl storm rule.
static func jib_target(avg_kn: float, reef: int, furl_now: float, cfg: AutoConfig) -> float:
	if reef < 2:
		return 1.0
	var storm: bool = avg_kn > cfg.storm_jib_kn
	if HeavyWeather.is_storm_jib(furl_now):
		storm = avg_kn > cfg.storm_jib_off_kn
	return cfg.storm_jib_furl if storm else cfg.jib_half_furl_at_reef2


## The 30 s mean TWS calls for reef 2 and only reef 1 or none is in: tuck it in now, not a
## reef_min_interval_s after the last reef (a storm wind arriving would otherwise wait a minute
## at reef 1).
static func reef2_due(avg_kn: float, reef: int, cfg: AutoConfig) -> bool:
	return reef < 2 and avg_kn >= cfg.reef2_kn


## Seconds on one tack of a beat: in a storm a tack costs most of its way, so the boards are
## long (storm_leg_time_s) and only the laylines turn the boat.
static func leg_time(ap: Autopilot) -> float:
	if is_storm(ap):
		return maxf(ap.cfg.leg_time_s, ap.cfg.storm_leg_time_s)
	return ap.cfg.leg_time_s


## The main sheet target (0 hard in .. 1 eased) of the trim rules: `main_t` plus the ease for
## a heel over heel_ease_deg and for a bow `bear_err` (rad) above its target, and in a storm
## slowed under storm_low_kn with its bow more than storm_low_bear_deg above the angle it wants,
## the main eased to storm_low_main_sheet at least, so the bow falls off and the boat builds speed
## on the wider angle (a stalled boat has no rudder).
func main_target(ap: Autopilot, main_t: float, bear_err: float) -> float:
	var cfg: AutoConfig = ap.cfg
	var heel_x: float = absf(rad_to_deg(ap.physics.heel)) - cfg.heel_ease_deg
	var bear_deg: float = rad_to_deg(bear_err)
	var bear_x: float = bear_deg - cfg.bear_ease_deg
	var bear_k: float = cfg.storm_bear_ease_per_deg if is_storm(ap) else cfg.bear_ease_per_deg
	var t: float = main_t + maxf(heel_x, 0.0) * cfg.heel_ease_per_deg + maxf(bear_x, 0.0) * bear_k
	# Pinching (a tack just made, a header): the sails hard in this close to the wind are what a
	# gust heels over (#10: triangle_18 reached 32 deg three seconds after a tack): ease the main.
	var pinch_deg: float = cfg.pinch_twa_deg - absf(rad_to_deg(ap.physics.twa))
	var gusty: bool = absf(rad_to_deg(ap.physics.heel)) > cfg.pinch_heel_deg
	if gusty and ap.tws_avg_kn() < cfg.pinch_max_tws_kn:
		t += maxf(pinch_deg, 0.0) * cfg.pinch_ease_per_deg
	if _low and bear_deg > cfg.storm_low_bear_deg and is_storm(ap):
		t = maxf(t, cfg.storm_low_main_sheet)
	return t


## Whether the helm works backwards (the inflow over the rudder is astern). In a storm, in waves
## the speed through the water swings across 0 in a stall: a band round 0 keeps the last sense,
## so the rudder does not flip with every wave. Otherwise the sign of the inflow decides.
func reverse_helm(ap: Autopilot) -> bool:
	var inflow: float = ap.physics.cfg.rudder_inflow_factor * ap.physics.stw
	inflow += ap.physics.rudder_inflow_extra
	if not is_storm(ap):
		_astern = inflow < 0.0
	elif inflow < -ap.cfg.storm_helm_band_mps:
		_astern = true
	elif inflow > ap.cfg.storm_helm_band_mps:
		_astern = false
	return _astern


## Water speed (m/s) for the irons check; call once per tick. In a storm it is smoothed over
## storm_stw_tau_s (in 2 m seas the raw speed swings across 0 in a stall, which hid irons and
## flipped the slow-down state); otherwise it is the raw speed, and it keeps following it so no
## stale value is left when a storm starts.
func smooth_stw(ap: Autopilot, dt: float) -> float:
	var raw: float = ap.physics.stw
	if is_storm(ap):
		_stw += (raw - _stw) * minf(dt / maxf(ap.cfg.storm_stw_tau_s, 1e-3), 1.0)
	else:
		_stw = raw
	return _stw


## Forget the smoothed state.
func reset(stw: float) -> void:
	_stw = stw
	_low = false
	_astern = false


func to_dict() -> Dictionary:
	return {"stw": _stw, "low": _low, "astern": _astern}


func from_dict(d: Dictionary) -> void:
	_stw = float(d.get("stw", 0.0))
	_low = bool(d.get("low", false))
	_astern = bool(d.get("astern", false))
