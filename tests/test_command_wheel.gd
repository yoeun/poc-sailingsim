extends GutTest
## Ticket 59: the crew command wheel in a Learn World (open water): L3 and the right stick, the
## boat staying live while it is open, the horn page and its pattern, the direct keys, Let go's
## anchor drop, a lesson checker's had_command through LessonRunner, and Cruise keeping L3 for
## auto-sail.

const DT: float = 1.0 / 60.0
const PAD: int = 0
const WORLD_SCENE: String = "res://world/world.tscn"


## A checker for the runner test: its one step needs "Ready about" within 10 s of the tack.
class TackCallChecker:
	extends SkillChecker

	func _setup() -> void:
		add_step("LEARN_STEP_TACK")

	func _on_event(name: StringName, _data: Dictionary) -> void:
		if name != &"tacked":
			return
		if had_command(&"ready_about", 10.0):
			complete_step(0)
		else:
			fail_now("LEARN_FAIL_TIME")


var _mode: StringName
var _clock: Dictionary
var _world: Node
var _wheel: CommandWheel
var _boat: PlayerBoat
var _calls: Array[StringName] = []
var _sounds: Array[StringName] = []
var _cmds: Array[StringName] = []


func before_all() -> void:
	_mode = Game.mode
	_clock = Clock.to_dict()
	InputRouter.set_process(false)  # stepped by hand
	InputSetup.apply_defaults()
	Game.mode = &"learn"
	Game.pending_lesson = &""
	InputRouter.reset()
	Clock.paused = false
	Clock.set_start(1, 10.0)
	_world = (load(WORLD_SCENE) as PackedScene).instantiate()
	_world.set("region_path", "")
	add_child(_world)
	_world.set_physics_process(false)
	_wheel = _world.get("command_wheel") as CommandWheel
	_boat = _world.call("boat")


func after_all() -> void:
	if is_instance_valid(_world):
		_world.free()
	Seabed.depth_override = Callable()
	Seabed.bottom_override = Callable()
	InputRouter.reset()
	InputRouter.set_process(true)
	Game.mode = _mode
	Clock.from_dict(_clock)
	Clock.paused = false


func before_each() -> void:
	Game.mode = &"learn"
	Clock.paused = false
	InputRouter.reset()
	_wheel.close()
	_wheel.horn.stop()
	_calls.clear()
	_sounds.clear()
	_cmds.clear()
	Events.crew_command.connect(_on_call)
	Events.sound_signal.connect(_on_sound)
	InputRouter.command.connect(_on_cmd)


func after_each() -> void:
	Events.crew_command.disconnect(_on_call)
	Events.sound_signal.disconnect(_on_sound)
	InputRouter.command.disconnect(_on_cmd)
	for b: JoyButton in [JOY_BUTTON_LEFT_STICK, JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_DPAD_LEFT]:
		_btn(b, false)
	for a: JoyAxis in [JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, JOY_AXIS_LEFT_X]:
		_axis(a, 0.0)
	_wheel.close()
	InputRouter.reset()


func _on_call(id: StringName) -> void:
	_calls.append(id)


func _on_sound(kind: StringName) -> void:
	_sounds.append(kind)


func _on_cmd(name: StringName) -> void:
	_cmds.append(name)


func _send(ev: InputEvent) -> void:
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _btn(button: JoyButton, pressed: bool) -> void:
	var ev := InputEventJoypadButton.new()
	ev.device = PAD
	ev.button_index = button
	ev.pressed = pressed
	_send(ev)


func _axis(joy_axis: JoyAxis, value: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.device = PAD
	ev.axis = joy_axis
	ev.axis_value = value
	_send(ev)


func _key(code: Key, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.keycode = code
	ev.pressed = pressed
	_send(ev)


func _tap_key(code: Key) -> void:
	_key(code, true)
	_key(code, false)


## The right stick at deg (0 = up, clockwise) and deflection.
func _stick(deg: float, amount: float) -> void:
	var a: float = deg_to_rad(deg)
	_axis(JOY_AXIS_RIGHT_X, sin(a) * amount)
	_axis(JOY_AXIS_RIGHT_Y, -cos(a) * amount)


## Steps the router, the wheel and the World for s seconds.
func _step(s: float) -> void:
	for i: int in roundi(s / DT):
		InputRouter._process(DT)
		_wheel.step(DT)
		_world.call("sim_step", DT)


## L3 down, the stick at deg / amount, a few frames, L3 up.
func _flick(deg: float, amount: float) -> void:
	_btn(JOY_BUTTON_LEFT_STICK, true)
	_stick(deg, amount)
	_step(0.1)
	_btn(JOY_BUTTON_LEFT_STICK, false)
	_stick(0.0, 0.0)
	_step(0.05)


func test_l3_and_the_right_stick_give_the_pointed_call() -> void:
	_flick(0.0, 1.0)
	assert_eq(_calls, [&"ready_about"] as Array[StringName], "stick up: Ready about, once")
	assert_false(_wheel.open, "release closes it")
	assert_eq(InputRouter.context(), InputRouter.Context.SAILING)
	_flick(30.0, 1.0)
	assert_eq(_calls, [&"ready_about", &"hard_alee"] as Array[StringName], "30 deg: Hard alee")
	_flick(30.0, 0.3)
	assert_eq(_calls.size(), 2, "0.3 deflection highlights nothing; release gives nothing")
	assert_false(_wheel.open)
	assert_false(&"auto_toggle" in _cmds, "L3 is not auto-sail in Learn")
	assert_false(_boat.autopilot.enabled)


func test_steering_trimming_and_time_stay_live_while_open() -> void:
	_btn(JOY_BUTTON_LEFT_STICK, true)
	_step(0.05)
	assert_true(_wheel.open)
	assert_eq(InputRouter.context(), InputRouter.Context.COMMAND_WHEEL)
	assert_true(InputRouter.boat_input_active())
	var t0: float = Clock.sim_time
	var r0: float = _boat.physics.rudder_target
	_axis(JOY_AXIS_LEFT_X, 1.0)
	_stick(90.0, 1.0)
	assert_almost_eq(InputRouter.steer(), 1.0, 0.01, "steer() follows the left stick")
	assert_eq(InputRouter.look_stick(), Vector2.ZERO, "the camera holds still")
	assert_eq(InputRouter.look_stick_raw(), Vector2.ZERO, "first-person look holds still")
	_cmds.clear()
	_btn(JOY_BUTTON_A, true)
	_btn(JOY_BUTTON_A, false)
	_btn(JOY_BUTTON_DPAD_LEFT, true)
	_btn(JOY_BUTTON_DPAD_LEFT, false)
	_step(0.5)
	assert_gt(_boat.physics.rudder_target, r0 + 0.1, "the rudder moves")
	assert_gt(Clock.sim_time, t0 + 0.4, "time runs")
	for c: StringName in _cmds:
		assert_true(String(c).begins_with("wheel_"), "A and the D-pad give no boat command: %s" % c)
	assert_true(_calls.is_empty(), "A on the main page while held gives nothing")
	assert_eq(_boat.anchor.state, Anchor.State.UP)
	assert_eq(_wheel.highlighted, 3, "the right stick picks on the wheel (90 deg: slot 3)")
	_axis(JOY_AXIS_LEFT_X, 0.0)
	_stick(0.0, 0.0)
	_step(0.05)
	_btn(JOY_BUTTON_LEFT_STICK, false)
	assert_true(_calls.is_empty(), "centred stick: nothing given")


func test_horn_page_and_pattern() -> void:
	_flick(330.0, 1.0)  # slot 11, Horn
	assert_true(_wheel.open, "Horn opens its page in place")
	assert_eq(_wheel.page, &"horn")
	assert_true(_calls.is_empty())
	_stick(110.0, 1.0)  # option 2 of 7 (ticket 62): one prolonged, two short
	_step(0.05)
	assert_eq(_wheel.highlighted, 2)
	_btn(JOY_BUTTON_A, true)
	_btn(JOY_BUTTON_A, false)
	assert_eq(_sounds, [&"one_prolonged_two_short"] as Array[StringName], "sound_signal once")
	assert_false(_wheel.open)
	var h: HornPlayer = _wheel.horn
	assert_true(h.is_playing())
	assert_almost_eq(h.total_s, 9.0, 1e-6, "5 + 1 + 1 + 1 + 1 s")
	h.advance(8.9)
	assert_true(h.is_playing(), "still sounding at 8.9 s")
	h.advance(0.2)
	assert_false(h.is_playing(), "done after 9 s")
	assert_eq(_sounds.size(), 1, "emitted once, when the pattern starts")


func test_b_goes_back_then_closes() -> void:
	_flick(330.0, 1.0)
	assert_eq(_wheel.page, &"horn")
	_btn(JOY_BUTTON_B, true)
	_btn(JOY_BUTTON_B, false)
	assert_true(_wheel.open)
	assert_eq(_wheel.page, &"main")
	_btn(JOY_BUTTON_B, true)
	_btn(JOY_BUTTON_B, false)
	assert_false(_wheel.open)
	assert_true(_calls.is_empty() and _sounds.is_empty(), "nothing given")
	assert_eq(InputRouter.context(), InputRouter.Context.SAILING)


func test_keyboard_direct_keys() -> void:
	_tap_key(KEY_2)
	assert_eq(_calls, [&"hard_alee"] as Array[StringName], "key 2: Hard alee")
	assert_false(_wheel.open, "no wheel")
	_tap_key(KEY_MINUS)
	assert_true(_wheel.open)
	assert_eq(_wheel.page, &"extinguisher")
	_tap_key(KEY_1)
	assert_eq(_calls, [&"hard_alee", &"extinguisher_b"] as Array[StringName], "then 1")
	assert_false(_wheel.open)
	_tap_key(KEY_EQUAL)
	assert_eq(_wheel.page, &"horn")
	_tap_key(KEY_7)  # ticket 62: two_prolonged is the second horn slot
	assert_eq(_sounds, [&"five_short"] as Array[StringName])


func test_z_and_the_mouse() -> void:
	_key(KEY_Z, true)
	assert_true(_wheel.open)
	var ev := InputEventMouseMotion.new()
	ev.position = _wheel.size * 0.5 + Vector2(0.0, 100.0)  # straight down: slot 6
	_wheel._input(ev)
	assert_eq(_wheel.highlighted, 6)
	_key(KEY_Z, false)
	assert_eq(_calls, [&"prepare_to_anchor"] as Array[StringName])
	assert_false(_wheel.open)


func test_caption_shows_the_call_for_two_seconds() -> void:
	_wheel.give(&"heading_up")
	var cap: CommandCaption = _wheel.caption
	assert_eq(cap.text, tr("CREW_CALL_HEADING_UP"))
	assert_true(cap.text.begins_with("“"), "in quotes")
	cap.advance(1.9)
	assert_true(cap.showing())
	cap.advance(0.2)
	assert_false(cap.showing())
	_wheel.give(&"three_short")
	assert_eq(cap.pattern, [false, false, false])


func test_let_go_drops_the_anchor() -> void:
	Seabed.depth_override = func(_p: Vector2) -> float: return 6.0
	Seabed.bottom_override = func(_p: Vector2) -> Seabed.Bottom: return Seabed.Bottom.SAND
	var p: BoatPhysics = _boat.physics
	p.u = 0.0
	p.v = 0.0
	p.sog = 0.0
	assert_eq(_boat.anchor.state, Anchor.State.UP)
	_wheel.give(&"let_go")
	assert_eq(_calls, [&"let_go"] as Array[StringName])
	assert_eq(_boat.anchor.state, Anchor.State.DROPPING)
	_boat.anchor.from_dict({"state": Anchor.State.UP})
	Seabed.depth_override = Callable()
	Seabed.bottom_override = Callable()


func test_lesson_checker_hears_the_call_through_the_runner() -> void:
	for gap_s: float in [5.0, 12.0]:
		var lesson := LessonData.new()
		lesson.id = &"test_call"
		lesson.checker = TackCallChecker
		var runner := LessonRunner.new()
		runner.show_ui = false
		_world.add_child(runner)
		runner.begin(lesson)
		runner.start_exercise()
		_wheel.give(&"ready_about")
		for i: int in roundi(gap_s / DT):
			runner.tick(DT)
		Events.tacked.emit()
		if gap_s < 10.0:
			assert_eq(runner.checker.result, SkillChecker.Result.PASSED, "called 5 s before")
		else:
			assert_eq(runner.checker.result, SkillChecker.Result.FAILED, "called 12 s before")
		_world.remove_child(runner)
		runner.free()
	Clock.paused = false


func test_cruise_keeps_l3_for_auto_sail() -> void:
	var hud: Node = _wheel.get_parent()
	hud.remove_child(_wheel)  # as in a Cruise World: no wheel in the tree
	Game.mode = &"cruise"
	var w: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	w.set("region_path", "")
	add_child(w)
	w.set_physics_process(false)
	assert_null(w.get("command_wheel"), "no wheel in Cruise")
	assert_eq(w.find_children("*", "CommandWheel", true, false).size(), 0)
	assert_false(InputRouter.wheel_enabled)
	_btn(JOY_BUTTON_LEFT_STICK, true)
	_btn(JOY_BUTTON_LEFT_STICK, false)
	assert_true(&"auto_toggle" in _cmds, "L3 toggles auto-sail")
	assert_false(&"wheel_open" in _cmds)
	assert_eq(InputRouter.context(), InputRouter.Context.SAILING)
	w.free()
	Game.mode = &"learn"
	hud.add_child(_wheel)
	assert_true(InputRouter.wheel_enabled)
