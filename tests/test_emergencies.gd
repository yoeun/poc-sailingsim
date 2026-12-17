extends GutTest
## Issue #86: emergencies and breakdowns in a Cruise World (open water): taking on water behind a
## seacock, steering failure and the emergency tiller, the fouled propeller, engine failure, the
## parted shroud and dismasting (with the tow offer), the engine and electrical fires and their
## extinguishers, the dragging anchor, Cruise random breakdowns (Off / Rare, seeded), auto-sail
## switched off by the alarm, dock repairs, the logbook rule and saving mid-leak.

const DT: float = 1.0 / 60.0
const KN: float = 0.514444
const WORLD_SCENE: String = "res://world/world.tscn"
const TEST_PROGRESS := "user://test_learn/emergencies_learn.json"
const TEST_SETTINGS := "user://test_settings/emergencies_settings.cfg"

var _mode: StringName
var _clock: Dictionary
var _seed: String
var _progress_saved: String
var _settings_saved: String
var _world: Node
var _boat: PlayerBoat
var _sys: BoatSystems
var _em: Emergencies
var _msgs: Array[Array] = []
var _events: Array[Array] = []  # [kind, phase, reason]
var _charges: Array[Array] = []
var _offers: Array[StringName] = []


func before_all() -> void:
	_mode = Game.mode
	_clock = Clock.to_dict()
	_seed = Game.seed_text
	_progress_saved = LearnProgress.path
	DirAccess.make_dir_recursive_absolute(TEST_PROGRESS.get_base_dir())
	LearnProgress.path = TEST_PROGRESS
	_settings_saved = Settings.path
	DirAccess.make_dir_recursive_absolute(TEST_SETTINGS.get_base_dir())
	Settings.path = TEST_SETTINGS
	Settings.load_file()
	InputRouter.set_process(false)  # stepped by hand
	Game.mode = &"cruise"
	Game.pending_lesson = &""
	InputRouter.reset()
	Clock.paused = false
	Clock.set_start(1, 10.0)
	_world = (load(WORLD_SCENE) as PackedScene).instantiate()
	_world.set("region_path", "")
	add_child(_world)
	_world.set_physics_process(false)
	_boat = _world.call("boat")
	_sys = _world.get("boat_systems") as BoatSystems
	_em = _world.get("emergencies") as Emergencies
	(_world.get("tow") as Tow).offered.connect(_on_offered)


func after_all() -> void:
	if is_instance_valid(_world):
		_world.free()
	Seabed.depth_override = Callable()
	Seabed.bottom_override = Callable()
	InputRouter.reset()
	InputRouter.set_process(true)
	Game.mode = _mode
	Game.set_seed(_seed)
	Clock.from_dict(_clock)
	Clock.paused = false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PROGRESS))
	LearnProgress.path = _progress_saved
	LearnProgress.load_file()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SETTINGS))
	Settings.path = _settings_saved
	Settings.load_file()


func before_each() -> void:
	Game.mode = &"cruise"
	Clock.paused = false
	Seabed.depth_override = func(_p: Vector2) -> float: return 50.0
	Seabed.bottom_override = Callable()
	Wind.main = Wind.new(7, deg_to_rad(75.0), 11.0 * KN, 0.0)
	Settings.set_value("gameplay", "breakdowns", "off")
	_em.repair_all()
	_em.from_dict({})
	_em.leak_seacock = &""
	_em.shroud_side = 0
	_boat.motor.prop_fouled = false
	_boat.motor.failed = false
	var ap: Autopilot = _boat.autopilot
	if ap.enabled:
		ap._set_enabled(false)
	_sys.reset_defaults()
	_sys.hull.water_l = 0.0
	var p: BoatPhysics = _boat.physics
	p.hull_damage = 0.0
	p.rudder_jammed = false
	p.dismasted = false
	p.pos = Vector2.ZERO
	p.heading = 0.0
	p.u = 0.0
	p.v = 0.0
	p.yaw_rate = 0.0
	p.heel = 0.0
	p.heel_rate = 0.0
	p.rudder = 0.0
	p.rudder_target = 0.0
	_boat.motor.from_dict({"state": Motor.State.OFF, "step_index": 2, "throttle": 0.0})
	_boat.motor.fuel_l = _boat.motor.cfg.tank_l
	_boat.anchor.from_dict({"state": Anchor.State.UP})
	_boat.anchor.holding_scale = 1.0
	var c: Dictionary = _boat.controls.to_dict()
	c["main_state"] = int(BoatControls.MainState.UP)
	c["main_hoist"] = 1.0
	c["reef"] = 0
	c["reef_to"] = 0
	c["jib_furl"] = 1.0
	c["furl_target"] = 1.0
	_boat.controls.from_dict(c)
	p.reef = 0
	p.main_hoist = 1.0
	p.jib_furl = 1.0
	_boat.controls.input_enabled = true
	_boat.controls.cmd_steer(0.0, false)
	(_world.get("tow") as Tow).dismasted = false
	_msgs.clear()
	_events.clear()
	_charges.clear()
	_offers.clear()
	Events.message.connect(_on_msg)
	Events.emergency.connect(_on_emergency)
	Events.charge.connect(_on_charge)


func after_each() -> void:
	Events.message.disconnect(_on_msg)
	Events.emergency.disconnect(_on_emergency)
	Events.charge.disconnect(_on_charge)
	var tw: Tow = _world.get("tow") as Tow
	if tw.prompt != null and tw.prompt.is_open():
		tw.prompt.close()


func _on_msg(text: String, kind: StringName) -> void:
	_msgs.append([text, kind])


func _on_emergency(kind: StringName, phase: StringName, reason: StringName) -> void:
	_events.append([kind, phase, reason])


func _on_charge(amount: float, reason: StringName) -> void:
	_charges.append([amount, reason])


func _on_offered(reason: StringName) -> void:
	_offers.append(reason)


func _has_msg(key: String, kind: StringName = &"") -> bool:
	for m: Array in _msgs:
		if m[0] == tr(key) and (kind == &"" or m[1] == kind):
			return true
	return false


func _had(kind: StringName, phase: StringName, reason: StringName = &"") -> bool:
	for e: Array in _events:
		if e[0] == kind and e[1] == phase and (reason == &"" or e[2] == reason):
			return true
	return false


func _step(s: float, dt: float = DT) -> void:
	for i: int in roundi(s / dt):
		_world.call("sim_step", dt)


## Steps until cond() is true (or max_s); returns the sim seconds taken.
func _step_until(cond: Callable, max_s: float, dt: float = DT) -> float:
	var t: float = 0.0
	while t < max_s and not bool(cond.call()):
		_world.call("sim_step", dt)
		t += dt
	return t


func _run_engine(step_index: int = 2) -> void:
	(
		_boat
		. motor
		. from_dict(
			{
				"state": Motor.State.RUNNING,
				"step_index": step_index,
				"throttle": _boat.motor.cfg.steps[step_index],
			}
		)
	)


func _hold_still() -> void:
	var p: BoatPhysics = _boat.physics
	p.pos = Vector2.ZERO
	p.u = 0.0
	p.v = 0.0
	p.yaw_rate = 0.0


# --- taking on water ---


func test_taking_on_water_at_the_galley_sink() -> void:
	_sys.set_electric_pump(false)
	_em.start(&"taking_on_water", {"seacock": &"galley_sink"})
	assert_true(_em.is_active(&"taking_on_water"))
	_step(10.0, 0.05)
	assert_almost_eq(_sys.hull.water_l, 30.0, 0.5, "3 L/s with the pumps off")
	assert_false(_had(&"taking_on_water", &"started"), "no alarm under 50 L")
	_step(10.0, 0.05)
	assert_true(_has_msg("MSG_EMERG_WATER", &"alarm"), "the bilge alarm at 50 L")
	assert_true(_has_msg("MSG_LEAK_AT_GALLEY"), "the location hint")
	assert_true(_had(&"taking_on_water", &"started"))
	_sys.set_seacock(&"head_intake", false)
	var w: float = _sys.hull.water_l
	_step(5.0, 0.05)
	assert_almost_eq(_sys.hull.water_l - w, 15.0, 0.5, "the wrong seacock changes nothing")
	_sys.set_seacock(&"galley_sink", false)
	w = _sys.hull.water_l
	_step(5.0, 0.05)
	assert_almost_eq(_sys.hull.water_l, w, 0.01, "the right seacock stops the leak")
	assert_true(_had(&"taking_on_water", &"resolved"), "closed and under 200 L: resolved")
	assert_false(_em.is_active(&"taking_on_water"))
	assert_true(_em.broken.has(&"taking_on_water"), "Cruise: the hose stays broken")


func test_water_with_the_pump_resolves_when_closed_at_60_s() -> void:
	_em.start(&"taking_on_water", {"seacock": &"galley_sink"})
	_step(60.0, 0.05)
	assert_gt(_sys.hull.water_l, 50.0, "rising 1 L/s net against the electric pump")
	_sys.set_seacock(&"galley_sink", false)
	var t: float = _step_until(func() -> bool: return _had(&"taking_on_water", &"resolved"), 60.0)
	assert_lt(t, 60.0, "resolved")
	assert_lt(_sys.hull.water_l, 200.0)


func test_water_left_alone_sinks() -> void:
	_sys.set_electric_pump(false)
	_em.start(&"taking_on_water", {"seacock": &"head_outlet"})
	_step(1.0, 0.05)
	_sys.hull.water_l = 1950.0
	_step(20.0, 0.05)
	assert_true(_sys.hull.is_full())
	assert_true(_had(&"taking_on_water", &"failed", &"sinking"), "failed: sinking")
	assert_has(_offers, &"bilge_full", "Cruise: the tow is offered")


# --- steering ---


func test_steering_failure_then_the_emergency_tiller() -> void:
	_em.start(&"steering_failure", {"angle_deg": 12.0})
	assert_true(_has_msg("MSG_EMERG_STEERING", &"alarm"))
	_boat.controls.cmd_steer(-1.0, false)
	_step(2.0)
	assert_almost_eq(rad_to_deg(_boat.physics.rudder), 12.0, 0.01, "the rudder stays at 12°")
	var full: float = -deg_to_rad(_boat.physics.cfg.rudder_max_deg)
	assert_almost_eq(_boat.physics.rudder_target, full, 0.01, "full stick")
	_sys.rig_emergency_tiller()
	_step(29.0)
	assert_false(_had(&"steering_failure", &"resolved"))
	_step(1.5)
	assert_true(_had(&"steering_failure", &"resolved"), "tiller rigged: resolved")
	assert_false(_boat.physics.rudder_jammed, "the jam is cleared")
	assert_lt(rad_to_deg(_boat.physics.rudder), 0.0, "the tiller steers")


# --- fouled propeller ---


func _foul() -> void:
	_em.start(&"fouled_prop")
	assert_true(_em.is_active(&"fouled_prop"), "armed")
	_run_engine(2)
	_step(0.5)
	assert_false(_boat.motor.prop_fouled, "not in neutral")
	_boat.motor.cmd_set_step(0)
	_step(1.2)
	assert_true(_boat.motor.prop_fouled, "full astern 1 s wraps the line")


func test_fouled_prop_stopped_in_time_and_sailed_clear() -> void:
	_foul()
	assert_true(_has_msg("MSG_EMERG_FOULED", &"alarm"))
	assert_true(_had(&"fouled_prop", &"started"))
	var f: Vector4 = _boat.motor._thrust_force(_boat.physics, Vector2.ZERO)
	assert_eq(f, Vector4.ZERO, "no thrust")
	assert_eq(_boat.motor.state, Motor.State.RUNNING, "it labours on in gear")
	_boat.motor.cmd_set_step(2)
	_boat.motor.cmd_toggle()
	_step(3.0)
	assert_eq(_boat.motor.state, Motor.State.OFF)
	assert_false(_had(&"fouled_prop", &"resolved"), "not yet 200 m away")
	_boat.physics.pos = Vector2(0.0, -205.0)
	_step(0.1)
	assert_true(_had(&"fouled_prop", &"resolved"), "sailed 200 m from the stall point")
	_boat.motor.cmd_toggle()
	_step(2.5)
	assert_eq(_boat.motor.state, Motor.State.RUNNING, "a fouled engine still starts")
	_boat.motor.cmd_set_step(3)
	_step(1.3)
	assert_eq(_boat.motor.state, Motor.State.OFF, "any gear stalls it in 1 s")
	assert_true(_has_msg("MSG_ENGINE_STALLED"))


func test_fouled_prop_left_running_damages_the_engine() -> void:
	_foul()
	_step(10.5)
	assert_true(_had(&"fouled_prop", &"failed", &"engine_damaged"), "failed: engine damaged")
	assert_true(_boat.motor.failed)
	assert_true(_had(&"engine_failure", &"started"), "an engine failure follows")
	assert_eq(_boat.motor.state, Motor.State.OFF)
	_boat.motor.cmd_set_step(2)
	_boat.motor.cmd_toggle()
	_step(2.5)
	assert_eq(_boat.motor.state, Motor.State.OFF, "restart fails")
	assert_true(_has_msg("MSG_ENGINE_WONT_START", &"warning"))


# --- engine failure ---


func test_engine_failure_restart_fails_and_anchoring_resolves() -> void:
	_run_engine(4)
	_step(0.5)
	_em.start(&"engine_failure")
	assert_eq(_boat.motor.state, Motor.State.OFF, "stopped")
	assert_true(_has_msg("MSG_EMERG_ENGINE", &"alarm"))
	_boat.motor.cmd_set_step(2)
	for i: int in 2:
		_boat.motor.cmd_toggle()
		assert_eq(_boat.motor.state, Motor.State.STARTING, "it cranks")
		_step(2.2)
		assert_eq(_boat.motor.state, Motor.State.OFF, "and gives up")
	assert_false(_had(&"engine_failure", &"resolved"))
	Seabed.depth_override = func(_p: Vector2) -> float: return 5.0
	_hold_still()
	_boat.anchor.from_dict(
		{"state": Anchor.State.SET, "anchor_x": 0.0, "anchor_z": -20.0, "rode_out": 25.0}
	)
	_step(1.0)
	assert_true(_had(&"engine_failure", &"resolved"), "anchored under sail: resolved")


# --- rigging failure ---


## The shroud parts on starboard tack (wind from starboard); Emergencies reads twa and heel.
func _part_shroud() -> void:
	_boat.physics.twa = deg_to_rad(45.0)
	_em.start(&"rigging_failure")
	assert_eq(_em.shroud_side, 1, "the starboard (windward) shroud")
	assert_true(_has_msg("MSG_EMERG_SHROUD", &"alarm"))


func _tick_em(s: float, twa_deg: float, heel_deg: float) -> void:
	for i: int in roundi(s / 0.1):
		_boat.physics.twa = deg_to_rad(twa_deg)
		_boat.physics.heel = deg_to_rad(heel_deg)
		_em.tick(0.1)


func test_shroud_tack_in_time_and_reef_resolves() -> void:
	_part_shroud()
	_tick_em(10.0, 45.0, -18.0)
	_tick_em(10.0, -45.0, 18.0)  # tacked: the broken side to leeward
	assert_false(_had(&"rigging_failure", &"resolved"), "not reefed yet")
	_boat.controls.reef = 1
	_tick_em(0.2, -45.0, 18.0)
	assert_true(_had(&"rigging_failure", &"resolved"), "tacked in time and reefed")
	assert_false(_boat.physics.dismasted)
	_tick_em(9.0, 45.0, -18.0)
	assert_false(_boat.physics.dismasted, "back on the bad tack: 9 s")
	_tick_em(1.5, 45.0, -18.0)
	assert_true(_boat.physics.dismasted, "broken side to windward heeled 10 s: dismasted")


func test_shroud_held_on_dismasts() -> void:
	_part_shroud()
	_tick_em(29.0, 45.0, -18.0)
	assert_false(_boat.physics.dismasted)
	_tick_em(1.5, 45.0, -18.0)
	assert_true(_boat.physics.dismasted, "held on heeled over 15° for 30 s")
	assert_true(_had(&"rigging_failure", &"failed", &"dismasted"))
	assert_true(_has_msg("MSG_EMERG_DISMASTED", &"alarm"))
	_step(3.0)
	var p: BoatPhysics = _boat.physics
	assert_eq(p.main_force, Vector2.ZERO, "no main")
	assert_eq(p.jib_force, Vector2.ZERO, "no jib")
	assert_eq(p.jib_furl, 0.0)
	assert_eq(_boat.controls.main_state, BoatControls.MainState.DOWN)
	_boat.controls.cmd_hoist_or_drop()
	_step(1.0)
	assert_eq(_boat.controls.main_state, BoatControls.MainState.DOWN, "sail controls do nothing")
	assert_true((_world.get("tow") as Tow).dismasted)
	assert_has(_offers, &"dismasted", "Cruise: the tow is offered")
	_boat.rig_visuals.update_look(1.0)
	_boat.rig_visuals.update_look(1.0)
	assert_eq(_boat.rig_visuals.look, RigVisuals.Look.DOWN, "the mast fell")
	assert_false(_boat.rig_visuals.mast.visible)


# --- fire ---


func test_engine_fire_with_fuel_on_comes_back_then_b_with_fuel_off() -> void:
	_em.start(&"fire")
	assert_true(_has_msg("MSG_FIRE_ENGINE", &"alarm"))
	assert_not_null(_em.smoke(), "smoke from the companionway")
	assert_true(_em.smoke().emitting)
	assert_true(_sys.use_extinguisher(&"abc"))
	_step(10.2, 0.05)
	assert_false(_em.fire_burning(), "out")
	assert_true(_has_msg("MSG_FIRE_OUT"))
	assert_false(_has_msg("MSG_EXTINGUISHER_DISCHARGED"), "the generic message is left out")
	_step(14.0, 0.05)
	assert_false(_em.fire_burning())
	_step(1.2, 0.05)
	assert_true(_em.fire_burning(), "back 15 s later")
	assert_true(_has_msg("MSG_FIRE_BACK", &"alarm"))
	_sys.set_fuel(false)
	assert_true(_sys.use_extinguisher(&"b"))
	_step(10.2, 0.05)
	assert_false(_em.fire_burning())
	assert_true(_had(&"fire", &"resolved"), "class B with the fuel off: resolved")
	_step(16.0, 0.05)
	assert_false(_em.fire_burning(), "stays out")


func test_electrical_fire_ignores_b_and_burns_out_of_control() -> void:
	_em.start(&"fire", {"variant": &"electrical"})
	assert_true(_has_msg("MSG_FIRE_ELECTRICAL", &"alarm"))
	_sys.set_battery(BoatSystems.Battery.OFF)
	assert_true(_sys.use_extinguisher(&"b"))
	_step(10.2, 0.05)
	assert_true(_em.fire_burning(), "class B does nothing to an electrical fire")
	assert_gt(_em.fire_density(), 0.1, "the smoke thickens")
	_step(50.0, 0.05)
	assert_true(_had(&"fire", &"failed", &"fire_out_of_control"), "burning 60 s: failed")


func test_electrical_fire_abc_with_the_battery_off() -> void:
	_em.start(&"fire", {"variant": &"electrical"})
	_sys.set_battery(BoatSystems.Battery.OFF)
	_sys.use_extinguisher(&"abc")
	_step(10.2, 0.05)
	assert_true(_had(&"fire", &"resolved"))


# --- dragging anchor ---


func test_dragging_anchor_then_reanchored_at_7_to_1() -> void:
	Seabed.depth_override = func(_p: Vector2) -> float: return 5.0
	Seabed.bottom_override = func(_p: Vector2) -> Seabed.Bottom: return Seabed.Bottom.SAND
	# Weather locked so the 20 kn holds: unlocked, the weather plan steers the wind to its own
	# (here a few knots, set by what earlier tests left on the clock and seed), and whether the
	# anchor drags in time depended on the test order.
	var wx: Weather = _world.get("weather") as Weather
	wx.locked = true
	Wind.main = Wind.new(7, 0.0, 20.0 * KN, 0.0)
	var c: Dictionary = _boat.controls.to_dict()
	c["main_state"] = int(BoatControls.MainState.DOWN)
	c["main_hoist"] = 0.0
	c["jib_furl"] = 0.0
	c["furl_target"] = 0.0
	_boat.controls.from_dict(c)
	_em.start(&"dragging_anchor")
	assert_false(_em.is_active(&"dragging_anchor"), "needs the boat anchored")
	var a: Anchor = _boat.anchor
	_boat.physics.u = -0.5
	a.cmd_tap()
	assert_lt(_step_until(func() -> bool: return a.state == Anchor.State.SET, 240.0, 0.05), 240.0)
	_step(30.0, 0.05)
	assert_false(a.dragging, "holds at 5:1 in 20 kn")
	_em.start(&"dragging_anchor")
	assert_true(_em.is_active(&"dragging_anchor"))
	assert_lt(_step_until(func() -> bool: return a.dragging, 180.0, 0.05), 180.0, "it drags")
	assert_true(_has_msg("MSG_ANCHOR_DRAGGING", &"alarm"))
	assert_true(_had(&"dragging_anchor", &"started"))
	a.cmd_hold()
	assert_lt(_step_until(func() -> bool: return a.state == Anchor.State.UP, 240.0, 0.05), 240.0)
	assert_eq(a.holding_scale, 1.0, "raised: the holding is back")
	_boat.physics.u = -0.5
	a.cmd_tap()
	assert_lt(_step_until(func() -> bool: return a.state == Anchor.State.SET, 240.0, 0.05), 240.0)
	assert_false(_had(&"dragging_anchor", &"resolved"), "5:1 is not enough")
	a.cmd_tap()
	a.cmd_tap()
	var t: float = _step_until(
		func() -> bool: return _had(&"dragging_anchor", &"resolved"), 240.0, 0.05
	)
	assert_lt(t, 240.0, "re-anchored at 7:1: resolved")
	assert_gte(a.scope(), 7.0 - 1e-3)
	wx.locked = false


# --- Cruise breakdowns ---


func _prepare_breakdowns(seed_text: String) -> void:
	Game.set_seed(seed_text)
	_em.reseed()
	_em.session_s = 0.0
	_em.active.clear()
	_em.broken.clear()


## Ticks the Emergencies alone at 1 s (the boat sailing in open water) until something starts;
## returns its session time or -1.
func _first_breakdown(max_s: float) -> float:
	var t: float = 0.0
	while t < max_s:
		_em.tick(1.0)
		t += 1.0
		if not _em.active.is_empty():
			return _em.session_s
	return -1.0


func test_breakdowns_off_never_break() -> void:
	_prepare_breakdowns("1234")
	assert_true(_em.can_break(), "sailing in open water")
	assert_eq(_first_breakdown(36000.0), -1.0, "10 real hours: nothing")


func test_breakdowns_rare_are_seeded_and_kept_offshore() -> void:
	Settings.set_value("gameplay", "breakdowns", "rare")
	_prepare_breakdowns("1234")
	var a: float = _first_breakdown(80000.0)
	var kind_a: Array = _em.active.keys()
	_prepare_breakdowns("1234")
	var b: float = _first_breakdown(80000.0)
	assert_gt(a, 0.0, "one starts")
	assert_eq(b, a, "at the same sim time on every run")
	assert_eq(_em.active.keys(), kind_a, "the same kind")
	assert_gt(a, 1800.0, "never in the first 30 min")
	gut.p("first breakdown at %.0f s: %s" % [a, str(kind_a)])
	Seabed.bottom_override = func(p: Vector2) -> Seabed.Bottom:
		return Seabed.Bottom.LAND if p.x > 400.0 else Seabed.Bottom.SAND
	_prepare_breakdowns("1234")
	assert_eq(_first_breakdown(a + 36000.0), -1.0, "never within 500 m of land")
	Seabed.bottom_override = Callable()
	Seabed.depth_override = func(_p: Vector2) -> float: return 15.0
	_prepare_breakdowns("1234")
	assert_eq(_first_breakdown(a + 36000.0), -1.0, "never in water under 20 m")


func test_alarm_switches_auto_sail_off() -> void:
	var ap: Autopilot = _boat.autopilot
	if not ap.enabled:
		ap.toggle()
	assert_true(ap.enabled)
	_em.start(&"steering_failure")
	assert_false(ap.enabled, "the alarm switches auto-sail off")
	assert_true(_has_msg("MSG_AUTO_OFF_EMERGENCY", &"info"))


func test_dock_repair_charges_and_clears_broken() -> void:
	_em.start(&"steering_failure")
	_em.start(&"engine_failure")
	_em.start(&"taking_on_water", {"seacock": &"head_intake"})
	var econ: Economy = _world.get("economy") as Economy
	assert_eq(_em.repair_cost(), 150 + 200 + 40)
	assert_eq(econ.repair_breakdowns(), "")
	assert_eq(_charges.size(), 1)
	assert_almost_eq(float(_charges[0][0]), 390.0, 0.01, "the configured costs")
	assert_true(_em.broken.is_empty())
	assert_true(_em.active.is_empty())
	assert_false(_boat.motor.failed)
	assert_false(_boat.physics.rudder_jammed)
	_step(1.0)
	assert_eq(_sys.hull.extra_leak_lps, 0.0, "the hose is fixed")
	assert_ne(econ.repair_breakdowns(), "", "nothing left to repair")


func test_dock_repair_brings_the_rig_back() -> void:
	_part_shroud()
	_tick_em(31.0, 45.0, -18.0)
	assert_true(_boat.physics.dismasted)
	(_world.get("economy") as Economy).repair_breakdowns()
	assert_false(_boat.physics.dismasted, "the rig is back")
	assert_false((_world.get("tow") as Tow).dismasted)
	_boat.rig_visuals.update_look(0.1)
	assert_true(_boat.rig_visuals.mast.visible)


# --- logbook ---


func test_logbook_ticks_emergencies_on_a_resolved_breakdown() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PROGRESS))
	LearnProgress.load_file()
	var lb: Logbook = _world.get("logbook")
	lb.call("_build_checkers")
	assert_not_null(lb.checker(&"emergencies"), "the row is available with a checker")
	_em.start(&"steering_failure")
	assert_false(LearnProgress.is_ticked(&"emergencies"))
	_sys.rig_emergency_tiller()
	_step(31.0, 0.05)
	assert_true(LearnProgress.is_ticked(&"emergencies"), "resolved: ticked")


# --- save ---


func test_save_and_load_mid_leak_resumes() -> void:
	_sys.set_electric_pump(false)
	_em.start(&"taking_on_water", {"seacock": &"galley_sink"})
	_step(20.0, 0.05)
	var water: float = _sys.hull.water_l
	var d: Dictionary = JSON.parse_string(JSON.stringify(SaveGame.capture(_world)))
	_em.from_dict({})
	_em.leak_seacock = &""
	_sys.hull.water_l = 0.0
	SaveGame.apply(_world, d)
	assert_true(_em.is_active(&"taking_on_water"))
	assert_eq(_em.leak_seacock, &"galley_sink")
	assert_true(bool(_em.active[&"taking_on_water"]["begun"]), "the alarm was given")
	assert_almost_eq(_sys.hull.water_l, water, 0.01)
	_step(10.0, 0.05)
	assert_almost_eq(_sys.hull.water_l, water + 30.0, 0.5, "the same leak goes on")
	assert_true(_em.broken.has(&"taking_on_water"))
