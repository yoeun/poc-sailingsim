extends GutTest
## Ticket 34: the helm lock, heaving to (drift, HUD line, getting going again), the auto-sail
## hand-over and HoveToChecker.

const KN: float = 0.514444
const DT: float = 1.0 / 60.0
const SEED: int = 7
const HUD_SCENE := preload("res://ui/hud/hud.tscn")
const TWS_KN: float = 16.0
const CLOSE_TWA_DEG: float = 42.0
## Spec section 25: the drift test's locked rudder (the ticket's tuning knob, 10-25 deg).
const LOCK_DEG: float = 25.0
## The main eased for heaving to (ticket fix: the ticket's 0.6 lets the boom out to 56 deg, past
## the apparent wind at 50-60 deg TWA, so the main stops drawing and the boat falls off to 70+).
const MAIN_HOVE: float = 0.4
const TEST_PROGRESS := "user://test_learn/heave_to_learn.json"


## A stand-in PlayerBoat (the HUD and the checker read these fields) ticked as PlayerBoat does.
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


func _run(b: Boat, seconds: float, each: Callable = Callable()) -> void:
	for i in roundi(seconds / DT):
		if each.is_valid():
			each.call()
		b.step()


## Sheets set so each sail meets the apparent wind at about 15 degrees.
func _trim(p: BoatPhysics) -> void:
	var a: float = absf(rad_to_deg(p.awa))
	p.jib_sheet = clampf((a - 14.0 - _cfg.jib_sheet_min_deg) / _cfg.jib_sheet_range_deg, 0.0, 1.0)
	p.main_sheet = clampf(
		(a - 15.0 - _cfg.main_sheet_min_deg) / _cfg.main_sheet_range_deg, 0.0, 1.0
	)


func _hold(b: Boat, heading: float) -> void:
	var p: BoatPhysics = b.physics
	var err: float = angle_difference(heading, p.heading)
	var stick: float = (-1.3 * err - 1.6 * p.yaw_rate) / deg_to_rad(_cfg.rudder_max_deg)
	b.controls.cmd_steer(clampf(stick, -1.0, 1.0), false)


## Puts the rudder at deg (+ starboard) and locks it there once it has got there.
func _lock_at(b: Boat, deg: float) -> void:
	b.controls.cmd_steer(deg / _cfg.rudder_max_deg, false)
	var t: float = 0.0
	while absf(rad_to_deg(b.physics.rudder) - deg) > 0.05 and t < 5.0:
		b.step()
		t += DT
	b.controls.cmd_helm_lock()


## The drift test's set-up: close-hauled on starboard, tack with L2 held, ease the main and lock
## the helm LOCK_DEG to windward (to port: the wind is then from port).
func _heave_to() -> Boat:
	var b: Boat = _boat(TWS_KN, CLOSE_TWA_DEG, 6.0)
	var p: BoatPhysics = b.physics
	var hdg: float = p.heading
	_run(
		b,
		30.0,
		func() -> void:
			_hold(b, hdg)
			_trim(p)
	)
	b.controls.cmd_jib_hold_backed(true)
	var t: float = 0.0
	while p.twa > 0.0 and t < 20.0:
		b.controls.cmd_steer(1.0, false)
		b.step()
		t += DT
	assert_lt(t, 20.0, "tacked")
	p.main_sheet = MAIN_HOVE
	_lock_at(b, -LOCK_DEG)
	return b


func _hud_for(b: Boat) -> Hud:
	var hud := HUD_SCENE.instantiate() as Hud
	hud.boat = b
	hud.screen_override = Vector2(1280.0, 800.0)
	add_child_autofree(hud)
	return hud


func _main_state_text(hud: Hud) -> String:
	hud.main_box.refresh()
	var rows: Array = hud.main_box.rows
	return String(rows[rows.size() - 1][0])


func test_lock_holds_the_rudder_and_a_grab_unlocks() -> void:
	var b: Boat = _boat(12.0, 60.0, 4.0)
	var c: BoatControls = b.controls
	_lock_at(b, -18.0)
	assert_true(c.helm_lock.locked)
	assert_almost_eq(rad_to_deg(c.helm_lock.angle), -18.0, 0.1)
	assert_has(_msgs, "Helm locked at 18° to port")
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var worst: float = 0.0
	for i in roundi(60.0 / DT):
		c.cmd_steer(rng.randf_range(-0.5, 0.5), false)
		b.step()
		worst = maxf(worst, absf(rad_to_deg(b.physics.rudder) + 18.0))
	assert_true(c.helm_lock.locked, "small stick moves never unlock")
	assert_lt(worst, 0.1, "rudder stays at 18 deg port")
	c.cmd_steer(0.7, false)
	_run(b, 0.25)
	assert_true(c.helm_lock.locked, "not before 0.3 s")
	_run(b, 0.1)
	assert_false(c.helm_lock.locked, "a push past 0.6 for 0.3 s unlocks")
	assert_has(_msgs, "Helm unlocked")
	_run(b, 2.0)
	assert_gt(b.physics.rudder, 0.0, "the stick steers again")


func test_lock_button_toggles_and_names_the_side() -> void:
	var b: Boat = _boat(12.0, 60.0, 4.0)
	_lock_at(b, 12.0)
	assert_has(_msgs, "Helm locked at 12° to starboard")
	InputRouter.command.emit(&"helm_lock")
	assert_false(b.controls.helm_lock.locked, "D-pad right again unlocks")
	_lock_at(b, 0.0)
	assert_has(_msgs, "Helm locked amidships")
	b.controls.input_enabled = false  # an automated sequence takes the boat
	b.step()
	assert_false(b.controls.helm_lock.locked)


func test_heave_to_drift_hud_and_resume() -> void:
	var b: Boat = _heave_to()
	var p: BoatPhysics = b.physics
	var c: BoatControls = b.controls
	_run(b, 90.0)
	var n: int = 0
	var twa: float = 0.0
	var lo: float = INF
	var hi: float = -INF
	var hdg0: float = p.heading
	var hdg_dev: float = 0.0
	var hove: bool = true
	for i in roundi(120.0 / DT):
		b.step()
		n += 1
		twa += absf(rad_to_deg(p.twa))
		lo = minf(lo, p.stw)
		hi = maxf(hi, p.stw)
		hdg_dev = maxf(hdg_dev, absf(rad_to_deg(angle_difference(hdg0, p.heading))))
		hove = hove and HelmLock.is_hove_to(c, p)
	var msg: String = "STW %.2f-%.2f kn, mean TWA %.1f deg, heading within %.1f deg"
	gut.p("hove to: " + msg % [lo / KN, hi / KN, twa / n, hdg_dev])
	assert_between(lo / KN, 1.0, 2.0, "STW low")
	assert_between(hi / KN, 1.0, 2.0, "STW high")
	assert_between(twa / n, 50.0, 60.0, "mean TWA")
	assert_lt(hdg_dev, 15.0, "heading steady")
	assert_true(hove, "is_hove_to the whole time")
	var hud: Hud = _hud_for(b)
	assert_eq(_main_state_text(hud), "Hove to")
	# Get going again: release L2, ease the jib past 0.5, unlock, bear away with the main let
	# go, then trim.
	c.cmd_jib_hold_backed(false)
	var t: float = 0.0
	while p.jib_side_mode != 0 and t < 5.0:
		c.cmd_jib_sheet(1.0, 1.0)
		b.step()
		t += DT
	c.cmd_jib_sheet(0.0, 0.0)
	assert_eq(p.jib_side_mode, 0, "the jib crossed")
	c.cmd_helm_lock()
	assert_false(c.helm_lock.locked)
	assert_ne(_main_state_text(hud), "Hove to")
	var reach: float = deg_to_rad(80.0)  # TWA 80 on port (wind from north)
	t = 0.0
	while p.stw < 3.0 * KN and t < 60.0:
		_hold(b, reach)
		_trim(p)
		if absf(p.twa) < deg_to_rad(65.0):
			p.main_sheet = 1.0  # main let go until the bow is off: no weather helm
		b.step()
		t += DT
	assert_lt(t, 60.0, "over 3 kn within 60 s (took %.1f s)" % t)


func test_auto_sail_lock_hands_the_helm_over() -> void:
	var b: Boat = _boat(12.0, 60.0, 5.0)
	var ap: Autopilot = b.autopilot
	ap.toggle()
	assert_true(ap.enabled)
	_run(b, 5.0)
	var held: float = b.physics.rudder
	b.controls.cmd_helm_lock()
	assert_true(ap.is_hand(&"helm"), "helm is a hand task")
	assert_false(ap.assist_helm)
	_run(b, 20.0)
	assert_almost_eq(b.physics.rudder, held, 1e-4, "auto-sail no longer steers")
	var hud: Hud = _hud_for(b)
	hud.mode_chip.refresh()
	assert_string_contains(hud.mode_chip.plain_text(), "Helm: hand")
	b.controls.cmd_helm_lock()
	assert_true(ap.is_hand(&"helm"), "unlocking does not give it back")
	ap.toggle()
	ap.toggle()
	assert_false(ap.is_hand(&"helm"), "L3 twice gives it back")
	assert_true(ap.assist_helm)


func test_checker_passes_after_two_minutes_not_before() -> void:
	var b: Boat = _heave_to()
	_run(b, 60.0)  # settle under 2 kn
	assert_true(HelmLock.is_hove_to(b.controls, b.physics))
	var chk := HoveToChecker.new()
	chk.setup(b, {}, &"logbook")
	for i in roundi(110.0 / DT):
		b.step()
		chk.tick(b, DT)
	assert_eq(chk.result, SkillChecker.Result.RUNNING, "not after 1:50")
	assert_false(LearnProgress.is_ticked(&"heave_to"))
	for i in roundi(10.5 / DT):
		b.step()
		chk.tick(b, DT)
	assert_eq(chk.result, SkillChecker.Result.PASSED, "passes after 2:00")
	assert_true(LearnProgress.is_ticked(&"heave_to"), "logbook ticked")


func test_checker_needs_it_by_hand_and_unbroken() -> void:
	var b: Boat = _heave_to()
	_run(b, 60.0)
	var chk := HoveToChecker.new()
	chk.setup(b, {}, &"logbook")
	for i in roundi(100.0 / DT):
		b.step()
		chk.tick(b, DT)
	b.controls.cmd_helm_lock()  # unlocked for 5 s: the 2 minutes start again
	_run(b, 5.0, func() -> void: chk.tick(b, DT))
	_lock_at(b, -LOCK_DEG)
	for i in roundi(60.0 / DT):
		b.step()
		chk.tick(b, DT)
	assert_eq(chk.result, SkillChecker.Result.RUNNING, "a break restarts the 2 minutes")
	assert_false(LearnProgress.is_ticked(&"heave_to"))
	b.autopilot.enabled = true  # auto-sail steering does not count
	b.autopilot.assist_helm = true
	assert_false(HoveToChecker.by_hand(b.autopilot))
	b.autopilot.assist_helm = false
	assert_true(HoveToChecker.by_hand(b.autopilot), "helm handed over counts")


func test_backed_jib_pushes_to_leeward_and_holds_back() -> void:
	for b_deg: float in [5.0, 30.0, 50.0, 70.0]:
		var b: float = deg_to_rad(b_deg)
		var c: Vector2 = SailCoeffs.held_backed_cl_cd(b + deg_to_rad(8.0), 1.4)
		var drive: float = c.x * sin(b) - c.y * cos(b)
		var side: float = c.x * cos(b) + c.y * sin(b)
		assert_gt(side, 0.0, "to leeward at AWA %d" % b_deg)
		assert_lt(drive, 0.0, "no drive at AWA %d" % b_deg)


func test_a_stick_held_through_the_lock_is_no_grab() -> void:
	var b: Boat = _boat(12.0, 60.0, 4.0)
	_lock_at(b, 28.0)  # stick 0.8, still held
	_run(b, 2.0)
	assert_true(b.controls.helm_lock.locked, "held over from before the lock")
	b.controls.cmd_steer(0.0, false)
	_run(b, 0.5)
	b.controls.cmd_steer(-0.8, false)
	_run(b, 0.35)
	assert_false(b.controls.helm_lock.locked, "a fresh push unlocks")
