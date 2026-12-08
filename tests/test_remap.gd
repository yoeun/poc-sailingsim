extends GutTest
## Ticket 52: custom key and controller rebinding: clash check, swap / keep both, the locked
## Menu button, resets, play with rebound inputs, persistence, glyphs, hold times and rows of
## actions added after this ticket.

const SCREEN_SCENE := preload("res://ui/menus/settings_screen.tscn")
const SETTINGS_SCRIPT := preload("res://autoload/settings.gd")
const HELP_SCRIPT := preload("res://ui/help_overlay.gd")
const DIR := "user://test_remap_52/"
const LIVE_PATH := DIR + "live.cfg"

var _saved_text: String
var _cmds: Array[StringName] = []
var _scr: SettingsScreen


func before_all() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	_saved_text = Settings.cfg.encode_to_text()


func after_all() -> void:
	Settings.path = Settings.PATH
	Settings.cfg = ConfigFile.new()
	Settings.cfg.parse(_saved_text)
	InputSetup.apply_all()
	DirAccess.remove_absolute(LIVE_PATH)


func before_each() -> void:
	Settings.path = LIVE_PATH
	Settings.cfg = ConfigFile.new()
	Remap.rows_override = []
	InputSetup.apply_all()
	InputRouter.reset()
	_cmds.clear()
	if not InputRouter.command.is_connected(_on_cmd):
		InputRouter.command.connect(_on_cmd)
	_scr = SCREEN_SCENE.instantiate() as SettingsScreen
	_scr.page = &"controls_pad"
	_scr.deck = false
	add_child_autofree(_scr)


func after_each() -> void:
	Remap.rows_override = []
	if InputRouter.command.is_connected(_on_cmd):
		InputRouter.command.disconnect(_on_cmd)
	InputRouter.reset()


func _on_cmd(n: StringName) -> void:
	_cmds.append(n)


static func _pad(b: JoyButton) -> InputEventJoypadButton:
	var ev := InputEventJoypadButton.new()
	ev.button_index = b
	ev.pressed = true
	return ev


static func _key(k: Key, pressed: bool = true) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = k
	ev.physical_keycode = k
	ev.pressed = pressed
	return ev


func _first(action: StringName, list: StringName) -> Dictionary:
	var evs: Array[InputEvent] = Remap.events(action, list)
	return Remap.to_dict(evs[0]) if not evs.is_empty() else {}


func _y() -> Dictionary:
	return {"type": "joy_button", "index": JOY_BUTTON_Y}


func _x() -> Dictionary:
	return {"type": "joy_button", "index": JOY_BUTTON_X}


func test_rebinding_onto_a_used_button_asks_to_swap_and_swaps() -> void:
	_scr.start_capture(&"reef_in")
	assert_true(_scr.capturing())
	_scr.feed_capture(_pad(JOY_BUTTON_Y))
	assert_false(_scr.pending.is_empty(), "Y is the jib furl's: asks")
	assert_eq(_scr.pending["others"], [&"jib_furl"] as Array[StringName])
	_scr.resolve_clash(&"swap")
	assert_eq(_first(&"reef_in", Remap.PAD), _y())
	assert_eq(_first(&"jib_furl", Remap.PAD), _x(), "the jib furl gets X")
	assert_eq(Remap.clash_count(), 0)
	var ev: InputEventJoypadButton = _pad(JOY_BUTTON_Y)
	assert_true(InputMap.event_is_action(ev, &"reef_in"), "the InputMap follows at once")
	assert_false(InputMap.event_is_action(ev, &"jib_furl"))


func test_keep_both_marks_both_rows_and_counts_one_clash() -> void:
	_scr.start_capture(&"reef_in")
	_scr.feed_capture(_pad(JOY_BUTTON_Y))
	_scr.resolve_clash(&"keep")
	await wait_process_frames(1)
	assert_eq(Remap.clash_count(), 1)
	assert_eq(_scr.clash_text(), tr("SET_CLASHES_ONE"))
	assert_eq(_scr._clashes.text, tr("SET_CLASHES_ONE"), "the header shows it")
	assert_true((_scr.row(&"reef_in") as SettingsRows.Binding).clashing)
	assert_true((_scr.row(&"jib_furl") as SettingsRows.Binding).clashing)
	assert_false((_scr.row(&"engine") as SettingsRows.Binding).clashing)


func test_no_warning_when_the_contexts_never_overlap() -> void:
	# Enter is only the Menus' accept; helm lock never fires in the menus.
	_scr.open_page(&"controls_keys")
	_scr.start_capture(&"helm_lock")
	_scr.feed_capture(_key(KEY_ENTER))
	assert_true(_scr.pending.is_empty(), "no question")
	assert_eq(_first(&"helm_lock", Remap.KEYS)["keycode"], KEY_ENTER)
	assert_eq(Remap.clash_count(), 0)
	# A button used only in the Chart context, given to a Menus-only action: no warning.
	var rows: Array[Dictionary] = InputMapTable.rows()
	var fake: Dictionary = InputMapTable._row(&"chart_fake", "ACT_CHART", [], [])
	fake["pad"] = [InputMapTable.btn(JOY_BUTTON_MISC1)]
	fake["contexts"] = [InputRouter.Context.CHART]
	rows.append(fake)
	Remap.rows_override = rows
	var misc: InputEvent = InputMapTable.btn(JOY_BUTTON_MISC1)
	assert_true(Remap.clashes_with(&"ui_accept", Remap.PAD, misc).is_empty())
	assert_eq(
		Remap.clashes_with(&"reef_in", Remap.PAD, misc),
		[&"chart_fake"] as Array[StringName],
		"reef in is Passage in the chart, so it does overlap there"
	)


func test_default_table_and_shared_ok_pairs_never_warn() -> void:
	assert_eq(Remap.clash_count(), 0, "the default table has no clash")
	for p: Array in InputMapTable.SHARED_OK:
		for list: StringName in Remap.LISTS:
			for r: Dictionary in InputMapTable.rows():
				var a: StringName = r["action"]
				if not (p[0] in Remap._names(a) or p[1] in Remap._names(a)):
					continue
				assert_false(Remap.is_clashing(a, list), "%s (%s)" % [a, list])


func test_menu_button_cannot_be_unbound_or_taken() -> void:
	assert_false(Remap.rebindable(Remap.row(&"pause"), Remap.PAD))
	assert_false(Remap.rebindable(Remap.row(&"pause"), Remap.KEYS))
	assert_null(_scr.row(&"pause"), "the Menu row is shown but can't take focus")
	_scr.start_capture(&"pause")
	assert_false(_scr.capturing())
	_scr.start_capture(&"reef_in")
	_scr.feed_capture(_pad(JOY_BUTTON_START))
	assert_true(_scr.capturing(), "Start is refused; still waiting")
	assert_eq(_first(&"reef_in", Remap.PAD), _x())
	_scr.cancel_capture()
	_scr.open_page(&"controls_keys")
	_scr.start_capture(&"reef_in")
	_scr.feed_capture(_key(KEY_ESCAPE))
	assert_false(_scr.capturing(), "Esc cancels")
	assert_eq(_first(&"pause", Remap.KEYS)["keycode"], KEY_ESCAPE)


func test_b_twice_binds_b_and_once_waits() -> void:
	_scr.start_capture(&"helm_lock")
	_scr.feed_capture(_pad(JOY_BUTTON_B))
	assert_true(_scr.capturing(), "one B: press again to bind it")
	_scr.feed_capture(_pad(JOY_BUTTON_B))
	assert_false(_scr.capturing())
	assert_false(_scr.pending.is_empty(), "B is reef out's: asks")
	_scr.resolve_clash(&"cancel")
	assert_eq(_first(&"helm_lock", Remap.PAD)["index"], JOY_BUTTON_DPAD_RIGHT, "cancel keeps it")


func test_capture_times_out() -> void:
	_scr.start_capture(&"reef_in")
	_scr._process(SettingsScreen.CAPTURE_S + 0.1)
	assert_false(_scr.capturing())


func test_reset_row_and_list_restore_the_table() -> void:
	Remap.bind(&"reef_in", Remap.PAD, InputMapTable.btn(JOY_BUTTON_Y))
	Remap.bind(&"engine", Remap.PAD, InputMapTable.btn(JOY_BUTTON_MISC1))
	await wait_process_frames(1)
	_scr.row(&"reef_in").grab_focus()
	_scr._input(_pad(JOY_BUTTON_Y))  # Y on a row: reset that row
	assert_true(Remap.is_default(&"reef_in", Remap.PAD))
	assert_false(Remap.is_default(&"engine", Remap.PAD))
	Remap.bind(&"reef_in", Remap.KEYS, InputMapTable.key(KEY_O))
	_scr.row(&"reset_list").activate()
	assert_true(Remap.is_default(&"engine", Remap.PAD))
	assert_false(Remap.is_default(&"reef_in", Remap.KEYS), "the other list is kept")
	for r: Dictionary in InputMapTable.rows():
		var want: Array[InputEvent] = Remap.default_events(r, Remap.PAD)
		var have: Array[InputEvent] = Remap.events(r["action"], Remap.PAD)
		assert_eq(have.size(), want.size(), String(r["action"]))


func test_rebound_key_and_trigger_drive_the_action() -> void:
	Remap.bind(&"engine", Remap.KEYS, InputMapTable.key(KEY_K))
	InputRouter._input(_key(KEY_K))
	InputRouter._input(_key(KEY_K, false))
	assert_eq(_cmds, [&"engine_toggle"] as Array[StringName], "the new key")
	_cmds.clear()
	InputRouter._input(_key(KEY_M))
	InputRouter._input(_key(KEY_M, false))
	assert_eq(_cmds, [] as Array[StringName], "the old key no longer")
	Remap.bind(&"engine", Remap.PAD, InputMapTable.axis(JOY_AXIS_TRIGGER_LEFT, 1.0))
	var t := InputEventJoypadMotion.new()
	t.axis = JOY_AXIS_TRIGGER_LEFT
	t.axis_value = 1.0
	InputRouter._input(t)
	assert_eq(_cmds, [&"engine_toggle"] as Array[StringName], "the trigger")


func test_rebinding_persists_across_a_restart() -> void:
	Remap.bind(&"reef_in", Remap.PAD, InputMapTable.btn(JOY_BUTTON_Y))
	Remap.bind(&"anchor", Remap.KEYS, InputMapTable.key(KEY_V))
	var s: Node = SETTINGS_SCRIPT.new()
	s.set(&"path", LIVE_PATH)
	s.set(&"apply_on_ready", false)
	add_child(s)
	var cfg: ConfigFile = s.get(&"cfg")
	assert_eq(cfg.get_value("controls", "pad/reef_in"), _y())
	assert_eq(cfg.get_value("controls", "keys/anchor"), {"type": "key", "keycode": KEY_V})
	s.free()
	InputSetup.apply_defaults()
	assert_false(InputMap.event_is_action(_pad(JOY_BUTTON_Y), &"reef_in"))
	InputSetup.apply_overrides()  # what Game does at start
	assert_true(InputMap.event_is_action(_pad(JOY_BUTTON_Y), &"reef_in"))
	assert_true(InputMap.event_is_action(_key(KEY_V), &"anchor"))


func test_help_overlay_hud_chip_and_hint_show_the_new_glyph() -> void:
	Remap.bind(&"reef_in", Remap.PAD, InputMapTable.btn(JOY_BUTTON_Y))
	Remap.bind(&"engine", Remap.PAD, InputMapTable.btn(JOY_BUTTON_X))
	var help: Array = HELP_SCRIPT.lines_for(InputRouter.Context.SAILING, Glyphs.DEVICE_XBOX)
	var found: bool = false
	for line: Array in help:
		if line[0] == "ACT_REEF_IN":
			found = (line[1] as Array).has(&"xbox_y")
	assert_true(found, "help overlay: reef in shows Y")
	assert_eq(HudStyle.chip_text(&"engine", Glyphs.DEVICE_XBOX), "X", "HUD chip")
	var hint: String = Hints.fill_text(tr("HINT_CHART"), Glyphs.DEVICE_XBOX)
	assert_true(hint.contains("with X"), "hint: " + hint)
	await wait_process_frames(1)
	assert_eq((_scr.row(&"reef_in") as SettingsRows.Binding).glyph, &"xbox_y", "the row too")


func test_a_rebound_hold_action_keeps_its_hold_time() -> void:
	Remap.bind(&"reef_in", Remap.PAD, InputMapTable.btn(JOY_BUTTON_Y))
	Remap.bind(&"jib_furl", Remap.PAD, InputMapTable.btn(JOY_BUTTON_X))
	InputRouter._input(_pad(JOY_BUTTON_Y))
	InputRouter._process(1.9)
	assert_false(_cmds.has(&"main_hoist_drop"), "not before 2 s")
	InputRouter._process(0.2)
	assert_true(_cmds.has(&"main_hoist_drop"), "the 2 s hold on the new button")


func test_actions_added_later_appear_in_the_lists() -> void:
	var rows: Array[Dictionary] = InputMapTable.rows()
	rows.append(
		InputMapTable._row(
			&"horn_fake",
			"ACT_HELP",
			[InputMapTable.btn(JOY_BUTTON_MISC1)],
			[InputMapTable.key(KEY_O)]
		)
	)
	Remap.rows_override = rows
	_scr.open_page(&"controls_pad")
	assert_not_null(_scr.row(&"horn_fake"))
	_scr.open_page(&"controls_keys")
	assert_not_null(_scr.row(&"horn_fake"))
