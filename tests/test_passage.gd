extends GutTest
## Issue #80: passage mode. The sim_step loop at ×16 (clock, and the same end state as ×1 in
## the default region), the start refusals, and the stops: shoal on the route (and not 200 m to
## the side), arrival, squall, weather, B; the factor chips and the 3D view.

const WORLD_SCENE: String = "res://world/world.tscn"
const KN: float = 0.514444
const DT: float = 1.0 / 60.0
const PALM: StringName = &"palm_cay_dock"
const CALDER: StringName = &"port_calder_cargo"
const OPEN_DEPTH_M: float = 50.0
const SHOAL_R_M: float = 40.0

var _worlds: Array[Node] = []
var _mode: StringName
var _seed: String
var _clock: Dictionary
var _rate: float
var _stops: Array[StringName] = []


func before_each() -> void:
	_mode = Game.mode
	_seed = Game.seed_text
	_clock = Clock.to_dict()
	_rate = Clock.day_rate
	_stops.clear()
	Game.pending_load = {}


func after_each() -> void:
	for w: Node in _worlds:
		if is_instance_valid(w):
			w.free()
	_worlds.clear()
	Seabed.depth_override = Callable()
	InputRouter.reset()
	Game.mode = _mode
	Game.set_seed(_seed)
	Clock.from_dict(_clock)
	Clock.day_rate = _rate
	Clock.paused = false
	Clock.passage_factor = 1
	get_viewport().disable_3d = false


## A World with seed "1234" at 10:00, Sunny and locked: the default region, or open water
## (OPEN_DEPTH_M everywhere) with `region` false.
func _world(region: bool) -> Node:
	Game.set_seed("1234")
	Game.mode = &"cruise"
	InputRouter.reset()
	Clock.paused = false
	Clock.passage_factor = 1
	Clock.set_start(1, 10.0)
	if not region:
		Seabed.depth_override = func(_p: Vector2) -> float: return OPEN_DEPTH_M
	var w: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	w.set("region_path", RegionIndex.default_path() if region else "")
	add_child(w)
	w.set_physics_process(false)
	_worlds.append(w)
	TriangleRun.lock_weather(w, &"sunny")
	return w


func _drop(w: Node) -> void:
	_worlds.erase(w)
	w.free()


func _boat(w: Node) -> PlayerBoat:
	return w.call("boat")


func _passage(w: Node) -> Passage:
	var p: Passage = w.get("passage")
	p.stopped.connect(func(r: StringName) -> void: _stops.append(r))
	return p


## The wind and a sea fully built for it (Waves' sea state is static: the last test's would
## carry over and two runs would differ).
func _wind(from_deg: float, kn: float) -> void:
	var from: float = deg_to_rad(from_deg)
	Wind.main.set_now(from, kn * KN, 0.0)
	var wc: WaterConfig = Waves.cfg()
	Waves.sea_scale = clampf(
		pow(kn * KN / wc.ref_wind_mps, wc.wind_exponent), wc.sea_scale_min, wc.sea_scale_max
	)
	Waves.sea_dir = Vector2(sin(from + PI), -cos(from + PI))
	Waves.phase_anchor = _boat(_worlds[-1]).physics.pos


## Open water, wind from the east (a beam reach north), the boat at the origin heading north at
## 3 m/s with auto-sail on toward a point `dist` m north.
func _reach_north(dist: float) -> Node:
	var w: Node = _world(false)
	_wind(90.0, 12.0)
	var b: PlayerBoat = _boat(w)
	b.physics.pos = Vector2.ZERO
	b.physics.heading = 0.0
	b.physics.u = 3.0
	b.snap_visual()
	if not b.autopilot.enabled:
		b.autopilot.toggle()
	b.autopilot.set_destination(Vector2(0.0, -dist), &"point")
	return w


## Frames of World.sim_step until the passage stops (true) or max_frames ran out (false).
func _run_until_stop(w: Node, max_frames: int) -> bool:
	var p: Passage = w.get("passage")
	for i: int in max_frames:
		w.call("sim_step", DT)
		if not p.active:
			return true
	return false


# --- the loop ---


func test_clock_at_x16() -> void:
	var w: Node = _world(false)
	Clock.day_rate = 12.0  # #16: the default is 24 now; this case states its rate
	var sim0: float = Clock.sim_time
	var game0: float = Clock.game_time
	Clock.passage_factor = 16
	for i: int in 60:
		w.call("sim_step", DT)
	assert_almost_eq(Clock.sim_time - sim0, 16.0, 1e-6)
	assert_almost_eq(Clock.game_time - game0, 192.0, 1e-4)
	Clock.day_rate = 24.0
	game0 = Clock.game_time
	for i: int in 60:
		w.call("sim_step", DT)
	assert_almost_eq(Clock.game_time - game0, 384.0, 1e-4)


## Spec acceptance: 600 frames at ×16 end where 9,600 frames at ×1 end (bit for bit).
func test_same_result_as_x1() -> void:
	var ends: Array[Array] = []
	for run: int in 2:
		var w: Node = _world(true)
		var b: PlayerBoat = _boat(w)
		var start: Vector2 = FullChart.dock_target(CALDER, Vector2.ZERO)  # the marina entrance
		b.physics.pos = start
		b.physics.heading = deg_to_rad(57.0)
		b.snap_visual()
		_wind(75.0, 12.0)
		if not b.autopilot.enabled:
			b.autopilot.toggle()
		b.autopilot.set_destination(FullChart.dock_target(PALM, Vector2.ZERO), &"dock", PALM)
		Clock.passage_factor = 16 if run == 0 else 1
		for i: int in 600 if run == 0 else 9600:
			w.call("sim_step", DT)
		Clock.passage_factor = 1
		ends.append([b.physics.pos, b.physics.heading, Clock.sim_time, Clock.game_time, start])
		_drop(w)
	var a: Array = ends[0]
	var c: Array = ends[1]
	assert_gt((a[0] as Vector2).distance_to(a[4]), 100.0, "the boat sailed")
	assert_almost_eq((a[0] as Vector2).distance_to(c[0]), 0.0, 1e-6, "position")
	assert_almost_eq(float(a[1]), float(c[1]), 1e-6, "heading")
	assert_almost_eq(float(a[2]), 160.0, 1e-6, "sim_time")
	assert_almost_eq(float(a[2]), float(c[2]), 1e-6, "sim_time")
	assert_almost_eq(float(a[3]), float(c[3]), 1e-6, "game_time")


# --- starting ---


func test_start_refusals() -> void:
	var w: Node = _reach_north(3000.0)
	var p: Passage = _passage(w)
	var b: PlayerBoat = _boat(w)
	var ap: Autopilot = b.autopilot
	assert_eq(p.can_start(), "", "ready to go")
	Game.mode = &"learn"
	assert_eq(p.can_start(), tr("PASSAGE_NOT_HERE"))
	Game.mode = &"cruise"
	Clock.config.passage_allowed = false
	assert_eq(p.can_start(), tr("PASSAGE_NOT_HERE"))
	Clock.config.passage_allowed = true
	ap.clear_destination()
	assert_eq(p.can_start(), tr("PASSAGE_NO_DEST"))
	ap.set_destination(Vector2(0.0, -3000.0), &"point")
	ap.toggle()
	assert_eq(p.can_start(), tr("PASSAGE_NO_AUTO"))
	ap.toggle()
	var dk: DockingSequence = w.get("docking")
	dk.state = DockingSequence.State.DOCKED
	assert_eq(p.can_start(), tr("PASSAGE_CAST_OFF"))
	dk.state = DockingSequence.State.NONE
	b.anchor.state = Anchor.State.SET
	assert_eq(p.can_start(), tr("PASSAGE_RAISE_ANCHOR"))
	b.anchor.state = Anchor.State.UP
	var g: Grounding = w.get("grounding")
	g.state = Grounding.State.GROUNDED
	assert_eq(p.can_start(), tr("PASSAGE_AGROUND"))
	g.state = Grounding.State.AFLOAT
	var wx: Weather = w.get("weather")
	wx.set_kind_now(&"stormy")
	assert_eq(p.can_start(), tr("PASSAGE_TOO_ROUGH"))
	wx.set_kind_now(&"sunny")
	Seabed.depth_override = func(q: Vector2) -> float:
		return 8.0 if q.distance_to(Vector2(250.0, 0.0)) < 30.0 else OPEN_DEPTH_M
	assert_eq(p.can_start(), tr("PASSAGE_SHALLOW_NEAR"))
	Seabed.depth_override = func(_q: Vector2) -> float: return OPEN_DEPTH_M
	ap.set_destination(Vector2(0.0, -300.0), &"point")
	assert_eq(p.can_start(), tr("PASSAGE_CLOSE_DEST"))
	ap.set_destination(Vector2(0.0, -3000.0), &"point")
	dk.state = DockingSequence.State.APPROACHING
	assert_eq(p.can_start(), tr("PASSAGE_BUSY"))
	dk.state = DockingSequence.State.NONE
	assert_eq(p.can_start(), "")
	p.start()
	assert_true(p.active)


func test_refused_start_says_why() -> void:
	var w: Node = _reach_north(3000.0)
	var p: Passage = _passage(w)
	_boat(w).autopilot.toggle()
	p.start()
	assert_false(p.active)
	assert_eq(p.last_message, tr("PASSAGE_NO_AUTO"))
	assert_eq(Clock.passage_factor, 1)


func test_x_on_the_chart_starts_and_hides_3d() -> void:
	var w: Node = _reach_north(3000.0)
	var p: Passage = _passage(w)
	var fc: FullChart = w.get("full_chart")
	InputRouter.command.emit(&"passage")
	assert_false(p.active, "X does nothing with the chart closed")
	fc.open()
	InputRouter.command.emit(&"passage")
	assert_true(p.active)
	assert_eq(Clock.passage_factor, 8, "the default chip")
	assert_true(get_viewport().disable_3d, "3D hidden")
	assert_false(_boat(w).physics.visuals)
	assert_true(fc.is_open and fc.locked)
	assert_true((w.get("audio") as AudioDirector).passage, "ambience only")
	assert_eq(SaveRules.can_save(w), tr("SAVE_NO_PASSAGE"))
	InputRouter.command.emit(&"passage_factor_up")
	assert_eq(p.factor, 16)
	assert_eq(Clock.passage_factor, 16)
	InputRouter.command.emit(&"passage_factor_up")
	assert_eq(p.factor, 16, "16 is the top speed")
	for i: int in 3:
		InputRouter.command.emit(&"passage_factor_down")
	assert_eq(p.factor, 2)
	InputRouter.command.emit(&"passage_factor_down")
	assert_eq(p.factor, 2, "2 is the lowest")
	assert_true(p.row_chips.visible)
	assert_true(p.top_chip.visible)
	assert_eq(p.top_chip.factor_text(p.factor), "×2")


# --- stopping ---


func test_b_cancels() -> void:
	var w: Node = _reach_north(3000.0)
	var p: Passage = _passage(w)
	var fc: FullChart = w.get("full_chart")
	p.start()
	assert_true(p.active)
	w.call("sim_step", DT)
	InputRouter.command.emit(&"chart_close")
	assert_false(p.active)
	assert_eq(_stops, [&"cancel"] as Array[StringName])
	assert_false(fc.is_open, "chart closed")
	assert_false(fc.locked)
	assert_false(get_viewport().disable_3d, "3D shown")
	assert_true(_boat(w).physics.visuals)
	assert_eq(Clock.passage_factor, 1)
	assert_false((w.get("audio") as AudioDirector).passage)
	assert_eq(p.last_message, tr("PASSAGE_STOPPED"))
	assert_false(p.top_chip.visible and p.top_chip.is_visible_in_tree())


func test_shoal_beside_the_route_keeps_going() -> void:
	var w: Node = _reach_north(3000.0)
	var p: Passage = _passage(w)
	var shoal := Vector2(200.0, -900.0)
	Seabed.depth_override = func(q: Vector2) -> float:
		return 1.0 if q.distance_to(shoal) < SHOAL_R_M else OPEN_DEPTH_M
	p.set_factor(16)
	p.start()
	var b: BoatPhysics = _boat(w).physics
	for i: int in 2400:
		w.call("sim_step", DT)
		if not p.active or b.pos.y < shoal.y - 200.0:
			break
	assert_true(p.active, "still going past the shoal (%s)" % [_stops])
	assert_lt(b.pos.y, shoal.y - 200.0, "the boat passed the shoal")


func test_shoal_on_the_route_stops() -> void:
	var w: Node = _reach_north(3000.0)
	var p: Passage = _passage(w)
	var shoal := Vector2(0.0, -900.0)
	Seabed.depth_override = func(q: Vector2) -> float:
		return 1.0 if q.distance_to(shoal) < SHOAL_R_M else OPEN_DEPTH_M
	p.set_factor(16)
	p.start()
	assert_true(_run_until_stop(w, 2400), "stopped")
	assert_eq(_stops, [&"shoal"] as Array[StringName])
	var b: BoatPhysics = _boat(w).physics
	assert_gt(b.pos.distance_to(shoal), 250.0, "stopped before 250 m from it")
	assert_eq(Clock.passage_factor, 1)
	assert_eq(p.last_message, "Shallow water ahead")


func test_arrival() -> void:
	var w: Node = _reach_north(1200.0)
	var p: Passage = _passage(w)
	var ap: Autopilot = _boat(w).autopilot
	p.set_factor(16)
	p.start()
	assert_true(_run_until_stop(w, 2400), "stopped")
	assert_eq(_stops, [&"arrived"] as Array[StringName])
	var b: BoatPhysics = _boat(w).physics
	var step_m: float = b.world_velocity().length() * DT
	assert_lt(b.pos.distance_to(ap.destination), Passage.ARRIVE_M + step_m + 1e-3)
	assert_gt(b.pos.distance_to(ap.destination), Passage.ARRIVE_M - step_m - 1e-3)
	assert_true(ap.enabled, "auto-sail carries on at ×1")
	assert_eq(Clock.passage_factor, 1)
	assert_eq(p.last_message, tr("PASSAGE_ARRIVED") % tr("NAV_POINT"))


func test_squall_ahead_stops() -> void:
	var w: Node = _reach_north(3000.0)
	var p: Passage = _passage(w)
	p.start()
	w.call("sim_step", DT)
	assert_true(p.active)
	var sq: Squalls = w.get("squalls")
	var b: BoatPhysics = _boat(w).physics
	var c: SquallCell = sq.spawn_now(1200.0)
	c.center = b.pos + b.forward() * (1200.0 + c.radius)  # straight ahead, its edge 1,200 m off
	w.call("sim_step", DT)
	assert_eq(_stops, [&"squall"] as Array[StringName])
	assert_eq(p.last_message, tr("PASSAGE_SQUALL"))


func test_weather_turning_stormy_stops() -> void:
	var w: Node = _reach_north(3000.0)
	var p: Passage = _passage(w)
	p.start()
	w.call("sim_step", DT)
	(w.get("weather") as Weather).set_kind_now(&"stormy")
	w.call("sim_step", DT)
	assert_eq(_stops, [&"weather"] as Array[StringName])
	assert_eq(p.last_message, tr("PASSAGE_WEATHER"))


func test_auto_sail_off_and_alarm_stop() -> void:
	var w: Node = _reach_north(3000.0)
	var p: Passage = _passage(w)
	p.start()
	_boat(w).autopilot.toggle()
	w.call("sim_step", DT)
	assert_eq(_stops, [&"autosail_off"] as Array[StringName])
	_boat(w).autopilot.toggle()
	p.start()
	(w.get("grounding") as Grounding).state = Grounding.State.GROUNDED
	w.call("sim_step", DT)
	assert_eq(_stops[-1], &"alarm")
	assert_eq(p.last_message, tr("PASSAGE_ALARM") % tr("PASSAGE_ALARM_AGROUND"))
