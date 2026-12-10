class_name LearnMath
extends RefCounted
## Static helpers the lesson and logbook checkers share (ticket 57): trim held, irons, point of
## sail, bow point. WindowTimer (learn/window_timer.gd) is the "held for X s" timer.

const TRIM_TOLERANCE_DEG := 5.0
const EASED_SHEET := 0.97  # a sheet eased this far is "all the way out"
const IRONS_STW_KN := 0.5
const IRONS_TWA_DEG := 35.0
const KN := 0.514444
const AUTO_CONFIG_PATH := "res://data/auto_config.tres"

static var _auto: AutoConfig


## The bow in world x, z (the boat type's bow_point_x forward of its reference point).
static func bow_point(physics: BoatPhysics) -> Vector2:
	var h: float = physics.heading
	var bow_x: float = BoatTypes.of_physics(physics).bow_point_x  # ticket 86
	return physics.pos + bow_x * Vector2(sin(h), -cos(h))


## |angle of attack - best| <= 5 degrees for &"main" or &"jib"; best = AutoConfig main_aoa_deg /
## jib_aoa_deg. A furled jib or a main that is down counts as ok, and so does a sail eased all
## the way out when its best angle is beyond the sheet's reach (broad reach, run).
static func trim_ok(physics: BoatPhysics, which: StringName) -> bool:
	var cfg: AutoConfig = auto_config()
	var bc: BoatConfig = physics.cfg
	var awa: float = absf(rad_to_deg(physics.awa))
	if which == &"jib":
		if physics.jib_furl <= 0.001:
			return true
		if _eased_past_reach(
			awa - cfg.jib_aoa_deg, bc.jib_sheet_min_deg + bc.jib_sheet_range_deg, physics.jib_sheet
		):
			return true
		return absf(rad_to_deg(physics.jib_aoa) - cfg.jib_aoa_deg) <= TRIM_TOLERANCE_DEG
	if physics.main_hoist <= 0.001:
		return true
	if _eased_past_reach(
		awa - cfg.main_aoa_deg, bc.main_sheet_min_deg + bc.main_sheet_range_deg, physics.main_sheet
	):
		return true
	return absf(rad_to_deg(physics.main_aoa) - cfg.main_aoa_deg) <= TRIM_TOLERANCE_DEG


## Ticket 64: on a broad reach or a run the best angle lies beyond the sheet's reach (the boom
## stops at 90 degrees, the jib at 65): a sail eased all the way out is as trimmed as it gets.
static func _eased_past_reach(want_deg: float, max_deg: float, sheet: float) -> bool:
	return want_deg > max_deg and sheet >= EASED_SHEET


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
