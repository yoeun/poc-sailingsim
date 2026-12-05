## Registers input actions at startup with keyboard and gamepad bindings, so
## the game plays on Steam Deck controls and on a Mac keyboard.
extends RefCounted


static func setup() -> void:
	_add("steer_left", [_key(KEY_A), _key(KEY_LEFT), _axis(JOY_AXIS_LEFT_X, -1.0)])
	_add("steer_right", [_key(KEY_D), _key(KEY_RIGHT), _axis(JOY_AXIS_LEFT_X, 1.0)])
	_add("main_trim", [_key(KEY_W), _axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)])
	_add("main_ease", [_key(KEY_S), _btn(JOY_BUTTON_RIGHT_SHOULDER)])
	_add("jib_trim", [_key(KEY_E), _axis(JOY_AXIS_TRIGGER_LEFT, 1.0)])
	_add("jib_ease", [_key(KEY_Q), _btn(JOY_BUTTON_LEFT_SHOULDER)])
	_add("jib_toggle", [_key(KEY_J), _btn(JOY_BUTTON_Y)])
	_add("reef_in", [_key(KEY_R), _btn(JOY_BUTTON_X)])
	_add("reef_out", [_key(KEY_F), _btn(JOY_BUTTON_B)])
	_add("zoom_in", [_key(KEY_EQUAL)])
	_add("zoom_out", [_key(KEY_MINUS)])
	_add("engine_toggle", [_key(KEY_M), _btn(JOY_BUTTON_A)])
	_add("throttle_up", [_key(KEY_UP), _btn(JOY_BUTTON_DPAD_UP)])
	_add("throttle_down", [_key(KEY_DOWN), _btn(JOY_BUTTON_DPAD_DOWN)])
	_add("anchor_toggle", [_key(KEY_N), _btn(JOY_BUTTON_DPAD_LEFT)])
	_add("cam_left", [_axis(JOY_AXIS_RIGHT_X, -1.0)])
	_add("cam_right", [_axis(JOY_AXIS_RIGHT_X, 1.0)])
	_add("cam_up", [_axis(JOY_AXIS_RIGHT_Y, -1.0)])
	_add("cam_down", [_axis(JOY_AXIS_RIGHT_Y, 1.0)])
	_add("camera_reset", [_key(KEY_C), _btn(JOY_BUTTON_RIGHT_STICK)])
	_add("camera_mode", [_key(KEY_TAB), _btn(JOY_BUTTON_BACK)])
	_add("toggle_help", [_key(KEY_H)])
	_add("pause_menu", [_key(KEY_ESCAPE), _btn(JOY_BUTTON_START)])
	_add("auto_toggle", [_key(KEY_P), _btn(JOY_BUTTON_LEFT_STICK)])
	_add("wind_up", [_key(KEY_BRACKETRIGHT)])
	_add("wind_down", [_key(KEY_BRACKETLEFT)])
	_add("wind_veer", [_key(KEY_PERIOD)])
	_add("wind_back", [_key(KEY_COMMA)])
	_add("weather_next", [_key(KEY_K)])
	_add("time_skip", [_key(KEY_T)])


static func _add(action: StringName, events: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.15)
	for e: InputEvent in events:
		InputMap.action_add_event(action, e)


static func _key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	return e


static func _btn(b: JoyButton) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.button_index = b
	return e


static func _axis(a: JoyAxis, v: float) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.axis = a
	e.axis_value = v
	return e
