extends QualityScript
## storm_beat (ticket 41): Stormy, open water. Auto-sail beats towards a point 1 nm dead upwind
## under full sail in 12 kn; at WIND_AT_S the 26 kn storm wind arrives at once (mark "wind").
## Auto-sail must have reef 2 in and the storm jib set (jib furl 0 < f <= 0.25) within 60 s of
## it, keep the heel under 30 deg for 90% of the time from the wind on, and never be knocked
## down (heel over 35 deg for 3 s running, spec 34.1). The run ends on arrival or RUN_S after
## the wind. result() gives tools/quality/metrics.py the numbers (storm_set_s, heel_under_30,
## knockdowns, max_heel_deg); a still "storm_jib" (chase) at mark "rig": the storm rig set and drawing.

const LIGHT_KN: float = 12.0
const LIGHT_GUST: float = 0.6
const WIND_AT_S: float = 60.0
const RUN_S: float = 900.0
const GOAL_M: float = 1852.0
const HEEL_OK_DEG: float = 30.0
const KNOCK_DEG: float = 35.0
const KNOCK_S: float = 3.0
const DT: float = 1.0 / 60.0
const RIG_AFTER_S: float = 10.0
const RIG_TWA_DEG: float = 50.0
const RIG_STW_KN: float = 1.5
const RIG_HEEL_DEG: float = 8.0
const RIG_LATEST_S: float = 600.0

var _wind_t: float = -1.0
var _set_t: float = -1.0
var _samples: int = 0
var _under: int = 0
var _over_t: float = 0.0
var _knocks: int = 0
var _max_heel: float = 0.0
var _arrived_t: float = -1.0


func setup(parent: Node) -> void:
	open_water(parent, sc.wind_from_deg + 45.0)
	set_wind(LIGHT_KN, sc.wind_from_deg, LIGHT_GUST)
	var a: float = deg_to_rad(sc.wind_from_deg)
	boat.autopilot.toggle()
	boat.autopilot.set_destination(Vector2(sin(a), -cos(a)) * GOAL_M, &"point", &"storm_beat")
	boat.autopilot.arrived.connect(_on_arrived)


func tick(t: float) -> void:
	if _wind_t < 0.0:
		if t >= WIND_AT_S:
			_wind_t = t
			set_wind(sc.wind_kn, sc.wind_from_deg, TriangleRun.gustiness_for(sc.weather))
			mark("wind")
		return
	var p: BoatPhysics = boat.physics
	if _set_t < 0.0 and boat.controls.reef >= 2 and HeavyWeather.is_storm_jib(p.jib_furl):
		_set_t = t
		mark("storm_set")
	var heel: float = absf(rad_to_deg(p.heel))
	_mark_rig(t, heel)
	_max_heel = maxf(_max_heel, heel)
	_samples += 1
	if heel < HEEL_OK_DEG:
		_under += 1
	if heel > KNOCK_DEG:
		_over_t += DT
		if _over_t >= KNOCK_S and _over_t - DT < KNOCK_S:
			_knocks += 1
	else:
		_over_t = 0.0
	if _arrived_t >= 0.0 or t >= _wind_t + RUN_S:
		finish()


## The still's moment: the storm rig set and drawing (|TWA| over RIG_TWA_DEG, STW over
## RIG_STW_KN, heeled over RIG_HEEL_DEG) at least RIG_AFTER_S after it was set, so the sails
## stand filled rather than flogging head to wind; RIG_LATEST_S after the wind at the latest.
func _mark_rig(t: float, heel: float) -> void:
	if has_mark("rig") or _set_t < 0.0 or t < _set_t + RIG_AFTER_S:
		return
	var p: BoatPhysics = boat.physics
	var drawing: bool = (
		absf(rad_to_deg(p.twa)) > RIG_TWA_DEG and p.stw > RIG_STW_KN * KN and heel > RIG_HEEL_DEG
	)
	if drawing or t >= _wind_t + RIG_LATEST_S:
		mark("rig")


func _on_arrived(_kind: StringName, _id: StringName) -> void:
	if _arrived_t < 0.0:
		_arrived_t = Clock.sim_time
		mark("arrived")


func result() -> Dictionary:
	var a: float = deg_to_rad(sc.wind_from_deg)
	var made: float = boat.physics.pos.dot(Vector2(sin(a), -cos(a)))
	return {
		"storm_set_s": _set_t - _wind_t if _set_t >= 0.0 else 1e9,
		"heel_under_30": float(_under) / float(maxi(_samples, 1)),
		"knockdowns": _knocks,
		"max_heel_deg": snappedf(_max_heel, 0.1),
		"upwind_made_m": snappedf(made, 1.0),
		"arrived_s": _arrived_t - _wind_t if _arrived_t >= 0.0 else -1.0,
	}
