class_name LessonRunner
extends Node
## Runs one Learn lesson in its World (ticket 57): child of the World in Learn mode. begin()
## builds the checker's steps and shows the brief (the clocks stop under it); start_exercise()
## starts the clocks; World.sim_step calls tick() at the end of every step: the checker, the
## common fail rules (CommonRules), the time limit and the 10 s replay buffer. The sailing events
## reach the rules first, then the checker. On a pass or a fail the clocks stop, input is
## ignored and the results card shows (over a top-down replay on a fail); a pass that completes
## the course shows the certificate first. The pause menu's Retry, Brief and Quit lesson items
## are this runner's. Debug builds: F7 records the player's input for lesson tests.

signal phase_changed(phase: Phase)

enum Phase { BRIEF, RUNNING, FINISHED }

const HINT_EVERY_S: float = 10.0
const LAYER: int = 30  # above the HUD (10), below the trade screen (40) and pause menu (50)
const BRIEF_SCENE := preload("res://ui/learn/brief_screen.tscn")
const CARD_SCENE := preload("res://ui/learn/lesson_card.tscn")
const RESULTS_SCENE := preload("res://ui/learn/results_card.tscn")
const CERTIFICATE_SCENE := preload("res://ui/learn/certificate_screen.tscn")
const RECORDINGS_DIR := "user://recordings/"
const PAUSE_IDS: Array[StringName] = [&"retry", &"brief", &"quit_lesson"]

var lesson: LessonData
var checker: SkillChecker
var rules: CommonRules
var phase: Phase = Phase.BRIEF
var started_sim_time: float = 0.0
var replay := ReplayBuffer.new()
## Build the brief, lesson card and results UI (LessonHarness turns it off for speed).
var show_ui: bool = true
var passed: bool = false
var reason_key: String = ""
var reason_args: Array = []
var finish_time_s: float = 0.0
var recording: InputRecording  # F7 (debug builds): the run being recorded, or null
var last_recording_path: String = ""

var world: Node
var card: LessonCard
var brief: BriefScreen
var results: ResultsCard
var certificate: CertificateScreen
var replay_view: ReplayView

var _layer: CanvasLayer
var _last_hint_t: float = -INF
var _connected: Array[Array] = []  # [signal, callable]
var _menus: bool = false  # holds the MENUS input context for a card


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _exit_tree() -> void:
	for c: Array in _connected:
		var s: Signal = c[0]
		if s.is_connected(c[1]):
			s.disconnect(c[1])
	_connected.clear()
	for id: StringName in PAUSE_IDS:
		PauseMenu.unregister_item(id)
	_set_menus(false)
	if InputRouter.recorder == recording and recording != null:
		InputRouter.recorder = null


## Called by World after the start state is applied: builds the checker (its steps), connects
## the events and shows the brief with the clocks stopped.
func begin(l: LessonData) -> void:
	lesson = l
	world = get_parent()
	checker = _make_checker()
	checker.finished.connect(_on_checker_finished)
	checker.hint.connect(show_hint)
	checker.quiz_requested.connect(_on_quiz_requested)
	checker.step_changed.connect(_on_step_changed)
	checker.setup(world, lesson.checker_params, &"learn")
	rules = CommonRules.new(self)
	_connect_events()
	_register_pause_items()
	phase = Phase.BRIEF
	Clock.paused = true
	if show_ui:
		_build_ui()
		open_brief(false)
	phase_changed.emit(phase)


func _make_checker() -> SkillChecker:
	var c: SkillChecker = null
	if lesson.checker != null:
		c = lesson.checker.new() as SkillChecker
	return c if c != null else SkillChecker.new()


## The brief's Start: the clocks run and the checker starts ticking.
func start_exercise() -> void:
	if phase != Phase.BRIEF:
		return
	_close_brief()
	Clock.paused = false
	started_sim_time = Clock.sim_time
	phase = Phase.RUNNING
	if recording != null:
		InputRouter.recorder = recording
	Events.lesson_started.emit(lesson.id)
	phase_changed.emit(phase)


## One sim step (World.sim_step, after every system): checker, common rules, time limit, replay.
func tick(dt: float) -> void:
	if phase != Phase.RUNNING:
		return
	checker.tick(world, dt)
	if phase != Phase.RUNNING:
		return
	var r: String = rules.tick(world, dt)
	if r != "":
		_finish(false, r, rules.args)
		return
	replay.tick(Clock.sim_time, dt, _physics())


## Real seconds since Start (sim seconds: the sim runs at real time in play).
func time_used() -> float:
	if phase == Phase.BRIEF:
		return 0.0
	if phase == Phase.FINISHED:
		return finish_time_s
	return Clock.sim_time - started_sim_time


## Seconds left before the time limit; INF without one.
func time_left() -> float:
	if lesson == null or lesson.limit_s <= 0.0:
		return INF
	return maxf(0.0, lesson.limit_s - time_used())


## A checker's object (dummy, encounter boat, mark) for the replay's next frame.
func replay_extra(kind: StringName, id: StringName, pos: Vector2, heading: float) -> void:
	replay.add_extra(kind, id, pos, heading)


## A checker or rule hint as an info message, at most one every 10 s.
func show_hint(key: String) -> void:
	var t: float = Clock.sim_time
	if t - _last_hint_t < HINT_EVERY_S:
		return
	_last_hint_t = t
	Events.message.emit(tr(key), &"info")


## The fail reason as text ("Hard touch at 0.4 m/s: come in slower"); "" after a pass.
func reason_text() -> String:
	if reason_key == "":
		return ""
	var t: String = tr(reason_key)
	return t % reason_args if not reason_args.is_empty() else t


## Reload the World with the same lesson (fresh start state, same seed).
func retry() -> void:
	_stop_recording(false)
	LearnProgress.open_lesson(lesson.id)


## Back to the course screen (Lessons, Quit lesson).
func quit_lesson() -> void:
	_stop_recording(false)
	LearnProgress.to_course_screen(lesson.course)


## The next lesson in the course (&"" after the last).
func next_lesson_id() -> StringName:
	var c: CourseData = LearnProgress.course_data(lesson.course)
	return c.next_after(lesson.id) if c != null else &""


func next_lesson() -> void:
	var n: StringName = next_lesson_id()
	if n == &"":
		quit_lesson()
		return
	LearnProgress.open_lesson(n)


# --- finishing ---


func _on_checker_finished(result: SkillChecker.Result) -> void:
	if result == SkillChecker.Result.PASSED:
		_finish(true, "", [])
	else:
		_finish(false, checker.fail_reason, checker.fail_args)


func _finish(ok: bool, key: String, args: Array) -> void:
	if phase == Phase.FINISHED:
		return
	finish_time_s = Clock.sim_time - started_sim_time if phase == Phase.RUNNING else 0.0
	phase = Phase.FINISHED
	passed = ok
	reason_key = key
	reason_args = args
	if checker.result == SkillChecker.Result.RUNNING:
		checker.result = SkillChecker.Result.PASSED if ok else SkillChecker.Result.FAILED
	Clock.paused = true
	_set_boat_input(false)
	var b: Node = _boat()
	if b != null:
		replay.record(Clock.sim_time, _physics())
	_stop_recording(true)
	var cert_before: String = LearnProgress.certificate_date(lesson.course)
	if ok:
		LearnProgress.record_pass(lesson.id, finish_time_s)
	Events.lesson_finished.emit(lesson.id, ok, key)
	phase_changed.emit(phase)
	if not show_ui:
		return
	var earned: bool = (
		ok and cert_before == "" and LearnProgress.certificate_date(lesson.course) != ""
	)
	if earned:
		open_certificate(lesson.course, true)
	else:
		open_results()


func _set_boat_input(on: bool) -> void:
	var b: Node = _boat()
	if b == null:
		return
	var pb := b as PlayerBoat
	if pb != null:
		pb.controls.input_enabled = on
		pb.motor.input_enabled = on


# --- events ---


func _connect_events() -> void:
	_listen(Events.crew_command, func(id: StringName) -> void: _event(&"command", {"id": id}))
	_listen(Events.sound_signal, func(k: StringName) -> void: _event(&"sound", {"kind": k}))
	_listen(Events.tacked, func() -> void: _event(&"tacked", {}))
	_listen(Events.jibed, func() -> void: _event(&"jibed", {}))
	_listen(
		Events.hull_contact,
		func(s: float, hard: bool, _dmg: float) -> void:
			_event(&"hull_contact", {"speed": s, "hard": hard})
	)
	_listen(
		Events.boat_contact,
		func(id: StringName, s: float) -> void:
			_event(&"boat_contact", {"other_id": id, "speed": s})
	)
	_listen(Events.grounded, func(sev: float) -> void: _event(&"grounded", {"severity": sev}))
	_listen(
		Events.fix_plotted,
		func(fp: Vector2, tp: Vector2) -> void: _event(&"fix_plotted", {"fix_p": fp, "true_p": tp})
	)
	_listen(
		Events.anchor_state_changed, func(st: int) -> void: _event(&"anchor_state", {"state": st})
	)
	_listen(  # ticket 58
		Events.boat_secured,
		func(id: StringName, berth: int) -> void: _event(&"secured", {"id": id, "berth": berth})
	)
	_listen(Events.boat_released, func(id: StringName) -> void: _event(&"cast_off", {"id": id}))
	_listen(  # ticket 60: the boat's systems
		Events.systems_changed,
		func(what: StringName, v: Variant) -> void: _event(&"systems", {"what": what, "value": v})
	)
	_listen(
		Events.radio_check,
		func(ch: int, ok: bool) -> void: _event(&"radio_check", {"channel": ch, "answered": ok})
	)
	_listen(
		Events.engine_start_refused,
		func(r: StringName) -> void: _event(&"engine_refused", {"reason": r})
	)
	_listen(  # ticket 61
		Events.emergency,
		func(k: StringName, ph: StringName, r: StringName) -> void:
			_event(&"emergency", {"kind": k, "phase": ph, "reason": r})
	)
	var p: BoatPhysics = _physics()
	if p != null:
		_listen(p.boom_crossed, _on_boom_crossed)


func _listen(s: Signal, c: Callable) -> void:
	s.connect(c)
	_connected.append([s, c])


func _on_boom_crossed(angular_speed: float) -> void:
	var p: BoatPhysics = _physics()
	var sheet: float = p.main_sheet if p != null else 0.0
	_event(&"boom_crossed", {"angular_speed": angular_speed, "main_sheet": sheet})


## Forwards an event to the rules (first) and the checker while running.
func on_event(name: StringName, data: Dictionary) -> void:
	_event(name, data)


func _event(name: StringName, data: Dictionary) -> void:
	if phase != Phase.RUNNING:
		return
	var r: String = rules.on_event(name, data)
	if r != "":
		_finish(false, r, rules.args)
		return
	checker.on_event(name, data)


func _on_quiz_requested(bank: StringName, count: int, pass_mark: int, filter: Dictionary) -> void:
	var host: Node = get_node_or_null(^"/root/QuizHost")
	if host == null or not host.has_method(&"ask"):
		_finish(false, "LEARN_FAIL_NO_QUIZ", [])
		return
	host.call(&"ask", self, bank, count, pass_mark, filter)


## Ticket 63's QuizHost answers here.
func on_quiz_done(correct: int, total: int) -> void:
	checker.on_quiz_result(correct, total)
	_event(&"quiz_done", {"correct": correct, "total": total})


func _on_step_changed(_index: int) -> void:
	if card != null:
		card.refresh_steps(true)


# --- UI ---


func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.name = "LearnLayer"
	_layer.layer = LAYER
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_layer)
	var hud: Hud = world.call(&"hud") as Hud if world != null and world.has_method(&"hud") else null
	if hud != null:
		hud.lesson_text = lesson.id + " " + tr(lesson.title_key)
		card = CARD_SCENE.instantiate() as LessonCard
		card.runner = self
		card.fps_counter = world.get(&"fps_counter") as Control
		hud.slot_lesson_card.add_child(card)


## The brief card: from the start (Start / Back) or from the pause menu (Close only).
func open_brief(from_pause: bool) -> void:
	var b := BRIEF_SCENE.instantiate() as BriefScreen
	b.runner = self
	b.from_pause = from_pause
	if from_pause:
		var pm: PauseMenu = _pause_menu()
		if pm == null:
			return
		b.close_requested.connect(func() -> void: pm.close_overlay())
		pm.open_overlay(b)
		return
	brief = b
	b.start_requested.connect(start_exercise)
	b.back_requested.connect(quit_lesson)
	_layer.add_child(b)
	_set_menus(true)


func _close_brief() -> void:
	if brief != null:
		_drop(brief)
		brief = null
	_set_menus(false)


func open_results() -> void:
	if results != null:
		return
	_hide_hud()
	if not passed and not replay.is_empty():
		replay_view = ReplayView.new()
		replay_view.name = "ReplayView"
		replay_view.buffer = replay
		replay_view.world = world
		add_child(replay_view)
	results = RESULTS_SCENE.instantiate() as ResultsCard
	results.runner = self
	results.replay_view = replay_view
	results.next_requested.connect(next_lesson)
	results.retry_requested.connect(retry)
	results.lessons_requested.connect(quit_lesson)
	results.brief_requested.connect(_on_results_brief)
	_layer.add_child(results)
	_set_menus(true)


## The finished lesson's cards and replay take the screen: the HUD hides (a retry reloads it).
func _hide_hud() -> void:
	var hud: Hud = world.call(&"hud") as Hud if world != null and world.has_method(&"hud") else null
	if hud != null:
		hud.visible = false


func open_certificate(course: StringName, then_results: bool) -> void:
	_hide_hud()
	certificate = CERTIFICATE_SCENE.instantiate() as CertificateScreen
	certificate.course = course
	certificate.continue_requested.connect(
		func() -> void:
			_drop(certificate)
			certificate = null
			if then_results:
				open_results()
	)
	_layer.add_child(certificate)
	_set_menus(true)


## Y on a failed results card: the brief again with Close, over the results.
func _on_results_brief() -> void:
	var b := BRIEF_SCENE.instantiate() as BriefScreen
	b.runner = self
	b.from_pause = true
	b.close_requested.connect(
		func() -> void:
			_drop(b)
			if results != null:
				results.focus_default()
	)
	_layer.add_child(b)


## Takes a card out of the tree at once (its input handling stops this frame) and frees it.
static func _drop(c: Node) -> void:
	if c.get_parent() != null:
		c.get_parent().remove_child(c)
	c.queue_free()


func _set_menus(on: bool) -> void:
	if on == _menus:
		return
	_menus = on
	InputRouter.request_context(InputRouter.Context.MENUS, on)


# --- pause menu ---


func _register_pause_items() -> void:
	var learn := func() -> bool: return Game.mode == &"learn"
	PauseMenu.register_item(
		&"retry", "PAUSE_RETRY", PauseMenu.ORDER_RETRY, _confirm_retry, Callable(), learn
	)
	PauseMenu.register_item(
		&"brief", "PAUSE_BRIEF", PauseMenu.ORDER_BRIEF, open_brief.bind(true), Callable(), learn
	)
	PauseMenu.register_item(
		&"quit_lesson", "PAUSE_QUIT_LESSON", PauseMenu.ORDER_QUIT, _confirm_quit, Callable(), learn
	)


func _confirm_retry() -> void:
	var pm: PauseMenu = _pause_menu()
	if pm != null:
		pm.open_quit_confirm(
			func() -> void:
				pm.close()
				retry(),
			"LEARN_RETRY_CONFIRM"
		)


func _confirm_quit() -> void:
	var pm: PauseMenu = _pause_menu()
	if pm != null:
		pm.open_quit_confirm(
			func() -> void:
				pm.close()
				quit_lesson(),
			"LEARN_QUIT_CONFIRM"
		)


# --- input recordings (debug, spec section 30) ---


func _unhandled_key_input(event: InputEvent) -> void:
	if not Game.debug_build:
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or key.keycode != KEY_F7:
		return
	toggle_recording()
	get_viewport().set_input_as_handled()


## F7: records from Start to the end of the lesson (on again: off, nothing saved).
func toggle_recording() -> void:
	if recording != null:
		_stop_recording(false)
		Events.message.emit(tr("LEARN_RECORD_OFF"), &"info")
		return
	recording = InputRecording.new()
	recording.lesson_id = lesson.id
	if phase == Phase.RUNNING:
		InputRouter.recorder = recording
	Events.message.emit(tr("LEARN_RECORD_ON"), &"info")


## Stops recording; on a finish saves user://recordings/<id>_<pass|fail>_<n>.json.
func _stop_recording(save: bool) -> void:
	if recording == null:
		return
	if InputRouter.recorder == recording:
		InputRouter.recorder = null
	if save:
		DirAccess.make_dir_recursive_absolute(RECORDINGS_DIR)
		var stem: String = "%s_%s_" % [lesson.id, "pass" if passed else "fail"]
		var n: int = 1
		while FileAccess.file_exists(RECORDINGS_DIR + stem + str(n) + ".json"):
			n += 1
		last_recording_path = RECORDINGS_DIR + stem + str(n) + ".json"
		recording.save(last_recording_path)
		Events.message.emit(
			tr("LEARN_RECORD_SAVED") % ProjectSettings.globalize_path(last_recording_path), &"info"
		)
	recording = null


# --- world access ---


func _boat() -> Node:
	if world == null or not world.has_method(&"boat"):
		return null
	return world.call(&"boat")


func _physics() -> BoatPhysics:
	var b: Node = _boat()
	return b.get(&"physics") as BoatPhysics if b != null else null


func _pause_menu() -> PauseMenu:
	if world == null or not world.has_method(&"pause_menu"):
		return null
	return world.call(&"pause_menu") as PauseMenu
