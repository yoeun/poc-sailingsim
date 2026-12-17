extends GutTest
## Issue #85: the boat's systems in a Cruise World (open water): the battery and the engine
## start, nav lights and instruments on their breakers, the electric and manual pumps, the
## raw-water and fuel stops, the VHF radio check, the emergency tiller (and the rudder's
## authority), the Systems overlay on Menu held with the boat live, saving, and the logbook's
## "Boat checks" rule.

const DT: float = 1.0 / 60.0
const KN: float = 0.514444
const PAD: int = 0
const WORLD_SCENE: String = "res://world/world.tscn"
const TEST_PROGRESS := "user://test_learn/boat_systems_learn.json"

var _mode: StringName
var _clock: Dictionary
var _progress_saved: String
var _world: Node
var _boat: PlayerBoat
var _sys: BoatSystems
var _overlay: SystemsOverlay
var _msgs: Array[Array] = []
var _refused: Array[StringName] = []
var _radio: Array[Array] = []
var _changes: Array[StringName] = []


func before_all() -> void:
	_mode = Game.mode
	_clock = Clock.to_dict()
	_progress_saved = LearnProgress.path
	DirAccess.make_dir_recursive_absolute(TEST_PROGRESS.get_base_dir())
	LearnProgress.path = TEST_PROGRESS
	InputRouter.set_process(false)  # stepped by hand
	InputSetup.apply_defaults()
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
	_overlay = _world.get("systems_overlay") as SystemsOverlay
	_overlay.poll_pump_keys = false


func after_all() -> void:
	if is_instance_valid(_world):
		_world.free()
	Seabed.depth_override = Callable()
	InputRouter.reset()
	InputRouter.set_process(true)
	Game.mode = _mode
	Clock.from_dict(_clock)
	Clock.paused = false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PROGRESS))
	LearnProgress.path = _progress_saved
	LearnProgress.load_file()


func before_each() -> void:
	Game.mode = &"cruise"
	Clock.paused = false
	InputRouter.reset()
	_overlay.close()
	_sys.reset_defaults()
	_sys.hull.water_l = 0.0
	_boat.physics.hull_damage = 0.0
	_boat.physics.rudder_jammed = false
	_boat.motor.from_dict({"state": Motor.State.OFF, "step_index": 2, "throttle": 0.0})
	_boat.motor.fuel_l = _boat.motor.cfg.tank_l
	_boat.anchor.from_dict({"state": Anchor.State.UP})
	_boat.physics.pos = Vector2.ZERO
	_boat.physics.u = 0.0
	_boat.physics.v = 0.0
	_boat.physics.yaw_rate = 0.0
	_boat.physics.rudder_target = 0.0
	_boat.controls.input_enabled = true
	_boat.nav_lights.docked = false
	_msgs.clear()
	_refused.clear()
	_radio.clear()
	_changes.clear()
	Events.message.connect(_on_msg)
	Events.engine_start_refused.connect(_on_refused)
	Events.radio_check.connect(_on_radio)
	Events.systems_changed.connect(_on_changed)


func after_each() -> void:
	Events.message.disconnect(_on_msg)
	Events.engine_start_refused.disconnect(_on_refused)
	Events.radio_check.disconnect(_on_radio)
	Events.systems_changed.disconnect(_on_changed)
	for b: JoyButton in [JOY_BUTTON_START, JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_DPAD_DOWN]:
		_btn(b, false)
	_axis(JOY_AXIS_LEFT_X, 0.0)
	_overlay.close()
	InputRouter.reset()


func _on_msg(text: String, kind: StringName) -> void:
	_msgs.append([text, kind])


func _on_refused(r: StringName) -> void:
	_refused.append(r)


func _on_radio(ch: int, ok: bool) -> void:
	_radio.append([ch, ok])


func _on_changed(what: StringName, _v: Variant) -> void:
	_changes.append(what)


func _has_msg(key: String, kind: StringName = &"") -> bool:
	for m: Array in _msgs:
		if m[0] == tr(key) and (kind == &"" or m[1] == kind):
			return true
	return false


func _msg_time_of(key: String) -> int:
	for i: int in _msgs.size():
		if _msgs[i][0] == tr(key):
			return i
	return -1


func _send(ev: InputEvent) -> void:
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _btn(button: JoyButton, pressed: bool) -> void:
	var ev := InputEventJoypadButton.new()
	ev.device = PAD
	ev.button_index = button
	ev.pressed = pressed
	_send(ev)


func _tap(button: JoyButton) -> void:
	_btn(button, true)
	_btn(button, false)


func _axis(joy_axis: JoyAxis, value: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.device = PAD
	ev.axis = joy_axis
	ev.axis_value = value
	_send(ev)


## Steps the router and the World for s seconds at dt.
func _step(s: float, dt: float = DT) -> void:
	for i: int in roundi(s / dt):
		InputRouter._process(dt)
		_world.call("sim_step", dt)


## Steps until cond() is true (or max_s); returns the sim seconds taken.
func _step_until(cond: Callable, max_s: float, dt: float = DT) -> float:
	var t: float = 0.0
	while t < max_s and not bool(cond.call()):
		_world.call("sim_step", dt)
		t += dt
	return t


func _run_engine() -> void:
	_boat.motor.from_dict({"state": Motor.State.RUNNING, "step_index": 2, "throttle": 0.0})


# --- electrical ---


func test_battery_off_refuses_the_engine_and_kills_lights_instruments_pump() -> void:
	_sys.set_battery(BoatSystems.Battery.OFF)
	_boat.motor.cmd_toggle()
	assert_eq(_boat.motor.state, Motor.State.OFF)
	assert_true(_has_msg("MSG_BATTERY_SWITCH_OFF", &"warning"))
	assert_eq(_refused, [&"battery_off"] as Array[StringName])
	Clock.game_time = 21.0 * 3600.0
	assert_true(_sys.breakers[&"nav_lights"], "the breaker stays on")
	_boat.nav_lights.refresh()
	assert_false(_boat.nav_lights.lights_on(), "no lights at 21:00 with the battery off")
	assert_false(_boat.nav_lights.lamp(&"port").lit)
	var hud: Hud = _world.call("hud")
	hud.speed_box.refresh()
	assert_eq(hud.speed_box.sog_text, "—")
	assert_eq(hud.speed_box.vmg_text, "—")
	assert_eq(hud.depth_chart.depth_text(), "—")
	_sys.hull.water_l = 100.0
	_step(1.0)
	assert_false(_sys.hull.electric_pump_on, "no power, no pump")
	assert_almost_eq(_sys.hull.water_l, 100.0, 0.01)


func test_nav_lights_follow_their_breaker_at_night() -> void:
	Clock.game_time = 21.0 * 3600.0
	_boat.nav_lights.refresh()
	for id: StringName in [&"port", &"starboard", &"stern"]:
		assert_true(_boat.nav_lights.lamp(id).lit, "%s on at 21:00" % id)
	_sys.set_breaker(&"nav_lights", false)
	_boat.nav_lights.refresh()
	for id: StringName in [&"port", &"starboard", &"stern"]:
		assert_false(_boat.nav_lights.lamp(id).lit, "%s off with its breaker" % id)
	assert_eq(_boat.nav_lights.visible_from(Vector3(0, 0, -10)).size(), 0)
	Clock.game_time = 10.0 * 3600.0


func test_instruments_breaker_silences_the_shallow_alarm() -> void:
	Seabed.depth_override = func(_p: Vector2) -> float: return 2.0
	_sys.set_breaker(&"instruments", false)
	_step(0.6)
	var alarm: ShallowAlarm = _world.get("shallow_alarm")
	assert_false(alarm.under_keel_active, "silent with the instruments off")
	_sys.set_breaker(&"instruments", true)
	_step(0.6)
	assert_true(alarm.under_keel_active)
	Seabed.depth_override = Callable()


func test_battery_off_with_engine_running_warns_and_keeps_running() -> void:
	_run_engine()
	_sys.set_battery(BoatSystems.Battery.OFF)
	assert_true(_has_msg("MSG_BATTERY_OFF_RUNNING", &"warning"))
	_step(1.0)
	assert_eq(_boat.motor.state, Motor.State.RUNNING, "a diesel keeps running")


func test_start_in_gear_is_reported() -> void:
	_boat.motor.cmd_set_step(3)
	_boat.motor.cmd_toggle()
	assert_has(_changes, &"engine_started_in_gear")
	assert_true(_has_msg("MSG_THROTTLE_NEUTRAL"))


# --- engine interlocks ---


func test_raw_water_closed_overheats_then_stops() -> void:
	_run_engine()
	_sys.set_seacock(&"engine_raw_water", false)
	var warn_t: float = _step_until(func() -> bool: return _has_msg("MSG_ENGINE_OVERHEATING"), 40.0)
	assert_almost_eq(warn_t, 30.0, 0.1, "warning at 30 s")
	var stop_t: float = _step_until(
		func() -> bool: return _boat.motor.state == Motor.State.OFF, 40.0
	)
	assert_almost_eq(warn_t + stop_t, 60.0, 0.1, "engine off at 60 s")
	assert_true(_has_msg("MSG_ENGINE_OVERHEATED"))
	_sys.set_seacock(&"engine_raw_water", true)
	_boat.motor.cmd_toggle()
	_step(3.0, 0.05)
	assert_eq(_boat.motor.state, Motor.State.RUNNING, "restarts once reopened")


func test_raw_water_reopened_in_time_keeps_running() -> void:
	_run_engine()
	_sys.set_seacock(&"engine_raw_water", false)
	_step(45.0, 0.05)
	_sys.set_seacock(&"engine_raw_water", true)
	_step(45.0, 0.05)
	assert_eq(_boat.motor.state, Motor.State.RUNNING, "still running at 90 s")
	assert_false(_has_msg("MSG_ENGINE_OVERHEATED"))


func test_fuel_closed_stops_the_engine_and_refuses_a_start() -> void:
	_run_engine()
	_sys.set_fuel(false)
	var t: float = _step_until(func() -> bool: return _boat.motor.state == Motor.State.OFF, 30.0)
	assert_almost_eq(t, 20.0, 0.1, "stops at 20 s")
	_boat.motor.cmd_toggle()
	assert_eq(_boat.motor.state, Motor.State.OFF)
	assert_true(_has_msg("MSG_FUEL_SHUT_OFF", &"warning"))
	assert_eq(_refused, [&"fuel_off"] as Array[StringName])


# --- VHF ---


func test_radio_check_answers_on_working_channels() -> void:
	_sys.set_vhf_channel(68)
	_sys.radio_check()
	var t: float = _step_until(func() -> bool: return not _radio.is_empty(), 5.0)
	assert_almost_eq(t, 3.0, 0.1, "answered after 3 s")
	assert_eq(_radio[0], [68, true])
	assert_eq(_sys.radio_reply, tr("VHF_REPLY_OK") % tr("VHF_STATION_DEFAULT"))
	assert_true(
		_msgs.any(func(m: Array) -> bool: return m[0] == _sys.radio_reply and m[1] == &"info")
	)


func test_radio_check_names_the_harbour_of_the_region() -> void:
	# #11: the station comes from the region file, not the code.
	var calder := load(RegionIndex.default_path()) as RegionData
	var harlow := load("res://data/regions/northwest.tres") as RegionData
	assert_eq(tr(calder.vhf_station_key), "Port Calder Harbour")
	assert_eq(tr(harlow.vhf_station_key), "Port Harlow Harbour")
	_sys.station_key = harlow.vhf_station_key
	_sys.set_vhf_channel(68)
	_sys.radio_check()
	_step_until(func() -> bool: return not _radio.is_empty(), 5.0)
	assert_eq(_sys.radio_reply, "Sloop 32, Port Harlow Harbour. Reading you loud and clear. Over.")


func test_radio_check_on_16_is_refused() -> void:
	_sys.set_vhf_channel(16)
	_sys.radio_check()
	assert_eq(_radio, [[16, false]])
	assert_eq(_sys.radio_reply, tr("VHF_REPLY_16"))


func test_radio_check_on_72_gets_no_reply() -> void:
	_sys.set_vhf_channel(72)
	_sys.radio_check()
	var t: float = _step_until(func() -> bool: return not _radio.is_empty(), 15.0)
	assert_almost_eq(t, 10.0, 0.1, "No reply after 10 s")
	assert_eq(_radio[0], [72, false])
	assert_eq(_sys.radio_reply, tr("VHF_NO_REPLY"))


func test_radio_check_needs_vhf_power() -> void:
	_sys.set_breaker(&"vhf", false)
	_sys.set_vhf_channel(9)
	_sys.radio_check()
	_step(4.0, 0.05)
	assert_true(_has_msg("MSG_VHF_NO_POWER"))
	assert_eq(_radio.size(), 0, "impossible")


func test_channel_22_reads_22a() -> void:
	assert_eq(BoatSystems.channel_text(22), "22A")
	_sys.set_vhf_channel(16)
	_sys.step_vhf_channel(1)
	assert_eq(_sys.vhf_channel, 22)


# --- steering ---


func test_emergency_tiller_rigs_in_30_s_and_clears_a_jam() -> void:
	_boat.physics.rudder_jammed = true
	_boat.physics.rudder_jam_angle = deg_to_rad(10.0)
	_step(0.5)
	assert_almost_eq(_boat.physics.rudder, deg_to_rad(10.0), 1e-4, "jammed at 10 deg")
	_sys.rig_emergency_tiller()
	assert_eq(_sys.tiller, BoatSystems.Tiller.RIGGING)
	var t: float = _step_until(
		func() -> bool: return _sys.tiller == BoatSystems.Tiller.RIGGED, 40.0
	)
	assert_almost_eq(t, 30.0, 0.1, "rigged after 30 s")
	assert_false(_boat.physics.rudder_jammed, "the jam clears")
	assert_almost_eq(_boat.physics.rudder_authority, 0.6, 1e-6)
	assert_true(_has_msg("MSG_TILLER_RIGGED"))
	_sys.rig_emergency_tiller()
	assert_eq(_sys.tiller, BoatSystems.Tiller.STOWED, "A while rigged stows it")
	assert_almost_eq(_boat.physics.rudder_authority, 1.0, 1e-6)


func test_tiller_cannot_be_stowed_while_jammed() -> void:
	_sys.from_dict({"tiller": BoatSystems.Tiller.RIGGED})
	_boat.physics.rudder_jammed = true
	_sys.rig_emergency_tiller()
	assert_eq(_sys.tiller, BoatSystems.Tiller.RIGGED)
	assert_true(_has_msg("MSG_TILLER_WHEEL_BROKEN"))


func test_tiller_rudder_gives_60_percent_of_the_yaw_moment() -> void:
	var saved: Wind = Wind.main
	Wind.main = null
	# Each against its own zero-rudder kick: the waves' orbital flow loads the rudder a little.
	var wheel: float = _yaw_kick(20.0, 1.0) - _yaw_kick(0.0, 1.0)
	var tiller: float = _yaw_kick(20.0, 0.6) - _yaw_kick(0.0, 0.6)
	Wind.main = saved
	assert_gt(absf(wheel), 1e-6)
	assert_almost_eq(tiller / wheel, 0.6, 0.05)


## Yaw rate after one short step at 6 kn with the rudder at deg and this authority (no sails).
func _yaw_kick(deg: float, authority: float) -> float:
	var p := BoatPhysics.new(_boat.physics.cfg)
	p.visuals = false
	p.main_hoist = 0.0
	p.jib_furl = 0.0
	p.u = 6.0 * KN
	p.rudder = deg_to_rad(deg)
	p.rudder_target = p.rudder
	p.rudder_authority = authority
	p.step(0.002)
	return p.yaw_rate


# --- water ---


func test_manual_pump_held_10_s() -> void:
	_sys.set_electric_pump(false)
	_sys.hull.water_l = 100.0
	_sys.manual_pump_held = true
	_step(10.0)
	_sys.manual_pump_held = false
	assert_almost_eq(_sys.hull.water_l, 90.0, 0.5)


func test_electric_pump_runs_on_auto_with_power() -> void:
	_sys.hull.water_l = 100.0
	_step(5.0)
	assert_almost_eq(_sys.hull.water_l, 90.0, 0.5, "2 L/s")
	_sys.set_breaker(&"bilge_pump", false)
	_step(1.0)
	assert_false(_sys.hull.electric_pump_on)


# --- extinguishers ---


func test_extinguisher_discharges_then_is_empty_and_recharges_docked() -> void:
	assert_true(_sys.use_extinguisher(&"extinguisher_abc"), "the wheel's id works too")
	_step(9.5, 0.05)
	assert_true(_sys.discharging(&"abc"))
	_step(1.0, 0.05)
	assert_false(_sys.extinguishers[&"abc"], "empty after 10 s")
	assert_true(_has_msg("MSG_EXTINGUISHER_DISCHARGED"))
	assert_false(_sys.use_extinguisher(&"abc"))
	Events.docked.emit(&"test")
	assert_true(_sys.extinguishers[&"abc"], "recharged at a dock in Cruise")
	Events.cast_off.emit()


# --- overlay ---


func test_overlay_opens_on_menu_hold_with_the_boat_live() -> void:
	_btn(JOY_BUTTON_START, true)
	_step(0.7)
	_btn(JOY_BUTTON_START, false)
	assert_true(_overlay.is_open, "Menu held 0.6 s opens it")
	assert_eq(InputRouter.context(), InputRouter.Context.SYSTEMS)
	assert_true(InputRouter.boat_input_active())
	var hud: Hud = _world.call("hud")
	assert_true(hud.systems_open)
	hud.call("_update")
	assert_false(hud.speed_box.visible, "the left column hides")
	assert_false(hud.depth_chart.visible)
	assert_true(hud.wind_rose.visible, "the right column stays")
	var t0: float = Clock.sim_time
	_axis(JOY_AXIS_LEFT_X, 1.0)
	_step(0.5)
	_axis(JOY_AXIS_LEFT_X, 0.0)
	assert_gt(_boat.physics.rudder_target, 0.1, "the rudder follows the stick")
	assert_gt(Clock.sim_time, t0 + 0.4, "time runs")
	assert_eq(_overlay.selected_id(), &"battery")
	_tap(JOY_BUTTON_DPAD_DOWN)
	assert_eq(_overlay.selected_id(), &"nav_lights")
	_tap(JOY_BUTTON_A)
	assert_false(_sys.breakers[&"nav_lights"], "A toggles")
	_tap(JOY_BUTTON_DPAD_RIGHT)
	assert_true(_sys.breakers[&"nav_lights"], "right switches on")
	_tap(JOY_BUTTON_DPAD_UP)
	_tap(JOY_BUTTON_DPAD_LEFT)
	assert_eq(_sys.battery, BoatSystems.Battery.TWO, "left steps the battery down")
	_tap(JOY_BUTTON_B)
	assert_false(_overlay.is_open, "B closes")
	assert_false(hud.systems_open)
	assert_eq(InputRouter.context(), InputRouter.Context.SAILING)


func test_overlay_manual_pump_row_and_groups() -> void:
	_overlay.open()
	_overlay.select_group(&"water")
	assert_eq(_overlay.selected_id(), &"bilge")
	_overlay.move(1)
	_overlay.move(1)
	assert_eq(_overlay.selected_id(), &"manual_pump")
	_overlay.activate()
	assert_true(_sys.manual_pump_held, "A held on the row pumps")
	_overlay.move(-1)
	assert_false(_sys.manual_pump_held, "leaving the row stops")
	_overlay.select_group(&"seacocks")
	assert_eq(_overlay.selected_id(), &"head_intake")
	assert_eq(_overlay.value_of(&"head_intake")[0], tr("SYS_OPEN"))
	_overlay.close()


func test_pause_menu_systems_item_opens_the_overlay() -> void:
	assert_true(PauseMenu.is_registered(&"systems"))
	var pm: PauseMenu = _world.call("pause_menu")
	pm.open()
	_overlay.open_from_pause()
	assert_false(pm.is_open())
	assert_true(_overlay.is_open)
	_overlay.close()


# --- save ---


func test_save_and_load_restore_every_switch_and_the_timer() -> void:
	_run_engine()
	_sys.set_battery(BoatSystems.Battery.ONE)
	_sys.set_breaker(&"anchor_light", false)
	_sys.set_seacock(&"galley_sink", false)
	_sys.set_seacock(&"engine_raw_water", false)
	_sys.set_electric_pump(false)
	_sys.set_vhf_channel(69)
	_sys.rig_emergency_tiller()
	_step(12.0, 0.05)
	_sys.from_dict({"extinguishers": {"b": false}})
	var d: Dictionary = SaveGame.capture(_world)
	var json: Dictionary = JSON.parse_string(JSON.stringify(d))
	var saved_t: float = _sys.overheat_s
	assert_almost_eq(saved_t, 12.0, 0.1)
	_sys.reset_defaults()
	SaveGame.apply(_world, json)
	assert_eq(_sys.battery, BoatSystems.Battery.ONE)
	assert_false(_sys.breakers[&"anchor_light"])
	assert_true(_sys.breakers[&"vhf"])
	assert_false(_sys.seacocks[&"galley_sink"])
	assert_false(_sys.seacocks[&"engine_raw_water"])
	assert_false(_sys.electric_pump_auto)
	assert_eq(_sys.vhf_channel, 69)
	assert_eq(_sys.tiller, BoatSystems.Tiller.RIGGING)
	assert_almost_eq(_sys.tiller_progress_s, 12.0, 0.1)
	assert_false(_sys.extinguishers[&"b"])
	assert_true(_sys.extinguishers[&"abc"])
	assert_almost_eq(_sys.overheat_s, saved_t, 1e-6, "the raw-water timer")


# --- logbook ---


func _boat_checks_run(leave_hour: float) -> bool:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PROGRESS))
	LearnProgress.load_file()
	var lb: Logbook = _world.get("logbook")
	assert_not_null(lb, "Cruise runs the logbook")
	lb.call("_build_checkers")  # a fresh checker each run
	var c := lb.checker(&"boat_checks") as BoatChecksChecker
	var fake := DockingSequence.new()
	c.docking = fake
	c.docks = [Vector2.ZERO] as Array[Vector2]
	c.in_stay = false
	fake.state = DockingSequence.State.DOCKED
	Clock.game_time = 17.0 * 3600.0
	_step(0.1)
	assert_true(c.in_stay, "docked: a stay in harbour")
	_sys.set_battery(BoatSystems.Battery.OFF)  # shut down at the dock
	for b: StringName in BoatSystems.BREAKERS:
		_sys.set_breaker(b, false)
	_step(1.0)
	_sys.set_battery(BoatSystems.Battery.BOTH)
	for b: StringName in [&"nav_lights", &"vhf", &"instruments"]:
		_sys.set_breaker(b, true)
	_sys.set_vhf_channel(9)
	_sys.radio_check()
	_step(3.5)
	assert_true(c.all_done(), "every check done")
	Clock.game_time = leave_hour * 3600.0
	fake.state = DockingSequence.State.NONE
	_step(0.1)
	assert_true(c.in_stay, "still within 500 m")
	_boat.physics.pos = Vector2(600.0, 0.0)
	_step(0.1)
	var ticked: bool = LearnProgress.is_ticked(&"boat_checks")
	fake.free()
	c.docking = null
	return ticked


func test_logbook_boat_checks_ticks_only_on_a_night_departure() -> void:
	assert_true(_boat_checks_run(20.0), "leaving at 20:00 ticks Boat checks")
	after_each()  # a fresh start for the second run
	before_each()
	assert_false(_boat_checks_run(12.0), "the same at noon does not")
