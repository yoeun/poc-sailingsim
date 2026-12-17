extends GutTest
## Issue #55: the dock zone at Palm Cay, automatic docking, cancel, cast off and the trade screen.

const KN: float = 0.514444
const DT: float = 1.0 / 60.0
const WORLD_SCENE: String = "res://world/world.tscn"
const DOCK_ID: StringName = &"palm_cay_dock"

var _mode: StringName
var _clock: Dictionary
var _world: Node
var _seq: DockingSequence
var _boat: PlayerBoat
var _p: BoatPhysics
var _dock: DockData
var _zone: DockZone
var _messages: Array[String] = []
var _max_jump: float = 0.0
var _max_yaw: float = 0.0
var _prev: Vector2
var _fresh: Dictionary  # the World as built: each test starts from it


## One World for the file (#130); before_each restores it as built. The Learn-mode test builds its
## own World and runs last.
func before_all() -> void:
	_mode = Game.mode
	_clock = Clock.to_dict()
	Game.mode = &"cruise"
	InputRouter.reset()
	_build_world()
	_fresh = SimSnapshot.capture(_world)


func after_all() -> void:
	if Events.message.is_connected(_on_message):
		Events.message.disconnect(_on_message)
	if is_instance_valid(_world):
		_world.free()
	InputRouter.reset()
	Game.mode = _mode
	Clock.from_dict(_clock)
	Clock.paused = false


func before_each() -> void:
	Game.mode = &"cruise"
	InputRouter.reset()
	Clock.paused = false
	Clock.set_start(1, 10.0)
	SimSnapshot.restore(_world, _fresh)
	var ts: TradeScreen = _world.get("trade_screen")
	if ts.is_open():
		ts.close()
	for c: Control in ts._tab_buttons + ts._pages:  # as a fresh World names its tabs
		c.free()
	ts._tab_buttons.clear()
	ts._pages.clear()
	InputRouter.reset()
	Wind.main.set_now(deg_to_rad(75.0), 12.0 * KN, 0.0)
	_messages.clear()
	_max_jump = 0.0
	_max_yaw = 0.0
	_prev = _p.pos


func after_each() -> void:
	InputRouter.reset()


func _build_world() -> void:
	Clock.paused = false
	Clock.set_start(1, 10.0)
	_world = (load(WORLD_SCENE) as PackedScene).instantiate()
	_world.set("region_path", RegionIndex.default_path())
	add_child(_world)
	_world.set_physics_process(false)
	_seq = _world.get("docking")
	_boat = _world.call("boat")
	_p = _boat.physics
	_dock = _seq.dock_by_id(DOCK_ID)
	for z: Node in _seq.zones:
		if z is DockZone and (z as DockZone).dock == _dock:
			_zone = z
	Wind.main.set_now(deg_to_rad(75.0), 12.0 * KN, 0.0)
	_messages.clear()
	Events.message.connect(_on_message)


func _on_message(text: String, _kind: StringName) -> void:
	_messages.append(text)


func _step(n: int = 1) -> void:
	for i: int in n:
		_world.call("sim_step", DT)
		_max_jump = maxf(_max_jump, _p.pos.distance_to(_prev))
		if _seq.is_busy():
			_max_yaw = maxf(_max_yaw, absf(rad_to_deg(_p.yaw_rate)))
		_prev = _p.pos


## Boat at pos heading psi at speed kn, sails down and engine off (hand sailing, coasting).
func _place(pos: Vector2, psi: float, kn: float) -> void:
	_p.sleeping = false
	_p.pos = pos
	_p.heading = wrapf(psi, 0.0, TAU)
	_p.u = kn * KN
	_p.v = 0.0
	_p.yaw_rate = 0.0
	_p.sog = kn * KN
	_boat.controls.cmd_lower_main(50.0)
	_boat.controls.cmd_furl_all()
	_p.jib_furl = 0.0
	_boat.snap_visual()
	_prev = pos
	_max_jump = 0.0
	_max_yaw = 0.0


## A spot just outside the zone, in open water, whose docking curve is the shortest.
func _entry() -> Array:
	var c: Vector2 = _zone.center
	var best: Array = []
	var best_len: float = INF
	for k: int in 36:
		var a: float = TAU * k / 36.0
		var pos: Vector2 = c + DockPath.heading_vec(a) * (_zone.radius() + 0.6)
		var psi: float = DockPath.bearing(pos, c)
		if QualityScript.min_depth(pos, pos + DockPath.heading_vec(psi) * 20.0) < 4.0:
			continue
		var b: Transform3D = _dock.berths[0]
		if absf(angle_difference(psi, DockPath.berth_heading(b))) > deg_to_rad(70.0):
			continue  # coming in from the berth's own side, no U-turn
		var curve: Curve2D = DockPath.approach(pos, psi, _dock, b)
		if DockPath.clearance(DockPath.sample(curve)) < 1.0:
			continue
		if curve.get_baked_length() < best_len:
			best_len = curve.get_baked_length()
			best = [pos, psi]
	return best


func _run_until(cond: Callable, max_s: float) -> float:
	var t: float = 0.0
	while t < max_s:
		_step()
		t += DT
		if bool(cond.call()):
			return t
	return -1.0


func _berth_err() -> Vector2:
	var b: Transform3D = _dock.berths[_seq.berth_index]
	var d: float = _p.pos.distance_to(Vector2(b.origin.x, b.origin.z))
	var h: float = absf(rad_to_deg(angle_difference(_p.heading, DockPath.berth_heading(b))))
	return Vector2(d, h)


func test_zone_constants() -> void:
	assert_eq(DockZone.RADIUS, 40.0)
	assert_not_null(_zone, "a zone at Palm Cay")
	assert_almost_eq(_zone.radius(), DockZone.RADIUS, 1e-6)


func test_enter_slowly_docks_and_opens_the_trade_screen() -> void:
	var e: Array = _entry()
	assert_false(e.is_empty(), "an open-water entry spot")
	_place(e[0], e[1], 2.0)
	var t_in: float = _run_until(func() -> bool: return _zone.inside, 5.0)
	assert_gt(t_in, 0.0, "entered the zone")
	assert_eq(_seq.banner_kind(), &"prompt_dock", "A: Dock shows")
	assert_eq(InputRouter.context(), InputRouter.Context.DOCK_PROMPT)
	var t: float = _run_until(
		func() -> bool: return _seq.state == DockingSequence.State.DOCKED, 40.0
	)
	gut.p("entered at %.1f s, docked %.1f s later" % [t_in, t])
	assert_gt(t, 0.0, "docked")
	assert_lt(t, 30.0, "within 30 s of entering (%.1f s)" % t)
	var ts: TradeScreen = _world.get("trade_screen")
	assert_true(ts.is_open(), "the trade screen opens")
	assert_eq(InputRouter.context(), InputRouter.Context.MENUS)
	var err: Vector2 = _berth_err()
	assert_lt(err.x, 0.05, "on the berth marker (%.3f m)" % err.x)
	assert_lt(err.y, 1.0, "heading as the marker (%.2f deg)" % err.y)
	assert_lt(_max_jump, 0.2, "no position jump over 0.2 m (%.3f)" % _max_jump)
	assert_lt(_max_yaw, 20.0, "yaw rate under 20 deg/s (%.1f)" % _max_yaw)
	assert_true(_boat.props.shown, "fenders and lines")
	assert_gt(_boat.props.part_count(), 3)
	assert_true(_p.sleeping)
	assert_almost_eq(_p.main_hoist, 0.0, 1e-6)
	assert_almost_eq(_p.jib_furl, 0.0, 1e-6)
	# Docked: the boat stays put and only bobs a little; game time runs with the screen open.
	var g0: float = Clock.game_time
	_step(120)
	assert_eq(_boat.motor.state, Motor.State.OFF, "engine off")
	assert_lt(_berth_err().x, 1e-4)
	assert_lt(absf(_p.vis_height - Waves.tide_m), 0.1 + 1e-6)
	assert_gt(Clock.game_time, g0, "clocks not paused")
	assert_true(_world.call("can_skip"), "skip time while docked")
	ts.stay()
	assert_eq(_seq.banner_kind(), &"docked")
	_step()
	assert_eq(InputRouter.context(), InputRouter.Context.DOCK_PROMPT, "A: trade, hold A: cast off")
	InputRouter.command.emit(&"dock")
	assert_true(ts.is_open(), "A opens the trade screen again")


func test_passing_through_at_4_kn_does_nothing() -> void:
	var c: Vector2 = _zone.center
	var e: Array = _entry()
	var psi: float = float(e[1])
	_place(c - DockPath.heading_vec(psi) * 60.0, psi, 4.0)
	var prompted: bool = false
	for i: int in 60 * 30:
		_p.u = 4.0 * KN
		_step()
		prompted = prompted or _seq.prompt_owner != null
	assert_false(prompted, "no prompt")
	assert_eq(_seq.state, DockingSequence.State.NONE, "no docking")


func test_a_in_the_zone_starts_at_once() -> void:
	var e: Array = _entry()
	_place(e[0], e[1], 2.0)
	_run_until(func() -> bool: return _seq.prompt_owner == _zone, 5.0)
	assert_eq(_seq.prompt_owner, _zone)
	InputRouter.command.emit(&"dock")
	assert_eq(_seq.state, DockingSequence.State.APPROACHING, "at once")
	assert_eq(InputRouter.context(), InputRouter.Context.AUTOMATED)
	assert_true(_boat.autopilot.paused_by_sequence)
	assert_eq(_seq.banner_kind(), &"docking")


func test_cancel_gives_the_boat_back() -> void:
	var e: Array = _entry()
	_place(e[0], e[1], 2.0)
	_run_until(func() -> bool: return _seq.prompt_owner == _zone, 5.0)
	InputRouter.command.emit(&"dock")
	_step(60 * 4)
	assert_eq(_seq.state, DockingSequence.State.APPROACHING)
	InputRouter.command.emit(&"cancel_sequence")
	var t: float = _run_until(func() -> bool: return _seq.state == DockingSequence.State.NONE, 3.0)
	assert_gt(t, 0.0)
	assert_lt(t, 2.0 + 2.0 * DT, "control back within 2 s (%.2f s)" % t)
	assert_false(InputRouter.is_context_active(InputRouter.Context.AUTOMATED), "AUTOMATED released")
	assert_false(_p.sleeping)
	assert_false(_boat.autopilot.paused_by_sequence)
	assert_true(_messages.has(tr("MSG_DOCKING_CANCELLED")))
	_step(60 * 5)
	assert_lt(_p.sog, 0.3, "stopped or nearly 5 s later (%.2f m/s)" % _p.sog)
	assert_lt(_max_jump, 0.2)
	assert_lt(_max_yaw, 20.0)
	# Still inside and slow: not offered again.
	assert_true(_zone.inside)
	_step(60 * 3)
	assert_null(_seq.prompt_owner, "no prompt again without leaving")
	assert_eq(_seq.state, DockingSequence.State.NONE)
	# Leave and come back: offered again.
	_place(e[0] + (e[0] - _zone.center).normalized() * 30.0, e[1], 0.0)
	_step(2)
	assert_false(_zone.inside)
	_place(e[0], e[1], 2.0)
	_run_until(func() -> bool: return _seq.prompt_owner == _zone, 5.0)
	assert_eq(_seq.prompt_owner, _zone, "offered again after leaving")


func test_cast_off_hands_the_boat_back_60_m_off() -> void:
	var ap: Autopilot = _boat.autopilot
	ap.toggle()  # auto-sail on before docking
	assert_true(ap.enabled)
	ap.set_destination(DockPath.approach_point(_dock), &"dock", DOCK_ID)
	_seq.dock_now(_dock, 0)
	assert_eq(_seq.state, DockingSequence.State.DOCKED)
	var ts: TradeScreen = _world.get("trade_screen")
	assert_true(ts.is_open())
	_prev = _p.pos
	ts.cast_off()  # B on the trade screen
	assert_eq(_seq.state, DockingSequence.State.CASTING_OFF)
	assert_false(_boat.props.shown, "fenders and lines away")
	assert_eq(_seq.banner_kind(), &"casting_off")
	var t: float = _run_until(
		func() -> bool: return _seq.state == DockingSequence.State.NONE, 120.0
	)
	assert_gt(t, 0.0, "cast off done")
	var off: float = _p.pos.distance_to(_dock.position)
	assert_almost_eq(off, 60.0, 5.0, "60 m off the T-head (%.1f)" % off)
	var dh: float = absf(rad_to_deg(angle_difference(_p.heading, deg_to_rad(_dock.heading_deg))))
	assert_lt(dh, 15.0, "bow to open water (%.1f deg)" % dh)
	assert_almost_eq(_boat.motor.cfg.steps[_boat.motor.step_index], 0.0, 1e-6, "throttle 0")
	assert_eq(ap.destination_kind, &"", "destination cleared")
	assert_true(ap.enabled, "auto-sail still on")
	assert_false(_p.sleeping)
	assert_false(InputRouter.is_context_active(InputRouter.Context.AUTOMATED))
	assert_lt(_max_jump, 0.2)
	assert_lt(_max_yaw, 20.0)
	# Still inside the zone, stopped: no new prompt until the boat has left.
	_p.u = 0.0
	_step(60 * 3)
	assert_null(_seq.prompt_owner)


func test_auto_sail_bound_for_the_dock_starts_on_entering() -> void:
	var ap: Autopilot = _boat.autopilot
	var e: Array = _entry()
	_place(e[0], e[1], 5.0)
	ap.toggle()
	ap.set_destination(DockPath.approach_point(_dock), &"dock", DOCK_ID)
	var t: float = _run_until(func() -> bool: return _seq.is_busy(), 5.0)
	assert_gt(t, 0.0)
	assert_eq(_seq.state, DockingSequence.State.APPROACHING, "no 2 s prompt at 5 kn")
	assert_eq(_seq.dock_id, DOCK_ID)


func test_free_berths_keep_two_free() -> void:
	assert_eq(_seq.free_berths(_dock), [0, 1] as Array[int])
	assert_false(_seq.reserve_berth(_dock, 1), "a T-dock's two berths stay free")
	var visitor: DockData = _seq.dock_by_id(&"port_calder_visitor")
	assert_true(_seq.reserve_berth(visitor, 0))
	assert_eq(_seq.free_berths(visitor).size(), visitor.berths.size() - 1)
	_seq.release_berth(visitor, 0)
	assert_eq(_seq.free_berths(visitor).size(), visitor.berths.size())


func test_trade_screen_shell() -> void:
	_seq.dock_now(_dock, 0)
	var ts: TradeScreen = _world.get("trade_screen")
	assert_true(ts.is_open())
	await wait_process_frames(2)
	var want: Array[String] = []
	for t: Dictionary in TradeScreen.tabs():
		if t["id"] == &"boatyard" and not Boatyard.is_yard(_dock):
			continue  # #9: the Boatyard tab only at a marina's slips and quay
		want.append(tr(String(t["title_key"])))
	assert_eq(ts.tab_titles(), want, "#56's tabs at a market dock")
	var r: Rect2 = ts.panel_rect()
	assert_almost_eq(r.size.x, 760.0, 1.0)
	assert_almost_eq(r.size.y, 560.0, 1.0)
	var vs: Vector2 = ts.get_viewport().get_visible_rect().size
	var cols: float = HudStyle.EDGE + HudStyle.COL_W
	if is_equal_approx(vs.x, HudStyle.REF_SIZE.x):
		assert_gt(r.position.x, cols, "clears the left column")
		assert_lt(r.end.x, vs.x - cols, "clears the right column")
	var n: int = TradeScreen.tabs().size()
	TradeScreen.register_tab(&"extra", "TRADE_TAB_DOCK", 99, null)
	assert_eq(TradeScreen.tabs().size(), n + 1)
	TradeScreen.unregister_tab(&"extra")
	assert_eq(TradeScreen.tabs().size(), n)
	ts.stay()
	assert_false(ts.is_open())
	assert_eq(_seq.state, DockingSequence.State.DOCKED, "Y stays docked")


## Last: it replaces the shared World with a Learn one.
func test_learn_mode_has_no_dock_zones() -> void:
	_world.free()
	Game.mode = &"learn"
	if Events.message.is_connected(_on_message):
		Events.message.disconnect(_on_message)
	_build_world()
	assert_eq(_seq.zones.size(), 0, "no zones")
	assert_null(_seq.pickup, "no mooring pickup")
	assert_null(_world.find_child("DockZone_*", true, false))
