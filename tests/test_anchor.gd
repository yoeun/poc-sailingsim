extends GutTest

const KN: float = 0.514444
const DT: float = 1.0 / 60.0
const CONFIG_PATH: String = "res://data/boats/sloop32_physics.tres"
const SEED: int = 7
const RUNNING_033: int = 3  # Motor lever index of 0.33 ahead

var _amp_saved: float = 0.0
var _cfg: BoatConfig
var _msgs: Array[Array] = []  # [text, kind]
var _alarms: Array[StringName] = []
var _motor: Motor


func before_all() -> void:
	_amp_saved = Waves.cfg().amp_scale
	_cfg = load(CONFIG_PATH) as BoatConfig


func before_each() -> void:
	Waves.cfg().amp_scale = 0.0
	Waves.time = 0.0
	Waves.sea_scale = 1.0
	Waves.sea_dir = Vector2(0, 1)
	_msgs.clear()
	_alarms.clear()
	_motor = null
	if not Events.message.is_connected(_on_message):
		Events.message.connect(_on_message)


func after_each() -> void:
	if Events.message.is_connected(_on_message):
		Events.message.disconnect(_on_message)
	Seabed.depth_override = Callable()
	Seabed.bottom_override = Callable()


func after_all() -> void:
	Waves.cfg().amp_scale = _amp_saved
	Waves.time = 0.0
	Wind.main = null


func _on_message(text: String, kind: StringName) -> void:
	_msgs.append([text, kind])


func _on_alarm(kind: StringName) -> void:
	_alarms.append(kind)


## True if a message of key was shown (formatted keys match on the text before the first %).
func _has_msg(key: String, kind: StringName = &"") -> bool:
	var prefix: String = tr(key).split("%")[0]
	for m: Array in _msgs:
		if String(m[0]).begins_with(prefix) and (kind == &"" or m[1] == kind):
			return true
	return false


## Flat water, sails down, the boat heading north (head to a north wind) at the origin.
func _setup(
	depth: float,
	bottom: Seabed.Bottom,
	wind_kn: float,
	gustiness: float = 0.0,
	with_motor: bool = false
) -> Anchor:
	Seabed.depth_override = func(_p: Vector2) -> float: return depth
	Seabed.bottom_override = func(_p: Vector2) -> Seabed.Bottom: return bottom
	Wind.main = Wind.new(SEED, 0.0, wind_kn * KN, gustiness)
	var bp := BoatPhysics.new(_cfg)
	bp.main_hoist = 0.0
	bp.jib_furl = 0.0
	var a: Anchor = autofree(Anchor.new())
	a.physics = bp
	a.alarm.connect(_on_alarm)
	if with_motor:
		_motor = autofree(Motor.new())
		_motor.physics = bp
	return a


func _step(a: Anchor) -> void:
	Wind.main.step(DT)
	a.tick(DT)
	if _motor != null:
		_motor.tick(DT)
	a.physics.step(DT)


func _run(a: Anchor, seconds: float) -> void:
	for i in roundi(seconds / DT):
		_step(a)


## Runs until the anchor reaches state s or the time runs out; returns the time taken or -1.
func _run_until(a: Anchor, s: Anchor.State, seconds: float) -> float:
	var t: float = 0.0
	while t < seconds:
		if a.state == s:
			return t
		_step(a)
		t += DT
	return t if a.state == s else -1.0


## The spec's set scenario: drifting back at 0.5 m/s in steady wind, tap, wait for SET.
func _set_anchor(a: Anchor) -> void:
	a.physics.u = -0.5
	a.physics.step(DT)
	a.cmd_tap()
	assert_eq(a.state, Anchor.State.DROPPING)
	assert_gt(_run_until(a, Anchor.State.SET, 240.0), 0.0, "anchor sets")


func test_set() -> void:
	var a: Anchor = _setup(5.0, Seabed.Bottom.SAND, 12.0)
	_set_anchor(a)
	assert_eq(a.state, Anchor.State.SET)
	assert_gte(a.scope(), 4.8, "scope >= 4.8:1")
	assert_true(_has_msg("MSG_ANCHOR_SET", &"info"))
	assert_true(_has_msg("MSG_ANCHOR_DROPPING"))
	_run(a, 60.0)
	assert_false(a.dragging, "5:1 in sand holds in 12 kn")


func test_drag() -> void:
	var a: Anchor = _setup(5.0, Seabed.Bottom.CORAL, 30.0, 1.3)
	a.cmd_tap()
	a.rode_target = 3.0 * 5.0  # rode limited to give 3:1
	var dragged: bool = false
	var t: float = 0.0
	while t < 120.0 and not dragged:
		_step(a)
		t += DT
		dragged = a.dragging
	assert_true(dragged, "drags within 2 min")
	assert_eq(a.state, Anchor.State.SET)
	assert_almost_eq(a.scope(), 3.0, 0.01)
	assert_has(_alarms, &"dragging")
	assert_true(_has_msg("MSG_ANCHOR_DRAGGING", &"alarm"))


func test_raise() -> void:
	var a: Anchor = _setup(5.0, Seabed.Bottom.SAND, 5.0)
	_set_anchor(a)
	var vis: AnchorVisual = AnchorVisual.new()
	vis.anchor = a
	add_child_autofree(vis)
	vis.refresh()
	assert_true(vis.buoy_visible(), "buoy out while anchored")
	a.cmd_hold()
	assert_eq(a.state, Anchor.State.RAISING)
	assert_gt(_run_until(a, Anchor.State.UP, 180.0), 0.0, "anchor comes up")
	assert_eq(a.rode_out, 0.0)
	assert_true(_has_msg("MSG_ANCHOR_UP"))
	vis.refresh()
	assert_false(vis.buoy_visible(), "buoy stowed")


func test_drop_refused_too_fast_too_deep_too_shallow() -> void:
	# [case, depth, speed u, message key, text the message names ("" for none)]
	for c: Array in [
		["too fast", 5.0, 1.5, "MSG_TOO_FAST_ANCHOR", "2 kn"],
		["too deep", 25.0, 0.0, "MSG_TOO_DEEP_ANCHOR", "18 m"],
		["too shallow", 2.0, 0.0, "MSG_TOO_SHALLOW_ANCHOR", ""],
	]:
		_msgs.clear()
		var a: Anchor = _setup(c[1], Seabed.Bottom.SAND, 0.0)
		if c[2] > 0.0:
			a.physics.u = c[2]
			a.physics.step(DT)
		a.cmd_tap()
		assert_eq(a.state, Anchor.State.UP, "%s: stays up" % c[0])
		assert_true(_has_msg(c[3], &"warning"), "%s: %s" % [c[0], c[3]])
		if c[4] != "":
			assert_true(_msgs[0][0].contains(c[4]), "%s: the message names %s" % [c[0], c[4]])


func test_let_out() -> void:
	var a: Anchor = _setup(5.0, Seabed.Bottom.SAND, 12.0)
	_set_anchor(a)
	assert_almost_eq(a.rode_out, 25.0, 1e-3)
	a.cmd_tap()
	assert_almost_eq(a.rode_target, 30.0, 1e-6)
	var y0: float = a.physics.pos.y
	_run(a, 90.0)
	assert_almost_eq(a.rode_out, 30.0, 1e-3, "rode paid out to 30 m")
	assert_gt(a.physics.pos.y, y0 + 3.0, "the boat fell back downwind")
	for i in 5:
		a.cmd_tap()
	assert_almost_eq(a.rode_target, 55.0, 1e-6)
	assert_false(_has_msg("MSG_RODE_ALL_OUT"))
	a.cmd_tap()
	assert_true(_has_msg("MSG_RODE_ALL_OUT"))
	assert_true(_msgs.back()[0].contains("55 m"))
	assert_almost_eq(a.rode_target, 55.0, 1e-6)


func test_swing_alarm() -> void:
	var a: Anchor = _setup(5.0, Seabed.Bottom.SAND, 12.0)
	_set_anchor(a)
	assert_eq(_alarms.size(), 0)
	var away: Vector2 = (a.bow() - a.anchor_pos).normalized()
	var r: float = a.swing_radius()
	a.physics.pos = a.anchor_pos + away * (r + 20.0) - a.physics.forward() * a.cfg.bow_x_m
	for i in 5:
		a.tick(DT)
	assert_eq(_alarms.count(&"swing_circle"), 1, "one swing alarm")
	assert_true(_has_msg("MSG_SWING_ALARM", &"alarm"))
	a.physics.pos = a.anchor_pos - a.physics.forward() * a.cfg.bow_x_m
	a.tick(DT)
	a.physics.pos = a.anchor_pos + away * (r + 20.0) - a.physics.forward() * a.cfg.bow_x_m
	a.tick(DT)
	assert_eq(_alarms.count(&"swing_circle"), 2, "re-armed once back inside")


# #10: the boat's astern drag damps the rode snatches, so the pull that stops the windlass
# needs a stronger wind (40 kn) than it did undamped (25 kn).
func test_windlass_limit() -> void:
	var a: Anchor = _setup(5.0, Seabed.Bottom.SAND, 40.0, 0.6, true)
	_set_anchor(a)
	_run(a, 30.0)
	a.cmd_hold()
	_run(a, 10.0)
	assert_true(_has_msg("MSG_MOTOR_TO_ANCHOR", &"warning"), "windlass pauses in 40 kn")
	assert_eq(a.hint, "")
	assert_eq(a.state, Anchor.State.RAISING)

	_msgs.clear()
	var b: Anchor = _setup(5.0, Seabed.Bottom.SAND, 40.0, 0.6, true)
	_set_anchor(b)
	_run(b, 30.0)
	_motor.cmd_toggle()
	_run(b, _motor.cfg.start_time_s + 0.1)
	_motor.cmd_set_step(RUNNING_033)
	b.cmd_hold()
	assert_gt(_run_until(b, Anchor.State.UP, 240.0), 0.0, "with the engine at 0.33 it completes")
	assert_eq(b.rode_out, 0.0)


func test_stall_hint() -> void:
	var a: Anchor = _setup(5.0, Seabed.Bottom.SAND, 0.0)
	a.cmd_tap()
	_run(a, 19.0)
	assert_false(_has_msg("MSG_MOTOR_ASTERN_SET"))
	_run(a, 2.0)
	assert_true(_has_msg("MSG_MOTOR_ASTERN_SET"), "hint after 20 s")
	assert_eq(a.hint, "MSG_MOTOR_ASTERN_SET")
	assert_false(_has_msg("MSG_LET_OUT_MORE"))
	_run(a, 40.0)
	assert_true(a.paused, "stopped paying out after 60 s")
	assert_true(_has_msg("MSG_LET_OUT_MORE"), "set check ran: too little rode out")
	assert_eq(a.state, Anchor.State.DROPPING)
	a.cmd_tap()
	assert_false(a.paused, "a tap resumes paying out")


func test_save() -> void:
	var a: Anchor = _setup(5.0, Seabed.Bottom.CORAL, 30.0, 1.3)
	a.cmd_tap()
	a.rode_target = 15.0
	var t: float = 0.0
	while t < 120.0 and not a.dragging:
		_step(a)
		t += DT
	assert_true(a.dragging)
	var ad: Dictionary = a.to_dict()
	var bd: Dictionary = a.physics.to_dict()
	var wd: Dictionary = Wind.main.to_dict()
	var trace: Array[Vector4] = []
	for i in 60:
		_run(a, 1.0)
		trace.append(Vector4(a.physics.pos.x, a.physics.pos.y, a.anchor_pos.x, a.rode_out))

	Wind.main = Wind.new(SEED, 0.0, 30.0 * KN, 1.3)
	Wind.main.from_dict(wd)
	var bp := BoatPhysics.new(_cfg)
	bp.from_dict(bd)
	var b: Anchor = autofree(Anchor.new())
	b.physics = bp
	b.from_dict(ad)
	assert_eq(b.state, Anchor.State.SET)
	assert_true(b.dragging)
	assert_eq(b.anchor_pos, Vector2(ad["anchor_x"], ad["anchor_z"]))
	for i in 60:
		_run(b, 1.0)
		var e: Vector4 = trace[i]
		var g := Vector4(b.physics.pos.x, b.physics.pos.y, b.anchor_pos.x, b.rode_out)
		assert_almost_eq(g.distance_to(e), 0.0, 1e-4, "second %d matches" % (i + 1))
