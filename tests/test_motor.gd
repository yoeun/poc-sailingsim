extends GutTest

const KN: float = 0.514444
const DT: float = 1.0 / 60.0
const CONFIG_PATH: String = "res://data/boats/sloop32_physics.tres"
const SEED: int = 7
const BOAT_LENGTH_M: float = 9.75
const FULL_AHEAD: int = 5
const FULL_ASTERN: int = 0
const NEUTRAL: int = 2

var _amp_saved: float = 0.0
var _cfg: BoatConfig
var _msgs: Array[Array] = []  # [text, kind]


func before_all() -> void:
	_amp_saved = Waves.cfg().amp_scale
	_cfg = load(CONFIG_PATH) as BoatConfig


func before_each() -> void:
	Waves.cfg().amp_scale = 0.0
	Waves.time = 0.0
	Waves.sea_scale = 1.0
	Waves.sea_dir = Vector2(0, 1)
	Wind.main = Wind.new(SEED, 0.0, 0.0, 0.0)
	_msgs.clear()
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
	_msgs.append([text, kind])


func _has_msg(key: String, kind: StringName = &"") -> bool:
	for m: Array in _msgs:
		if m[0] == tr(key) and (kind == &"" or m[1] == kind):
			return true
	return false


## Flat water, no wind, sails down; a motor on the boat, its engine off and lever in neutral.
func _setup() -> Motor:
	var bp := BoatPhysics.new(_cfg)
	bp.main_hoist = 0.0
	bp.jib_furl = 0.0
	var m: Motor = autofree(Motor.new())
	m.physics = bp
	return m


## As _setup, with the engine already running.
func _running() -> Motor:
	var m: Motor = _setup()
	m.cmd_toggle()
	_run(m, m.cfg.start_time_s + 0.1)
	assert_eq(m.state, Motor.State.RUNNING)
	return m


func _run(m: Motor, seconds: float) -> void:
	for i in roundi(seconds / DT):
		_step(m)


func _step(m: Motor) -> void:
	m.tick(DT)
	m.physics.step(DT)


func _rudder(m: Motor, deg: float) -> void:
	m.physics.rudder_target = deg_to_rad(deg)


func test_top_speed() -> void:
	var m: Motor = _running()
	m.cmd_set_step(FULL_AHEAD)
	var reached: float = -1.0
	var t: float = 0.0
	while t < 40.0:
		_step(m)
		t += DT
		if reached < 0.0 and m.physics.stw / KN >= 5.8:
			reached = t
	assert_between(reached, 0.0, 40.0, "reaches 5.8 kn in under 40 s")
	assert_between(m.physics.stw / KN, 5.8, 6.2, "5.8-6.2 kn at 40 s")
	_run(m, 120.0)
	assert_between(m.physics.stw / KN, 5.7, 6.3, "settles at 6.0 +- 0.3 kn")


func test_prop_walk() -> void:
	var m: Motor = _running()
	m.cmd_set_step(FULL_ASTERN)
	_rudder(m, 0.0)
	var h0: float = m.physics.heading
	_run(m, 10.0)
	var turned: float = rad_to_deg(angle_difference(h0, m.physics.heading))
	assert_gt(turned, 10.0, "stern walks to port: heading turns clockwise > 10 deg")
	assert_lt(m.physics.u, 0.0, "going astern")


func test_start_in_gear() -> void:
	var m: Motor = _setup()
	m.cmd_step(1)
	assert_almost_eq(m.lever(), 0.33, 1e-6)
	m.cmd_toggle()
	assert_eq(m.state, Motor.State.OFF)
	assert_true(_has_msg("MSG_THROTTLE_NEUTRAL", &"warning"))
	_run(m, 3.0)
	assert_eq(m.state, Motor.State.OFF)


func test_timings() -> void:
	var m: Motor = _setup()
	m.cmd_toggle()
	assert_eq(m.state, Motor.State.STARTING)
	assert_true(_has_msg("MSG_ENGINE_STARTING"))
	_run(m, 1.9)
	assert_eq(m.state, Motor.State.STARTING)
	m.cmd_toggle()  # ignored while starting
	assert_eq(m.state, Motor.State.STARTING)
	_run(m, 0.1)
	assert_eq(m.state, Motor.State.RUNNING)
	assert_true(_has_msg("MSG_ENGINE_ON"))
	assert_almost_eq(m.rpm(), 800.0, 1e-3)

	m.cmd_step(1)
	m.cmd_step(1)
	m.cmd_step(1)
	assert_eq(m.step_index, FULL_AHEAD)
	m.cmd_step(1)  # clamped at full ahead
	assert_eq(m.step_index, FULL_AHEAD)
	_run(m, 1.2)
	assert_lt(m.throttle, 1.0)
	_run(m, 0.05)
	assert_almost_eq(m.throttle, 1.0, 1e-4, "0 to 1 in 1.25 s")
	assert_almost_eq(m.rpm(), 3000.0, 1e-2)

	m.cmd_toggle()
	assert_eq(m.state, Motor.State.STOPPING)
	_run(m, 0.9)
	assert_eq(m.state, Motor.State.STOPPING)
	assert_eq(m.rpm(), 0.0)
	_run(m, 0.1)
	assert_eq(m.state, Motor.State.OFF)
	assert_true(_has_msg("MSG_ENGINE_OFF"))
	assert_eq(m.step_index, NEUTRAL, "#138: stopping in gear returns the lever to neutral")
	m.cmd_toggle()
	assert_eq(m.state, Motor.State.STARTING, "restarts without touching the throttle")


func test_lever_moves_with_engine_off_without_thrust() -> void:
	var m: Motor = _setup()
	m.cmd_set_step(FULL_AHEAD)
	_run(m, 5.0)
	assert_almost_eq(m.throttle, 1.0, 1e-4)
	assert_almost_eq(m.physics.u, 0.0, 1e-6)
	assert_eq(m.physics.rudder_inflow_extra, 0.0)


func test_turning_circle() -> void:
	var m: Motor = _running()
	m.cmd_set_step(FULL_AHEAD)
	_run(m, 30.0)
	_rudder(m, 35.0)
	_run(m, 60.0)
	var d: float = 2.0 * m.physics.sog / absf(m.physics.yaw_rate)
	gut.p("turning diameter %.1f m at %.2f kn" % [d, m.physics.sog / KN])
	assert_between(d, 2.0 * BOAT_LENGTH_M, 3.0 * BOAT_LENGTH_M, "2-3 boat lengths")


func test_stopping() -> void:
	var m: Motor = _running()
	m.cmd_set_step(FULL_AHEAD)
	while m.physics.stw < 5.0 * KN:
		_step(m)
	var p0: Vector2 = m.physics.pos
	m.cmd_set_step(FULL_ASTERN)
	var t: float = 0.0
	while m.physics.u > 0.0 and t < 60.0:
		_step(m)
		t += DT
	var dist: float = m.physics.pos.distance_to(p0)
	gut.p("stopped in %.1f m, %.1f s" % [dist, t])
	assert_lt(t, 60.0, "stops")
	assert_lt(dist, 3.0 * BOAT_LENGTH_M, "within 3 boat lengths")


func test_steering_at_rest() -> void:
	var m: Motor = _running()
	var h0: float = m.physics.heading
	m.cmd_set_step(FULL_AHEAD)
	_rudder(m, 35.0)
	_run(m, 5.0)
	var turned: float = absf(rad_to_deg(angle_difference(h0, m.physics.heading)))
	gut.p("turned %.1f deg in 5 s" % turned)
	assert_gt(turned, 20.0)
	assert_almost_eq(m.prop_wash(1.0, 0.0), 2.5, 1e-6, "full prop wash at rest")
	assert_almost_eq(m.prop_wash(1.0, 0.75), 1.25, 1e-6, "fades with water speed")
	assert_eq(m.prop_wash(1.0, 2.0), 0.0)
	assert_eq(m.prop_wash(-1.0, 0.0), 0.0, "ahead only")


func test_fuel() -> void:
	var m: Motor = _running()
	var f0: float = m.fuel_l
	var h0: float = m.engine_hours
	m.throttle = 1.0
	m.cmd_set_step(FULL_AHEAD)
	var dt: float = 0.5
	for i in 7200:  # 1 h of sim time; motor only, the boat is not needed here
		m.tick(dt)
	assert_almost_eq(f0 - m.fuel_l, 3.0, 0.01, "3 L per hour at full")
	assert_almost_eq(m.engine_hours - h0, 1.0, 1e-6)

	m.fuel_l = 0.0005  # less than 1 s at full (0.00083 L)
	_msgs.clear()
	m.tick(1.0)
	assert_eq(m.fuel_l, 0.0)
	assert_eq(m.state, Motor.State.STOPPING)
	assert_true(_has_msg("MSG_OUT_OF_FUEL", &"alarm"))
	m.tick(1.0)
	assert_eq(m.state, Motor.State.OFF)
	m.cmd_set_step(NEUTRAL)
	_msgs.clear()
	m.cmd_toggle()
	assert_eq(m.state, Motor.State.OFF, "won't start with no fuel")
	assert_true(_has_msg("MSG_OUT_OF_FUEL"))


func test_save() -> void:
	var m: Motor = _running()
	m.cmd_set_step(4)
	_run(m, 0.5)
	m.fuel_l = 42.5
	var d: Dictionary = m.to_dict()
	var n: Motor = _setup()
	n.from_dict(d)
	assert_eq(n.state, Motor.State.RUNNING)
	assert_eq(n.step_index, 4)
	assert_almost_eq(n.throttle, m.throttle, 1e-6)
	assert_almost_eq(n.fuel_l, 42.5, 1e-6)
	assert_almost_eq(n.engine_hours, m.engine_hours, 1e-9)

	m.cmd_toggle()  # STOPPING saves as OFF
	assert_eq(int(m.to_dict()["state"]), int(Motor.State.OFF))
	var o: Motor = _setup()
	o.cmd_toggle()  # STARTING saves as OFF
	assert_eq(int(o.to_dict()["state"]), int(Motor.State.OFF))


func test_input_commands() -> void:
	var m: Motor = _setup()
	add_child(m)
	InputRouter.command.emit(&"throttle_up")
	assert_eq(m.step_index, NEUTRAL + 1)
	InputRouter.command.emit(&"throttle_down")
	InputRouter.command.emit(&"engine_toggle")
	assert_eq(m.state, Motor.State.STARTING)
	m.input_enabled = false
	InputRouter.command.emit(&"throttle_up")
	assert_eq(m.step_index, NEUTRAL, "ignored during an automated sequence")


func test_thrust_registered_once() -> void:
	var m: Motor = _setup()
	var bp: BoatPhysics = m.physics
	assert_eq(bp.external_forces.size(), 1)
	m.physics = bp
	assert_eq(bp.external_forces.size(), 1)
