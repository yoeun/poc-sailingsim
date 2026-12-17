class_name LearnSetup
extends RefCounted
## World's Learn setup from a LessonData (#82, "Learn world setup"): the clock and seed,
## the region, the locked weather and wind, the boat's start state (position, speed, sails,
## engine, anchor), auto-sail off with every assist, the camera view and the LessonRunner.
## Dock zones (#55), passage chips (#80), saving (#57), the tow (#81) and hurricanes (#71) already
## stay out of Learn by Game.mode.

const KN: float = 0.514444


## The lesson the World about to be built sets up: Learn mode with Game.pending_lesson set and
## its file present; else null (a Learn World without a lesson is a plain World: tests).
static func pending() -> LessonData:
	if Game.mode != &"learn" or Game.pending_lesson == &"":
		return null
	var l: LessonData = LearnProgress.lesson(Game.pending_lesson)
	return l if l != null and not l.menu_only else null


## Before the World builds: Learn clock (day rate 1, the lesson's hour), the fixed seed and the
## region file ("" = open water).
static func before_build(lesson: LessonData) -> String:
	Clock.set_mode(&"learn")
	Clock.set_start(0, lesson.time_of_day_h)
	Clock.passage_factor = 1
	Clock.warp_factor = 1  # #16
	Game.set_seed(lesson.seed)
	Game.new_game_options = {}
	Game.pending_load = {}
	if lesson.region == &"":
		return ""
	return RegionIndex.path_for(lesson.region)


## After every system is built: weather, wind, sea, boat, auto-sail, camera; then the runner
## (begin shows the brief with the clocks stopped). Returns the runner.
static func apply(world: Node, lesson: LessonData, show_ui: bool = true) -> LessonRunner:
	_apply_weather(world, lesson)
	var boat: PlayerBoat = world.call(&"boat") as PlayerBoat
	_apply_boat(boat, lesson)
	var md: ManualDocking = world.get(&"manual_docking") as ManualDocking
	if lesson.start_berth != &"" and md != null:  # #83
		md.place_at_berth(lesson.start_berth)
	var rig: CameraRig = world.get_node_or_null(^"CameraRig") as CameraRig
	if rig != null:
		var mode: CameraRig.ViewMode = CameraRig.ViewMode.FIRST_PERSON
		if lesson.view == &"boat_up":
			mode = CameraRig.ViewMode.BOAT_UP
		elif lesson.view == &"north_up":
			mode = CameraRig.ViewMode.NORTH_UP
		rig.set_view_mode(mode)
		rig.set(&"_snapped", false)
	var runner := LessonRunner.new()
	runner.name = "LessonRunner"
	runner.show_ui = show_ui
	world.add_child(runner)
	runner.begin(lesson)
	return runner


static func _apply_weather(world: Node, lesson: LessonData) -> void:
	var from_deg: float = lesson.start_wind_from_deg()
	var wx: Weather = world.get(&"weather") as Weather
	if wx != null:
		wx.set_kind_now(lesson.weather_kind, from_deg)
		wx.locked = true
	var fog: FogOverlay = world.get(&"fog") as FogOverlay
	if fog != null and lesson.fog:  # #87: a fog lesson starts in full fog
		fog.set_active(true, true)
		if wx != null:
			wx.tick(0.0)
	var from: float = deg_to_rad(from_deg)
	var tws: float = lesson.wind_kn * KN
	Wind.main.set_now(from, tws, lesson.gustiness)
	var wc: WaterConfig = Waves.cfg()
	Waves.sea_scale = clampf(
		pow(tws / wc.ref_wind_mps, wc.wind_exponent), wc.sea_scale_min, wc.sea_scale_max
	)
	Waves.sea_dir = Vector2(sin(from + PI), -cos(from + PI))


static func _apply_boat(boat: PlayerBoat, lesson: LessonData) -> void:
	var p: BoatPhysics = boat.physics
	if lesson.start_berth == &"":
		p.pos = lesson.start_position()
		p.heading = wrapf(deg_to_rad(lesson.start_heading()), 0.0, TAU)
	p.u = lesson.start_stw_kn * KN
	p.v = 0.0
	p.yaw_rate = 0.0
	p.heel = 0.0
	p.heel_rate = 0.0
	p.rudder = 0.0
	p.rudder_target = 0.0
	var up: bool = lesson.main_state == BoatControls.MainState.UP
	(
		boat
		. controls
		. from_dict(
			{
				"main_state": lesson.main_state,
				"reef": lesson.reef,
				"main_hoist": 1.0 if up else 0.0,
				"main_sheet": lesson.main_sheet,
				"jib_sheet": lesson.jib_sheet,
				"jib_furl": lesson.jib_furl,
				"furl_target": lesson.jib_furl,
			}
		)
	)
	p.boom = 0.0
	p.jib_angle = 0.0
	var m: Motor = boat.motor
	var step: int = clampi(lesson.throttle_step, 0, m.cfg.steps.size() - 1)
	(
		m
		. from_dict(
			{
				"state": Motor.State.RUNNING if lesson.engine_running else Motor.State.OFF,
				"step_index": step,
				"throttle": float(m.cfg.steps[step]) if lesson.engine_running else 0.0,
			}
		)
	)
	if boat.systems != null:  # #85: defaults, or the lesson's `systems` param (#89)
		boat.systems.apply_lesson(lesson.checker_params.get("systems", {}) as Dictionary)
	var ap: Autopilot = boat.autopilot
	if ap.enabled:
		ap.toggle()  # in Learn toggle() only turns it off
	ap.enabled = false
	ap.assist_helm = false
	ap.assist_trim = false
	ap.assist_reef = false
	ap.auto_anchor = false
	ap.hand_tasks.clear()
	ap.clear_destination()
	boat.controls.input_enabled = true
	m.input_enabled = true
	boat.snap_visual()
