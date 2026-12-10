extends GutTest
## Ticket 35: the crew-overboard dummy (drop, drift), MobChecker (the K7 rule: pass, time,
## too fast, engine, the Learn call), the Cruise practice (pause item, auto-sail off, the drop
## 5-30 s later, the skill tick, the MOB pill and its text) and a sailed figure-8 recovery.

const KN: float = 0.514444
const DT: float = 1.0 / 60.0
const SEED: int = 35
const TWS_KN: float = 12.0
const BROAD_TWA_DEG: float = 130.0
const TEST_PROGRESS := "user://test_learn/mob_learn.json"


## A stand-in PlayerBoat (MobPractice and the checker read these fields) ticked as PlayerBoat.
class Boat:
	extends Node
	var physics: BoatPhysics
	var controls: BoatControls
	var motor: Motor
	var anchor: Anchor
	var autopilot: Autopilot

	func step() -> void:
		autopilot.tick(DT)
		controls.tick(DT)
		motor.tick(DT)
		anchor.tick(DT)
		physics.step(DT)


var _cfg: BoatConfig
var _amp_saved: float = 0.0
var _mode_saved: StringName
var _progress_saved: String
var _msgs: Array[String] = []


func before_all() -> void:
	_amp_saved = Waves.cfg().amp_scale
	_cfg = load("res://data/boats/sloop32_physics.tres") as BoatConfig
	_progress_saved = LearnProgress.path
	DirAccess.make_dir_recursive_absolute(TEST_PROGRESS.get_base_dir())
	LearnProgress.path = TEST_PROGRESS


func before_each() -> void:
	Waves.cfg().amp_scale = 0.0
	Waves.time = 0.0
	Waves.sea_scale = 1.0
	Waves.current_fn = Callable()
	Clock.paused = false
	_mode_saved = Game.mode
	Game.mode = &"cruise"
	InputRouter.reset()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PROGRESS))
	LearnProgress.load_file()
	_msgs.clear()
	if not Events.message.is_connected(_on_message):
		Events.message.connect(_on_message)


func after_each() -> void:
	Game.mode = _mode_saved
	if Events.message.is_connected(_on_message):
		Events.message.disconnect(_on_message)


func after_all() -> void:
	Waves.cfg().amp_scale = _amp_saved
	Wind.main = null
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PROGRESS))
	LearnProgress.path = _progress_saved
	LearnProgress.load_file()


func _on_message(text: String, _kind: StringName) -> void:
	_msgs.append(text)


func _has_msg(prefix: String) -> bool:
	for m: String in _msgs:
		if m.begins_with(prefix):
			return true
	return false


## A boat in a steady wind from north at tws_kn, at twa_deg (+ = from starboard), start_kn ahead.
func _boat(tws_kn: float, twa_deg: float, start_kn: float) -> Boat:
	Wind.main = Wind.new(SEED, 0.0, tws_kn * KN, 0.0)
	var b := Boat.new()
	var p := BoatPhysics.new(_cfg)
	p.heading = wrapf(-deg_to_rad(twa_deg), 0.0, TAU)
	p.u = start_kn * KN
	b.physics = p
	b.controls = BoatControls.new()
	b.controls.physics = p
	b.motor = Motor.new()
	b.motor.physics = p
	b.anchor = Anchor.new()
	b.anchor.physics = p
	b.autopilot = Autopilot.new()
	for n: Node in [b.controls, b.motor, b.anchor, b.autopilot]:
		b.add_child(n)
	b.autopilot.setup(p, b.controls, b.motor, b.anchor)
	add_child_autofree(b)
	return b


## A dummy dropped by a stopped boat at the origin heading north: it sits 5.35 m south of it.
## With no wind and no current it stays there.
func _still_dummy(b: Boat) -> DummyOverboard:
	Wind.main = null
	b.physics.pos = Vector2.ZERO
	b.physics.heading = 0.0
	b.physics.u = 0.0
	b.physics.v = 0.0
	var d := DummyOverboard.new()
	add_child_autofree(d)
	d.drop_from(b.physics)
	return d


func _checker(b: Boat, d: DummyOverboard, p: Dictionary = {}) -> MobChecker:
	var c := MobChecker.new()
	c.dummy = d
	c.physics = b.physics
	c.motor = b.motor
	c.setup(null, p, &"logbook")
	return c


## Puts the boat (heading north) so its bow is `bow_m` from the dummy along a line from the south,
## moving north at sog_kn (a kinematic script: the physics does not step).
func _place_bow(
	b: Boat, d: DummyOverboard, bow_m: float, sog_kn: float, side_m: float = 0.0
) -> void:
	var p: BoatPhysics = b.physics
	p.heading = 0.0
	p.pos = d.pos + Vector2(side_m, bow_m + MobChecker.BOW_M)
	p.sog = sog_kn * KN


## A scripted approach: from far off at 5 kn, slowing along the way, until t_end seconds after
## the drop, ending with the bow end_m from the dummy at end_kn. Ticks the checker each step.
func _approach(
	b: Boat, d: DummyOverboard, c: MobChecker, t_end: float, end_m: float, end_kn: float
) -> void:
	var n: int = roundi(t_end / DT)
	for i: int in n:
		var f: float = float(i + 1) / float(n)
		var bow: float = lerpf(300.0, end_m, f)
		_place_bow(b, d, bow, lerpf(5.0, end_kn, f), 20.0 * (1.0 - f))
		d.tick(DT)
		c.tick(null, DT)
		if c.result != SkillChecker.Result.RUNNING:
			return


# --- the dummy ---


func test_drop_behind_the_transom_with_a_share_of_the_boat_speed() -> void:
	var b: Boat = _boat(TWS_KN, 90.0, 6.0)
	var p: BoatPhysics = b.physics
	p.pos = Vector2(10.0, 20.0)
	var d := DummyOverboard.new()
	add_child_autofree(d)
	Clock.sim_time = 100.0
	d.drop_from(p)
	assert_true(d.dropped)
	assert_almost_eq(d.drop_sim_time, 100.0, 1e-6)
	var behind: Vector2 = p.pos - p.forward() * (d.cfg.transom_m + d.cfg.drop_behind_m)
	assert_almost_eq(d.pos.distance_to(behind), 0.0, 1e-4, "0.5 m behind the transom")
	assert_almost_eq(d.vel.distance_to(p.world_velocity() * 0.3), 0.0, 1e-4, "boat velocity x 0.3")
	assert_not_null(d.get_node_or_null("Body"), "low-poly ring and dan buoy")
	assert_not_null(d.get_node_or_null("FlagPivot/Flag"))
	assert_not_null(d.get_node_or_null("Strobe"))


func test_drifts_downwind_at_three_percent_of_the_wind() -> void:
	Wind.main = Wind.new(SEED, 0.0, TWS_KN * KN, 0.0)  # from north: the air goes south (+z)
	var d := DummyOverboard.new()
	add_child_autofree(d)
	d.vel = Vector2.ZERO
	d.dropped = true
	var start: Vector2 = d.pos
	for i: int in roundi(30.0 / DT):  # the drop's push has eased
		d.tick(DT)
	var p0: Vector2 = d.pos
	for i: int in roundi(60.0 / DT):
		d.tick(DT)
	var v: Vector2 = (d.pos - p0) / 60.0
	assert_almost_eq(v.length() / KN, 0.36, 0.05, "12 kn wind -> 0.36 kn")
	assert_gt(v.y, 0.0, "downwind (south)")
	assert_lt(absf(v.x), 0.01 * KN)
	assert_gt(d.pos.y, start.y)


func test_drifts_with_the_current() -> void:
	Wind.main = null
	Waves.current_fn = func(_p: Vector2) -> Vector2: return Vector2(0.5, 0.0)
	var d := DummyOverboard.new()
	add_child_autofree(d)
	d.dropped = true
	for i: int in roundi(40.0 / DT):
		d.tick(DT)
	assert_almost_eq(d.vel.x, 0.5, 0.01)
	Waves.current_fn = Callable()


func test_floats_on_the_waves() -> void:
	Waves.cfg().amp_scale = 1.0
	Waves.time = 12.0
	Wind.main = null
	var d := DummyOverboard.new()
	add_child_autofree(d)
	d.pos = Vector2(30.0, -12.0)
	d.dropped = true
	d.tick(DT)
	var h: float = Waves.height(d.pos)
	assert_almost_eq(d.position.y, h, 0.2, "on the surface")
	assert_almost_eq(d.position.x, 30.0, 1e-4)


func test_strobe_flashes_every_two_seconds_at_night_only() -> void:
	var d := DummyOverboard.new()
	add_child_autofree(d)
	assert_true(d.strobe_lit(0.1, -10.0))
	assert_false(d.strobe_lit(1.0, -10.0))
	assert_true(d.strobe_lit(2.1, -10.0), "again 2 s later")
	assert_true(d.strobe_lit(4.2, -10.0))
	assert_false(d.strobe_lit(0.1, 30.0), "never by day")


# --- the rule ---


func test_quick_stop_bow_two_m_at_point_six_kn_passes() -> void:
	var b: Boat = _boat(TWS_KN, BROAD_TWA_DEG, 0.0)
	var d: DummyOverboard = _still_dummy(b)
	var c: MobChecker = _checker(b, d)
	_approach(b, d, c, 150.0, 2.0, 0.6)
	assert_eq(c.result, SkillChecker.Result.PASSED)
	assert_almost_eq(c.since_drop, 150.0, 1.0, "at 2:30")
	assert_true(LearnProgress.is_ticked(&"mob"), "logbook mode ticks the skill")


func test_four_m_away_runs_until_four_minutes_then_fails_time() -> void:
	var b: Boat = _boat(TWS_KN, BROAD_TWA_DEG, 0.0)
	var d: DummyOverboard = _still_dummy(b)
	var c: MobChecker = _checker(b, d)
	_approach(b, d, c, 150.0, 4.0, 0.6)
	assert_eq(c.result, SkillChecker.Result.RUNNING, "4 m is not alongside")
	_place_bow(b, d, 4.0, 0.0)
	while c.since_drop < 239.0 and c.result == SkillChecker.Result.RUNNING:
		c.tick(null, DT)
	assert_eq(c.result, SkillChecker.Result.RUNNING, "still running at 3:59")
	for i: int in roundi(1.5 / DT):
		c.tick(null, DT)
	assert_eq(c.result, SkillChecker.Result.FAILED)
	assert_eq(c.reason_id(), &"time")
	assert_almost_eq(c.since_drop, MobChecker.LIMIT_S, 0.05)
	assert_false(LearnProgress.is_ticked(&"mob"))


func test_passing_through_at_two_kn_fails_too_fast() -> void:
	var b: Boat = _boat(TWS_KN, BROAD_TWA_DEG, 0.0)
	var d: DummyOverboard = _still_dummy(b)
	var c: MobChecker = _checker(b, d)
	# Past the dummy 0.8 m off the centreline at 2 kn: the bow goes by, then the hull.
	for i: int in 600:
		_place_bow(b, d, 6.0 - float(i) * 2.0 * KN * DT, 2.0, 0.8)
		c.tick(null, DT)
		if c.result != SkillChecker.Result.RUNNING:
			break
	assert_eq(c.result, SkillChecker.Result.FAILED)
	assert_eq(c.reason_id(), &"too_fast")
	assert_eq(tr(c.fail_reason), "Too fast: you'd hit them")


func test_slow_close_pass_is_not_too_fast() -> void:
	var b: Boat = _boat(TWS_KN, BROAD_TWA_DEG, 0.0)
	var d: DummyOverboard = _still_dummy(b)
	var c: MobChecker = _checker(b, d)
	_place_bow(b, d, -2.0, 0.5, 0.8)  # the bow past it, alongside at 0.5 kn
	c.tick(null, DT)
	assert_eq(c.result, SkillChecker.Result.PASSED)


func test_starting_the_engine_fails_unless_allowed() -> void:
	var b: Boat = _boat(TWS_KN, BROAD_TWA_DEG, 0.0)
	var d: DummyOverboard = _still_dummy(b)
	var c: MobChecker = _checker(b, d)
	_place_bow(b, d, 50.0, 3.0)
	c.tick(null, DT)
	b.motor.cmd_toggle()
	c.tick(null, DT)
	assert_eq(c.result, SkillChecker.Result.FAILED)
	assert_eq(c.reason_id(), &"engine")
	var b2: Boat = _boat(TWS_KN, BROAD_TWA_DEG, 0.0)
	var d2: DummyOverboard = _still_dummy(b2)
	var c2: MobChecker = _checker(b2, d2, {"allow_engine": true})
	assert_true(c2.allow_engine)
	_place_bow(b2, d2, 50.0, 3.0)
	b2.motor.cmd_toggle()
	for i: int in roundi(5.0 / DT):
		b2.motor.tick(DT)
		c2.tick(null, DT)
	b2.motor.cmd_set_step(3)
	c2.tick(null, DT)
	assert_eq(b2.motor.state, Motor.State.RUNNING)
	assert_eq(c2.result, SkillChecker.Result.RUNNING, "allowed (C10 run 1)")


func test_throttle_out_of_neutral_fails() -> void:
	var b: Boat = _boat(TWS_KN, BROAD_TWA_DEG, 0.0)
	var d: DummyOverboard = _still_dummy(b)
	var c: MobChecker = _checker(b, d)
	_place_bow(b, d, 50.0, 3.0)
	b.motor.cmd_step(1)
	c.tick(null, DT)
	assert_eq(c.reason_id(), &"engine")


func test_nothing_runs_before_the_drop() -> void:
	var b: Boat = _boat(TWS_KN, BROAD_TWA_DEG, 0.0)
	var d := DummyOverboard.new()
	add_child_autofree(d)
	var c: MobChecker = _checker(b, d)
	b.motor.cmd_toggle()
	for i: int in roundi(300.0 / DT):
		c.tick(null, DT)
	assert_eq(c.result, SkillChecker.Result.RUNNING)
	assert_eq(c.since_drop, 0.0)


func test_learn_needs_the_call_within_five_s() -> void:
	var b: Boat = _boat(TWS_KN, BROAD_TWA_DEG, 0.0)
	var d: DummyOverboard = _still_dummy(b)
	var c := MobChecker.new()
	c.dummy = d
	c.physics = b.physics
	c.setup(null, {"require_command": true}, &"learn")
	assert_eq(c.steps.size(), 2)
	_place_bow(b, d, 50.0, 3.0)
	for i: int in roundi(5.5 / DT):
		c.tick(null, DT)
	assert_eq(c.reason_id(), &"no_call")
	var c2 := MobChecker.new()
	c2.dummy = d
	c2.physics = b.physics
	c2.require_command = true
	c2.setup(null, {}, &"learn")
	for i: int in roundi(2.0 / DT):
		c2.tick(null, DT)
	c2.on_event(&"command", {"id": &"man_overboard"})
	assert_true(bool(c2.steps[c2.call_step]["done"]))
	for i: int in roundi(10.0 / DT):
		c2.tick(null, DT)
	assert_eq(c2.result, SkillChecker.Result.RUNNING)
	_place_bow(b, d, 1.5, 0.3)
	c2.tick(null, DT)
	assert_eq(c2.result, SkillChecker.Result.PASSED)
	assert_false(LearnProgress.is_ticked(&"mob"), "Learn does not tick the logbook")


# --- the Cruise practice ---


func _practice(b: Boat) -> MobPractice:
	var m := MobPractice.new()
	m.boat = b
	add_child_autofree(m)
	return m


func _run_practice(b: Boat, m: MobPractice, seconds: float, each: Callable = Callable()) -> void:
	for i: int in roundi(seconds / DT):
		if each.is_valid():
			each.call()
		b.step()
		Clock.advance(DT)
		m.tick(DT)


func test_pause_item_registered_and_enabled_only_when_sailing() -> void:
	var b: Boat = _boat(TWS_KN, BROAD_TWA_DEG, 6.0)
	var m: MobPractice = _practice(b)
	assert_true(PauseMenu.is_registered(MobPractice.MENU_ID))
	assert_true(m.can_start(), "sailing, main up, engine off")
	b.controls.main_state = BoatControls.MainState.DOWN
	assert_false(m.can_start(), "main down")
	b.controls.main_state = BoatControls.MainState.UP
	b.motor.cmd_toggle()
	assert_false(m.can_start(), "engine on")
	b.motor.state = Motor.State.OFF
	b.anchor.state = Anchor.State.SET
	assert_false(m.can_start(), "anchored")
	b.anchor.state = Anchor.State.UP
	b.controls.input_enabled = false
	assert_false(m.can_start(), "in a sequence")
	b.controls.input_enabled = true
	Game.mode = &"learn"
	assert_false(m.can_start(), "Cruise only")
	Game.mode = &"cruise"
	m.start()
	assert_false(m.can_start(), "one at a time")


func test_practice_switches_auto_sail_off_drops_and_passes() -> void:
	var b: Boat = _boat(TWS_KN, BROAD_TWA_DEG, 6.0)
	b.autopilot.toggle()
	assert_true(b.autopilot.enabled)
	var m: MobPractice = _practice(b)
	_msgs.clear()
	m.start()
	assert_false(b.autopilot.enabled, "auto-sail off")
	assert_has(_msgs, "Auto-sail off: get back to the dummy!")
	assert_between(m.delay_s, 5.0, 30.0)
	var t: float = 0.0
	while m.state == MobPractice.State.WAITING and t < 40.0:
		_run_practice(b, m, DT)
		t += DT
	assert_eq(m.state, MobPractice.State.RUNNING)
	assert_between(t, 5.0, 30.0 + DT, "drops 5-30 s after the menu")
	assert_almost_eq(t, m.delay_s, 2.0 * DT)
	assert_has(_msgs, "Dummy overboard!")
	assert_not_null(m.dummy)
	assert_string_starts_with(m.pill_text(), "MOB ")
	# A scripted stop alongside.
	var d: DummyOverboard = m.dummy
	_run_practice(b, m, 20.0)
	b.physics.u = 0.0
	b.physics.v = 0.0
	b.physics.heading = 0.0
	b.physics.pos = d.pos + Vector2(0.0, MobChecker.BOW_M + 1.5)
	_run_practice(b, m, DT)
	assert_true(m.last_passed)
	assert_eq(m.state, MobPractice.State.IDLE)
	assert_null(m.dummy, "the dummy disappears")
	assert_true(_has_msg("Dummy recovered in 0:2"), str(_msgs))
	assert_true(LearnProgress.is_ticked(&"mob"))
	assert_false(b.autopilot.enabled, "auto-sail stays off")
	assert_eq(m.pill_text(), "")


func test_practice_fail_says_why_and_removes_the_dummy_after_three_s() -> void:
	var b: Boat = _boat(TWS_KN, BROAD_TWA_DEG, 6.0)
	var m: MobPractice = _practice(b)
	m.start()
	_run_practice(b, m, 31.0)
	assert_eq(m.state, MobPractice.State.RUNNING)
	b.motor.cmd_toggle()
	_run_practice(b, m, DT)
	assert_eq(m.state, MobPractice.State.ENDED)
	assert_has(_msgs, "Engine used: this practice is under sail")
	assert_not_null(m.dummy)
	_run_practice(b, m, 2.9)
	assert_not_null(m.dummy, "still there before 3 s")
	_run_practice(b, m, 0.2)
	assert_null(m.dummy)
	assert_eq(m.state, MobPractice.State.IDLE)
	assert_false(LearnProgress.is_ticked(&"mob"))


func test_pill_and_time_text() -> void:
	assert_eq(MobPractice.time_text(42.4), "0:42")
	assert_eq(MobPractice.time_text(134.0), "2:14")
	var b: Boat = _boat(TWS_KN, BROAD_TWA_DEG, 0.0)
	var m: MobPractice = _practice(b)
	m.start()
	_run_practice(b, m, 31.0)
	var d: DummyOverboard = m.dummy
	b.physics.pos = d.pos + Vector2(-45.0, 0.0)  # the dummy 45 m east: bearing 090 true
	var t: String = m.pill_text()
	var brg: int = roundi(NavUtil.to_magnetic_deg(90.0)) % 360
	assert_true(t.begins_with("MOB 45 m · %03d°M · 0:" % brg), t)
	var hud := (load("res://ui/hud/hud.tscn") as PackedScene).instantiate() as Hud
	hud.boat = b
	hud.screen_override = Vector2(1280.0, 800.0)
	add_child_autofree(hud)
	hud.mob_pill.source = m.pill_text
	hud._update()
	assert_true(hud.mob_pill.visible)
	assert_false(hud.objective_pill.visible, "replaces the objective pill")
	assert_eq(hud.mob_pill.label, t)


# --- a sailed recovery ---


## The figure-8 of the test: reach off on a beam reach, tack, come back to a point downwind of the
## dummy, then a close-reach approach letting the sheets fly to slow down, stopping at the bow.
class Figure8:
	var b: Node
	var d: DummyOverboard
	var cfg: BoatConfig
	var phase: int = 0  # 0 reach off, 1 tack, 2 return, 3 approach
	var t: float = 0.0
	var side: int = 1  # +1: the wind from starboard on the return

	func steer_to(hdg: float) -> void:
		var p: BoatPhysics = b.get(&"physics")
		var err: float = angle_difference(hdg, p.heading)
		var stick: float = (-1.3 * err - 1.6 * p.yaw_rate) / deg_to_rad(cfg.rudder_max_deg)
		(b.get(&"controls") as BoatControls).cmd_steer(clampf(stick, -1.0, 1.0), false)

	func trim(ease: bool) -> void:
		var p: BoatPhysics = b.get(&"physics")
		if ease:
			p.main_sheet = 1.0
			p.jib_sheet = 1.0
			return
		var a: float = absf(rad_to_deg(p.awa))
		p.jib_sheet = clampf((a - 14.0 - cfg.jib_sheet_min_deg) / cfg.jib_sheet_range_deg, 0.0, 1.0)
		p.main_sheet = clampf(
			(a - 15.0 - cfg.main_sheet_min_deg) / cfg.main_sheet_range_deg, 0.0, 1.0
		)

	## Heading (true, rad) for a TWA (deg, + = wind from starboard) with the wind from north.
	static func hdg_for(twa_deg: float) -> float:
		return wrapf(-deg_to_rad(twa_deg), 0.0, TAU)

	func step(dt: float) -> void:
		var p: BoatPhysics = b.get(&"physics")
		t += dt
		var start_side: int = 1 if p.twa >= 0.0 else -1
		match phase:
			0:
				steer_to(hdg_for(90.0 * start_side))
				trim(false)
				if t > 14.0:
					phase = 1
					side = -start_side
			1:
				steer_to(hdg_for(70.0 * side))
				trim(false)
				if p.twa * side > 40.0 * PI / 180.0:
					phase = 2
			2:
				var aim: Vector2 = _below()
				var h: float = atan2(aim.x - p.pos.x, -(aim.y - p.pos.y))
				steer_to(_clamp_twa(h, 50.0))
				trim(p.sog > 1.6)  # come back at 3 kn or so
				if p.pos.distance_to(aim) < 12.0:
					phase = 3
			3:
				var bow: Vector2 = p.pos + p.forward() * MobChecker.BOW_M
				var dist: float = bow.distance_to(d.pos)
				var h: float = atan2(d.pos.x - p.pos.x, -(d.pos.y - p.pos.y))
				var want: float = clampf(0.06 * dist, 0.35, 1.4)
				if dist < 10.0 and p.sog > want + 0.15:
					steer_to(hdg_for(10.0 * side))  # shoot up toward the wind to brake
				else:
					steer_to(_clamp_twa(h, 38.0))
				trim(p.sog > want)

	## The point the approach starts from: 45 m from the dummy on a 60 deg close reach.
	func _below() -> Vector2:
		var h: float = hdg_for(60.0 * side)
		return d.pos - Vector2(sin(h), -cos(h)) * 45.0

	## A heading no closer to the wind (from north) than min_deg.
	func _clamp_twa(h: float, min_deg: float) -> float:
		var twa: float = rad_to_deg(angle_difference(h, 0.0))  # + = wind from starboard
		if absf(twa) < min_deg:
			twa = min_deg * (1.0 if twa >= 0.0 else -1.0)
		return wrapf(-deg_to_rad(twa), 0.0, TAU)


func test_figure_eight_under_sail_recovers_the_dummy() -> void:
	var b: Boat = _boat(TWS_KN, BROAD_TWA_DEG, 6.0)
	var m: MobPractice = _practice(b)
	m.start()
	m._wait = 0.0
	var f := Figure8.new()
	f.cfg = _cfg
	f.b = b
	var t: float = 0.0
	var each := func() -> void:
		if m.dummy != null and f.d == null:
			f.d = m.dummy
		if f.d != null:
			f.step(DT)
	while m.state != MobPractice.State.IDLE and t < 300.0:
		_run_practice(b, m, DT, each)
		t += DT
	assert_true(m.last_passed, "recovered (%s)" % tr(m.last_reason))
	assert_lt(m.last_time_s, MobChecker.LIMIT_S)
	gut.p("figure-8 recovery in %s" % MobPractice.time_text(m.last_time_s))
