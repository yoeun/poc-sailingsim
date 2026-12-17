class_name InputMapTable
extends RefCounted
## The one input table, as data: every action with its default pad and keyboard bindings,
## its help label and its hold time. Read by InputSetup, the help overlay, the controls
## screen (#77) and the Steam Input template (#3).
##
## Row: { action: StringName, label_key: String, pad: Array[InputEvent], keys: Array[InputEvent],
##        hold_s: float (0 = none), deadzone: float, hint: Array[StringName] (glyphs shown in help
##        when the action has no keyboard event, e.g. the mouse for the camera) }

const STICK_DEADZONE := 0.15
const TRIGGER_DEADZONE := 0.05
const BUTTON_DEADZONE := 0.5
## Default action / command pairs that share a button on purpose (contexts never overlap).
const SHARED_OK: Array = [
	[&"engine", &"secure"],
	[&"engine", &"dock"],
	[&"anchor", &"prev_berth"],
	[&"helm_lock", &"next_berth"],
	[&"reef_in", &"passage"],
	[&"jib_furl", &"chart_tools"],
	[&"throttle_up", &"passage_factor_up"],
	[&"throttle_down", &"passage_factor_down"],
	[&"auto_mode", &"command_wheel"],  # #84: L3 is the command wheel in Learn only
	[&"warp_up", &"command_12"],  # #16: Cruise warps, Learn has the wheel's keys
	[&"warp_down", &"command_11"],
]
## Issue #84 (Learn): the direct keys for the wheel's slots 0-11 (1-9, 0, minus, equal).
const COMMAND_KEYS: Array[Key] = [
	KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9, KEY_0, KEY_MINUS, KEY_EQUAL
]


static func rows() -> Array[Dictionary]:
	var lx: JoyAxis = JOY_AXIS_LEFT_X
	var ly: JoyAxis = JOY_AXIS_LEFT_Y
	var rx: JoyAxis = JOY_AXIS_RIGHT_X
	var ry: JoyAxis = JOY_AXIS_RIGHT_Y
	var lsb: JoyButton = JOY_BUTTON_LEFT_STICK
	var out: Array[Dictionary] = [
		_row(
			&"steer_left",
			"ACT_STEER",
			[axis(lx, -1)],
			[key(KEY_A), key(KEY_LEFT)],
			0.0,
			STICK_DEADZONE
		),
		_row(
			&"steer_right",
			"ACT_STEER",
			[axis(lx, 1)],
			[key(KEY_D), key(KEY_RIGHT)],
			0.0,
			STICK_DEADZONE
		),
		_row(
			&"main_trim",
			"ACT_MAIN_TRIM",
			[axis(JOY_AXIS_TRIGGER_RIGHT, 1)],
			[key(KEY_W)],
			0.0,
			TRIGGER_DEADZONE
		),
		_row(&"main_ease", "ACT_MAIN_TRIM", [btn(JOY_BUTTON_RIGHT_SHOULDER)], [key(KEY_S)]),
		_row(
			&"jib_trim",
			"ACT_JIB_TRIM",
			[axis(JOY_AXIS_TRIGGER_LEFT, 1)],
			[key(KEY_E)],
			0.0,
			TRIGGER_DEADZONE
		),
		_row(&"jib_ease", "ACT_JIB_TRIM", [btn(JOY_BUTTON_LEFT_SHOULDER)], [key(KEY_Q)]),
		_row(&"jib_furl", "ACT_JIB_FURL", [btn(JOY_BUTTON_Y)], [key(KEY_J)], 0.3),
		_row(&"reef_in", "ACT_REEF_IN", [btn(JOY_BUTTON_X)], [key(KEY_R)], 2.0),
		_row(&"reef_out", "ACT_REEF_OUT", [btn(JOY_BUTTON_B)], [key(KEY_F)]),
		_row(&"engine", "ACT_ENGINE", [btn(JOY_BUTTON_A)], [key(KEY_M)], 0.6),
		_row(&"throttle_up", "ACT_THROTTLE", [btn(JOY_BUTTON_DPAD_UP)], [key(KEY_UP)]),
		_row(&"throttle_down", "ACT_THROTTLE", [btn(JOY_BUTTON_DPAD_DOWN)], [key(KEY_DOWN)]),
		_row(&"anchor", "ACT_ANCHOR", [btn(JOY_BUTTON_DPAD_LEFT)], [key(KEY_N)], 1.0),
		_row(&"helm_lock", "ACT_HELM_LOCK", [btn(JOY_BUTTON_DPAD_RIGHT)], [key(KEY_L)]),
		_row(
			&"cam_left",
			"ACT_CAMERA",
			[axis(rx, -1)],
			[],
			0.0,
			STICK_DEADZONE,
			[&"mouse_right", &"mouse_wheel"]
		),
		_row(&"cam_right", "ACT_CAMERA", [axis(rx, 1)], [], 0.0, STICK_DEADZONE, [&"mouse_right"]),
		_row(&"cam_up", "ACT_CAMERA", [axis(ry, -1)], [], 0.0, STICK_DEADZONE, [&"mouse_right"]),
		_row(&"cam_down", "ACT_CAMERA", [axis(ry, 1)], [], 0.0, STICK_DEADZONE, [&"mouse_right"]),
		_row(&"cam_reset", "ACT_CAMERA_RESET", [btn(JOY_BUTTON_RIGHT_STICK)], [key(KEY_C)], 0.6),
		_row(&"telltale_view", "ACT_TELLTALE_VIEW", [], [key(KEY_T)]),  # #6: pad: hold R3
		_row(&"view", "ACT_VIEW", [btn(JOY_BUTTON_BACK)], [key(KEY_TAB)], 0.4),
		_row(&"chart", "ACT_CHART", [], [key(KEY_G)]),
		_row(&"auto_mode", "ACT_AUTO_MODE", [btn(JOY_BUTTON_LEFT_STICK)], [key(KEY_P)]),
		_row(&"pause", "ACT_PAUSE", [btn(JOY_BUTTON_START)], [key(KEY_ESCAPE)], 0.6),
		_row(&"help", "ACT_HELP", [], [key(KEY_H)]),
		_row(&"warp_up", "ACT_WARP_UP", [], [key(KEY_EQUAL)]),  # #16: the pad is full
		_row(&"warp_down", "ACT_WARP_DOWN", [], [key(KEY_MINUS)]),
		_row(&"chart_up", "ACT_CHART_PAN", [axis(ly, -1)], [], 0.0, STICK_DEADZONE),
		_row(&"chart_down", "ACT_CHART_PAN", [axis(ly, 1)], [], 0.0, STICK_DEADZONE),
		_row(&"ui_accept", "ACT_UI_ACCEPT", [btn(JOY_BUTTON_A)], [key(KEY_ENTER)]),
		_row(&"ui_cancel", "ACT_UI_CANCEL", [btn(JOY_BUTTON_B)], [key(KEY_ESCAPE)]),
		_row(&"ui_tab_prev", "ACT_UI_TABS", [btn(JOY_BUTTON_LEFT_SHOULDER)], [key(KEY_Q)]),
		_row(&"ui_tab_next", "ACT_UI_TABS", [btn(JOY_BUTTON_RIGHT_SHOULDER)], [key(KEY_E)]),
	]
	out.append(_learn(_row(&"command_wheel", "ACT_COMMAND_WHEEL", [btn(lsb)], [key(KEY_Z)])))
	for i: int in COMMAND_KEYS.size():
		var a: StringName = StringName("command_%d" % (i + 1))
		out.append(_learn(_row(a, "ACT_COMMAND_%d" % (i + 1), [], [key(COMMAND_KEYS[i])])))
	return out


## Issue #84: a row shown in the Controls screen's Learn group.
static func _learn(r: Dictionary) -> Dictionary:
	r["group"] = &"learn"
	return r


## The row for one action, or an empty Dictionary.
static func row(action: StringName) -> Dictionary:
	for r: Dictionary in rows():
		if r["action"] == action:
			return r
	return {}


static func _row(
	action: StringName,
	label_key: String,
	pad: Array,
	keys: Array,
	hold_s: float = 0.0,
	deadzone: float = BUTTON_DEADZONE,
	hint: Array[StringName] = [],
) -> Dictionary:
	return {
		"action": action,
		"label_key": label_key,
		"pad": pad,
		"keys": keys,
		"hold_s": hold_s,
		"deadzone": deadzone,
		"hint": hint,
	}


static func btn(button: JoyButton) -> InputEventJoypadButton:
	var ev := InputEventJoypadButton.new()
	ev.button_index = button
	ev.device = -1  # all devices
	return ev


static func axis(joy_axis: JoyAxis, dir: float) -> InputEventJoypadMotion:
	var ev := InputEventJoypadMotion.new()
	ev.axis = joy_axis
	ev.axis_value = dir
	ev.device = -1
	return ev


static func key(keycode: Key) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.physical_keycode = keycode
	return ev
