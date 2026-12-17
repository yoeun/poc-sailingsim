class_name Remap
extends RefCounted
## Control rebinding rules (#77): which rows can be rebound, the bindings stored in
## Settings [controls] ("pad/<action>" / "keys/<action>" = an event description), and the clash
## check. Two actions clash when they share an input in the same list and can both fire in one
## context (InputRouter's routes: an action listed for a context, or a Sailing action not
## overridden there). Default pairs in InputMapTable.SHARED_OK never warn while both keep their
## default binding. Rows come from InputMapTable.rows(), so actions added later appear by
## themselves; a row may carry "group" (StringName, see GROUPS) and "contexts" (Array of
## InputRouter.Context) for actions InputRouter does not route.

const SECTION := "controls"
const PAD: StringName = &"pad"
const KEYS: StringName = &"keys"
const LISTS: Array[StringName] = [&"pad", &"keys"]
const GROUPS: Array[StringName] = [&"sailing", &"chart", &"docking", &"learn", &"menus"]
const GROUP_KEYS: Dictionary = {
	&"sailing": "CTRL_GROUP_SAILING",
	&"chart": "CTRL_GROUP_CHART",
	&"docking": "CTRL_GROUP_DOCKING",
	&"learn": "CTRL_GROUP_LEARN",
	&"menus": "CTRL_GROUP_MENUS",
}
## The Menu button (pad) and Esc (keys) open the pause menu and can't be unbound or taken.
const LOCKED: Array[StringName] = [&"pause"]
const STICK_AXES: Array[int] = [
	JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y
]
const TRIGGER_PRESS: float = 0.5
const MENU_ACTIONS: Array[StringName] = [&"ui_accept", &"ui_cancel", &"ui_tab_prev", &"ui_tab_next"]

## Tests: a table to use instead of InputMapTable.rows() (empty = the real table).
static var rows_override: Array[Dictionary] = []
## InputMapTable.rows() builds the whole table (new InputEvents) on every call, and the clash
## check looks rows up thousands of times: build it once here, and index it by action.
static var _real_rows: Array[Dictionary] = []
static var _indexed: Array[Dictionary] = []
static var _by_action: Dictionary = {}


static func table() -> Array[Dictionary]:
	if not rows_override.is_empty():
		return rows_override
	if _real_rows.is_empty():
		_real_rows = InputMapTable.rows()
	return _real_rows


static func row(action: StringName) -> Dictionary:
	var rows: Array[Dictionary] = table()
	if not is_same(rows, _indexed):
		_indexed = rows
		_by_action.clear()
		for r: Dictionary in rows:
			if not _by_action.has(r["action"]):
				_by_action[r["action"]] = r
	return _by_action.get(action, {})


static func group_of(r: Dictionary) -> StringName:
	if r.has("group"):
		return StringName(r["group"])
	var a: StringName = r["action"]
	if a in MENU_ACTIONS:
		return &"menus"
	if a in [&"chart", &"chart_up", &"chart_down"]:
		return &"chart"
	return &"sailing"


## Can this row be rebound in this list? Not the Menu / Esc row, and on the pad not the sticks.
static func rebindable(r: Dictionary, list: StringName) -> bool:
	if StringName(r["action"]) in LOCKED:
		return false
	if list == PAD:
		for ev: InputEvent in r["pad"]:
			if ev is InputEventJoypadMotion and (ev as InputEventJoypadMotion).axis in STICK_AXES:
				return false
	return true


static func key_for(action: StringName, list: StringName) -> String:
	return String(list) + "/" + String(action)


static func default_events(r: Dictionary, list: StringName) -> Array[InputEvent]:
	var out: Array[InputEvent] = []
	for ev: InputEvent in r["pad" if list == PAD else "keys"]:
		out.append(ev)
	return out


## The action's bindings in one list now (the player's, else the defaults).
static func events(action: StringName, list: StringName) -> Array[InputEvent]:
	var k: String = key_for(action, list)
	if Settings.cfg.has_section_key(SECTION, k):
		var ev: InputEvent = from_dict(Settings.cfg.get_value(SECTION, k, {}))
		if ev != null:
			return [ev] as Array[InputEvent]
	return default_events(row(action), list)


static func is_default(action: StringName, list: StringName) -> bool:
	return not Settings.cfg.has_section_key(SECTION, key_for(action, list))


# --- event descriptions ---


static func to_dict(ev: InputEvent) -> Dictionary:
	if ev is InputEventJoypadButton:
		return {"type": "joy_button", "index": int((ev as InputEventJoypadButton).button_index)}
	if ev is InputEventJoypadMotion:
		var m := ev as InputEventJoypadMotion
		return {"type": "joy_axis", "axis": int(m.axis), "sign": 1 if m.axis_value >= 0.0 else -1}
	if ev is InputEventKey:
		var k := ev as InputEventKey
		var code: Key = k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
		return {"type": "key", "keycode": int(code)}
	if ev is InputEventMouseButton:
		return {"type": "mouse_button", "index": int((ev as InputEventMouseButton).button_index)}
	return {}


## The event a description stands for, or null if it is malformed.
static func from_dict(v: Variant) -> InputEvent:
	if not v is Dictionary:
		return null
	var d: Dictionary = v
	match str(d.get("type", "")):
		"joy_button":
			return InputMapTable.btn(int(d.get("index", -1)) as JoyButton)
		"joy_axis":
			var s: float = 1.0 if int(d.get("sign", 1)) >= 0 else -1.0
			return InputMapTable.axis(int(d.get("axis", 0)) as JoyAxis, s)
		"key":
			return InputMapTable.key(int(d.get("keycode", 0)) as Key)
		"mouse_button":
			var mb := InputEventMouseButton.new()
			mb.button_index = int(d.get("index", 1)) as MouseButton
			return mb
	return null


## Same physical input (button, axis direction, key or mouse button)?
static func same_input(a: InputEvent, b: InputEvent) -> bool:
	if a == null or b == null:
		return false
	return to_dict(a) == to_dict(b) and not to_dict(a).is_empty()


## The binding a captured event makes for a list, or null if it does not belong there: on the
## pad a button, D-pad direction or trigger; on the keyboard a key or mouse button.
static func capture(ev: InputEvent, list: StringName) -> InputEvent:
	if list == PAD:
		if ev is InputEventJoypadButton and ev.is_pressed():
			return InputMapTable.btn((ev as InputEventJoypadButton).button_index)
		if ev is InputEventJoypadMotion:
			var m := ev as InputEventJoypadMotion
			var trig: bool = m.axis in [JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT]
			if trig and m.axis_value >= TRIGGER_PRESS:
				return InputMapTable.axis(m.axis, 1.0)
		return null
	if ev is InputEventKey and ev.is_pressed() and not (ev as InputEventKey).echo:
		var k := ev as InputEventKey
		var code: Key = k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
		return InputMapTable.key(code)
	if ev is InputEventMouseButton and ev.is_pressed():
		return from_dict(
			{"type": "mouse_button", "index": (ev as InputEventMouseButton).button_index}
		)
	return null


## Is this input reserved for the Menu / Esc row (it can't be given to another action)?
static func reserved(ev: InputEvent, list: StringName) -> bool:
	for a: StringName in LOCKED:
		for e: InputEvent in default_events(row(a), list):
			if same_input(e, ev):
				return true
	return false


# --- contexts and clashes ---


## The contexts in which an action can fire.
static func contexts_of(action: StringName) -> Array[int]:
	var out: Array[int] = []
	var r: Dictionary = row(action)
	if r.has("contexts"):
		for c: Variant in r["contexts"]:
			out.append(int(c))
		return out
	for c: int in InputRouter.Context.values():
		if _fires_in(action, c):
			out.append(c)
	return out


static func _fires_in(action: StringName, ctx: int) -> bool:
	var boat: bool = InputRouter.boat_input_active_in(ctx)
	var chart: bool = ctx == InputRouter.Context.CHART
	var menus: bool = ctx == InputRouter.Context.MENUS
	if action in MENU_ACTIONS:
		return menus
	if action in InputRouter.WHEEL_ACTIONS:  # #84: Learn's command wheel
		return ctx in InputRouter.WHEEL_CONTEXTS
	match action:
		&"chart_up", &"chart_down":
			return chart
		&"steer_left", &"steer_right", &"main_trim", &"jib_trim":
			return boat or chart
		&"main_ease", &"jib_ease":
			return boat or chart  # #68: fine-tune in the chart tools
		&"cam_left", &"cam_right", &"cam_up", &"cam_down":
			return not menus
	if action in InputRouter.BUTTONS:
		return not InputRouter.route(ctx, action).is_empty()
	return boat


static func overlap(a: StringName, b: StringName) -> bool:
	var cb: Array[int] = contexts_of(b)
	for c: int in contexts_of(a):
		if c in cb:
			return true
	return false


## The action plus every command it gives in any context (to match SHARED_OK entries).
static func _names(action: StringName) -> Array[StringName]:
	var out: Array[StringName] = [action]
	for c: int in InputRouter.Context.values():
		var rt: Dictionary = InputRouter.route(c, action)
		for k: String in ["tap", "hold", "end"]:
			var n: StringName = rt.get(k, &"")
			if n != &"" and not out.has(n):
				out.append(n)
	return out


## A SHARED_OK pair, both still on their default binding in this list?
static func shared_ok(a: StringName, b: StringName, list: StringName) -> bool:
	if not (is_default(a, list) and is_default(b, list)):
		return false
	var na: Array[StringName] = _names(a)
	var nb: Array[StringName] = _names(b)
	for p: Array in InputMapTable.SHARED_OK:
		var x: StringName = p[0]
		var y: StringName = p[1]
		if (x in na and y in nb) or (y in na and x in nb):
			return true
	return false


## The other actions in the list that would clash with `action` bound to `ev`.
static func clashes_with(action: StringName, list: StringName, ev: InputEvent) -> Array[StringName]:
	var out: Array[StringName] = []
	for r: Dictionary in table():
		var other: StringName = r["action"]
		if other == action:
			continue
		var hit: bool = false
		for e: InputEvent in events(other, list):
			if same_input(e, ev):
				hit = true
		if hit and overlap(action, other) and not shared_ok(action, other, list):
			out.append(other)
	return out


## Every clashing pair now: [list, action_a, action_b] (a before b in table order).
static func clash_pairs() -> Array:
	var out: Array = []
	var rows: Array[Dictionary] = table()
	for list: StringName in LISTS:
		for i: int in rows.size():
			var a: StringName = rows[i]["action"]
			for ev: InputEvent in events(a, list):
				for b: StringName in clashes_with(a, list, ev):
					var j: int = _index(rows, b)
					if j > i and not _has_pair(out, list, a, b):
						out.append([list, a, b])
	return out


static func clash_count() -> int:
	return clash_pairs().size()


## Does this row clash with another in its list? (Checks every pair: for many rows, take
## clashing() once.)
static func is_clashing(action: StringName, list: StringName) -> bool:
	return clashing(list).has(action)


## The actions of a list that clash with another one now (action -> true).
static func clashing(list: StringName) -> Dictionary:
	var out: Dictionary = {}
	for p: Array in clash_pairs():
		if p[0] == list:
			out[p[1]] = true
			out[p[2]] = true
	return out


static func _index(rows: Array[Dictionary], action: StringName) -> int:
	for i: int in rows.size():
		if rows[i]["action"] == action:
			return i
	return -1


static func _has_pair(pairs: Array, list: StringName, a: StringName, b: StringName) -> bool:
	for p: Array in pairs:
		if p[0] == list and p[1] == a and p[2] == b:
			return true
	return false


# --- changes (each saves and re-applies the InputMap through Settings.changed) ---


## Binds `ev` to the action in the list (keep both: no check here).
static func bind(action: StringName, list: StringName, ev: InputEvent) -> void:
	Settings.set_value(SECTION, key_for(action, list), to_dict(ev))


## Gives `action` the input `ev` and `other` the action's old binding.
static func swap(action: StringName, other: StringName, list: StringName, ev: InputEvent) -> void:
	var old: Array[InputEvent] = events(action, list)
	if not old.is_empty():
		Settings.set_value(SECTION, key_for(other, list), to_dict(old[0]))
	else:
		Settings.erase_value(SECTION, key_for(other, list))
	bind(action, list, ev)


static func reset_row(action: StringName, list: StringName) -> void:
	Settings.erase_value(SECTION, key_for(action, list))


static func reset_list(list: StringName) -> void:
	Settings.erase_prefix(SECTION, String(list) + "/")


## The glyph name of a list's binding for a device kind (pad lists: the pad kind).
static func glyph_for(action: StringName, list: StringName, device: StringName) -> StringName:
	var evs: Array[InputEvent] = events(action, list)
	if evs.is_empty():
		return &""
	return Glyphs.glyph_name(evs[0], device if list == PAD else Glyphs.DEVICE_KEYBOARD)
