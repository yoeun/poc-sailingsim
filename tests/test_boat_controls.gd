extends GutTest

const KN: float = 0.514444
const DT: float = 1.0 / 60.0
const CONFIG_PATH: String = "res://data/boats/sloop32_physics.tres"
const SEED: int = 7
const HELM_P: float = 1.3
const HELM_D: float = 1.6

var _amp_saved: float = 0.0
var _cfg: BoatConfig
var _msgs: Array[Array] = []  # [text, kind, t]
var _t: float = 0.0


func before_all() -> void:
	_amp_saved = Waves.cfg().amp_scale
	_cfg = load(CONFIG_PATH) as BoatConfig


func before_each() -> void:
	Waves.cfg().amp_scale = 0.0
	Waves.time = 0.0
	Waves.sea_scale = 1.0
	Waves.sea_dir = Vector2(0, 1)
	_msgs.clear()
	_t = 0.0
	if not Events.message.is_connected(_on_message):
		Events.message.connect(_on_message)


func after_each() -> void:
	if Events.message.is_connected(_on_message):
		Events.message.disconnect(_on_message)


func after_all() -> void:
	Waves.cfg().amp_scale = _amp_saved
	Waves.time = 0.0
	Wind.main = null


func _on_message(text: String, kind: StringName) -> void:
	_msgs.append([text, kind, _t])


func _count_msg(key: String) -> int:
	var n: int = 0
	for m: Array in _msgs:
		if m[0] == tr(key):
			n += 1
	return n


func _first_msg_t(key: String) -> float:
	for m: Array in _msgs:
		if m[0] == tr(key):
			return m[2]
	return -1.0


## Physics in a steady wind from north at tws_kn, heading for twa_deg, plus its controls.
func _setup(tws_kn: float, twa_deg: float = 0.0, start_kn: float = 0.0) -> BoatControls:
	Wind.main = Wind.new(SEED, 0.0, tws_kn * KN, 0.0)
	var bp := BoatPhysics.new(_cfg)
	bp.heading = wrapf(-deg_to_rad(twa_deg), 0.0, TAU)
	bp.u = start_kn * KN
	var c: BoatControls = autofree(BoatControls.new())
	c.physics = bp
	return c


func _tick(c: BoatControls, seconds: float) -> void:
	for i in roundi(seconds / DT):
		_step(c)


func _step(c: BoatControls) -> void:
	c.tick(DT)
	c.physics.step(DT)
	_t += DT


## Seconds of ticks until cond(c) is true (or -1 after max_s).
func _time_until(c: BoatControls, cond: Callable, max_s: float) -> float:
	var t: float = 0.0
	while t < max_s:
		_step(c)
		t += DT
		if cond.call(c):
			return t
	return -1.0


## P helm toward a heading through the stick API.
func _helm(c: BoatControls, target: float) -> void:
	var bp: BoatPhysics = c.physics
	var err: float = angle_difference(target, bp.heading)
	var lim: float = deg_to_rad(_cfg.rudder_max_deg)
	c.cmd_steer(clampf((-HELM_P * err - HELM_D * bp.yaw_rate) / lim, -1.0, 1.0), false)


func _steer_for(c: BoatControls, target: float, seconds: float) -> void:
	for i in roundi(seconds / DT):
		_helm(c, target)
		_step(c)


func _heading_for_twa(twa_deg: float) -> float:
	return wrapf(-deg_to_rad(twa_deg), 0.0, TAU)


func test_end_stops() -> void:
	var c: BoatControls = _setup(0.0)
	c.physics.main_sheet = 0.0
	c.cmd_main_sheet(1.0, 1.0)
	var t: float = _time_until(
		c, func(x: BoatControls) -> bool: return x.physics.main_sheet >= 1.0, 10
	)
	assert_almost_eq(t, 3.33, 0.05, "main sheet end to end")
	c.physics.jib_sheet = 0.0
	c.cmd_jib_sheet(1.0, 1.0)
	t = _time_until(c, func(x: BoatControls) -> bool: return x.physics.jib_sheet >= 1.0, 10)
	assert_almost_eq(t, 2.86, 0.05, "jib sheet end to end")
	c.cmd_furl_tap()
	t = _time_until(c, func(x: BoatControls) -> bool: return x.physics.jib_furl <= 0.0, 10)
	assert_almost_eq(t, 3.33, 0.05, "furl tap from out to in")
	var lim: float = deg_to_rad(35.0) - 1e-5
	c.cmd_steer(1.0, false)
	t = _time_until(c, func(x: BoatControls) -> bool: return x.physics.rudder >= lim, 5)
	assert_almost_eq(t, 0.61, 0.02, "stick rudder")
	c.cmd_steer(0.0, false)
	_tick(c, 2.0)
	c.cmd_steer(1.0, true)
	t = _time_until(c, func(x: BoatControls) -> bool: return x.physics.rudder_target >= lim, 5)
	assert_almost_eq(t, 0.58, 0.02, "keyboard rudder target")


func test_hoist() -> void:
	var c: BoatControls = _setup(0.0)
	c.from_dict({"main_state": BoatControls.MainState.DOWN, "reef": 2, "main_hoist": 0.0})
	_tick(c, 2.0)  # the 2 s hold
	c.cmd_hoist_or_drop()
	assert_eq(c.main_state, BoatControls.MainState.HOISTING)
	var t: float = _time_until(
		c, func(x: BoatControls) -> bool: return x.main_state == BoatControls.MainState.UP, 40
	)
	assert_almost_eq(t + 2.0, 24.0, 1.0, "hoisted after the hold")
	assert_eq(c.reef, 0)
	assert_eq(c.physics.main_hoist, 1.0)
	assert_eq(_count_msg("MSG_MAIN_UP"), 1)


func test_reef() -> void:
	var c: BoatControls = _setup(0.0)
	c.physics.main_sheet = 0.2
	c.cmd_reef_in()
	assert_eq(c.main_state, BoatControls.MainState.REEFING)
	_tick(c, 1.0)
	assert_false(c.physics.main_lift_enabled, "no lift during the change")
	assert_almost_eq(c.physics.main_sheet, 0.5, 1e-4, "sheet eased by 0.3")
	c.cmd_reef_in()  # queued
	assert_eq(c.reef_queue, 1)
	var t: float = _time_until(c, func(x: BoatControls) -> bool: return x.physics.reef == 1, 10)
	assert_almost_eq(t + 1.0, 6.0, 0.05, "reef 1 after 6 s")
	assert_eq(c.main_state, BoatControls.MainState.REEFING, "queued change runs right after")
	assert_almost_eq(c.physics.main_sheet, 0.5, 1e-4, "still eased")
	c.cmd_reef_in()  # queued but not valid when reef 2 is reached
	t = _time_until(c, func(x: BoatControls) -> bool: return x.physics.reef == 2, 10)
	assert_almost_eq(t + 6.0, 12.0, 0.1, "reef 2 at 12 s")
	assert_eq(c.main_state, BoatControls.MainState.UP)
	assert_true(c.physics.main_lift_enabled)
	assert_eq(c.reef_queue, 0)
	_tick(c, 2.05)
	assert_almost_eq(c.physics.main_sheet, 0.2, 1e-4, "sheet back within 2 s")
	assert_eq(_count_msg("MSG_REEF1"), 1)
	assert_eq(_count_msg("MSG_REEF2"), 1)
	c.cmd_reef_out()
	_tick(c, 6.1)
	assert_eq(c.reef, 1)
	assert_eq(_count_msg("MSG_REEF_OUT"), 1)


func test_ignored_inputs() -> void:
	var c: BoatControls = _setup(0.0)
	c.cmd_reef_out()  # reef 0
	assert_eq(c.main_state, BoatControls.MainState.UP)
	assert_eq(c.reef, 0)
	c.from_dict({"main_state": BoatControls.MainState.DOWN, "reef": 2, "main_hoist": 0.0})
	c.cmd_reef_out()
	c.cmd_reef_in()
	assert_eq(c.main_state, BoatControls.MainState.DOWN)
	c.cmd_hoist_or_drop()
	_tick(c, 1.0)
	c.cmd_reef_in()
	c.cmd_reef_out()
	assert_eq(c.main_state, BoatControls.MainState.HOISTING)
	assert_eq(c.reef_queue, 0)
	c.from_dict({"main_state": BoatControls.MainState.UP, "reef": 1, "main_hoist": 1.0})
	c.cmd_hoist_or_drop()
	assert_eq(c.main_state, BoatControls.MainState.UP)
	assert_eq(c.reef, 1)
	assert_eq(_count_msg("HINT_REEF_TWICE"), 1)


func test_drop() -> void:
	var c: BoatControls = _setup(0.0)
	c.from_dict({"main_state": BoatControls.MainState.UP, "reef": 2, "main_hoist": 1.0})
	c.cmd_hoist_or_drop()
	assert_eq(c.main_state, BoatControls.MainState.LOWERING)
	var t: float = _time_until(
		c, func(x: BoatControls) -> bool: return x.main_state == BoatControls.MainState.DOWN, 40
	)
	assert_almost_eq(t, 22.0, 1.0, "lowered")
	assert_eq(c.physics.main_hoist, 0.0)
	assert_eq(_count_msg("MSG_MAIN_DOWN"), 1)


func test_partial_furl() -> void:
	var c: BoatControls = _setup(0.0)
	c.cmd_furl_hold(true)
	_tick(c, 1.5)
	c.cmd_furl_hold(false)
	_tick(c, 1.0)
	assert_almost_eq(c.physics.jib_furl, 0.55, 0.02, "stops where released")
	c.cmd_furl_tap()
	_tick(c, 2.0)
	assert_almost_eq(c.physics.jib_furl, 1.0, 1e-4, "tap rolls it fully out")
	assert_eq(_count_msg("MSG_JIB_OUT"), 1)
	# A short press from fully out is a tap that rolls it in.
	c.cmd_furl_hold(true)
	_tick(c, 0.1)
	c.cmd_furl_hold(false)
	_tick(c, 4.0)
	assert_eq(c.physics.jib_furl, 0.0)
	assert_eq(_count_msg("MSG_JIB_FURLED"), 1)


## Close-hauled on starboard tack, then rudder +25 deg until the bow is through the wind.
func _tack(c: BoatControls, backed: bool) -> Dictionary:
	var bp: BoatPhysics = c.physics
	bp.main_sheet = 0.1
	bp.jib_sheet = 0.1
	_steer_for(c, _heading_for_twa(43.0), 40.0)
	var jib_before: float = signf(bp.jib_angle)
	watch_signals(Events)
	c.cmd_jib_hold_backed(backed)
	c.cmd_steer(25.0 / 35.0, false)
	var t: float = 0.0
	while bp.twa > 0.0 and t < 30.0:
		_step(c)
		t += DT
	return {"jib_before": jib_before, "through": t}


func test_tack() -> void:
	var c: BoatControls = _setup(12.0, 43.0, 5.0)
	var r: Dictionary = _tack(c, false)
	assert_lt(r["through"], 30.0, "through the wind")
	_steer_for(c, _heading_for_twa(-43.0), 30.0)
	assert_eq(signf(c.physics.jib_angle), -float(r["jib_before"]), "jib changed sides")
	assert_eq(get_signal_emit_count(Events, "tacked"), 1, "tacked once")
	assert_gt(c.physics.sog / KN, 4.0, "speed after 30 s")


func test_heave_to() -> void:
	var c: BoatControls = _setup(12.0, 43.0, 5.0)
	var r: Dictionary = _tack(c, true)
	var bp: BoatPhysics = c.physics
	# Ticket 34: the backed jib now pushes the bow off (to leeward); the turn is finished (TWA
	# -30 on the new tack) before the helm goes to windward, or the boat tacks straight back.
	while bp.twa > deg_to_rad(-30.0):
		_step(c)
	c.cmd_steer(-20.0 / 35.0, false)  # toward the wind, now from port
	bp.main_sheet = 0.5
	_tick(c, 60.0)
	assert_eq(signf(bp.jib_angle), float(r["jib_before"]), "jib backed on the old side")
	assert_lt(bp.sog / KN, 2.0, "hove to")
	# Released and eased past 0.5: the jib crosses over.
	c.cmd_jib_hold_backed(false)
	c.cmd_jib_sheet(1.0, 1.0)
	_tick(c, 3.0)
	assert_eq(bp.jib_side_mode, 0)


func test_wing_on_wing() -> void:
	var c: BoatControls = _setup(12.0, 170.0, 5.0)
	var bp: BoatPhysics = c.physics
	bp.main_sheet = 1.0
	bp.jib_sheet = 1.0
	_steer_for(c, _heading_for_twa(170.0), 20.0)
	assert_gt(absf(bp.awa), deg_to_rad(150.0))
	c.cmd_pole_out()
	assert_true(bp.jib_poled)
	_steer_for(c, _heading_for_twa(170.0), 10.0)
	assert_gt(bp.jib_angle, 0.0, "jib on the windward (starboard) side")
	_steer_for(c, _heading_for_twa(135.0), 30.0)
	assert_false(bp.jib_poled)
	assert_eq(bp.jib_side_mode, 0)
	assert_lt(bp.jib_angle, 0.0, "jib back to leeward")


func _jibe(sheet: float) -> int:
	var c: BoatControls = _setup(20.0, 175.0, 6.0)
	var bp: BoatPhysics = c.physics
	bp.main_sheet = sheet
	bp.jib_sheet = 1.0
	_steer_for(c, _heading_for_twa(175.0), 20.0)
	var counts: Dictionary = {"jibed": 0, "crash": 0}
	var on_jibe := func() -> void: counts["jibed"] += 1
	var on_crash := func() -> void: counts["crash"] += 1
	Events.jibed.connect(on_jibe)
	Events.crash_jibe.connect(on_crash)
	var hit: float = 0.0
	for i in roundi(30.0 / DT):
		_helm(c, _heading_for_twa(-165.0))
		_step(c)
		hit = maxf(hit, bp.last_boom_hit_speed)
	Events.jibed.disconnect(on_jibe)
	Events.crash_jibe.disconnect(on_crash)
	gut.p("sheet %.1f: boom hit %.2f rad/s" % [sheet, hit])
	assert_lt(bp.twa, 0.0, "jibed")
	assert_eq(counts["jibed"], 1, "jibed once")
	return counts["crash"]


func test_crash_jibe() -> void:
	assert_eq(_jibe(1.0), 1, "crash jibe with the main fully eased")
	assert_eq(_jibe(0.1), 0, "no crash jibe with the main sheeted in")


func test_irons() -> void:
	var c: BoatControls = _setup(12.0, 0.0, 0.0)
	_tick(c, 8.0)
	assert_almost_eq(_first_msg_t("MSG_IRONS"), 5.0, 0.1, "irons message")
	assert_eq(_count_msg("MSG_IRONS"), 1)


func test_save_mid_reef() -> void:
	var a: BoatControls = _setup(0.0)
	a.physics.main_sheet = 0.2
	a.cmd_reef_in()
	_tick(a, 2.0)
	a.cmd_reef_in()
	var d: Dictionary = a.to_dict()
	var b: BoatControls = autofree(BoatControls.new())
	b.physics = BoatPhysics.new(_cfg)
	b.from_dict(d)
	assert_eq(b.main_state, BoatControls.MainState.REEFING)
	assert_eq(b.reef_queue, 1)
	assert_false(b.physics.main_lift_enabled)
	for i in roundi(15.0 / DT):
		a.tick(DT)
		b.tick(DT)
		if i == roundi(4.5 / DT):
			assert_eq(b.physics.reef, 1, "timer restored")
			assert_eq(a.physics.reef, 1)
	assert_eq(b.reef, 2)
	assert_eq(b.main_state, BoatControls.MainState.UP)
	assert_almost_eq(b.physics.main_sheet, a.physics.main_sheet, 1e-6)
	assert_almost_eq(b.physics.main_sheet, 0.2, 1e-4)
