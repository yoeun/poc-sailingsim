class_name LearnMath
extends RefCounted
## Static helpers the lesson and logbook checkers share (ticket 57): trim held, irons, point of
## sail, bow point. WindowTimer (learn/window_timer.gd) is the "held for X s" timer.

const BOW_X_M := 4.6
const TRIM_TOLERANCE_DEG := 5.0
const IRONS_STW_KN := 0.5
const IRONS_TWA_DEG := 35.0
const KN := 0.514444
const AUTO_CONFIG_PATH := "res://data/auto_config.tres"

static var _auto: AutoConfig


## The bow in world x, z (BOW_X_M forward of the boat's reference point).
static func bow_point(physics: BoatPhysics) -> Vector2:
	var h: float = physics.heading
	return physics.pos + BOW_X_M * Vector2(sin(h), -cos(h))


## |angle of attack - best| <= 5 degrees for &"main" or &"jib"; best = AutoConfig main_aoa_deg /
## jib_aoa_deg. A furled jib or a main that is down counts as ok.
static func trim_ok(physics: BoatPhysics, which: StringName) -> bool:
	var cfg: AutoConfig = auto_config()
	if which == &"jib":
		if physics.jib_furl <= 0.001:
			return true
		return absf(rad_to_deg(physics.jib_aoa) - cfg.jib_aoa_deg) <= TRIM_TOLERANCE_DEG
	if physics.main_hoist <= 0.001:
		return true
	return absf(rad_to_deg(physics.main_aoa) - cfg.main_aoa_deg) <= TRIM_TOLERANCE_DEG


## |twa| in degrees: < 40 no_go, 40-55 close_hauled, 55-80 close_reach, 80-100 beam_reach,
## 100-150 broad_reach, 150-180 run.
static func point_of_sail(twa_deg: float) -> StringName:
	var a: float = absf(wrapf(twa_deg, -180.0, 180.0))
	if a < 40.0:
		return &"no_go"
	if a < 55.0:
		return &"close_hauled"
	if a < 80.0:
		return &"close_reach"
	if a < 100.0:
		return &"beam_reach"
	if a < 150.0:
		return &"broad_reach"
	return &"run"


## STW < 0.5 kn and |TWA| < 35 degrees (the timer lives in the caller).
static func in_irons(physics: BoatPhysics) -> bool:
	return physics.stw < IRONS_STW_KN * KN and absf(rad_to_deg(physics.twa)) < IRONS_TWA_DEG


static func auto_config() -> AutoConfig:
	if _auto == null:
		_auto = load(AUTO_CONFIG_PATH) as AutoConfig
		if _auto == null:
			_auto = AutoConfig.new()
	return _auto
