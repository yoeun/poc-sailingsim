extends GutTest
## Ticket 57: LessonRunner with the test lesson T1 (headless): a pass by a scripted helmsman,
## every common fail rule, the brief and finish freezes, auto-sail staying off, the same seed on
## a retry, the lesson menu hooks and the pause menu items.

const DT: float = 1.0 / 60.0
const PATH := "user://test_learn/runner_learn.json"

var _h: LessonHarness
var _old_path: String
var _messages: Array[String] = []


func before_all() -> void:
	_old_path = LearnProgress.path


func after_all() -> void:
	LearnProgress.path = _old_path
	LearnProgress.load_file()


func before_each() -> void:
	DirAccess.make_dir_recursive_absolute(PATH.get_base_dir())
	DirAccess.remove_absolute(PATH)
	LearnProgress.path = PATH
	LearnProgress.load_file()
	_h = LessonHarness.new(self)
	_messages.clear()
	Events.message.connect(_on_msg)


func after_each() -> void:
	Events.message.disconnect(_on_msg)
	T1Pilot.release()
	_h.free_world()
	LearnProgress.change_scene = Callable()
	Game.mode = &"cruise"
	Game.pending_lesson = &""
	Clock.set_mode(&"cruise")
	Clock.paused = false
	InputRouter.reset()


func _on_msg(t: String, _k: StringName) -> void:
	_messages.append(t)


func _physics() -> BoatPhysics:
	return (_h.world.call(&"boat") as PlayerBoat).physics


func _ticks(n: int) -> void:
	for i: int in n:
		_h.runner.tick(DT)


func test_scripted_helmsman_passes_and_records_the_pass() -> void:
	_h.build(&"T1")
	var pilot := T1Pilot.new(_physics())
	var r: LessonRunner = _h.runner
	var done: bool = _h.sim.run_until(
		func() -> bool:
			pilot.tick(r.time_used())
			return r.phase == LessonRunner.Phase.FINISHED,
		120.0
	)
	assert_true(done, "finished")
	assert_true(r.passed, "passed: " + r.reason_text())
	assert_eq(r.checker.done_count(), 2)
	assert_true(LearnProgress.is_passed(&"T1"), "the pass is recorded")
	assert_almost_eq(LearnProgress.best_time(&"T1"), r.finish_time_s, 1e-6)


func _expect_fail(reason: String) -> void:
	assert_eq(_h.runner.phase, LessonRunner.Phase.FINISHED, "finished: " + reason)
	assert_false(_h.runner.passed)
	assert_eq(_h.runner.reason_text(), reason)


func test_hard_touch() -> void:
	_h.build(&"T1")
	Events.hull_contact.emit(0.2, false, 0.0)
	assert_eq(_h.runner.phase, LessonRunner.Phase.RUNNING, "a soft touch is fine")
	Events.hull_contact.emit(0.4, true, 0.0)
	_expect_fail("Hard touch at 0.4 m/s: come in slower")


func test_grounding_and_collision() -> void:
	_h.build(&"T1")
	Events.grounded.emit(0.1)
	_expect_fail("You ran aground")
	_h.build(&"T1")
	Events.boat_contact.emit(&"ai_1", 0.5)
	_expect_fail("You hit another boat")


func test_grounding_off_for_one_lesson() -> void:
	_h.build(&"T1")
	_h.runner.rules.grounding_fails = false  # ticket 64: C13's grounding scenario
	Events.grounded.emit(0.1)
	assert_eq(_h.runner.phase, LessonRunner.Phase.RUNNING, "grounding is not a fail there")


func test_crash_jibe() -> void:
	_h.build(&"T1")
	var p: BoatPhysics = _physics()
	p.main_sheet = 0.4
	p.boom_crossed.emit(2.0)
	assert_eq(_h.runner.phase, LessonRunner.Phase.RUNNING, "sheet 0.4: no fail")
	p.main_sheet = 0.6
	p.boom_crossed.emit(2.0)
	_expect_fail("Crash jibe: sheet the main in before the boom crosses")


func test_knockdown() -> void:
	_h.build(&"T1")
	var p: BoatPhysics = _physics()
	p.heel = deg_to_rad(36.0)
	_ticks(174)  # 2.9 s
	assert_eq(_h.runner.phase, LessonRunner.Phase.RUNNING, "not after 2.9 s")
	_ticks(6)
	_expect_fail("Knocked down: ease the sheets or reef earlier")


func test_time_limit() -> void:
	_h.build(&"T1")
	_h.runner.started_sim_time = Clock.sim_time - 179.0
	_h.sim.run_for(0.9)
	assert_eq(_h.runner.phase, LessonRunner.Phase.RUNNING)
	_h.sim.run_for(0.2)
	_expect_fail("Out of time")


func _irons(n: int) -> void:
	var p: BoatPhysics = _physics()
	for i: int in n:
		p.stw = 0.0
		p.twa = 0.0
		p.heel = 0.0
		Clock.sim_time += DT
		_h.runner.tick(DT)


func test_irons_hint_or_fail() -> void:
	_h.build(&"T1")
	_irons(15 * 60 + 2)
	assert_eq(_h.runner.phase, LessonRunner.Phase.RUNNING, "irons_fails off: no fail")
	assert_true(_messages.has("In irons: back the jib to get out"), "the hint")
	_h.build(&"T1")
	_h.runner.rules.irons_fails = true
	_irons(14 * 60)
	assert_eq(_h.runner.phase, LessonRunner.Phase.RUNNING)
	_irons(60 + 2)
	_expect_fail("Stuck in irons for 15 s")


func test_no_irons_lying_to_a_dock_or_under_bare_poles() -> void:
	_h.build(&"T1")
	_h.runner.rules.irons_fails = true
	var b: PlayerBoat = _h.world.call(&"boat")
	b.controls.lying_to = true  # ticket 58: secured or moored, head to wind on purpose
	_irons(20 * 60)
	assert_eq(_h.runner.phase, LessonRunner.Phase.RUNNING, "lying to: no irons")
	b.controls.lying_to = false
	_physics().main_hoist = 0.0
	_physics().jib_furl = 0.0
	_irons(20 * 60)
	assert_eq(_h.runner.phase, LessonRunner.Phase.RUNNING, "no sail set: no irons")


func test_frozen_under_the_brief_and_after_finishing() -> void:
	_h.build(&"T1", false)
	assert_eq(_h.runner.phase, LessonRunner.Phase.BRIEF)
	var p: BoatPhysics = _physics()
	var pos: Vector2 = p.pos
	var t: float = Clock.sim_time
	_h.sim.run_for(1.0)
	assert_eq(p.pos, pos, "boat frozen under the brief")
	assert_eq(Clock.sim_time, t, "clock frozen under the brief")
	_h.runner.start_exercise()
	_h.sim.run_for(1.0)
	assert_ne(p.pos, pos, "moving after Start")
	Events.grounded.emit(0.2)
	pos = p.pos
	t = Clock.sim_time
	_h.sim.run_for(1.0)
	assert_eq(p.pos, pos, "boat frozen after finishing")
	assert_eq(Clock.sim_time, t, "clock frozen after finishing")
	assert_false((_h.world.call(&"boat") as PlayerBoat).controls.input_enabled, "input ignored")


func test_auto_sail_stays_off() -> void:
	_h.build(&"T1")
	var ap: Autopilot = (_h.world.call(&"boat") as PlayerBoat).autopilot
	assert_false(ap.enabled)
	assert_false(ap.auto_anchor)
	InputRouter.command.emit(&"auto_toggle")  # L3
	assert_false(ap.enabled, "L3 does nothing in Learn")


func test_start_state() -> void:
	_h.build(&"T1")
	_h.sim.run_for(DT)
	var p: BoatPhysics = _physics()
	assert_almost_eq(rad_to_deg(p.twa), 45.0, 3.0, "close-hauled on starboard")
	assert_almost_eq(Wind.main.base_speed, 10.0 * 0.514444, 1e-6)
	assert_true(Weather.main.locked)
	var rig: CameraRig = _h.world.get_node("CameraRig") as CameraRig
	assert_eq(rig.view_mode, CameraRig.ViewMode.FIRST_PERSON, "lessons start in first person")
	assert_eq(Clock.day_rate, 1.0, "Learn day rate")
	assert_null(_h.world.get("autosave"), "Learn never autosaves")


func _wind_at_30() -> float:
	_h.build(&"T1")
	_h.sim.run_for(30.0)
	return Wind.main.speed_from_at(_physics().pos).x


func test_retry_same_seed() -> void:
	var scenes: Array[String] = []
	LearnProgress.change_scene = func(s: String) -> void: scenes.append(s)
	var a: float = _wind_at_30()
	_h.runner.retry()
	assert_eq(scenes, [LearnProgress.WORLD_LOADING_SCENE] as Array[String], "retry reloads")
	assert_eq(Game.pending_lesson, &"T1", "with the same lesson")
	var b: float = _wind_at_30()
	assert_almost_eq(b, a, 1e-6, "same gusts")


func test_pause_menu_items_and_quit() -> void:
	var scenes: Array[String] = []
	LearnProgress.change_scene = func(s: String) -> void: scenes.append(s)
	_h.build(&"T1")
	var pm: PauseMenu = _h.world.call(&"pause_menu")
	pm.open()
	assert_eq(
		pm.item_ids(),
		(
			[&"resume", &"retry", &"brief", &"settings", &"controls", &"quit_lesson"]
			as Array[StringName]
		)
	)
	assert_false(bool(PauseMenu._registry[&"retry"].get("placeholder", false)), "the real Retry")
	pm.close()
	_h.runner.quit_lesson()
	assert_eq(scenes, [LearnProgress.MAIN_MENU_SCENE] as Array[String])
	assert_eq(LearnProgress.return_course, &"test", "back to the course screen")
	LearnProgress.return_course = &""
