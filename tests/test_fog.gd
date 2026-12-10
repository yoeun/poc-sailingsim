extends GutTest
## Issue #87: Learn's thick fog and the sound signals in a Learn World (open water): the fog's
## density and colour through Weather, a fog lesson starting in full fog, what a 150 m and a
## 400 m mark show through it, the Rule 35 signal for each engine state, the fog signal checker's
## timing, wrong pattern and speed limit, the AI boats' signals and safe speed, the Rule 34
## manoeuvre checker, the horn page's two_prolonged and a Cruise World never fogging.
##
## The dummy renderer of a headless run draws no pixels, so the mark contrast is Godot's own
## exponential fog formula at the Environment's density (1 - fog = exp(-density x distance));
## the learn_fog quality still checks the real render.

const DT: float = 1.0 / 60.0
const KN: float = 0.514444
const WORLD_SCENE: String = "res://world/world.tscn"
const HALF_AHEAD: int = 4
const NEUTRAL: int = 2
const FULL_ASTERN: int = 0

var _mode: StringName
var _clock: Dictionary
var _world: Node
var _boat: PlayerBoat
var _fog: FogOverlay
var _hints: Array[String] = []


func before_all() -> void:
	_mode = Game.mode
	_clock = Clock.to_dict()
	InputRouter.set_process(false)
	Game.mode = &"learn"
	Game.pending_lesson = &""
	InputRouter.reset()
	Clock.paused = false
	Clock.set_start(1, 10.0)
	_world = _make_world()
	_boat = _world.call("boat")
	_fog = _world.get("fog") as FogOverlay


func after_all() -> void:
	if is_instance_valid(_world):
		_world.free()
	Seabed.depth_override = Callable()
	InputRouter.reset()
	InputRouter.set_process(true)
	Game.mode = _mode
	Clock.from_dict(_clock)
	Clock.paused = false


func before_each() -> void:
	Game.mode = &"learn"
	Clock.paused = false
	Seabed.depth_override = func(_p: Vector2) -> float: return 50.0
	_fog.set_active(false, true)
	_fog.signals.play_sounds = false
	_set_motor(false, NEUTRAL)
	var p: BoatPhysics = _boat.physics
	p.pos = Vector2.ZERO
	p.heading = 0.0
	p.u = 0.0
	p.v = 0.0
	p.stw = 0.0
	p.yaw_rate = 0.0
	_hints.clear()


func _make_world() -> Node:
	var w: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	w.set("region_path", "")
	add_child(w)
	w.set_physics_process(false)
	return w


func _step(world: Node, s: float) -> void:
	for i: int in roundi(s / DT):
		world.call("sim_step", DT)


func _env() -> Environment:
	return (_world.get("weather") as Weather).environment


func _set_motor(running: bool, step: int) -> void:
	var m: Motor = _boat.motor
	(
		m
		. from_dict(
			{
				"state": Motor.State.RUNNING if running else Motor.State.OFF,
				"step_index": step,
				"throttle": float(m.cfg.steps[step]) if running else 0.0,
			}
		)
	)


func _checker(c: SkillChecker, params: Dictionary = {}) -> SkillChecker:
	c.setup(_world, params, &"learn")
	c.hint.connect(func(k: String) -> void: _hints.append(k))
	return c


## Ticks a checker by hand in 0.5 s steps until `until` seconds of its time.
func _tick_to(c: SkillChecker, until: float, dt: float = 0.5) -> void:
	while c.elapsed < until - 1e-6 and c.result == SkillChecker.Result.RUNNING:
		c.tick(_world, dt)


# --- the fog ---


func test_fog_reaches_full_density_within_five_seconds() -> void:
	var wx: Weather = _world.get("weather") as Weather
	assert_lt(_env().fog_density, 0.005, "clear before")
	_fog.set_active(true)
	_step(_world, 2.5)
	assert_gt(_env().fog_density, 0.005, "thickening")
	assert_lt(_env().fog_density, FogOverlay.DENSITY - 1e-4, "not full at 2.5 s")
	_step(_world, 2.6)
	assert_almost_eq(_env().fog_density, FogOverlay.DENSITY, 1e-6, "0.015 within 5 s")
	assert_true(_fog.is_full())
	assert_almost_eq(_env().fog_sky_affect, 1.0, 1e-6, "the sky disappears into it")
	assert_true(_env().fog_light_color.is_equal_approx(FogOverlay.DAY_COLOR), "#b9c2c6 by day")
	assert_eq(wx.rain, 0.0, "no rain")
	assert_true(wx.in_fog())
	assert_almost_eq(_fog.visibility_m(), 3.912 / 0.015, 0.5, "261 m")
	assert_eq(WeatherPill.fog_visibility_shown(), 200, "the pill says 200 m")
	_fog.set_active(false)
	_step(_world, 5.1)
	assert_lt(_env().fog_density, 0.005, "clears again")


func test_marks_at_150_and_400_m() -> void:
	_fog.set_active(true, true)
	_step(_world, DT)
	var d: float = _env().fog_density
	var c150: float = exp(-d * 150.0)
	var c400: float = exp(-d * 400.0)
	assert_gt(c150, 0.10, "a white mark at 150 m keeps over 10%% contrast (%.3f)" % c150)
	assert_lt(c400, 0.03, "at 400 m it is gone (%.4f)" % c400)


func test_night_fog_colour() -> void:
	assert_true(FogOverlay.color_at(-20.0).is_equal_approx(FogOverlay.NIGHT_COLOR))
	assert_true(FogOverlay.color_at(30.0).is_equal_approx(FogOverlay.DAY_COLOR))


func test_lights_on_in_fog() -> void:
	assert_false(AiLights.lights_time(), "10:00, sunny: off")
	_fog.set_active(true, true)
	_step(_world, DT)
	assert_true(AiLights.lights_time(), "restricted visibility: on (Rule 20(c))")


func test_a_fog_lesson_starts_in_full_fog() -> void:
	var l := LessonData.new()
	l.id = &"FOGTEST"
	l.fog = true
	l.weather_kind = &"cloudy"
	l.wind_kn = 6.0
	l.checker = FogSignalChecker
	var runner: LessonRunner = LearnSetup.apply(_world, l, false)
	assert_true(_fog.is_full(), "full at once")
	assert_almost_eq(_env().fog_density, FogOverlay.DENSITY, 1e-6)
	assert_true(runner.checker is FogSignalChecker)
	_world.remove_child(runner)
	runner.free()
	Clock.paused = false


# --- Rule 35 ---


func test_fog_signal_for() -> void:
	var p: BoatPhysics = _boat.physics
	_set_motor(false, NEUTRAL)
	assert_eq(ColregsSignals.fog_signal_for(_boat.motor, p), &"one_prolonged_two_short")
	_set_motor(true, HALF_AHEAD)
	assert_eq(ColregsSignals.fog_signal_for(_boat.motor, p), &"prolonged")
	_set_motor(true, NEUTRAL)
	p.stw = 0.0
	assert_eq(ColregsSignals.fog_signal_for(_boat.motor, p), &"two_prolonged")
	p.stw = 1.0 * KN
	assert_eq(ColregsSignals.fog_signal_for(_boat.motor, p), &"prolonged", "neutral, still way")
	assert_eq(ColregsSignals.manoeuvre_signal_for(30.0, false), &"short")
	assert_eq(ColregsSignals.manoeuvre_signal_for(-30.0, false), &"two_short")
	assert_eq(ColregsSignals.manoeuvre_signal_for(0.0, true), &"three_short")


func test_horn_page_has_two_prolonged() -> void:
	assert_eq(CrewCommands.HORN_IDS[1], &"two_prolonged")
	assert_almost_eq(CrewCommands.pattern_seconds(&"two_prolonged"), 11.0, 1e-6, "5 + 1 + 5 s")
	assert_ne(tr(CrewCommands.label_key(&"two_prolonged")), "CREW_LABEL_TWO_PROLONGED")


# --- the fog signal checker ---


func test_signals_every_two_minutes_are_on_time() -> void:
	_fog.set_active(true, true)
	var c := _checker(FogSignalChecker.new(), {"signals": 4}) as FogSignalChecker
	for t: float in [20.0, 140.0, 260.0]:
		_tick_to(c, t)
		c.on_event(&"sound", {"kind": &"one_prolonged_two_short"})
	assert_eq(c.result, SkillChecker.Result.RUNNING)
	assert_eq(c.signals_given, 3)
	assert_eq(c.signals_on_time, 3, "20 s, 140 s, 260 s: all on time")
	assert_true(c.step_text(c.signal_step).contains("due in 2:00"), c.step_text(c.signal_step))
	_tick_to(c, 410.0)
	assert_eq(c.result, SkillChecker.Result.RUNNING, "150 s after the last: not yet")
	_tick_to(c, 411.0)
	assert_eq(c.result, SkillChecker.Result.FAILED, "151 s after the last")
	assert_eq(c.fail_reason, "LEARN_FOG_FAIL_LATE")


func test_three_signals_pass() -> void:
	_fog.set_active(true, true)
	var c := _checker(FogSignalChecker.new()) as FogSignalChecker
	for t: float in [10.0, 130.0, 255.0]:
		_tick_to(c, t)
		c.on_event(&"sound", {"kind": &"one_prolonged_two_short"})
	assert_eq(c.result, SkillChecker.Result.PASSED)
	assert_eq(c.signals_on_time, 3, "10 s, then 120 s and 125 s after: on time")


func test_too_soon_and_a_little_late() -> void:
	_fog.set_active(true, true)
	var c := _checker(FogSignalChecker.new(), {"signals": 5}) as FogSignalChecker
	_tick_to(c, 10.0)
	c.on_event(&"sound", {"kind": &"one_prolonged_two_short"})
	_tick_to(c, 60.0)
	c.on_event(&"sound", {"kind": &"one_prolonged_two_short"})
	assert_eq(c.signals_given, 1, "50 s after: ignored")
	assert_has(_hints, "LEARN_FOG_HINT_SOON")
	_tick_to(c, 150.0)
	c.on_event(&"sound", {"kind": &"one_prolonged_two_short"})
	assert_eq(c.signals_given, 2, "140 s after: accepted")
	assert_eq(c.signals_on_time, 1)
	assert_has(_hints, "LEARN_FOG_HINT_LATE")


func test_wrong_pattern_fails() -> void:
	_fog.set_active(true, true)
	var c := _checker(FogSignalChecker.new()) as FogSignalChecker
	_tick_to(c, 10.0)
	c.on_event(&"sound", {"kind": &"prolonged"})
	assert_eq(c.result, SkillChecker.Result.FAILED, "prolonged under sail")
	assert_eq(c.fail_reason, "LEARN_FOG_FAIL_WRONG_SAIL")


func test_manoeuvre_signals_do_not_count_as_fog_signals() -> void:
	_fog.set_active(true, true)
	var c := _checker(FogSignalChecker.new()) as FogSignalChecker
	_tick_to(c, 10.0)
	c.on_event(&"sound", {"kind": &"five_short"})
	assert_eq(c.result, SkillChecker.Result.RUNNING)
	assert_eq(c.signals_given, 0)


func test_speed_limit() -> void:
	_fog.set_active(true, true)
	_boat.physics.stw = 4.5 * KN
	var c := _checker(FogSignalChecker.new()) as FogSignalChecker
	_tick_to(c, 29.0)
	assert_eq(c.result, SkillChecker.Result.RUNNING, "4.5 kn for 29 s")
	assert_false(bool(c.steps[c.speed_step]["done"]), "Keep under 4 kn: not ticked")
	_tick_to(c, 30.0)
	assert_eq(c.result, SkillChecker.Result.FAILED, "for 30 s")
	assert_eq(c.fail_reason, "LEARN_FOG_FAIL_FAST")


func test_timing_waits_for_the_fog() -> void:
	var c := _checker(FogSignalChecker.new()) as FogSignalChecker
	_tick_to(c, 100.0)
	assert_eq(c.result, SkillChecker.Result.RUNNING, "no fog: nothing due")
	assert_false(c.timing)
	_fog.set_active(true, true)
	_tick_to(c, 120.0)
	assert_true(c.timing)
	assert_true(bool(c.steps[c.speed_step]["done"]), "under 4 kn: ticked")
	assert_almost_eq(c.due_in(), 10.0, 0.6, "the first due 30 s after full fog")


# --- AI boats ---


func test_ai_motorboat_sounds_prolonged_every_two_minutes_at_safe_speed() -> void:
	var traffic: Traffic = _world.get("traffic") as Traffic
	_fog.set_active(true, true)
	_fog.tick(0.0)
	var b: AiBoat = traffic.spawn_encounter(
		&"head_on_power", {"distance_m": 1852.0, "speed_kn": 8.0}
	)
	assert_not_null(b)
	assert_lte(b.data.speed_kn, 5.0 + 1e-6, "spawned at safe speed")
	var times: Array[float] = []
	var kinds: Array[StringName] = []
	var t: Array[float] = [0.0]
	var on_sound := func(id: StringName, k: StringName) -> void:
		if id == b.id:
			times.append(t[0])
			kinds.append(k)
	_fog.signals.sounded.connect(on_sound)
	var max_kn: float = 0.0
	var dt: float = 0.05
	while t[0] < 400.0 and is_instance_valid(b):
		traffic.tick(dt)
		_fog.tick(dt)
		t[0] += dt
		max_kn = maxf(max_kn, b.speed / KN)
	_fog.signals.sounded.disconnect(on_sound)
	assert_lte(max_kn, 5.0 + 1e-3, "5 kn or less in fog")
	assert_gte(times.size(), 3, "three signals in 400 s")
	for k: StringName in kinds:
		assert_eq(k, &"prolonged")
	for i: int in range(1, times.size()):
		assert_almost_eq(times[i] - times[i - 1], 120.0, 0.1, "every 120 s")
	traffic.remove_boat(b)


func test_sloop_under_sail_sounds_one_prolonged_two_short() -> void:
	var traffic: Traffic = _world.get("traffic") as Traffic
	var b: AiBoat = traffic.spawn_encounter(&"sail_port_starboard", {"distance_m": 1500.0})
	assert_not_null(b)
	b.sailing = true
	assert_eq(AiFogSignals.kind_for(b), &"one_prolonged_two_short")
	b.sailing = false
	assert_eq(AiFogSignals.kind_for(b), &"prolonged", "a sloop under engine")
	traffic.remove_boat(b)


# --- the manoeuvre checker ---


## Steady for 9 s, then a turn of turn_deg at 3 deg/s; a signal at signal_t (< 0: none).
func _turn_run(turn_deg: float, signal_kind: StringName, signal_t: float) -> SkillChecker:
	var c := _checker(ManoeuvreSignalChecker.new(), {"in_sight": true})
	var p: BoatPhysics = _boat.physics
	p.heading = 0.0
	var dt: float = 0.1
	var signalled: bool = false
	while c.elapsed < 30.0 and c.result == SkillChecker.Result.RUNNING:
		if signal_t >= 0.0 and not signalled and c.elapsed >= signal_t - 1e-6:
			c.on_event(&"sound", {"kind": signal_kind})
			signalled = true
		var turned: float = absf(rad_to_deg(angle_difference(0.0, p.heading)))
		if c.elapsed >= 9.0 - 1e-6 and turned < absf(turn_deg):
			p.heading = wrapf(p.heading + deg_to_rad(3.0 * signf(turn_deg)) * dt, 0.0, TAU)
		c.tick(_world, dt)
	return c


func test_starboard_turn_with_one_short_passes() -> void:
	_set_motor(true, HALF_AHEAD)
	var c := _turn_run(30.0, &"short", 5.0)
	assert_eq(c.result, SkillChecker.Result.PASSED, "short given 4 s before the turn")


func test_starboard_turn_without_a_signal_fails() -> void:
	_set_motor(true, HALF_AHEAD)
	var c := _turn_run(30.0, &"short", -1.0)
	assert_eq(c.result, SkillChecker.Result.FAILED)
	assert_eq(c.fail_reason, "LEARN_MANOEUVRE_FAIL_SHORT")


func test_port_turn_needs_two_short() -> void:
	_set_motor(true, HALF_AHEAD)
	var c := _turn_run(-30.0, &"short", 10.0)
	assert_eq(c.result, SkillChecker.Result.FAILED, "one short for a turn to port")
	assert_eq(c.fail_reason, "LEARN_MANOEUVRE_FAIL_TWO_SHORT")


func test_under_sail_no_signal_needed() -> void:
	_set_motor(false, NEUTRAL)
	var c := _turn_run(30.0, &"short", -1.0)
	assert_eq(c.result, SkillChecker.Result.RUNNING, "under sail: not required")


func test_going_astern_needs_three_short() -> void:
	_set_motor(true, HALF_AHEAD)
	_boat.physics.u = 2.0
	var c := _checker(ManoeuvreSignalChecker.new(), {"in_sight": true})
	_tick_to(c, 5.0, 0.1)
	_set_motor(true, FULL_ASTERN)
	_tick_to(c, 8.0, 0.1)
	c.on_event(&"sound", {"kind": &"three_short"})
	_tick_to(c, 20.0, 0.1)
	assert_eq(c.result, SkillChecker.Result.PASSED)


func test_in_sight_needs_another_vessel_and_no_fog() -> void:
	_set_motor(true, HALF_AHEAD)
	var c := _checker(ManoeuvreSignalChecker.new()) as ManoeuvreSignalChecker
	assert_false(c.applies(), "nobody within 1 nm")
	var traffic: Traffic = _world.get("traffic") as Traffic
	var b: AiBoat = traffic.spawn_encounter(&"crossing_power_starboard", {"distance_m": 1000.0})
	assert_true(c.applies(), "a boat 1000 m off")
	_fog.set_active(true, true)
	assert_false(c.applies(), "not in fog (Rule 35 instead)")
	traffic.remove_boat(b)


func test_extra_signal_gets_a_hint() -> void:
	_set_motor(true, HALF_AHEAD)
	var c := _checker(ManoeuvreSignalChecker.new(), {"in_sight": true})
	_tick_to(c, 2.0, 0.1)
	c.on_event(&"sound", {"kind": &"two_short"})
	_tick_to(c, 45.0, 0.1)
	assert_eq(c.result, SkillChecker.Result.RUNNING)
	assert_has(_hints, "LEARN_MANOEUVRE_HINT_EXTRA")


# --- Cruise ---


func test_cruise_world_has_no_fog() -> void:
	Game.mode = &"cruise"
	var w: Node = _make_world()
	assert_null(w.get("fog"), "no fog overlay in Cruise")
	var wx: Weather = w.get("weather") as Weather
	_step(w, 1.0)
	assert_eq(wx.fog_overlay, 0.0, "Weather never uses a fog override")
	assert_false(wx.in_fog())
	w.free()
	Game.mode = &"learn"
