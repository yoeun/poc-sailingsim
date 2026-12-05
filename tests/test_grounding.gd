extends GutTest
## Ticket 19: grounding on a 1:50 slope rising to the north (calm water, no wind, sails down).

const KN: float = 0.514444
const DT: float = 1.0 / 60.0
const CONFIG_PATH: String = "res://data/boat_config.tres"
const SEED: int = 7
const FULL_ASTERN: int = 0
const AHEAD_033: int = 3
const NORTH := Vector2(0.0, -1.0)
## Impact-speed tests start 1 m short of the contact line so the hull drag of a 10 m coast does
## not lower the impact speed below the stated one (damage and severity are per impact speed).
const IMPACT_START_Z: float = 1.0
const U_DEEP: float = 1.80  # 3.5 kn: too deep for the engine alone, heel or tide frees her

var _amp_saved: float = 0.0
var _cfg: BoatConfig
var _gcfg: GroundingConfig
var _bottom: Seabed.Bottom = Seabed.Bottom.SAND
var _raise: float = 0.0  # metres added to the slope's depth (a rising tide)
var _events: Array[float] = []
var _msgs: Array[Array] = []  # [text, kind]
var _shakes: Array[Vector2] = []  # Events.camera_shake: (seconds, amplitude)


func before_all() -> void:
	_amp_saved = Waves.cfg().amp_scale
	_cfg = load(CONFIG_PATH) as BoatConfig
	_gcfg = load(Grounding.CONFIG_PATH) as GroundingConfig


func before_each() -> void:
	Waves.cfg().amp_scale = 0.0
	Waves.time = 0.0
	Waves.sea_scale = 0.0
	Waves.sea_dir = Vector2(0, 1)
	Wind.main = Wind.new(SEED, 0.0, 0.0, 0.0)
	_bottom = Seabed.Bottom.SAND
	_raise = 0.0
	Seabed.depth_override = func(p: Vector2) -> float: return 1.70 + p.y / 50.0 + _raise
	Seabed.bottom_override = func(_p: Vector2) -> Seabed.Bottom: return _bottom
	_events.clear()
	_msgs.clear()
	_shakes.clear()
	Events.grounded.connect(_on_grounded)
	Events.message.connect(_on_message)
	Events.camera_shake.connect(_on_shake)


func after_each() -> void:
	Events.grounded.disconnect(_on_grounded)
	Events.message.disconnect(_on_message)
	Events.camera_shake.disconnect(_on_shake)
	Seabed.depth_override = Callable()
	Seabed.bottom_override = Callable()


func after_all() -> void:
	Waves.cfg().amp_scale = _amp_saved
	Waves.time = 0.0
	Waves.sea_scale = 1.0
	Wind.main = null


func _on_grounded(severity: float) -> void:
	_events.append(severity)


func _on_message(text: String, kind: StringName) -> void:
	_msgs.append([text, kind])


func _on_shake(seconds: float, amplitude: float) -> void:
	_shakes.append(Vector2(seconds, amplitude))


## [BoatPhysics, Grounding, Motor]: sails down, heading north at (0, z) with surge u.
func _boat(z: float, u: float) -> Array:
	var bp := BoatPhysics.new(_cfg)
	bp.visuals = false
	bp.main_hoist = 0.0
	bp.jib_furl = 0.0
	bp.pos = Vector2(0.0, z)
	bp.heading = 0.0
	bp.u = u
	var g := Grounding.new(bp, _gcfg)
	var m: Motor = autofree(Motor.new())
	m.physics = bp
	return [bp, g, m]


func _tick(b: Array) -> void:
	(b[2] as Motor).tick(DT)
	(b[0] as BoatPhysics).step(DT)


## Steps until cond(b) is true; false when max_s ran out.
func _run_until(b: Array, cond: Callable, max_s: float) -> bool:
	for i in roundi(max_s / DT):
		_tick(b)
		if bool(cond.call(b)):
			return true
	return false


func _run(b: Array, seconds: float) -> void:
	for i in roundi(seconds / DT):
		_tick(b)


func _stopped(b: Array) -> bool:
	return (b[0] as BoatPhysics).world_velocity().length() < 0.01


func _afloat(b: Array) -> bool:
	return (b[1] as Grounding).state == Grounding.State.AFLOAT


func _full_astern(b: Array) -> void:
	var m: Motor = b[2]
	m.state = Motor.State.RUNNING
	m.cmd_set_step(FULL_ASTERN)
	m.throttle = -1.0


## Coasts north from z (default 10 m south of the keel's contact line) at u until stopped.
func _coast_to_stop(u: float, z: float = 10.0) -> Array:
	var b: Array = _boat(z, u)
	assert_true(_run_until(b, _stopped, 30.0), "stops within 30 s")
	return b


func test_1_5_kn_onto_sand_stops_and_backs_off() -> void:
	var b: Array = _coast_to_stop(0.77, IMPACT_START_Z)
	var bp: BoatPhysics = b[0]
	var g: Grounding = b[1]
	assert_eq(g.state, Grounding.State.GROUNDED)
	assert_lt(g.penetration, 0.13, "penetration under the astern limit")
	assert_almost_eq(bp.hull_damage, 3.1, 0.3, "damage")
	assert_eq(_events.size(), 1, "one grounded event")
	if _events.size() == 1:
		assert_almost_eq(_events[0], 0.26, 0.02, "severity")
	assert_eq(_msgs.size(), 1)
	if _msgs.size() == 1:
		assert_eq(_msgs[0][0], "Touched bottom (sand)")
		assert_eq(_msgs[0][1], &"warning")
	_full_astern(b)
	assert_true(_run_until(b, _afloat, 20.0), "full astern gets her off within 20 s")


func test_3_5_kn_onto_sand_needs_heel_or_tide() -> void:
	var b: Array = _coast_to_stop(U_DEEP)
	var g: Grounding = b[1]
	assert_almost_eq(g.penetration, 0.20, 0.04, "penetration")
	assert_gt(g.penetration, 0.13)
	_full_astern(b)
	_run(b, 60.0)
	assert_eq(g.state, Grounding.State.GROUNDED, "engine alone can't back her off")

	b = _coast_to_stop(U_DEEP)
	var bp: BoatPhysics = b[0]
	var target: float = deg_to_rad(20.0)
	var kp: float = 1.0e7
	var kd: float = 2.0 * sqrt(kp * _cfg.roll_inertia)
	bp.external_forces.append(
		func(p: BoatPhysics, _w: Vector2) -> Vector4:
			return Vector4(0, 0, 0, kp * (target - p.heel) - kd * p.heel_rate)
	)
	_run(b, 3.0)  # heel her over first
	assert_almost_eq(rad_to_deg(bp.heel), 20.0, 0.5, "heel held near 20 degrees")
	_full_astern(b)
	assert_true(_run_until(b, _afloat, 30.0), "heeled 20 degrees + astern: afloat within 30 s")

	b = _coast_to_stop(U_DEEP)
	_raise = 0.3
	_full_astern(b)
	assert_true(_run_until(b, _afloat, 20.0), "0.3 m more water + astern: afloat within 20 s")


func test_static_hold_no_creep() -> void:
	var b: Array = _boat(-5.0, 0.0)  # keel over 1.60 m: 0.10 m in the sand
	var bp: BoatPhysics = b[0]
	var g: Grounding = b[1]
	_run(b, 2.0)
	assert_eq(g.state, Grounding.State.GROUNDED, "settles aground")
	assert_almost_eq(g.penetration, 0.10, 0.001)
	var m: Motor = b[2]
	m.state = Motor.State.RUNNING
	m.cmd_set_step(AHEAD_033)
	var start: Vector2 = bp.pos
	_run(b, 60.0)
	assert_lt(bp.pos.distance_to(start), 0.01, "no creep under ahead thrust below the hold")


func test_clear_timing() -> void:
	var b: Array = _coast_to_stop(0.77)
	var g: Grounding = b[1]
	_full_astern(b)
	var t: float = 0.0
	var last_contact: float = 0.0
	var afloat_t: float = -1.0
	for i in roundi(20.0 / DT):
		_tick(b)
		t += DT
		if g.in_contact:
			last_contact = t
		if g.state == Grounding.State.AFLOAT:
			afloat_t = t
			break
	assert_gt(afloat_t, 0.0, "came off")
	assert_almost_eq(afloat_t - last_contact, 1.0, DT + 1e-6, "AFLOAT 1 s after the last contact")


func test_coral_at_4_kn() -> void:
	_bottom = Seabed.Bottom.CORAL
	var b: Array = _boat(IMPACT_START_Z, 2.06)
	var bp: BoatPhysics = b[0]
	var g: Grounding = b[1]
	var seen: Dictionary = {}
	g.state_changed.connect(
		func(_s: Grounding.State) -> void:
			if not seen.has("damage"):
				seen["damage"] = bp.hull_damage
				seen["vn_before"] = bp.world_velocity().dot(NORTH)
				seen["armed"] = true
	)
	bp.velocity_filters.append(
		func(vel: Vector2, _h: float) -> Vector2:
			if seen.get("armed", false):
				seen["armed"] = false
				seen["vn_after"] = vel.dot(NORTH)
			return vel
	)
	assert_true(_run_until(b, _stopped, 30.0), "stops")
	assert_almost_eq(float(seen.get("damage", -1.0)), 24.7, 0.5, "first contact damage")
	assert_lt(bp.hull_damage, 27.0, "total after grinding")
	assert_eq(g.state, Grounding.State.GROUNDED)
	assert_eq(_msgs.size(), 1)
	if _msgs.size() == 1:
		assert_true(str(_msgs[0][0]).begins_with("Hard aground on coral! Hull damage"), _msgs[0][0])
		assert_eq(_msgs[0][1], &"alarm")
	var before: float = seen.get("vn_before", 0.0)
	assert_gt(before, 1.9)
	assert_lte(float(seen.get("vn_after", 99.0)), 0.1 * before + 1e-6, "10% kept into the slope")


func test_land_wall() -> void:
	Seabed.depth_override = func(p: Vector2) -> float:
		return -1.0 if p.y < 0.0 else 1.70 + p.y / 50.0
	Seabed.bottom_override = func(p: Vector2) -> Seabed.Bottom:
		return Seabed.Bottom.LAND if p.y < 0.0 else Seabed.Bottom.SAND
	var b: Array = _boat(10.0, 2.0)
	var bp: BoatPhysics = b[0]
	var g: Grounding = b[1]
	var max_north: float = INF
	for i in roundi(30.0 / DT):
		_tick(b)
		assert_false(is_nan(bp.pos.x) or is_nan(bp.pos.y) or is_nan(bp.u), "no NaN")
		max_north = minf(max_north, bp.pos.y + _gcfg.keel_x * bp.forward().y)
	assert_gt(max_north, -0.5, "keel never past z = -0.5")
	assert_eq(g.state, Grounding.State.GROUNDED)
	assert_true(_msgs.size() >= 1 and str(_msgs[0][0]).begins_with("Hard aground on land!"))


func test_falling_tide_grounds_without_damage() -> void:
	var t: Array[float] = [0.0]
	Seabed.depth_override = func(_p: Vector2) -> float:
		return 1.80 - 0.15 * clampf(t[0] / 10.0, 0.0, 1.0)
	var b: Array = _boat(10.0, 0.0)
	var bp: BoatPhysics = b[0]
	var g: Grounding = b[1]
	for i in roundi(15.0 / DT):
		_tick(b)
		t[0] += DT
	assert_eq(g.state, Grounding.State.GROUNDED, "settled aground")
	assert_eq(bp.hull_damage, 0.0, "no impact damage")


func test_heel_lifts_the_keel() -> void:
	var b: Array = _boat(10.0, 0.0)
	var bp: BoatPhysics = b[0]
	bp.heel = deg_to_rad(20.0)
	var keel: Dictionary = (b[1] as Grounding).samples()[0]
	assert_eq(keel["name"], &"keel")
	assert_almost_eq(float(keel["draft_eff"]), 1.597, 0.001)


func test_no_contact_no_change() -> void:
	Seabed.depth_override = func(_p: Vector2) -> float: return 50.0
	Wind.main = Wind.new(SEED, 0.0, 12.0 * KN, 0.0)
	var runs: Array[Dictionary] = []
	for with_grounding: bool in [false, true]:
		Waves.time = 0.0
		var bp := BoatPhysics.new(_cfg)
		bp.heading = deg_to_rad(60.0)
		bp.u = 2.0
		bp.main_sheet = 0.3
		bp.jib_sheet = 0.3
		bp.rudder_target = 0.05
		var g: Grounding = Grounding.new(bp, _gcfg) if with_grounding else null
		for i in 600:
			bp.step(DT)
		if g != null:
			assert_false(g.in_contact)
		runs.append(bp.to_dict())
	assert_eq(runs[0], runs[1], "bit-identical over 600 ticks")


func test_empty_hooks_change_nothing() -> void:
	var bp := BoatPhysics.new(_cfg)
	assert_true(bp.friction_limits.is_empty() and bp.velocity_filters.is_empty())
	var g := Grounding.new(bp, _gcfg)
	assert_eq(bp.friction_limits.size(), 1)
	g.detach()
	assert_true(bp.friction_limits.is_empty() and bp.velocity_filters.is_empty())


# --- camera shake on grounding (ticket 70) ---


func test_coral_impact_shakes_once() -> void:
	_bottom = Seabed.Bottom.CORAL
	var b: Array = _boat(0.0, 3.0)  # keel on the contact line: the impact is at 3 m/s
	assert_true(_run_until(b, _stopped, 30.0), "stops")
	assert_eq(_events.size(), 1, "one grounded event")
	assert_eq(_shakes.size(), 1, "one camera shake")
	if _shakes.size() == 1:
		assert_almost_eq(_shakes[0].x, 0.3, 1e-6, "shake seconds")
		assert_almost_eq(_shakes[0].y, 0.15, 0.001, "shake amplitude at severity 1")


func test_gentle_sand_touch_no_shake() -> void:
	var b: Array = _boat(IMPACT_START_Z, 0.2)  # severity 0.067
	assert_true(_run_until(b, _stopped, 30.0), "stops")
	assert_eq(_events.size(), 1, "grounded event still sent")
	if _events.size() == 1:
		assert_lt(_events[0], 0.1)
	assert_eq(_shakes.size(), 0, "no shake below shake_min_severity")


func test_bounce_within_cooldown_no_second_shake() -> void:
	var gcfg: GroundingConfig = _gcfg.duplicate()
	gcfg.clear_after_s = 0.1  # lets a bounce re-ground inside the shake cooldown
	var deep: Array[bool] = [false]
	Seabed.depth_override = func(_p: Vector2) -> float: return 50.0 if deep[0] else 1.5
	var bp := BoatPhysics.new(_cfg)
	bp.visuals = false
	bp.main_hoist = 0.0
	bp.jib_furl = 0.0
	var g := Grounding.new(bp, gcfg)
	# Each phase: [deep, seconds]; the boat is given 1.5 m/s (severity 0.5) before every contact.
	var phases: Array = [[false, 0.1], [true, 0.15], [false, 0.1]]
	var t_first: float = -1.0
	var t: float = 0.0
	for ph: Array in phases:
		deep[0] = ph[0]
		if not deep[0]:
			bp.u = 1.5
		for i in roundi(float(ph[1]) / DT):
			bp.step(DT)
			t += DT
			if t_first < 0.0 and not _events.is_empty():
				t_first = t
	assert_eq(_events.size(), 2, "impact, clear, re-contact")
	assert_lt(t, t_first + 0.5, "the re-contact is inside the cooldown")
	assert_eq(_shakes.size(), 1, "a bounce inside 0.5 s does not shake again")
	if _shakes.size() == 1:
		assert_almost_eq(_shakes[0].y, 0.15 * lerpf(0.4, 1.0, 0.5), 0.005, "scaled by severity")
	deep[0] = true
	for i in roundi(0.6 / DT):
		bp.step(DT)
	assert_eq(g.state, Grounding.State.AFLOAT)
	deep[0] = false
	bp.u = 1.5
	for i in roundi(0.1 / DT):
		bp.step(DT)
	assert_eq(_events.size(), 3, "new impact")
	assert_eq(_shakes.size(), 2, "a new impact after 0.5 s shakes")


func test_held_aground_no_further_shakes() -> void:
	_bottom = Seabed.Bottom.CORAL
	var b: Array = _boat(IMPACT_START_Z, 3.0)
	assert_true(_run_until(b, _stopped, 30.0), "stops")
	assert_eq(_shakes.size(), 1)
	var m: Motor = b[2]
	m.state = Motor.State.RUNNING
	m.cmd_set_step(AHEAD_033)
	_run(b, 10.0)
	assert_eq((b[1] as Grounding).state, Grounding.State.GROUNDED, "still aground")
	assert_eq(_shakes.size(), 1, "no further shakes while held aground")
