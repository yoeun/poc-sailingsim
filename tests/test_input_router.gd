extends GutTest

const DT: float = 1.0 / 60.0
const PAD: int = 0
const HelpOverlayScript := preload("res://ui/help_overlay.gd")

var _cmds: Array[StringName] = []
var _times: Array[float] = []
var _progress: Array[float] = []
var _t: float = 0.0


func before_all() -> void:
	InputRouter.set_process(false)  # stepped by hand
	InputSetup.apply_defaults()


func after_all() -> void:
	InputRouter.reset()
	InputRouter.set_process(true)
	Clock.paused = false


func before_each() -> void:
	InputRouter.reset()
	Clock.paused = false
	_cmds.clear()
	_times.clear()
	_progress.clear()
	_t = 0.0
	InputRouter.command.connect(_on_command)
	InputRouter.hold_progress.connect(_on_progress)


func after_each() -> void:
	InputRouter.command.disconnect(_on_command)
	InputRouter.hold_progress.disconnect(_on_progress)
	for b: JoyButton in [
		JOY_BUTTON_A,
		JOY_BUTTON_B,
		JOY_BUTTON_X,
		JOY_BUTTON_Y,
		JOY_BUTTON_BACK,
		JOY_BUTTON_DPAD_UP,
	]:
		_btn(b, false)
	for a: JoyAxis in [JOY_AXIS_LEFT_X, JOY_AXIS_TRIGGER_RIGHT]:
		_axis(a, 0.0)
	InputRouter.reset()


func _on_command(name: StringName) -> void:
	_cmds.append(name)
	_times.append(_t)


func _on_progress(_name: StringName, fraction: float) -> void:
	_progress.append(fraction)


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


func _step(seconds: float) -> void:
	for i in roundi(seconds / DT):
		_t += DT
		InputRouter._process(DT)


func _hold(button: JoyButton, seconds: float) -> void:
	_btn(button, true)
	_step(seconds)
	_btn(button, false)


func test_tap() -> void:
	_hold(JOY_BUTTON_X, 0.2)
	assert_eq(_cmds, [&"reef_in"] as Array[StringName])


func test_hold() -> void:
	_hold(JOY_BUTTON_X, 2.1)
	assert_eq(_cmds, [&"main_hoist_drop"] as Array[StringName])
	assert_almost_eq(_times[0], 2.0, DT * 1.01)
	# #16: R3 tap still resets the camera; held it cycles time warp.
	_cmds.clear()
	_hold(JOY_BUTTON_RIGHT_STICK, 0.1)
	assert_eq(_cmds, [&"camera_reset"] as Array[StringName])
	_cmds.clear()
	_hold(JOY_BUTTON_RIGHT_STICK, 1.0)
	assert_eq(_cmds, [&"warp_cycle"] as Array[StringName])


func test_between() -> void:
	_hold(JOY_BUTTON_X, 1.0)
	assert_eq(_cmds.size(), 0)
	assert_gt(_progress.size(), 10)
	assert_lt(_progress[0], 0.02)
	assert_almost_eq(_progress.max(), (1.0 - 0.3) / 1.7, 0.012)


func test_no_hold_fires_on_press() -> void:
	_btn(JOY_BUTTON_B, true)
	assert_eq(_cmds, [&"reef_out"] as Array[StringName])
	_btn(JOY_BUTTON_B, false)
	assert_eq(_cmds.size(), 1)


func test_view() -> void:
	_hold(JOY_BUTTON_BACK, 0.1)
	assert_eq(_cmds, [&"view_cycle"] as Array[StringName])
	_cmds.clear()
	_hold(JOY_BUTTON_BACK, 0.5)
	assert_eq(_cmds, [&"chart_open"] as Array[StringName])


func test_furl() -> void:
	_t = 0.0
	_hold(JOY_BUTTON_Y, 1.5)
	assert_eq(_cmds, [&"furl_hold_start", &"furl_hold_end"] as Array[StringName])
	assert_almost_eq(_times[0], 0.3, DT * 1.01)
	assert_almost_eq(_times[1], 1.5, DT * 1.01)
	_cmds.clear()
	_hold(JOY_BUTTON_Y, 0.1)
	assert_eq(_cmds, [&"furl_tap"] as Array[StringName])


func test_dead_zones() -> void:
	_axis(JOY_AXIS_LEFT_X, 0.1)
	assert_eq(InputRouter.steer(), 0.0)
	_axis(JOY_AXIS_LEFT_X, 0.575)
	assert_almost_eq(InputRouter.steer(), 0.5, 0.001)
	_axis(JOY_AXIS_LEFT_X, -0.575)
	assert_almost_eq(InputRouter.steer(), -0.5, 0.001)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.04)
	assert_eq(InputRouter.main_trim(), 0.0)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	assert_almost_eq(InputRouter.main_trim(), 1.0, 0.001)


func test_contexts() -> void:
	var ctx := InputRouter.Context
	InputRouter.request_context(ctx.DOCK_PROMPT, true)
	_hold(JOY_BUTTON_A, 0.1)
	assert_eq(_cmds, [&"dock"] as Array[StringName])
	assert_true(InputRouter.boat_input_active())
	InputRouter.request_context(ctx.CHART, true)
	assert_eq(InputRouter.context(), ctx.CHART)
	_cmds.clear()
	_hold(JOY_BUTTON_A, 0.1)
	assert_eq(_cmds, [&"chart_select"] as Array[StringName])
	assert_false(InputRouter.boat_input_active())
	InputRouter.request_context(ctx.CHART, false)
	InputRouter.request_context(ctx.DOCK_PROMPT, false)
	assert_eq(InputRouter.context(), ctx.SAILING)
	_cmds.clear()
	_hold(JOY_BUTTON_A, 0.1)
	assert_eq(_cmds, [&"engine_toggle"] as Array[StringName])


func test_automated() -> void:
	InputRouter.request_context(InputRouter.Context.AUTOMATED, true)
	assert_false(InputRouter.boat_input_active())
	for b: JoyButton in [JOY_BUTTON_X, JOY_BUTTON_Y, JOY_BUTTON_A, JOY_BUTTON_DPAD_UP]:
		_hold(b, 0.1)
		_hold(b, 2.5)
	assert_eq(_cmds.size(), 0)
	_hold(JOY_BUTTON_B, 0.1)
	assert_eq(_cmds, [&"cancel_sequence"] as Array[StringName])
	_cmds.clear()
	_hold(JOY_BUTTON_RIGHT_STICK, 1.0)  # #16: no time warp while automated
	assert_false(_cmds.has(&"warp_cycle"))


func test_held_time() -> void:
	_btn(JOY_BUTTON_LEFT_SHOULDER, true)
	_step(1.0)
	assert_almost_eq(InputRouter.held_time(&"jib_ease"), 1.0, DT * 1.01)
	_btn(JOY_BUTTON_LEFT_SHOULDER, false)
	_step(DT)
	assert_eq(InputRouter.held_time(&"jib_ease"), 0.0)


func test_glyphs() -> void:
	assert_eq(Glyphs.pad_kind("DualSense Wireless Controller"), &"playstation")
	assert_eq(Glyphs.pad_kind("Xbox Wireless Controller"), &"xbox")
	assert_eq(Glyphs.pad_kind("Steam Deck"), &"deck")
	assert_eq(Glyphs.pad_kind("8BitDo Pro 2"), &"xbox")
	if not FirstLaunchCard.is_deck():
		assert_eq(Glyphs.pad_kind("Steam Virtual Gamepad"), &"xbox", "Steam on a Mac: not a Deck")
	var ps: Array[StringName] = Glyphs.names_for_action(&"engine", &"playstation")
	assert_eq(ps, [&"ps_cross"] as Array[StringName])
	assert_not_null(Glyphs.texture(&"ps_cross"))
	var kb: Array[StringName] = Glyphs.names_for_action(&"steer_left", &"keyboard")
	assert_eq(kb, [&"key_a", &"key_left"] as Array[StringName])
	for n: StringName in kb:
		assert_not_null(Glyphs.texture(n), String(n))


func test_every_table_glyph_has_a_texture() -> void:
	for device: StringName in [&"xbox", &"playstation", &"deck", &"keyboard"]:
		for r: Dictionary in InputMapTable.rows():
			var names: Array[StringName] = Glyphs.names_for_action(r["action"], device)
			names.append_array(r["hint"])
			for n: StringName in names:
				assert_not_null(Glyphs.texture(n), "%s %s" % [device, n])


func test_disconnect() -> void:
	_hold(JOY_BUTTON_A, 0.1)  # the pad is now the active device
	assert_ne(InputRouter.last_device(), &"keyboard")
	InputRouter._on_joy_connection_changed(PAD, false)
	assert_true(Clock.paused)
	assert_true(InputRouter.controller_lost_shown())
	InputRouter._on_joy_connection_changed(PAD, true)
	assert_true(InputRouter.controller_lost_shown(), "#78: waits for A after the reconnect")
	assert_true(Clock.paused)
	_hold(JOY_BUTTON_A, 0.05)
	assert_false(Clock.paused)
	assert_false(InputRouter.controller_lost_shown())


func test_table() -> void:
	var keys: Dictionary = {}
	var f := FileAccess.open("res://data/text/en.csv", FileAccess.READ)
	while not f.eof_reached():
		var line: String = f.get_line()
		if line != "":
			keys[line.get_slice(",", 0)] = true
	for r: Dictionary in InputMapTable.rows():
		assert_true(InputMap.has_action(r["action"]), String(r["action"]))
		assert_true(keys.has(r["label_key"]), r["label_key"])


func test_help_lines_have_text() -> void:
	var keys: Dictionary = {}
	var f := FileAccess.open("res://data/text/en.csv", FileAccess.READ)
	while not f.eof_reached():
		keys[f.get_line().get_slice(",", 0)] = true
	for ctx: int in InputRouter.Context.values():
		for device: StringName in [&"xbox", &"keyboard"]:
			for line: Array in HelpOverlayScript.lines_for(ctx, device):
				assert_true(keys.has(line[0]), "%d %s" % [ctx, line[0]])
