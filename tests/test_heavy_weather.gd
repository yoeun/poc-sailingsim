extends GutTest
## Issue #71: the storm jib label, the overpowered warning, the polar clamp, the squall-reef
## checker, auto-sail's storm jib, the hurricane rules (warning lead, banner, tow, docked, Learn,
## the shelter run) and the knockdown limit (no runaway heel with bare poles in a hurricane).

const KN: float = 0.514444
const H: float = 3600.0
const DT: float = 1.0 / 60.0
const CONFIG_PATH: String = "res://data/boats/sloop32_physics.tres"
const HUD_SCENE := preload("res://ui/hud/hud.tscn")
const WORLD_SCENE: String = "res://world/world.tscn"
const SEED: int = 7

var _clock: Dictionary
var _rate: float
var _wind: Wind
var _mode: StringName
var _amp: float
var _messages: Array[String] = []
var _cfg: BoatConfig


class StubBoat:
	extends Node
	var physics: BoatPhysics
	var controls: BoatControls
	var motor: Motor
	var anchor: Anchor
	var autopilot: Autopilot


func before_all() -> void:
	_cfg = load(CONFIG_PATH) as BoatConfig


func before_each() -> void:
	_clock = Clock.to_dict()
	_rate = Clock.day_rate
	_wind = Wind.main
	_mode = Game.mode
	_amp = Waves.cfg().amp_scale
	Game.mode = &"cruise"
	Clock.paused = false
	Clock.passage_factor = 1
	Clock.day_rate = 12.0
	Clock.game_time = 8.0 * H
	Clock.sim_time = 0.0
	Waves.cfg().amp_scale = 0.0
	Waves.time = 0.0
	_messages.clear()
	Events.message.connect(_on_message)


func after_each() -> void:
	Events.message.disconnect(_on_message)
	Clock.from_dict(_clock)
	Clock.day_rate = _rate
	Wind.main = _wind
	Game.mode = _mode
	Waves.cfg().amp_scale = _amp
	Seabed.depth_override = Callable()


func _on_message(text: String, _kind: StringName) -> void:
	_messages.append(text)


func _stub_boat() -> StubBoat:
	var b := StubBoat.new()
	var p := BoatPhysics.new(_cfg)
	p.visuals = false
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


func _heavy(b: StubBoat) -> HeavyWeather:
	var hw := HeavyWeather.new()
	hw.physics = b.physics
	hw.controls = b.controls
	hw.autopilot = b.autopilot
	add_child_autofree(hw)
	return hw


# --- storm jib ---


func test_storm_jib_rule_and_jib_box_label() -> void:
	assert_true(HeavyWeather.is_storm_jib(0.25))
	assert_true(HeavyWeather.is_storm_jib(0.1))
	assert_false(HeavyWeather.is_storm_jib(0.3))
	assert_false(HeavyWeather.is_storm_jib(0.0), "furled away is no jib at all")
	Seabed.depth_override = func(_p: Vector2) -> float: return 7.0
	var b := _stub_boat()
	var hud := HUD_SCENE.instantiate() as Hud
	hud.boat = b
	hud.screen_override = Vector2(1280.0, 800.0)
	add_child_autofree(hud)
	b.physics.jib_furl = 0.25
	hud.set_text_scale(1.0)
	assert_eq(hud.jib_box.rows[0][0], tr("HUD_STORM_JIB"), "furl 0.25: Storm jib")
	b.physics.jib_furl = 0.3
	hud.set_text_scale(1.0)
	assert_eq(hud.jib_box.rows[0][0], tr("HUD_JIB"), "furl 0.3: Jib")
	var hw := _heavy(b)
	b.physics.jib_furl = 0.2
	assert_true(hw.storm_jib())


# --- overpowered ---


func test_overpowered_within_6_s_hand_sailing_at_24_kn() -> void:
	Wind.main = Wind.new(SEED, 0.0, 24.0 * KN, 0.0)
	var b := _stub_boat()
	var hw := _heavy(b)
	var p: BoatPhysics = b.physics
	var states: Array[bool] = []
	hw.overpowered.connect(func(on: bool) -> void: states.append(on))
	p.heading = deg_to_rad(45.0)  # close-hauled, wind from starboard
	p.u = 5.0 * KN
	p.heel = deg_to_rad(25.0)  # already sailing, heeled, when the 24 kn arrive
	p.main_sheet = 0.1  # sheets trimmed in for close-hauled (hard in stalls the main)
	p.jib_sheet = 0.1
	var seen_at: float = -1.0
	for i in roundi(8.0 / DT):
		p.heading = deg_to_rad(45.0)  # the helmsman holds the course
		p.yaw_rate = 0.0
		p.step(DT)
		hw.tick(DT)
		if seen_at < 0.0 and _messages.has(tr("MSG_OVERPOWERED")):
			seen_at = float(i + 1) * DT
	gut.p("Overpowered after %.2f s (heel %.1f deg)" % [seen_at, rad_to_deg(p.heel)])
	assert_between(seen_at, 5.0, 6.0, "Overpowered appears within 6 s")
	assert_eq(states, [true], "overpowered(true) once")
	assert_eq(_messages.count(tr("MSG_OVERPOWERED")), 1, "at most every 30 s")


func test_overpowered_quiet_under_auto_sail_and_knockdown_alarm() -> void:
	Wind.main = Wind.new(SEED, 0.0, 10.0 * KN, 0.0)
	var b := _stub_boat()
	var hw := _heavy(b)
	b.autopilot.enabled = true
	b.physics.heel = deg_to_rad(35.0)
	for i in 600:
		hw.tick(DT)
	assert_false(_messages.has(tr("MSG_OVERPOWERED")), "auto-sail eases and reefs itself")
	b.autopilot.enabled = false
	b.physics.heel = deg_to_rad(42.0)
	hw.tick(DT)
	hw.tick(DT)
	assert_eq(_messages.count(tr("MSG_KNOCKDOWN_RISK")), 1, "Knockdown risk! once")
	b.physics.heel = deg_to_rad(20.0)
	hw.tick(DT)
	b.physics.heel = deg_to_rad(-41.0)
	hw.tick(DT)
	assert_eq(_messages.count(tr("MSG_KNOCKDOWN_RISK")), 2, "again after coming back up")


# --- polar ---


func test_polar_clamped_above_20_kn() -> void:
	for twa: float in [45.0, 60.0, 90.0, 135.0, 180.0]:
		assert_eq(Polars.speed_kn(30.0, twa), Polars.speed_kn(20.0, twa), "TWA %d" % twa)
	assert_eq(Polars.best_upwind_twa(30.0), Polars.best_upwind_twa(20.0))


# --- squall reef ---


## A Squalls layer on an 18 kn northerly, the boat (main up) at the origin facing the wind, a
## cell 2 km upwind. Ticks until the boat is inside it; reef_at_s >= 0 reefs by hand then.
func _squall_run(reef_at_s: float) -> bool:
	Wind.main = Wind.new(SEED, 0.0, 18.0 * KN, 0.0)
	var sq := Squalls.new()
	sq.visuals_on = false
	add_child_autofree(sq)
	sq.setup(Wind.main)
	sq.boat_pos = Vector2.ZERO
	sq.boat_heading = 0.0
	var cell: SquallCell = sq.spawn_now(2000.0)
	var b := _stub_boat()
	var checker := SquallReefChecker.new()
	checker.setup(null, {}, &"logbook")
	var old_path: String = LearnProgress.path
	LearnProgress.path = "user://test_learn/heavy_weather_learn.json"  # never the player's file
	DirAccess.make_dir_recursive_absolute("user://test_learn")
	DirAccess.remove_absolute(LearnProgress.path)
	LearnProgress.load_file()
	var ticks: Array[StringName] = []
	checker.ticked.connect(func(id: StringName) -> void: ticks.append(id))
	var dt: float = 0.1
	var t: float = 0.0
	var entered_at: float = -1.0
	var asked: bool = false
	while t < 900.0:
		sq.tick(dt)
		if reef_at_s >= 0.0 and t >= reef_at_s and not asked:
			asked = true
			b.controls.cmd_reef_in()
		b.controls.tick(dt)
		checker.judge(sq, Vector2.ZERO, b.controls, true)
		if entered_at < 0.0 and Vector2.ZERO.distance_to(cell.center) <= cell.radius:
			entered_at = t
		t += dt
		if entered_at >= 0.0 and t > entered_at + 30.0:
			break
	assert_true(cell.warned, "the warning was given for the cell ahead")
	assert_gt(entered_at, 0.0, "the gust front reached the boat")
	gut.p("front at %.0f s, reef %d at the end" % [entered_at, b.controls.reef])
	assert_eq(LearnProgress.is_ticked(SquallReefChecker.SKILL_ID), not ticks.is_empty(), "logbook")
	LearnProgress.path = old_path
	LearnProgress.load_file()
	return ticks == [SquallReefChecker.SKILL_ID]


func test_squall_reef_ticks_only_when_reefed_before_the_front() -> void:
	assert_true(_squall_run(20.0), "reef 1 by hand before the front: squall_reef")
	assert_false(_squall_run(-1.0), "no reef: nothing")
	assert_false(_squall_run(240.0), "reefed after the front (at 228 s): nothing")


func test_auto_reef_does_not_tick() -> void:
	var b := _stub_boat()
	var checker := SquallReefChecker.new()
	checker.setup(null, {}, &"logbook")
	b.controls.cmd_reef_in()
	for i in 80:
		b.controls.tick(0.1)
		checker.judge(null, Vector2.ZERO, b.controls, false)
	assert_eq(b.controls.reef, 1)
	var sq := Squalls.new()
	sq.visuals_on = false
	add_child_autofree(sq)
	var c := SquallCell.new()
	c.center = Vector2.ZERO
	c.warned = true
	sq.cells.append(c)
	checker.judge(sq, Vector2.ZERO, b.controls, false)
	assert_false(checker.passed, "a reef auto-sail made does not count")


# --- auto-sail storm jib ---


func test_auto_sail_storm_jib_rule() -> void:
	var ac: AutoConfig = load("res://data/auto_config.tres") as AutoConfig
	assert_eq(AutoHeavy.jib_target(26.0, 1, 1.0, ac), 1.0, "reef 1: full jib")
	assert_eq(AutoHeavy.jib_target(24.0, 2, 1.0, ac), ac.jib_half_furl_at_reef2, "reef 2, 24 kn")
	assert_eq(AutoHeavy.jib_target(26.0, 2, 0.5, ac), 0.25, "over 25 kn: the storm jib")
	assert_eq(AutoHeavy.jib_target(24.0, 2, 0.25, ac), 0.25, "stays storm jib down to 23 kn")
	assert_eq(AutoHeavy.jib_target(22.0, 2, 0.25, ac), ac.jib_half_furl_at_reef2, "under 23 kn")


# --- knockdown ---


func test_bare_poles_beam_on_in_a_hurricane_never_runs_away() -> void:
	Wind.main = Wind.new(SEED, 0.0, 75.0 * KN, 1.5)
	var p := BoatPhysics.new(_cfg)
	p.visuals = false
	p.main_hoist = 0.0
	p.jib_furl = 0.0
	p.heading = PI / 2.0
	var mx: float = 0.0
	for i in roundi(600.0 / DT):
		Wind.main.step(DT)
		p.heading = PI / 2.0  # pinned beam-on, the worst case
		p.yaw_rate = 0.0
		p.step(DT)
		mx = maxf(mx, absf(rad_to_deg(p.heel)))
	gut.p("max heel %.1f deg, final %.1f" % [mx, rad_to_deg(p.heel)])
	assert_true(is_finite(p.heel) and is_finite(p.u) and is_finite(p.v), "no NaN")
	assert_lte(mx, _cfg.knockdown_heel_deg + 1e-3, "never past the knockdown")
	assert_lt(absf(rad_to_deg(p.heel)), 45.0, "back up after the gusts")


func test_knockdown_limit_stops_the_roll() -> void:
	Wind.main = Wind.new(SEED, 0.0, 0.0, 0.0)
	var p := BoatPhysics.new(_cfg)
	p.visuals = false
	p.heel = deg_to_rad(80.0)
	p.heel_rate = 3.0  # rolling over fast
	for i in 30:
		p.step(DT)
		assert_lte(rad_to_deg(p.heel), _cfg.knockdown_heel_deg + 1e-3)
	for i in roundi(20.0 / DT):
		p.step(DT)
	assert_lt(absf(rad_to_deg(p.heel)), 5.0, "the righting arm brings her back up")


# --- hurricane rules ---


func test_hurricane_warned_24_h_ahead_and_never_in_learn() -> void:
	var cfg: WeatherConfig = (load(Weather.CONFIG_PATH) as WeatherConfig).duplicate()
	cfg.mix = {&"sunny": 0.3, &"rain": 0.2, &"stormy": 0.2, &"hurricane": 0.3}
	cfg.no_hurricane_days = 0
	for mode: StringName in [&"cruise", &"learn"]:
		Game.mode = mode
		Clock.game_time = 8.0 * H
		var w := Weather.new()
		w.config = cfg
		add_child_autofree(w)
		var leads: Array[float] = []
		w.hurricane_warning.connect(func(at: float) -> void: leads.append(at - Clock.game_time))
		w.setup(1234)
		var hurricanes: int = 0
		for i in 300:
			Clock.game_time = float(w.plan.steps[0]["at_game_time"])
			w.tick(0.0)
			if w.target.id == &"hurricane":
				hurricanes += 1
		w.force_hurricane_warning()
		if mode == &"learn":
			assert_eq(hurricanes, 0, "Learn never has a hurricane")
			assert_eq(leads.size(), 0, "nor its warning (even forced)")
		else:
			assert_gt(hurricanes, 0)
			for lead: float in leads.slice(1, leads.size() - 1):  # the first came with setup
				assert_true(lead >= 21.0 * H - 1e-3, "warned %.1f h ahead" % (lead / H))
			assert_true(leads[-1] >= 21.0 * H, "forced: the plan's last step")


func test_banner_time_left() -> void:
	var w := Weather.new()
	add_child_autofree(w)
	w.setup(1234)
	w.warning_at = Clock.game_time + 6.5 * H
	var banner := ShelterBanner.new()
	add_child_autofree(banner)
	assert_true(banner.wanted(), "shows when not docked")
	assert_eq(banner.label(), tr("BANNER_SEEK_SHELTER") + " · " + tr("BANNER_HURRICANE_IN") % 7)
	Events.docked.emit(&"x")
	assert_false(banner.wanted(), "docked: no banner")
	Events.cast_off.emit()


## A World in open water with one test dock 2 km east (as tests/test_tow.gd).
func _world() -> Node:
	Clock.paused = true
	var world: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	world.set("region_path", "")
	add_child_autofree(world)
	await wait_process_frames(1)
	var tow: Tow = world.get("tow")
	tow.fade = null
	var dock := DockData.new()
	dock.id = &"test_dock"
	dock.berths.assign([Transform3D(Basis(Vector3.UP, -PI / 2.0), Vector3(2000.0, 0.0, 0.0))])
	tow.docks.assign([dock])
	Wind.main.set_now(0.0, 10.0 * KN, 0.0)
	return world


func test_hurricane_anchored_free_tow_docked_stays() -> void:
	var world: Node = await _world()
	var tow: Tow = world.get("tow")
	var boat: PlayerBoat = world.call("boat")
	var towed: Array = []
	var on_towed := func(id: StringName, _c: float, free: bool) -> void: towed.append([id, free])
	Events.towed.connect(on_towed)
	boat.anchor.state = Anchor.State.SET
	var w: Weather = world.get("weather")
	w.set_kind(&"hurricane")
	tow.tick(DT)
	assert_eq(towed, [[&"test_dock", true]], "anchored when it arrives: a free tow")
	towed.clear()
	assert_true(tow.is_docked())
	var berth: Vector2 = boat.physics.pos
	w.set_kind(&"sunny")
	w.set_kind(&"hurricane")
	tow.tick(DT)
	Events.towed.disconnect(on_towed)
	assert_eq(towed, [], "docked: stays docked")
	assert_eq(boat.physics.pos, berth, "docked: the boat stays at the berth")
	assert_true(world.call("can_skip"), "docked: skip time works")
	assert_eq(world.call("_check_stormy"), "", "and the storm does not stop it")


func test_auto_sail_runs_for_shelter_in_a_hurricane() -> void:
	var world: Node = await _world()
	var hw: HeavyWeather = world.get("heavy_weather")
	var boat: PlayerBoat = world.call("boat")
	var w: Weather = world.get("weather")
	w.target = w.kind(&"hurricane")  # Hurricane conditions, no tow yet (cast off in it)
	boat.autopilot.toggle()
	boat.autopilot.set_destination(Vector2(0.0, -5000.0), &"point")
	hw.tick(DT)
	assert_eq(boat.autopilot.destination_kind, &"dock")
	assert_eq(boat.autopilot.destination_id, &"test_dock")
	assert_has(_messages, tr("MSG_AUTO_SHELTER") % "test_dock")
	boat.autopilot.set_destination(Vector2(0.0, -5000.0), &"point")
	hw.tick(DT)
	assert_eq(boat.autopilot.destination_kind, &"point", "once: the player may choose again")
