class_name AutoHeavy
extends RefCounted
## Auto-sail in heavy weather (ticket 41): with reef 2 in, the jib goes to the storm jib
## (AutoConfig.storm_jib_furl, 0.25) when the 30 s mean TWS tops storm_jib_kn and back to
## jib_half_furl_at_reef2 once it falls under storm_jib_off_kn (the jib already at storm size is
## the hysteresis state, so nothing extra is saved). Fully furled above jib_furl_kn stays the
## autopilot's own rule (ticket 08). And a storm reaches reef 2 without waiting out the reef
## interval after reef 1 (reef2_due).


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
