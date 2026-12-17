extends Node
## The one input layer every system reads. Continuous getters (with dead zones) for steering,
## sheets and sticks; a tap/hold state machine shared by every button; and context routing, so
## each button press becomes the right command for what the player is doing. Also owns the help
## overlay and the controller-lost screen.

signal command(name: StringName)  # a routed, context-aware command
signal hold_progress(name: StringName, fraction: float)  # 0..1 from 0.3 s until the hold fires
signal context_changed(context: Context)
signal device_changed(kind: StringName)  # &"deck", &"xbox", &"playstation", &"keyboard"

enum Context {
	SAILING,
	DOCK_PROMPT,
	MARINA_APPROACH,
	AUTOMATED,
	CHART,
	LEARN_ALONGSIDE,
	COMMAND_WHEEL,
	FIRST_PERSON,
	MENUS,
	SYSTEMS,
}

const TAP_MAX_S := 0.3  # a press shorter than this is a tap; hold progress starts here
const HOLD_EPS := 1e-4
const DEVICE_SWITCH_AXIS := 0.3  # stick or trigger travel that makes the pad the active device
## Highest priority first.
const PRIORITY: Array[Context] = [
	Context.MENUS,
	Context.COMMAND_WHEEL,
	Context.SYSTEMS,
	Context.CHART,
	Context.AUTOMATED,
	Context.LEARN_ALONGSIDE,
	Context.MARINA_APPROACH,
	Context.DOCK_PROMPT,
	Context.FIRST_PERSON,
]
## Actions that are buttons (routed through the tap/hold state machine).
const BUTTONS: Array[StringName] = [
	&"jib_furl",
	&"reef_in",
	&"reef_out",
	&"engine",
	&"throttle_up",
	&"throttle_down",
	&"anchor",
	&"helm_lock",
	&"cam_reset",
	&"telltale_view",
	&"view",
	&"chart",
	&"auto_mode",
	&"pause",
	&"help",
	&"warp_up",
	&"warp_down",
	&"command_wheel",
	&"command_1",
	&"command_2",
	&"command_3",
	&"command_4",
	&"command_5",
	&"command_6",
	&"command_7",
	&"command_8",
	&"command_9",
	&"command_10",
	&"command_11",
	&"command_12",
]
## Issue #84 (Learn): the command wheel's buttons. They do something only while a CommandWheel is
## in the tree (wheel_enabled) and in WHEEL_CONTEXTS: L3 / Z gives wheel_open on press and
## wheel_release on release; command_N gives command_N.
const WHEEL_ACTIONS: Array[StringName] = [
	&"command_wheel",
	&"command_1",
	&"command_2",
	&"command_3",
	&"command_4",
	&"command_5",
	&"command_6",
	&"command_7",
	&"command_8",
	&"command_9",
	&"command_10",
	&"command_11",
	&"command_12",
]
const WHEEL_CONTEXTS: Array[Context] = [
	Context.SAILING,
	Context.DOCK_PROMPT,
	Context.MARINA_APPROACH,
	Context.LEARN_ALONGSIDE,
	Context.COMMAND_WHEEL,
	Context.FIRST_PERSON,
]
## Button -> [tap command, hold command, end command] in SAILING. With a hold command the hold
## time comes from InputMapTable; without one the tap command fires on press.
const SAILING_ROUTES: Dictionary = {
	&"engine": [&"engine_toggle"],
	&"throttle_up": [&"throttle_up"],
	&"throttle_down": [&"throttle_down"],
	&"anchor": [&"anchor_tap", &"anchor_hold"],
	&"helm_lock": [&"helm_lock"],
	&"reef_in": [&"reef_in", &"main_hoist_drop"],
	&"reef_out": [&"reef_out"],
	&"jib_furl": [&"furl_tap", &"furl_hold_start", &"furl_hold_end"],
	&"view": [&"view_cycle", &"chart_open"],
	&"chart": [&"chart_open"],
	&"auto_mode": [&"auto_toggle"],
	&"cam_reset": [&"camera_reset", &"warp_cycle"],  # #16: hold R3 / C cycles time warp
	&"telltale_view": [&"telltale_toggle"],  # #6: T, the jib telltale view
	&"pause": [&"pause", &"systems_overlay"],
	&"help": [&"help"],
	&"warp_up": [&"warp_up"],
	&"warp_down": [&"warp_down"],
}
## Per-context overrides of SAILING_ROUTES; [] = ignored. Actions not listed keep their Sailing
## meaning, except in EXCLUSIVE contexts where they are ignored.
const CONTEXT_ROUTES: Dictionary = {
	Context.DOCK_PROMPT: {&"engine": [&"dock", &"dock_hold"]},  # hold: cast off (#55)
	Context.MARINA_APPROACH: {&"anchor": [&"prev_berth"], &"helm_lock": [&"next_berth"]},
	Context.AUTOMATED:
	{
		&"reef_out": [&"cancel_sequence"],
		&"anchor": [&"prev_berth"],
		&"helm_lock": [&"next_berth"],
		&"cam_reset": [&"camera_reset"],
		&"telltale_view": [&"telltale_toggle"],
		&"view": [&"view_cycle", &"chart_open"],
		&"chart": [&"chart_open"],
		&"pause": [&"pause", &"systems_overlay"],
	},
	Context.CHART:
	{
		&"engine": [&"chart_select"],
		&"reef_in": [&"passage"],
		&"jib_furl": [&"chart_tools"],  # #68: the tool wheel
		&"throttle_up": [&"passage_factor_up"],
		&"throttle_down": [&"passage_factor_down"],
		&"reef_out": [&"chart_back"],  # #68: wheel, Clear plot, tool, then the chart
		&"view": [&"chart_close"],
		&"chart": [&"chart_close"],
		&"telltale_view": [],
	},
	Context.LEARN_ALONGSIDE: {&"engine": [&"engine_toggle", &"secure"]},
	# #84: steering and trimming stay live; face buttons and the D-pad do nothing, but A
	# confirms and B goes back on the wheel's horn and extinguisher pages.
	Context.COMMAND_WHEEL:
	{
		&"engine": [&"wheel_accept"],
		&"reef_out": [&"wheel_back"],
		&"reef_in": [],
		&"jib_furl": [],
		&"auto_mode": [],
		&"throttle_up": [],
		&"throttle_down": [],
		&"anchor": [],
		&"helm_lock": [],
		&"view": [],
		&"cam_reset": [],
		&"telltale_view": [],
	},
	# #85: the Systems overlay. The D-pad moves and changes rows, A toggles (fires on press;
	# the overlay polls the hold for the manual pump), B or Menu closes; X and Y do nothing.
	# Sticks, triggers and bumpers keep steering and trimming.
	Context.SYSTEMS:
	{
		&"engine": [&"systems_accept"],
		&"reef_out": [&"systems_close"],
		&"pause": [&"systems_close"],
		&"throttle_up": [&"systems_up"],
		&"throttle_down": [&"systems_down"],
		&"anchor": [&"systems_left"],
		&"helm_lock": [&"systems_right"],
		&"reef_in": [],
		&"jib_furl": [],
		&"auto_mode": [],
		&"view": [],
		&"chart": [],
		&"telltale_view": [],
	},
	# #6: R3 / C tap looks ahead (or leaves the telltale view), hold toggles the telltale view.
	Context.FIRST_PERSON: {&"cam_reset": [&"camera_reset", &"telltale_toggle"]},
	Context.MENUS: {},
}
const EXCLUSIVE: Array[Context] = [Context.AUTOMATED, Context.MENUS]
## Issue #77, accessibility "Hold to toggle": a second tap within this time does the hold.
const DOUBLE_TAP_S := 0.4
const HELP_SCENE := preload("res://ui/help_overlay.tscn")
const LOST_SCENE := preload("res://ui/controller_lost.tscn")

## Issue #84: a CommandWheel is in the tree (Learn): L3 opens it instead of toggling auto-sail.
var wheel_enabled: bool = false
## Issue #77: every hold is done by a double tap instead (Settings accessibility/hold_to_toggle).
var hold_to_toggle: bool = false
## Issue #82 (lesson tests): when set, every getter returns the recording's value for the current
## sim tick, its commands are emitted on their tick (playback_tick) and live devices are ignored.
var playback: InputRecording = null:
	set(v):
		playback = v
		if v != null:
			v.start_playback()
## Issue #82 (F7 in Learn): when set, record_tick(self) runs every sim tick (sim_tick).
var recorder: InputRecording = null:
	set = _set_recorder
var _active: Dictionary = {}  # Context -> true
var _context: Context = Context.SAILING
var _pressed: Dictionary = {}  # action -> { t: float, r: Dictionary (route), fired: bool }
var _held: Dictionary = {}  # action -> seconds held (polled, every table action)
var _hold_s: Dictionary = {}  # action -> hold seconds from InputMapTable
var _table_actions: Array[StringName] = []
var _last_device: StringName = Glyphs.DEVICE_KEYBOARD
var _active_pad: int = -1
var _lost: CanvasLayer
var _lost_shown: bool = false
var _lost_paused: bool = false
var _lost_back: bool = false  # #78: the pad is back; A (or a key) resumes
var _help: CanvasLayer
var _help_open: bool = false
var _help_paused: bool = false
var _help_set_menus: bool = false
var _tap_wait: Dictionary = {}  # action -> { t: float, r: Dictionary }: a first tap, waiting
var _toggled: Dictionary = {}  # action -> route: a hold started by a double tap, ended by a tap


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for r: Dictionary in InputMapTable.rows():
		var a: StringName = r["action"]
		_hold_s[a] = float(r["hold_s"])
		if not _table_actions.has(a):
			_table_actions.append(a)
	if not Input.joy_connection_changed.is_connected(_on_joy_connection_changed):
		Input.joy_connection_changed.connect(_on_joy_connection_changed)
	hold_to_toggle = bool(Settings.get_or_default("accessibility", "hold_to_toggle"))
	if not Settings.changed.is_connected(_on_settings_changed):
		Settings.changed.connect(_on_settings_changed)


func _on_settings_changed(section: String, _key: String, _value: Variant) -> void:
	if section == "accessibility":
		hold_to_toggle = bool(Settings.get_or_default("accessibility", "hold_to_toggle"))


func _set_recorder(r: InputRecording) -> void:
	if recorder != null:
		if command.is_connected(recorder.on_command):
			command.disconnect(recorder.on_command)
		if hold_progress.is_connected(recorder.on_hold_progress):
			hold_progress.disconnect(recorder.on_hold_progress)
	recorder = r
	if r != null:
		command.connect(r.on_command)
		hold_progress.connect(r.on_hold_progress)


## World.sim_step, first thing each tick: the playback's frame, then the recorder's.
func sim_tick() -> void:
	playback_tick()
	if recorder != null:
		recorder.record_tick(self)


## Emits this tick's recorded hold progress and commands (playback only).
func playback_tick() -> void:
	if playback == null:
		return
	var out: Dictionary = playback.playback_step()
	for p: Array in out["p"]:
		hold_progress.emit(StringName(str(p[0])), float(p[1]))
	for c: Variant in out["c"]:
		command.emit(StringName(str(c)))


## Clears all contexts and button state (tests, new game).
func reset() -> void:
	_active.clear()
	_pressed.clear()
	_held.clear()
	_tap_wait.clear()
	_toggled.clear()
	_context = Context.SAILING


func request_context(ctx: Context, active: bool) -> void:
	if ctx == Context.SAILING:
		return
	if active:
		_active[ctx] = true
	else:
		_active.erase(ctx)
	var c: Context = Context.SAILING
	for p: Context in PRIORITY:
		if _active.has(p):
			c = p
			break
	if c != _context:
		_cancel_pressed()
		_context = c
		context_changed.emit(c)


func context() -> Context:
	return _context


func is_context_active(ctx: Context) -> bool:
	return ctx == Context.SAILING or _active.has(ctx)


## False in AUTOMATED, CHART and MENUS: boat controls hold their last values. True in
## COMMAND_WHEEL (#84): the left stick keeps steering and the triggers keep trimming.
func boat_input_active() -> bool:
	return boat_input_active_in(_context)


static func boat_input_active_in(ctx: Context) -> bool:
	return not (ctx in [Context.AUTOMATED, Context.CHART, Context.MENUS])


func steer() -> float:
	if playback != null:
		return float(playback.value(&"steer"))
	return Input.get_axis(&"steer_left", &"steer_right")


func steer_is_keyboard() -> bool:
	if playback != null:
		return bool(playback.value(&"steer_is_keyboard"))
	return _last_device == Glyphs.DEVICE_KEYBOARD


func main_trim() -> float:
	if playback != null:
		return float(playback.value(&"main_trim"))
	return Input.get_action_strength(&"main_trim")


func main_ease() -> float:
	if playback != null:
		return float(playback.value(&"main_ease"))
	return 1.0 if Input.is_action_pressed(&"main_ease") else 0.0


func jib_trim() -> float:
	if playback != null:
		return float(playback.value(&"jib_trim"))
	return Input.get_action_strength(&"jib_trim")


func jib_ease() -> float:
	if playback != null:
		return float(playback.value(&"jib_ease"))
	return 1.0 if Input.is_action_pressed(&"jib_ease") else 0.0


func held_time(action: StringName) -> float:
	if playback != null:
		return playback.held(action)
	return float(_held.get(action, 0.0))


func look_stick() -> Vector2:
	if playback != null:
		return playback.value(&"look_stick") as Vector2
	if _context in [Context.MENUS, Context.CHART, Context.COMMAND_WHEEL]:  # #68, #84: theirs
		return Vector2.ZERO
	return Input.get_vector(
		&"cam_left", &"cam_right", &"cam_up", &"cam_down", InputMapTable.STICK_DEADZONE
	)


## The right stick without the action dead zone (first-person head look applies its own).
func look_stick_raw() -> Vector2:
	if _context in [Context.MENUS, Context.CHART, Context.COMMAND_WHEEL]:
		return Vector2.ZERO
	return Input.get_vector(&"cam_left", &"cam_right", &"cam_up", &"cam_down", 0.0)


## Issue #84: the right stick, raw, while the command wheel is open (it picks a wedge).
func wheel_stick() -> Vector2:
	if _context != Context.COMMAND_WHEEL or playback != null:
		return Vector2.ZERO
	return Input.get_vector(&"cam_left", &"cam_right", &"cam_up", &"cam_down", 0.0)


func chart_stick() -> Vector2:
	if _context != Context.CHART:
		return Vector2.ZERO
	return Input.get_vector(
		&"steer_left", &"steer_right", &"chart_up", &"chart_down", InputMapTable.STICK_DEADZONE
	)


## Issue #68: the right stick in the chart (the tool wheel, the plotter's line).
func chart_look() -> Vector2:
	if _context != Context.CHART:
		return Vector2.ZERO
	return Input.get_vector(
		&"cam_left", &"cam_right", &"cam_up", &"cam_down", InputMapTable.STICK_DEADZONE
	)


## Issue #68: the bumpers in the chart (fine-tune by 1 degree): +1 right (main ease), -1 left
## (jib ease), 0 for none or both.
func chart_bumpers() -> int:
	if _context != Context.CHART:
		return 0
	var r: int = 1 if Input.is_action_pressed(&"main_ease") else 0
	var l: int = 1 if Input.is_action_pressed(&"jib_ease") else 0
	return r - l


func chart_zoom() -> float:
	if _context != Context.CHART:
		return 0.0
	return Input.get_action_strength(&"main_trim") - Input.get_action_strength(&"jib_trim")


func last_device() -> StringName:
	return _last_device


## What a button means in a context: { tap, hold, hold_s, end } (StringName commands; hold
## empty = fires tap on press). Empty Dictionary = the button does nothing there.
func route(ctx: Context, action: StringName) -> Dictionary:
	var table: Dictionary = CONTEXT_ROUTES.get(ctx, {})
	var cmds: Array = []
	if action in WHEEL_ACTIONS:
		if not wheel_enabled or not ctx in WHEEL_CONTEXTS:
			return {}
		cmds = [&"wheel_open" if action == &"command_wheel" else action]
	elif table.has(action):
		cmds = table[action]
	elif not ctx in EXCLUSIVE:
		cmds = SAILING_ROUTES.get(action, [])
	if cmds.is_empty():
		return {}
	var hold: StringName = cmds[1] if cmds.size() > 1 else &""
	return {
		"tap": cmds[0],
		"hold": hold,
		"hold_s": float(_hold_s.get(action, 0.0)) if hold != &"" else 0.0,
		"end": cmds[2] if cmds.size() > 2 else &"",
	}


func _input(event: InputEvent) -> void:
	_track_device(event)
	if _lost_shown and event is InputEventKey and event.is_pressed():
		_hide_lost()
		get_viewport().set_input_as_handled()
		return
	if _lost_shown:  # #78: nothing else gets through; A resumes once the pad is back
		if (
			_lost_back
			and event is InputEventJoypadButton
			and event.is_pressed()
			and event.is_action_pressed(&"ui_accept")
		):
			_hide_lost()
		get_viewport().set_input_as_handled()
		return
	if playback != null:
		return  # a playback ignores live devices
	for action: StringName in BUTTONS:
		if action == &"auto_mode" and wheel_enabled and event.is_action(&"command_wheel"):
			continue  # #84: in Learn, L3 is the command wheel
		if event.is_action_pressed(action):
			_press(action)
		elif event.is_action_released(action):
			_release(action)


func _process(delta: float) -> void:
	for a: StringName in _table_actions:
		if Input.is_action_pressed(a):
			_held[a] = float(_held.get(a, 0.0)) + delta
		else:
			_held.erase(a)
	for action: StringName in _tap_wait.keys():
		var w: Dictionary = _tap_wait[action]
		w["t"] = float(w["t"]) + delta
		if float(w["t"]) >= DOUBLE_TAP_S:
			_tap_wait.erase(action)
			_emit((w["r"] as Dictionary)["tap"])
	for action: StringName in _pressed.keys():
		var p: Dictionary = _pressed[action]
		if p["fired"]:
			continue
		p["t"] = float(p["t"]) + delta
		var r: Dictionary = p["r"]
		var hold_s: float = r["hold_s"]
		var t: float = p["t"]
		if t >= hold_s - HOLD_EPS:
			p["fired"] = true
			if hold_s > TAP_MAX_S:
				hold_progress.emit(r["hold"], 1.0)
			_emit(r["hold"])
		elif t >= TAP_MAX_S and hold_s > TAP_MAX_S:
			hold_progress.emit(r["hold"], (t - TAP_MAX_S) / (hold_s - TAP_MAX_S))


func _press(action: StringName) -> void:
	if _pressed.has(action):
		return
	var r: Dictionary = route(_context, action)
	if r.is_empty():
		return
	var has_hold: bool = r["hold"] != &""
	if has_hold and hold_to_toggle:
		_press_toggle(action, r)
		return
	_pressed[action] = {"t": 0.0, "r": r, "fired": not has_hold}
	if not has_hold:
		_emit(r["tap"])


## Hold to toggle: a tap waits DOUBLE_TAP_S for a second one; the second does the hold (and a
## hold with an end command stays on until the next tap ends it).
func _press_toggle(action: StringName, r: Dictionary) -> void:
	_pressed[action] = {"t": 0.0, "r": r, "fired": true, "toggle": true}
	if _toggled.has(action):
		var on: Dictionary = _toggled[action]
		_toggled.erase(action)
		_emit(on["end"])
	elif _tap_wait.has(action):
		_tap_wait.erase(action)
		_emit(r["hold"])
		if r["end"] != &"":
			_toggled[action] = r
	else:
		_tap_wait[action] = {"t": 0.0, "r": r}


func _release(action: StringName) -> void:
	if action == &"command_wheel" and wheel_enabled and _context == Context.COMMAND_WHEEL:
		_emit(&"wheel_release")
	if not _pressed.has(action):
		return
	var p: Dictionary = _pressed[action]
	_pressed.erase(action)
	var r: Dictionary = p["r"]
	if r["hold"] == &"" or p.get("toggle", false):
		return
	if p["fired"]:
		if r["end"] != &"":
			_emit(r["end"])
		return
	if float(r["hold_s"]) > TAP_MAX_S and float(p["t"]) >= TAP_MAX_S:
		hold_progress.emit(r["hold"], 0.0)
	if float(p["t"]) < TAP_MAX_S:
		_emit(r["tap"])


## A context change drops every pending press (a hold already running is ended cleanly).
func _cancel_pressed() -> void:
	_tap_wait.clear()
	for action: StringName in _toggled.keys():
		_emit((_toggled[action] as Dictionary)["end"])
	_toggled.clear()
	for action: StringName in _pressed.keys():
		var p: Dictionary = _pressed[action]
		var r: Dictionary = p["r"]
		if r["hold"] == &"" or p.get("toggle", false):
			continue
		if p["fired"]:
			if r["end"] != &"":
				_emit(r["end"])
		elif float(r["hold_s"]) > TAP_MAX_S and float(p["t"]) >= TAP_MAX_S:
			hold_progress.emit(r["hold"], 0.0)
	_pressed.clear()


func _emit(name: StringName) -> void:
	if name == &"":
		return
	command.emit(name)
	if name == &"help":
		show_help()


func _track_device(event: InputEvent) -> void:
	var kind: StringName = &""
	if event is InputEventJoypadButton:
		kind = _pad(event.device)
	elif event is InputEventJoypadMotion:
		if absf((event as InputEventJoypadMotion).axis_value) >= DEVICE_SWITCH_AXIS:
			kind = _pad(event.device)
	elif event is InputEventKey or event is InputEventMouseButton:
		kind = Glyphs.DEVICE_KEYBOARD
	if kind != &"" and kind != _last_device:
		_last_device = kind
		device_changed.emit(kind)


func _pad(device: int) -> StringName:
	_active_pad = device
	return Glyphs.pad_kind(Input.get_joy_name(device))


func _on_joy_connection_changed(device: int, connected: bool) -> void:
	if connected:
		if _lost_shown and device == _active_pad:
			reconnected()
		return
	if device != _active_pad or _last_device == Glyphs.DEVICE_KEYBOARD:
		return
	_show_lost()


func controller_lost_shown() -> bool:
	return _lost_shown


## Issue #78: the lost pad is connected again: the screen asks for A before play resumes.
func reconnected() -> void:
	if not _lost_shown:
		return
	_lost_back = true
	var prompt: RichTextLabel = _lost.get_node_or_null("Center/Box/Prompt") as RichTextLabel
	if prompt != null:
		MainMenu.fill_hint(prompt, "MSG_RECONNECTED")
		prompt.visible = true


func _show_lost() -> void:
	if _lost_shown:
		return
	_lost_shown = true
	_lost_back = false
	_lost_paused = not Clock.paused
	Clock.paused = true
	if _lost == null:
		_lost = LOST_SCENE.instantiate() as CanvasLayer
		add_child(_lost)
	_lost.visible = true


func _hide_lost() -> void:
	if not _lost_shown:
		return
	_lost_shown = false
	_lost_back = false
	if _lost != null:
		_lost.visible = false
		var prompt: Control = _lost.get_node_or_null("Center/Box/Prompt") as Control
		if prompt != null:
			prompt.visible = false
	if _lost_paused:
		Clock.paused = false
	_lost_paused = false


func help_open() -> bool:
	return _help_open


## Opens the help overlay listing the controls of the current context (H, or the pause menu).
func show_help() -> void:
	if _help_open:
		return
	var ctx: Context = _context
	_help_open = true
	_help_paused = not Clock.paused
	Clock.paused = true
	_help_set_menus = not _active.has(Context.MENUS)
	request_context(Context.MENUS, true)
	if _help == null:
		_help = HELP_SCENE.instantiate() as CanvasLayer
		add_child(_help)
	# Deferred, so the key press that opened it does not also close it.
	_help.call_deferred(&"open", ctx, _last_device)


func hide_help() -> void:
	if not _help_open:
		return
	_help_open = false
	if _help != null:
		_help.call(&"close")
	if _help_set_menus:
		request_context(Context.MENUS, false)
	_help_set_menus = false
	if _help_paused:
		Clock.paused = false
	_help_paused = false
