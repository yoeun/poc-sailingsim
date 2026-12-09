extends GutTest
## Ticket 57: the Learn screens with a gamepad alone: main menu > Learn > the course screen's tabs
## (LB / RB) > T1 > its brief > Start > pause > Retry, Quit lesson; the results card; the HUD
## lesson card; the certificate.

const MENU_SCENE := preload("res://ui/menus/main_menu.tscn")
const WORLD_SCENE := preload("res://world/world.tscn")
const PATH := "user://test_learn/screens_learn.json"

var _scenes: Array[String] = []
var _old_path: String
var _debug: bool
var _world: Node


func before_all() -> void:
	InputSetup.apply_defaults()
	_old_path = LearnProgress.path
	_debug = Game.debug_build


func after_all() -> void:
	LearnProgress.path = _old_path
	LearnProgress.load_file()
	Game.debug_build = _debug


func before_each() -> void:
	DirAccess.make_dir_recursive_absolute(PATH.get_base_dir())
	DirAccess.remove_absolute(PATH)
	LearnProgress.path = PATH
	LearnProgress.load_file()
	_scenes.clear()
	LearnProgress.change_scene = func(p: String) -> void: _scenes.append(p)
	Game.debug_build = true
	Settings.cfg.set_value("progress", "first_launch_done", true)


func after_each() -> void:
	if _world != null and is_instance_valid(_world):
		_world.free()
	_world = null
	LearnProgress.change_scene = Callable()
	LearnProgress.return_course = &""
	Game.mode = &"cruise"
	Game.pending_lesson = &""
	Clock.set_mode(&"cruise")
	Clock.paused = false
	InputRouter.reset()


func _joy(button: JoyButton) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.button_index = button
		ev.pressed = pressed
		Input.parse_input_event(ev)
		Input.flush_buffered_events()


func _focus() -> Control:
	return get_viewport().gui_get_focus_owner()


func _focus_to(id: String, dir: JoyButton = JOY_BUTTON_DPAD_DOWN) -> void:
	for i: int in 12:
		if _focus() != null and _focus().name == id:
			return
		_joy(dir)
	assert_eq(_focus().name if _focus() != null else "", id, "focus reaches " + id)


func test_menu_to_course_screen_to_t1() -> void:
	var m := MENU_SCENE.instantiate() as MainMenu
	m.background_enabled = false
	m.capture_loading_bg = false
	m.change_scene = func(_p: String) -> void: pass
	add_child_autofree(m)
	await wait_process_frames(2)
	_focus_to("learn")
	_joy(JOY_BUTTON_A)
	var cs := m.screen as CourseScreen
	assert_not_null(cs, "A on Learn opens the course screen")
	assert_eq(cs.tabs, [&"keelboat", &"coastal", &"test"] as Array[StringName], "test tab in debug")
	assert_eq(cs.list.ids().size(), 9, "the Keelboat lessons")
	assert_false((cs.list.item(&"K1") as Button).disabled, "ticket 64's lessons are playable")
	_joy(JOY_BUTTON_RIGHT_SHOULDER)
	assert_eq(cs.course, &"coastal")
	var kids: Array[StringName] = LearnProgress.course_data(&"coastal").children_of(&"C13")
	assert_eq(kids.size(), 9, "C13's nine scenarios")
	assert_eq(cs.list.ids().size(), 15 + kids.size(), "the lessons and C13's sub-list")
	var at: int = cs.list.ids().find(&"C13")
	assert_eq(cs.list.ids().slice(at + 1, at + 1 + kids.size()), kids, "children under C13")
	assert_string_starts_with(
		(cs.list.item(kids[0]) as Button).text, "        ", "the sub-list is indented"
	)
	_joy(JOY_BUTTON_RIGHT_SHOULDER)
	assert_eq(cs.course, &"test")
	assert_eq(CourseScreen.header_text(&"test"), "0 of 1 lessons passed")
	await wait_process_frames(1)
	assert_eq(_focus(), cs.list.item(&"T1"))
	_joy(JOY_BUTTON_A)
	assert_eq(_scenes, [LearnProgress.WORLD_LOADING_SCENE] as Array[String], "T1 opens")
	assert_eq(Game.mode, &"learn")
	assert_eq(Game.pending_lesson, &"T1")
	_joy(JOY_BUTTON_B)
	assert_null(m.screen, "B goes back")


func test_test_course_hidden_without_debug() -> void:
	Game.debug_build = false
	assert_false(CourseScreen.visible_courses().has(&"test"))


func test_course_screen_reopens_after_a_lesson() -> void:
	LearnProgress.return_course = &"coastal"
	var m := MENU_SCENE.instantiate() as MainMenu
	m.background_enabled = false
	m.capture_loading_bg = false
	add_child_autofree(m)
	assert_true(m.screen is CourseScreen)
	assert_eq((m.screen as CourseScreen).course, &"coastal")


func _lesson_world() -> Node:
	Game.mode = &"learn"
	Game.pending_lesson = &"T1"
	_world = WORLD_SCENE.instantiate()
	add_child(_world)
	return _world


func test_gamepad_brief_start_pause_retry_quit() -> void:
	var w: Node = _lesson_world()
	var r: LessonRunner = w.get("lesson_runner")
	await wait_process_frames(2)
	assert_not_null(r.brief, "the brief shows")
	assert_true(Clock.paused, "clocks stopped under the brief")
	assert_eq(_focus(), r.brief.start_button)
	_joy(JOY_BUTTON_A)
	assert_eq(r.phase, LessonRunner.Phase.RUNNING, "A starts")
	assert_false(Clock.paused)
	var card: LessonCard = r.card
	assert_eq(card.row_count(), 2, "the checklist")
	assert_string_contains(card.title_text(), "T1")
	var hud: Hud = w.call("hud")
	assert_string_contains(hud.mode_chip.plain_text(), "T1")
	var pm: PauseMenu = w.call("pause_menu")
	_joy(JOY_BUTTON_START)
	assert_true(pm.is_open(), "Menu opens the pause menu")
	_focus_to("retry")
	_joy(JOY_BUTTON_A)
	await wait_process_frames(1)
	assert_eq(_focus().name, "no", "Restart this lesson? asks first")
	_focus_to("yes")
	_joy(JOY_BUTTON_A)
	assert_eq(_scenes, [LearnProgress.WORLD_LOADING_SCENE] as Array[String], "Retry")
	_joy(JOY_BUTTON_START)
	assert_true(pm.is_open())
	_focus_to("brief")
	_joy(JOY_BUTTON_A)
	assert_true(pm.overlay is BriefScreen, "Brief from the pause menu")
	assert_null((pm.overlay as BriefScreen).start_button, "only Close")
	await wait_process_frames(1)
	_joy(JOY_BUTTON_A)
	assert_null(pm.overlay, "Close")
	await wait_process_frames(1)
	_focus_to("quit_lesson", JOY_BUTTON_DPAD_UP)
	_joy(JOY_BUTTON_A)
	await wait_process_frames(1)
	_focus_to("yes")
	_joy(JOY_BUTTON_A)
	assert_eq(_scenes.back(), LearnProgress.MAIN_MENU_SCENE, "Quit lesson: the course screen")


func test_results_card_on_fail_and_pass() -> void:
	var w: Node = _lesson_world()
	var r: LessonRunner = w.get("lesson_runner")
	r.start_exercise()
	SimRunner.new(w).run_for(3.0)
	Events.grounded.emit(0.3)
	await wait_process_frames(2)
	assert_not_null(r.results)
	assert_eq(r.results.button_ids(), [&"retry", &"brief", &"lessons"] as Array[StringName])
	assert_eq(r.results.title_label.text, "Not yet")
	assert_eq(r.results.reason_label.text, "You ran aground")
	assert_not_null(r.replay_view, "the replay plays behind it")
	assert_eq(_focus(), r.results.buttons[&"retry"])
	_joy(JOY_BUTTON_Y)
	await wait_process_frames(1)
	_joy(JOY_BUTTON_B)
	await wait_process_frames(1)
	_joy(JOY_BUTTON_B)
	assert_eq(_scenes, [LearnProgress.MAIN_MENU_SCENE] as Array[String], "B: Lessons")
	_world.free()
	w = _lesson_world()
	r = w.get("lesson_runner")
	r.start_exercise()
	r.checker.complete_step(0)
	r.checker.complete_step(1)
	await wait_process_frames(2)
	assert_true(r.passed)
	assert_not_null(r.certificate, "the only test lesson passed: its certificate first")
	_joy(JOY_BUTTON_A)
	await wait_process_frames(1)
	assert_not_null(r.results)
	assert_eq(r.results.title_label.text, "Passed")
	assert_eq(
		r.results.button_ids(),
		[&"retry", &"lessons"] as Array[StringName],
		"no next after the last"
	)
	assert_eq(LearnProgress.certificate_date(&"test"), Time.get_date_string_from_system())
