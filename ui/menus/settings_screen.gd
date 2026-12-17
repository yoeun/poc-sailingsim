class_name SettingsScreen
extends Control
## The settings screen (#77, spec section 20): tabs Graphics, Display, Audio, Camera, HUD,
## Controls (Gamepad and Keyboard & mouse lists), Accessibility, Gameplay, switched with L1 / R1
## (or a click). Every change is applied and saved at once (Settings.set_value), so there is no
## Apply button; B goes back. Opened by the main menu and the pause menu (Settings, and Controls
## straight on the Controls tab with the "Button map" key X showing the help overlay). Text
## follows HUD > Text size. Gamepad first; mouse and keyboard work too.

signal back_requested

const PAGES: Array[StringName] = [
	&"graphics",
	&"display",
	&"audio",
	&"camera",
	&"hud",
	&"controls_pad",
	&"controls_keys",
	&"accessibility",
	&"gameplay",
]
const TABS: Array[StringName] = [
	&"graphics", &"display", &"audio", &"camera", &"hud", &"controls", &"accessibility", &"gameplay"
]
const CAPTURE_S: float = 5.0
const PANEL_MAX := Vector2(1200.0, 760.0)
const PANEL_MARGIN: float = 40.0
const HINT_GLYPH_PX: int = 32
const BASE_THEME: Theme = preload("res://ui/menus/menu_theme.tres")

## The page shown (one of PAGES).
var page: StringName = &"graphics"
## Opened from the pause menu's Controls item: X (or H) shows the help overlay's button map.
var button_map: bool = false
## Steam Deck: no window mode or resolution rows (tests set it).
var deck: bool = FirstLaunchCard.is_deck()
## Rows of the page shown, top to bottom (focusable ones).
var rows: Array[SettingsRows.Row] = []
## Rebinding: the action waiting for an input, its list, the seconds left, B pressed once.
var capture_action: StringName = &""
var capture_list: StringName = &""
var capture_left: float = 0.0
var capture_b_once: bool = false
## A clash waiting for Swap / Keep both / Cancel: { action, list, event, others }.
var pending: Dictionary = {}
var text_scale: float = 1.0

var _panel: PanelContainer
var _title: Label
var _clashes: Label
var _tabs: Array[Button] = []
var _sub: HBoxContainer
var _sub_buttons: Array[Button] = []
var _scroll: ScrollContainer
var _rows_box: VBoxContainer
var _hint: RichTextLabel
var _modal: PanelContainer
var _modal_text: Label
var _modal_list: MenuList
var _refresh_queued: bool = false
var _help_focus: StringName = &""
var _last_focus: StringName = &""
var _note: Label
var _clashing: Dictionary = {}  # the page's clashing actions (action -> true), found once a build


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_frame()
	_apply_text_scale()
	if not Settings.changed.is_connected(_on_settings_changed):
		Settings.changed.connect(_on_settings_changed)
	if not InputRouter.device_changed.is_connected(_on_device_changed):
		InputRouter.device_changed.connect(_on_device_changed)
	open_page(page)


func _exit_tree() -> void:
	if Settings.changed.is_connected(_on_settings_changed):
		Settings.changed.disconnect(_on_settings_changed)
	if InputRouter.device_changed.is_connected(_on_device_changed):
		InputRouter.device_changed.disconnect(_on_device_changed)


# --- pages ---


## Shows a page (focus on its first row, or on `focus_id`).
func open_page(p: StringName, focus_id: StringName = &"") -> void:
	if not p in PAGES:
		p = &"graphics"
	page = p
	_message("")
	_build_rows()
	_update_tabs()
	_update_header()
	_update_hint()
	if focus_id != &"" and row(focus_id) != null:
		_focus_row(row(focus_id))
	elif not rows.is_empty():
		_focus_row(rows[0])


## L1 / R1: the previous / next page. The Controls tab has two lists; the one for the device
## in use comes first (controls_order()).
func next_page(dir: int) -> void:
	Cues.play(&"ui_click")
	open_page(page_after(page, dir))


## The page L1 (dir -1) / R1 (dir 1) goes to from `p`.
func page_after(p: StringName, dir: int) -> StringName:
	var order: Array[StringName] = controls_order()
	var j: int = order.find(p)
	if j >= 0 and j + dir >= 0 and j + dir < order.size():
		return order[j + dir]
	var t: int = TABS.find(tab_of(p))
	var nt: StringName = TABS[posmod(t + dir, TABS.size())]
	if nt == &"controls":
		return order[0] if dir > 0 else order[order.size() - 1]
	return nt


## The Controls tab's lists, the one for the device in use first: Keyboard & mouse after a key
## or mouse press (not on a Deck), else Gamepad.
func controls_order() -> Array[StringName]:
	if not deck and InputRouter.last_device() == Glyphs.DEVICE_KEYBOARD:
		return [&"controls_keys", &"controls_pad"]
	return [&"controls_pad", &"controls_keys"]


func tab_of(p: StringName) -> StringName:
	return &"controls" if String(p).begins_with("controls") else p


func row(id: StringName) -> SettingsRows.Row:
	for r: SettingsRows.Row in rows:
		if r.id == id:
			return r
	return null


func row_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for r: SettingsRows.Row in rows:
		out.append(r.id)
	return out


## The rows of a page as data: { kind, id, label, desc, ... } (see _make_row).
func page_spec(p: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	match p:
		&"graphics":
			out = _graphics_spec()
		&"display":
			out = _display_spec()
		&"audio":
			out = [
				_slider("audio", "master", "SET_MASTER", 0.0, 100.0, 5.0),
				_slider("audio", "music", "SET_MUSIC", 0.0, 100.0, 5.0),
				_slider("audio", "effects", "SET_EFFECTS", 0.0, 100.0, 5.0),
				_slider("audio", "ambience", "SET_AMBIENCE", 0.0, 100.0, 5.0),
			]
		&"camera":
			out = [
				_slider("camera", "sensitivity", "SET_SENSITIVITY", 0.5, 2.0, 0.05, _fmt_times),
				_toggle("camera", "invert_x", "SET_INVERT_X"),
				_toggle("camera", "invert_y", "SET_INVERT_Y"),
				_slider("camera", "first_person_roll", "SET_FP_ROLL", 0.0, 1.0, 0.05, _fmt_pct),
			]
		&"hud":
			out = [
				_toggle("hud", "depth_chart", "SET_HUD_DEPTH"),
				_toggle("hud", "wind_rose", "SET_HUD_ROSE"),
				_toggle("hud", "compass_tape", "SET_HUD_COMPASS"),
				_toggle("hud", "event_messages", "SET_HUD_EVENTS"),
				_toggle("hud", "gust_warning", "SET_HUD_GUST"),
				_toggle("hud", "trim_bands", "SET_HUD_TRIM"),
				_toggle("hud", "show_fps", "SET_HUD_FPS"),
				_option(
					"hud", "text_scale", "SET_TEXT_SIZE", ["100%", "125%", "150%"], [1.0, 1.25, 1.5]
				),
			]
		&"controls_pad":
			out = _controls_spec(Remap.PAD)
		&"controls_keys":
			out = _controls_spec(Remap.KEYS)
		&"accessibility":
			out = [
				_toggle("accessibility", "colour_blind_marks", "SET_COLOUR_BLIND"),
				_toggle("accessibility", "reduced_shake", "SET_REDUCED_SHAKE"),
				_toggle("accessibility", "hold_to_toggle", "SET_HOLD_TOGGLE"),
				_toggle("accessibility", "captions", "SET_CAPTIONS"),
				_toggle("accessibility", "reduced_flashes", "SET_REDUCED_FLASHES"),
				{"kind": &"text", "label": "SET_COLOUR_NOTE"},
			]
		&"gameplay":
			out = [
				_slider("hud", "shallow_alarm_m", "SET_SHALLOW", 1.0, 10.0, 0.5, _fmt_m),
				_toggle("gameplay", "auto_mode_allowed", "SET_AUTO_ALLOWED"),
				_toggle("gameplay", "tutorial_hints", "SET_HINTS"),
				{
					"kind": &"action",
					"id": &"hints_reset",
					"label": "SET_HINTS_AGAIN",
					"desc": "SET_HINTS_AGAIN_DESC",
					"call": _reset_hints,
				},
				_option(
					"gameplay",
					"breakdowns",
					"SET_BREAKDOWNS",
					["SET_BREAKDOWNS_OFF", "SET_BREAKDOWNS_RARE"],
					["off", "rare"]
				),
			]
	return out


func _graphics_spec() -> Array[Dictionary]:
	var presets: Array = ["SET_PRESET_LOW", "SET_PRESET_MEDIUM", "SET_PRESET_HIGH"]
	presets.append("SET_PRESET_DECK")
	presets.append("SET_PRESET_CUSTOM")
	var pr: Dictionary = _option(
		"graphics", "preset", "SET_PRESET", presets, ["low", "medium", "high", "deck", "custom"]
	)
	pr["skip"] = ["custom"]
	return [
		pr,
		_option(
			"graphics",
			"render_scale",
			"SET_RENDER_SCALE",
			["75%", "85%", "100%"],
			[0.75, 0.85, 1.0]
		),
		_option(
			"graphics",
			"max_3d_pixels",
			"SET_MAX_3D",
			["1280 × 800", "1920 × 1200", "2560 × 1600", "SET_NATIVE"],
			[1280 * 800, 1920 * 1200, 2560 * 1600, 0]
		),
		_option("graphics", "msaa", "SET_MSAA", ["SET_OFF", "2x", "4x"], [0, 2, 4]),
		_option(
			"graphics",
			"shadow_size",
			"SET_SHADOWS",
			["SET_OFF", "512", "1024", "2048"],
			[0, 512, 1024, 2048]
		),
		_option(
			"graphics",
			"ocean_grid",
			"SET_OCEAN",
			["100 × 100", "150 × 150", "200 × 200"],
			[100, 150, 200]
		),
		_option("graphics", "clouds", "SET_CLOUDS", ["20", "30", "40"], [20, 30, 40]),
		_option(
			"graphics",
			"rain_drops",
			"SET_RAIN",
			["2,000", "3,000", "4,000", "6,000"],
			[2000, 3000, 4000, 6000]
		),
		_toggle("graphics", "ssao", "SET_SSAO"),
	]


func _display_spec() -> Array[Dictionary]:
	var out: Array[Dictionary] = [
		_option(
			"display",
			"frame_cap",
			"SET_FRAME_CAP",
			["30", "40", "60", "SET_UNLIMITED"],
			GraphicsApplier.FRAME_CAPS.duplicate()
		),
		{"kind": &"text", "label": "SET_VSYNC_NOTE"},
	]
	if deck:
		return out
	out.append(
		_option(
			"display",
			"window_mode",
			"SET_WINDOW",
			["SET_WINDOWED", "SET_FULLSCREEN", "SET_BORDERLESS"],
			GraphicsApplier.WINDOW_MODES.duplicate()
		)
	)
	if str(Settings.get_or_default("display", "window_mode")) == "windowed":
		var res: Array = []
		for r: String in GraphicsApplier.RESOLUTIONS:
			res.append(r.replace("x", " × "))
		out.append(
			_option(
				"display",
				"resolution",
				"SET_RESOLUTION",
				res,
				GraphicsApplier.RESOLUTIONS.duplicate()
			)
		)
	return out


func _controls_spec(list: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = [
		{
			"kind": &"action",
			"id": &"reset_list",
			"label": "SET_RESET_LIST",
			"desc": "SET_RESET_LIST_DESC",
			"call": _reset_list.bind(list),
		}
	]
	var device: StringName = _device_for(list)
	for g: StringName in Remap.GROUPS:
		var group_rows: Array[Dictionary] = []
		for r: Dictionary in Remap.table():
			if Remap.group_of(r) != g:
				continue
			var a: StringName = r["action"]
			(
				group_rows
				. append(
					{
						"kind": &"binding" if Remap.rebindable(r, list) else &"fixed",
						"id": a,
						"label": action_label(r),
						"desc": "SET_BIND_DESC" if Remap.rebindable(r, list) else "SET_FIXED_DESC",
						"action": a,
						"list": list,
						"note": hold_note(r),
						"glyph": Remap.glyph_for(a, list, device),
					}
				)
			)
		if group_rows.is_empty():
			continue
		out.append({"kind": &"group", "label": Remap.GROUP_KEYS[g]})
		out.append_array(group_rows)
	return out


## "Steer left" (CTRL_<ACTION> when the table's label is shared), else the table's label.
func action_label(r: Dictionary) -> String:
	var k: String = "CTRL_" + String(r["action"]).to_upper()
	return k if tr(k) != k else String(r["label_key"])


## "Hold 2 s" for an action with a hold time (the time stays with the action when rebound).
func hold_note(r: Dictionary) -> String:
	var h: float = float(r.get("hold_s", 0.0))
	if h <= 0.0:
		return ""
	return tr("SET_HOLD_NOTE").replace("{s}", String.num(h, 1).trim_suffix(".0"))


func _slider(
	section: String,
	key: String,
	label: String,
	lo: float,
	hi: float,
	step_by: float,
	fmt: Callable = Callable()
) -> Dictionary:
	return {
		"kind": &"slider",
		"id": StringName(key),
		"section": section,
		"key": key,
		"label": label,
		"desc": label + "_DESC",
		"min": lo,
		"max": hi,
		"step": step_by,
		"format": fmt,
	}


func _toggle(section: String, key: String, label: String) -> Dictionary:
	return {
		"kind": &"toggle",
		"id": StringName(key),
		"section": section,
		"key": key,
		"label": label,
		"desc": label + "_DESC",
	}


func _option(
	section: String, key: String, label: String, texts: Array, values: Array
) -> Dictionary:
	return {
		"kind": &"option",
		"id": StringName(key),
		"section": section,
		"key": key,
		"label": label,
		"desc": label + "_DESC",
		"texts": texts,
		"values": values,
	}


static func _fmt_times(v: float) -> String:
	return "%.2f×" % v


static func _fmt_pct(v: float) -> String:
	return "%d%%" % roundi(v * 100.0)


static func _fmt_m(v: float) -> String:
	return "%.1f m" % v


func _build_rows() -> void:
	for c: Node in _rows_box.get_children():
		_rows_box.remove_child(c)
		c.queue_free()
	rows.clear()
	var specs: Array[Dictionary] = page_spec(page)
	_clashing.clear()
	if String(page).begins_with("controls"):
		_clashing = Remap.clashing(Remap.KEYS if page == &"controls_keys" else Remap.PAD)
	for spec: Dictionary in specs:
		var c: Control = _make_row(spec)
		if c == null:
			continue
		_rows_box.add_child(c)
		if c is SettingsRows.Row and (c as SettingsRows.Row).focus_mode != Control.FOCUS_NONE:
			rows.append(c as SettingsRows.Row)
	_wire()


func _make_row(spec: Dictionary) -> Control:
	var kind: StringName = spec["kind"]
	var label: String = tr(String(spec.get("label", "")))
	var desc: String = _desc_text(String(spec.get("desc", "")))
	var c: Control = null
	match kind:
		&"text", &"group":
			var l := Label.new()
			l.text = label
			l.theme_type_variation = &"SettingsGroup" if kind == &"group" else &"MenuReason"
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			c = l
		&"option":
			c = _make_option(spec, label, desc)
		&"toggle":
			var t := SettingsRows.Toggle.new(spec["id"], label, desc)
			t.setup(bool(Settings.get_or_default(spec["section"], spec["key"])))
			t.value_changed.connect(_on_value.bind(spec))
			c = t
		&"slider":
			var s := SettingsRows.SliderRow.new(spec["id"], label, desc)
			var v: float = float(Settings.get_or_default(spec["section"], spec["key"]))
			s.setup(spec["min"], spec["max"], spec["step"], v, spec.get("format", Callable()))
			s.value_changed.connect(_on_value.bind(spec))
			c = s
		&"action":
			var a := SettingsRows.Action.new(spec["id"], label, desc, "›")
			a.activated.connect(spec["call"])
			c = a
		&"binding", &"fixed":
			c = _make_binding(spec, label, desc)
	return c


func _make_option(spec: Dictionary, label: String, desc: String) -> SettingsRows.Option:
	var o := SettingsRows.Option.new(spec["id"], label, desc)
	var texts: Array[String] = []
	for t: Variant in spec["texts"]:
		texts.append(tr(str(t)))
	o.setup(texts, spec["values"], Settings.get_or_default(spec["section"], spec["key"]))
	o.skip = spec.get("skip", [])
	o.value_changed.connect(_on_value.bind(spec))
	return o


func _make_binding(spec: Dictionary, label: String, desc: String) -> SettingsRows.Binding:
	var b := SettingsRows.Binding.new(spec["id"], label, desc)
	var clash: bool = _clashing.has(spec["action"])
	b.setup(spec["action"], spec["list"], spec["note"], spec["glyph"], clash)
	if spec["kind"] == &"fixed":
		b.focus_mode = Control.FOCUS_NONE
		b.modulate = Color(1, 1, 1, 0.6)
	else:
		b.activated.connect(start_capture.bind(StringName(spec["action"])))
	return b


func _desc_text(key: String) -> String:
	if key == "":
		return ""
	var t: String = tr(key)
	return "" if t == key else t


## A row's new value: saved and applied at once.
func _on_value(value: Variant, spec: Dictionary) -> void:
	var section: String = spec["section"]
	var key: String = spec["key"]
	if section == "graphics" and key == "preset":
		Settings.apply_preset(StringName(str(value)))
		return
	Settings.set_value(section, key, value)


func _reset_hints() -> void:
	Hints.reset_all()
	_message(tr("SET_HINTS_AGAIN_DONE"))


func _reset_list(list: StringName) -> void:
	Remap.reset_list(list)


## Up / down wrap through the rows; left / right stay (the rows use them).
func _wire() -> void:
	var n: int = rows.size()
	for i: int in n:
		var c: Control = rows[i]
		c.focus_neighbor_top = c.get_path_to(rows[(i - 1 + n) % n])
		c.focus_neighbor_bottom = c.get_path_to(rows[(i + 1) % n])
		c.focus_neighbor_left = NodePath(".")
		c.focus_neighbor_right = NodePath(".")
		c.focus_previous = c.focus_neighbor_top
		c.focus_next = c.focus_neighbor_bottom


func _focus_row(r: Control) -> void:
	if r != null and r.is_inside_tree() and r.focus_mode != Control.FOCUS_NONE:
		r.grab_focus()


func focused_id() -> StringName:
	var f: Control = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	for r: SettingsRows.Row in rows:
		if r == f:
			return r.id
	return &""


## Settings changed (here or elsewhere): rebuild the page's values once, keeping the focus.
func _on_settings_changed(section: String, key: String, _value: Variant) -> void:
	if section == "hud" and key == "text_scale":
		_apply_text_scale()
	if not _refresh_queued:
		_refresh_queued = true
		_refresh.call_deferred()


func _refresh() -> void:
	_refresh_queued = false
	if not is_inside_tree():
		return
	var f: StringName = focused_id()
	var scroll: int = _scroll.scroll_vertical
	_build_rows()
	_update_header()
	_update_hint()
	if f != &"" and row(f) != null:
		_focus_row(row(f))
	_scroll.scroll_vertical = scroll


func _on_device_changed(_kind: StringName) -> void:
	_update_hint()
	if String(page).begins_with("controls"):
		_refresh()


## The pad kind whose glyphs a list shows (the keyboard list: keys and mouse).
func _device_for(list: StringName) -> StringName:
	if list == Remap.KEYS:
		return Glyphs.DEVICE_KEYBOARD
	var d: StringName = InputRouter.last_device()
	if d != Glyphs.DEVICE_KEYBOARD:
		return d
	var pads: Array[int] = Input.get_connected_joypads()
	if not pads.is_empty():
		return Glyphs.pad_kind(Input.get_joy_name(pads[0]))
	return Glyphs.DEVICE_DECK if deck else Glyphs.DEVICE_XBOX


# --- rebinding ---


## A on a binding row: "Press a button…" for 5 s (B or Esc cancels; B twice binds B).
func start_capture(action: StringName) -> void:
	var list: StringName = Remap.KEYS if page == &"controls_keys" else Remap.PAD
	if not Remap.rebindable(Remap.row(action), list):
		return
	capture_action = action
	_last_focus = action
	capture_list = list
	capture_left = CAPTURE_S
	capture_b_once = false
	_show_modal(_capture_text(), false)


func capturing() -> bool:
	return capture_action != &""


func cancel_capture() -> void:
	capture_action = &""
	_hide_modal()
	_focus_row(row(focused_or_last()))


## Feeds an input event to the capture (the screen's _input does this; tests call it).
## Returns true when the event was used.
func feed_capture(event: InputEvent) -> bool:
	if not capturing():
		return false
	var pad: bool = capture_list == Remap.PAD
	var esc: bool = _is_key(event, KEY_ESCAPE)
	var is_b: bool = _is_pad_button(event, JOY_BUTTON_B)
	if esc or (is_b and not pad):
		cancel_capture()
	elif is_b and not capture_b_once:
		capture_b_once = true
		_modal_text.text = _capture_text() + "\n" + tr("SET_PRESS_B_AGAIN")
	else:
		var ev: InputEvent = Remap.capture(event, capture_list)
		if ev == null:
			return (
				event is InputEventJoypadButton
				or event is InputEventKey
				or event is InputEventMouseButton
			)
		if Remap.reserved(ev, capture_list):
			_modal_text.text = tr("SET_RESERVED")
		else:
			_captured(ev)
	return true


## A captured input: bound at once, or the clash question.
func _captured(ev: InputEvent) -> void:
	var action: StringName = capture_action
	var list: StringName = capture_list
	capture_action = &""
	_last_focus = action
	var others: Array[StringName] = Remap.clashes_with(action, list, ev)
	if others.is_empty():
		_hide_modal()
		Remap.bind(action, list, ev)
		return
	pending = {"action": action, "list": list, "event": ev, "others": others}
	var other: Dictionary = Remap.row(others[0])
	var ctx: StringName = Remap.group_of(other)
	var text: String = tr("SET_CLASH_ASK").replace("{action}", tr(action_label(other))).replace(
		"{context}", tr(String(Remap.GROUP_KEYS[ctx]))
	)
	_show_modal(text, true)


func focused_or_last() -> StringName:
	return _last_focus if _last_focus != &"" else focused_id()


## The clash question's answer: &"swap", &"keep" (both, marked Clash) or &"cancel".
func resolve_clash(choice: StringName) -> void:
	if pending.is_empty():
		return
	var action: StringName = pending["action"]
	var list: StringName = pending["list"]
	var ev: InputEvent = pending["event"]
	var others: Array[StringName] = pending["others"]
	pending = {}
	_hide_modal()
	match choice:
		&"swap":
			Remap.swap(action, others[0], list, ev)
		&"keep":
			Remap.bind(action, list, ev)
	_last_focus = action
	_refresh()
	_focus_row(row(action))


func _capture_text() -> String:
	var name_text: String = tr(action_label(Remap.row(capture_action)))
	var key: String = "SET_PRESS_BUTTON" if capture_list == Remap.PAD else "SET_PRESS_KEY"
	return (
		tr(key).replace("{action}", name_text)
		+ "\n"
		+ tr("SET_CAPTURE_LEFT").replace("{s}", str(ceili(capture_left)))
	)


## "2 clashes" ("" when there are none).
func clash_text() -> String:
	var n: int = Remap.clash_count()
	if n == 0:
		return ""
	return tr("SET_CLASHES_ONE") if n == 1 else tr("SET_CLASHES").replace("{n}", str(n))


# --- input ---


func _process(delta: float) -> void:
	_sync_help()
	if capturing():
		capture_left -= delta
		if capture_left <= 0.0:
			cancel_capture()
		elif not capture_b_once and _modal_text.text.contains("\n"):
			_modal_text.text = _capture_text()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or InputRouter.help_open():
		return
	if capturing():
		if feed_capture(event):
			get_viewport().set_input_as_handled()
		return
	if not pending.is_empty():
		if event.is_action_pressed(&"ui_cancel"):
			get_viewport().set_input_as_handled()
			resolve_clash(&"cancel")
		elif _is_pad_button(event, JOY_BUTTON_X):
			get_viewport().set_input_as_handled()
			resolve_clash(&"keep")
		return
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		Cues.play(&"ui_back")
		back_requested.emit()
	elif event.is_action_pressed(&"ui_tab_prev"):
		get_viewport().set_input_as_handled()
		next_page(-1)
	elif event.is_action_pressed(&"ui_tab_next"):
		get_viewport().set_input_as_handled()
		next_page(1)
	elif String(page).begins_with("controls") and _is_reset_row(event):
		get_viewport().set_input_as_handled()
		var id: StringName = focused_id()
		var list: StringName = Remap.KEYS if page == &"controls_keys" else Remap.PAD
		if id != &"" and id != &"reset_list":
			Remap.reset_row(id, list)
	elif button_map and _is_button_map(event):
		get_viewport().set_input_as_handled()
		_help_focus = focused_id()
		InputRouter.show_help()


static func _is_pad_button(event: InputEvent, b: JoyButton) -> bool:
	return (
		event is InputEventJoypadButton
		and event.is_pressed()
		and (event as InputEventJoypadButton).button_index == b
	)


static func _is_key(event: InputEvent, k: Key) -> bool:
	if not (event is InputEventKey and event.is_pressed() and not (event as InputEventKey).echo):
		return false
	var e := event as InputEventKey
	return e.keycode == k or e.physical_keycode == k


static func _is_reset_row(event: InputEvent) -> bool:
	return (
		_is_pad_button(event, JOY_BUTTON_Y)
		or _is_key(event, KEY_BACKSPACE)
		or _is_key(event, KEY_DELETE)
	)


static func _is_button_map(event: InputEvent) -> bool:
	return _is_pad_button(event, JOY_BUTTON_X) or _is_key(event, KEY_H)


## While the help overlay (Button map) is open this screen hides; its focus comes back after.
func _sync_help() -> void:
	var help: bool = InputRouter.help_open()
	if help and _panel.visible:
		if _help_focus == &"":
			_help_focus = focused_id()
		_panel.visible = false
	elif not help and not _panel.visible:
		_panel.visible = true
		_focus_row(
			row(_help_focus) if _help_focus != &"" else (rows[0] if not rows.is_empty() else null)
		)
		_help_focus = &""


# --- frame ---


func _build_frame() -> void:
	var dim := ColorRect.new()
	dim.name = "Dim"
	dim.color = Color(0.0, 0.0, 0.0, 0.5)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	_panel = PanelContainer.new()
	_panel.name = "Panel"
	_panel.theme_type_variation = &"MenuPanel"
	add_child(_panel)
	var box := VBoxContainer.new()
	box.name = "Box"
	box.add_theme_constant_override(&"separation", 10)
	_panel.add_child(box)
	var head := HBoxContainer.new()
	head.name = "Head"
	box.add_child(head)
	_title = Label.new()
	_title.name = "Title"
	_title.theme_type_variation = &"MenuTitle"
	_title.text = tr("SET_TITLE")
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	_clashes = Label.new()
	_clashes.name = "Clashes"
	_clashes.theme_type_variation = &"SettingsClash"
	_clashes.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(_clashes)
	var tabs := HBoxContainer.new()
	tabs.name = "Tabs"
	tabs.add_theme_constant_override(&"separation", 2)
	box.add_child(tabs)
	tabs.add_child(_glyph_rect(&"ui_tab_prev"))
	for t: StringName in TABS:
		var b := Button.new()
		b.name = String(t).to_pascal_case()
		b.text = tr("SET_TAB_" + String(t).to_upper())
		b.theme_type_variation = &"SettingsTab"
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(_on_tab_clicked.bind(t))
		tabs.add_child(b)
		_tabs.append(b)
	tabs.add_child(_glyph_rect(&"ui_tab_next"))
	_sub = HBoxContainer.new()
	_sub.name = "Lists"
	_sub.add_theme_constant_override(&"separation", 2)
	box.add_child(_sub)
	for p: StringName in [&"controls_pad", &"controls_keys"]:
		var b := Button.new()
		b.name = String(p).to_pascal_case()
		b.text = tr("SET_LIST_PAD" if p == &"controls_pad" else "SET_LIST_KEYS")
		b.theme_type_variation = &"SettingsTab"
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(_on_tab_clicked.bind(p))
		_sub.add_child(b)
		_sub_buttons.append(b)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sub.add_child(spacer)
	_scroll = ScrollContainer.new()
	_scroll.name = "Scroll"
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	box.add_child(_scroll)
	_rows_box = VBoxContainer.new()
	_rows_box.name = "Rows"
	_rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows_box.add_theme_constant_override(&"separation", 4)
	_scroll.add_child(_rows_box)
	_note = Label.new()
	_note.name = "Note"
	_note.theme_type_variation = &"MenuReason"
	_note.visible = false
	box.add_child(_note)
	_hint = RichTextLabel.new()
	_hint.name = "Hint"
	_hint.fit_content = true
	_hint.scroll_active = false
	_hint.autowrap_mode = TextServer.AUTOWRAP_OFF
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_hint)
	_build_modal()
	resized.connect(_layout)
	_layout()


func _build_modal() -> void:
	_modal = PanelContainer.new()
	_modal.name = "Modal"
	_modal.theme_type_variation = &"MenuPanel"
	_modal.visible = false
	add_child(_modal)
	var box := VBoxContainer.new()
	box.add_theme_constant_override(&"separation", 12)
	_modal.add_child(box)
	_modal_text = Label.new()
	_modal_text.name = "Text"
	_modal_text.theme_type_variation = &"MenuText"
	_modal_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_modal_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_modal_text.custom_minimum_size = Vector2(460.0, 0.0)
	box.add_child(_modal_text)
	_modal_list = MenuList.new()
	_modal_list.name = "Choices"
	_modal_list.add_button(&"swap", tr("SET_SWAP"), resolve_clash.bind(&"swap"))
	_modal_list.add_button(&"keep", tr("SET_KEEP_BOTH"), resolve_clash.bind(&"keep"))
	_modal_list.add_button(&"cancel", tr("SET_CANCEL"), resolve_clash.bind(&"cancel"))
	box.add_child(_modal_list)


func _show_modal(text: String, choices: bool) -> void:
	_modal_text.text = text
	_modal_list.visible = choices
	_modal.visible = true
	for r: SettingsRows.Row in rows:
		r.focus_mode = Control.FOCUS_NONE
	var f: Control = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if f != null:
		f.release_focus()
	if choices:
		_modal_list.wire_focus()
		_modal_list.focus_item(&"swap")
	_layout()


func _hide_modal() -> void:
	_modal.visible = false
	var f: Control = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if f != null and _modal.is_ancestor_of(f):
		f.release_focus()
	for r: SettingsRows.Row in rows:
		r.focus_mode = Control.FOCUS_ALL


## A short note under the rows ("Hints will show again.").
func _message(text: String) -> void:
	_note.text = text
	_note.visible = text != ""


func _layout() -> void:
	var vp: Vector2 = size if size != Vector2.ZERO else get_viewport_rect().size
	var w: float = minf(PANEL_MAX.x, vp.x - PANEL_MARGIN * 2.0)
	var h: float = minf(PANEL_MAX.y, vp.y - PANEL_MARGIN)
	_panel.position = Vector2((vp.x - w) * 0.5, (vp.y - h) * 0.5)
	_panel.size = Vector2(w, h)
	_panel.custom_minimum_size = Vector2(w, h)
	if _modal != null and _modal.visible:
		_modal.reset_size()
		_modal.position = (vp - _modal.size) * 0.5


func _on_tab_clicked(t: StringName) -> void:
	Cues.play(&"ui_click")
	open_page(controls_order()[0] if t == &"controls" else t)


func _update_tabs() -> void:
	var t: StringName = tab_of(page)
	for i: int in TABS.size():
		_tabs[i].set_pressed_no_signal(TABS[i] == t)
	_sub.visible = t == &"controls"
	_sub_buttons[0].set_pressed_no_signal(page == &"controls_pad")
	_sub_buttons[1].set_pressed_no_signal(page == &"controls_keys")


func _update_header() -> void:
	_clashes.text = clash_text()


func _glyph_rect(action: StringName) -> Control:
	var host := HBoxContainer.new()
	host.name = String(action).to_pascal_case()
	host.set_meta(&"action", action)
	host.custom_minimum_size = Vector2(36.0, 30.0)
	host.alignment = BoxContainer.ALIGNMENT_CENTER
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return host


## The glyphs beside the tabs and the hint line for the active device.
func _update_hint() -> void:
	var device: StringName = InputRouter.last_device()
	for host: Node in _panel.find_children("UiTab*", "HBoxContainer", true, false):
		for c: Node in host.get_children():
			host.remove_child(c)
			c.queue_free()
		var names: Array[StringName] = Glyphs.names_for_action(host.get_meta(&"action"), device)
		host.add_child(SettingsRows.chip(names[0] if not names.is_empty() else &""))
	_hint.clear()
	var key: String = "SET_HINT"
	if String(page).begins_with("controls"):
		key = "SET_HINT_CONTROLS_MAP" if button_map else "SET_HINT_CONTROLS"
	var parts: PackedStringArray = tr(key).split("{")
	_hint.push_paragraph(HORIZONTAL_ALIGNMENT_CENTER)
	for i: int in parts.size():
		var part: String = parts[i]
		if i == 0:
			_hint.add_text(part)
			continue
		var end: int = part.find("}")
		if end < 0:
			_hint.add_text("{" + part)
			continue
		_add_hint_glyph(part.substr(0, end), device)
		_hint.add_text(part.substr(end + 1))
	_hint.pop()


func _add_hint_glyph(token: String, device: StringName) -> void:
	var g: StringName = &""
	var pad: bool = device != Glyphs.DEVICE_KEYBOARD
	match token:
		"accept", "cancel":
			var names: Array[StringName] = Glyphs.names_for_action(
				StringName("ui_" + token), device
			)
			g = names[0] if not names.is_empty() else &""
		"reset":
			g = (
				Glyphs.glyph_name(InputMapTable.btn(JOY_BUTTON_Y), device)
				if pad
				else &"key_backspace"
			)
		"map":
			g = Glyphs.glyph_name(InputMapTable.btn(JOY_BUTTON_X), device) if pad else &"key_h"
	var tex: Texture2D = Glyphs.texture(g) if g != &"" else null
	if tex != null:
		_hint.add_image(tex, _hint_px(), _hint_px(), Color.WHITE, INLINE_ALIGNMENT_CENTER)
	elif g != &"":
		_hint.add_text(Glyphs.fallback_text(g))


func _hint_px() -> int:
	return roundi(float(HINT_GLYPH_PX) * text_scale)


## Text size (HUD > Text size, 100 / 125 / 150%) scales every font of this screen.
func _apply_text_scale() -> void:
	text_scale = clampf(float(Settings.get_or_default("hud", "text_scale")), 1.0, 1.5)
	var t: Theme = BASE_THEME.duplicate() as Theme
	t.default_font_size = roundi(float(BASE_THEME.default_font_size) * text_scale)
	for type: StringName in t.get_font_size_type_list():
		for n: StringName in t.get_font_size_list(type):
			t.set_font_size(n, type, roundi(float(BASE_THEME.get_font_size(n, type)) * text_scale))
	theme = t
	if _hint != null:
		_hint.add_theme_font_size_override(&"normal_font_size", roundi(15.0 * text_scale))
