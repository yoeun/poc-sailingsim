extends GutTest
## Issue #77: Settings defaults, persistence, presets, live graphics, hold to toggle and the
## settings screen (gamepad reach, B, the main and pause menu entries).

const SETTINGS_SCRIPT := preload("res://autoload/settings.gd")
const SCREEN_SCENE := preload("res://ui/menus/settings_screen.tscn")
const PAUSE_SCENE := preload("res://ui/menus/pause_menu.tscn")
const MENU_SCENE := preload("res://ui/menus/main_menu.tscn")
const DIR := "user://test_settings_52/"
const OWN_PATH := DIR + "own.cfg"
const LIVE_PATH := DIR + "live.cfg"

var _saved_text: String
var _changes: Array = []


func before_all() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	_saved_text = Settings.cfg.encode_to_text()


func after_all() -> void:
	Settings.path = Settings.PATH
	Settings.cfg = ConfigFile.new()
	Settings.cfg.parse(_saved_text)
	InputSetup.apply_all()
	Settings.apply_audio()
	for f: String in [OWN_PATH, LIVE_PATH]:
		DirAccess.remove_absolute(f)


func before_each() -> void:
	# The autoload writes to a scratch file during these tests, starting from defaults.
	Settings.path = LIVE_PATH
	Settings.cfg = ConfigFile.new()
	Settings.cfg.set_value("progress", "first_launch_done", true)
	InputSetup.apply_all()
	InputRouter.reset()
	Clock.paused = false
	_changes.clear()
	DirAccess.remove_absolute(OWN_PATH)


func after_each() -> void:
	InputRouter.hold_to_toggle = false
	if InputRouter.help_open():
		InputRouter.hide_help()
	InputRouter.reset()
	Clock.paused = false


func _own() -> Node:
	var s: Node = SETTINGS_SCRIPT.new()
	s.set(&"path", OWN_PATH)
	s.set(&"apply_on_ready", false)
	add_child(s)
	return s


func _record(section: String, key: String, value: Variant) -> void:
	_changes.append([section, key, value])


## A value different from v of the same type.
static func _other(v: Variant) -> Variant:
	match typeof(v):
		TYPE_BOOL:
			return not v
		TYPE_INT:
			return int(v) + 1
		TYPE_FLOAT:
			return float(v) + 0.25
		TYPE_STRING:
			return str(v) + "_x"
	return v


func test_every_setting_survives_a_restart() -> void:
	var s: Node = _own()
	var expect: Dictionary = {}
	for section: String in SETTINGS_SCRIPT.DEFAULTS:
		for key: String in SETTINGS_SCRIPT.DEFAULTS[section]:
			var v: Variant = _other(SETTINGS_SCRIPT.DEFAULTS[section][key])
			s.call(&"set_value", section, key, v)
			expect[section + "/" + key] = v
	# A hand-changed graphics key turns the preset Custom: store the preset last.
	s.call(&"set_value", "graphics", "preset", expect["graphics/preset"])
	s.call(&"set_value", "controls", "pad/reef_in", {"type": "joy_button", "index": 3})
	expect["controls/pad/reef_in"] = {"type": "joy_button", "index": 3}
	s.free()
	var again: Node = _own()
	for k: String in expect:
		var section: String = k.get_slice("/", 0)
		var key: String = k.substr(section.length() + 1)
		assert_eq(again.call(&"get_or_default", section, key), expect[k], k)
	again.free()


func test_defaults_cover_every_screen_row() -> void:
	var scr := SCREEN_SCENE.instantiate() as SettingsScreen
	add_child_autofree(scr)
	for p: StringName in SettingsScreen.PAGES:
		for spec: Dictionary in scr.page_spec(p):
			if spec.has("section"):
				var d: Variant = Settings.get_or_default(spec["section"], spec["key"])
				assert_not_null(d, "%s/%s has a default" % [spec["section"], spec["key"]])


func test_corrupt_file_gives_defaults() -> void:
	var f := FileAccess.open(OWN_PATH, FileAccess.WRITE)
	f.store_string("[graphics\nthis is = = not a config file ]]]" + char(1))
	f.close()
	var s: Node = _own()
	assert_eq(s.call(&"get_or_default", "graphics", "preset"), "high")
	assert_eq(s.call(&"get_or_default", "audio", "music"), 60)
	var check := ConfigFile.new()
	assert_eq(check.load(OWN_PATH), OK, "replaced by a readable file")
	s.free()


func test_deck_preset_writes_the_deck_column() -> void:
	var s: Node = _own()
	s.call(&"apply_preset", &"deck")
	assert_eq(s.call(&"get_or_default", "graphics", "preset"), "deck")
	var want: Dictionary = SETTINGS_SCRIPT.PRESET_VALUES[&"deck"]
	assert_eq(float(s.call(&"get_or_default", "graphics", "render_scale")), 0.85)
	assert_eq(s.call(&"get_or_default", "graphics", "msaa"), 0)
	assert_eq(s.call(&"get_or_default", "graphics", "shadow_size"), 1024)
	assert_eq(s.call(&"get_or_default", "graphics", "ocean_grid"), 150)
	assert_eq(s.call(&"get_or_default", "graphics", "clouds"), 30)
	assert_eq(s.call(&"get_or_default", "graphics", "rain_drops"), 3000)
	assert_eq(s.call(&"get_or_default", "graphics", "ssao"), false)
	for k: String in want:
		assert_eq(s.call(&"get_or_default", "graphics", k), want[k], k)
	s.free()


func test_changing_msaa_makes_the_preset_custom() -> void:
	var s: Node = _own()
	s.call(&"apply_preset", &"high")
	(s.get(&"changed") as Signal).connect(_record)
	s.call(&"set_value", "graphics", "msaa", 2)
	assert_eq(s.call(&"get_or_default", "graphics", "preset"), "custom")
	var msaa_changes: int = 0
	for c: Array in _changes:
		if c[1] == "msaa":
			msaa_changes += 1
	assert_eq(msaa_changes, 1, "changed fires once for the change")
	s.free()


func test_changed_fires_once_per_change() -> void:
	var s: Node = _own()
	(s.get(&"changed") as Signal).connect(_record)
	s.call(&"set_value", "audio", "music", 40)
	assert_eq(_changes, [["audio", "music", 40]])
	s.free()


func test_preset_changes_the_viewport_in_the_same_frame() -> void:
	var vp := SubViewport.new()
	add_child_autofree(vp)
	var applier := GraphicsApplier.new()
	vp.add_child(applier)
	Settings.apply_preset(&"low")
	assert_almost_eq(vp.scaling_3d_scale, 0.75, 1e-4)
	assert_eq(vp.scaling_3d_mode, Viewport.SCALING_3D_MODE_FSR)
	assert_eq(vp.msaa_3d, Viewport.MSAA_DISABLED)
	Settings.apply_preset(&"high")
	assert_almost_eq(vp.scaling_3d_scale, 1.0, 1e-4)
	assert_eq(vp.msaa_3d, Viewport.MSAA_4X)
	Settings.set_value("graphics", "msaa", 2)
	assert_eq(vp.msaa_3d, Viewport.MSAA_2X)
	assert_eq(String(Settings.current_preset()), "custom")


## #117: the 3D resolution limit.
func test_effective_scale() -> void:
	var limit: int = 1920 * 1200
	var f := func(w: int, h: int, m: int, r: float) -> float:
		return GraphicsApplier.effective_scale(Vector2i(w, h), m, r)
	assert_almost_eq(f.call(1280, 800, limit, 1.0), 1.0, 1e-6)
	assert_almost_eq(f.call(3024, 1800, limit, 1.0), 0.651, 0.0005)
	assert_almost_eq(f.call(3840, 2160, limit, 1.0), 0.527, 0.0005)
	assert_almost_eq(f.call(3840, 2160, 0, 1.0), 1.0, 1e-6, "native")
	assert_almost_eq(f.call(3024, 1800, limit, 0.85), 0.651 * 0.85, 0.0005)
	assert_almost_eq(f.call(1280, 800, limit, 0.85), 0.85, 1e-6)
	assert_almost_eq(f.call(7680, 4320, 1280 * 800, 0.75), 0.33, 1e-6, "never under the floor")
	assert_almost_eq(f.call(0, 0, limit, 1.0), 1.0, 1e-6, "no window yet")


func test_every_preset_has_the_3d_limit() -> void:
	var want: Dictionary = {&"low": 1024000, &"medium": 2304000, &"high": 2304000, &"deck": 2304000}
	for p: StringName in SETTINGS_SCRIPT.PRESETS:
		assert_eq(SETTINGS_SCRIPT.PRESET_VALUES[p]["max_3d_pixels"], want[p], p)
	assert_eq(SETTINGS_SCRIPT.DEFAULTS["graphics"]["max_3d_pixels"], 2304000)


func test_a_file_from_before_the_3d_limit_keeps_its_preset() -> void:
	for p: StringName in SETTINGS_SCRIPT.PRESETS:
		var old := ConfigFile.new()
		old.set_value("graphics", "preset", String(p))
		for k: String in SETTINGS_SCRIPT.PRESET_VALUES[p]:
			if k != "max_3d_pixels":
				old.set_value("graphics", k, SETTINGS_SCRIPT.PRESET_VALUES[p][k])
		old.save(OWN_PATH)
		var s: Node = _own()
		var want: int = SETTINGS_SCRIPT.PRESET_VALUES[p]["max_3d_pixels"]
		assert_eq(s.call(&"get_or_default", "graphics", "max_3d_pixels"), want, p)
		assert_true(s.call(&"matches_preset", p), p)
		s.call(&"set_value", "graphics", "msaa", SETTINGS_SCRIPT.PRESET_VALUES[p]["msaa"])
		assert_eq(s.call(&"current_preset"), p, "still the preset")
		s.free()


func test_the_3d_limit_follows_the_window() -> void:
	var root: Window = get_tree().root
	var was: Vector2i = root.size
	var applier := GraphicsApplier.new()
	add_child_autofree(applier)
	Settings.apply_preset(&"high")
	root.size = Vector2i(3024, 1800)
	root.size_changed.emit()  # the headless window does not send it
	assert_almost_eq(root.scaling_3d_scale, 0.651, 0.0005)
	assert_eq(root.scaling_3d_mode, Viewport.SCALING_3D_MODE_FSR)
	Settings.set_value("graphics", "max_3d_pixels", 0)
	assert_almost_eq(root.scaling_3d_scale, 1.0, 1e-4, "native")
	Settings.set_value("graphics", "max_3d_pixels", 1280 * 800)
	assert_almost_eq(root.scaling_3d_scale, 0.4337, 0.0005)
	root.size = Vector2i(1280, 800)
	root.size_changed.emit()
	assert_almost_eq(root.scaling_3d_scale, 1.0, 1e-4)
	root.size = was


func test_the_3d_limit_row_is_on_the_graphics_page() -> void:
	var scr: SettingsScreen = _screen()
	var row := scr.row(&"max_3d_pixels") as SettingsRows.Option
	assert_not_null(row)
	if row != null:
		row.select_value(0)
		assert_eq(Settings.get_or_default("graphics", "max_3d_pixels"), 0)


func test_rain_clouds_and_ocean_follow_the_preset() -> void:
	var rain := (load("res://world/weather/rain.tscn") as PackedScene).instantiate() as Rain
	add_child_autofree(rain)
	var clouds := Clouds3D.new()
	add_child_autofree(clouds)
	Settings.apply_preset(&"low")
	assert_eq(rain.max_drops, 2000)
	assert_eq(clouds.max_clusters, 20)
	Settings.apply_preset(&"deck")
	assert_eq(rain.max_drops, 3000)
	assert_eq(clouds.max_clusters, 30)


func test_audio_volume_sets_the_bus() -> void:
	Settings.set_value("audio", "music", 50)
	var i: int = AudioServer.get_bus_index("Music")
	assert_almost_eq(AudioServer.get_bus_volume_db(i), linear_to_db(0.5), 0.01)
	Settings.set_value("audio", "effects", 0)
	assert_lt(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Boat")), -60.0)


# --- hold to toggle ---


func _press(action: StringName, pressed: bool) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = pressed
	InputRouter._input(ev)


func _cmd(name: StringName) -> void:
	_changes.append(name)


func test_hold_to_toggle_double_tap_does_the_hold() -> void:
	Settings.set_value("accessibility", "hold_to_toggle", true)
	assert_true(InputRouter.hold_to_toggle)
	InputRouter.command.connect(_cmd)
	_press(&"anchor", true)
	_press(&"anchor", false)
	_press(&"anchor", true)
	_press(&"anchor", false)
	assert_eq(_changes, [&"anchor_hold"], "double tap: the hold, no tap")
	_changes.clear()
	_press(&"anchor", true)
	_press(&"anchor", false)
	assert_eq(_changes, [], "a single tap waits for a second")
	InputRouter._process(0.5)
	assert_eq(_changes, [&"anchor_tap"], "then fires as a tap")
	_changes.clear()
	_press(&"jib_furl", true)
	_press(&"jib_furl", false)
	_press(&"jib_furl", true)
	_press(&"jib_furl", false)
	assert_eq(_changes, [&"furl_hold_start"], "a hold with an end stays on")
	_press(&"jib_furl", true)
	_press(&"jib_furl", false)
	assert_eq(_changes, [&"furl_hold_start", &"furl_hold_end"], "the next tap ends it")
	InputRouter.command.disconnect(_cmd)


# --- the screen ---


func _screen() -> SettingsScreen:
	var scr := SCREEN_SCENE.instantiate() as SettingsScreen
	scr.deck = false
	add_child_autofree(scr)
	return scr


func _action_event(action: StringName) -> InputEventAction:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	return ev


func test_gamepad_reaches_and_changes_every_row() -> void:
	var scr: SettingsScreen = _screen()
	await wait_process_frames(1)
	for p: StringName in SettingsScreen.PAGES:
		scr.open_page(p)
		var rows: Array[SettingsRows.Row] = scr.rows
		assert_gt(rows.size(), 0, "%s has rows" % p)
		# D-pad down from the first row visits every row and wraps.
		var seen: Array[StringName] = []
		var c: Control = rows[0]
		for _i: int in rows.size():
			seen.append((c as SettingsRows.Row).id)
			c = c.get_node(c.focus_neighbor_bottom) as Control
		assert_eq(c, rows[0], "%s: down wraps to the top" % p)
		assert_eq(seen.size(), rows.size())
		var ids: Array[StringName] = scr.row_ids()
		for id: StringName in ids:
			var r: SettingsRows.Row = scr.row(id)
			if r == null or r is SettingsRows.Action:
				continue
			if r is SettingsRows.Binding:
				r.activate()
				assert_true(scr.capturing(), "%s/%s: A starts a rebind" % [p, id])
				scr.cancel_capture()
				continue
			var before: String = r.value_text()
			r._gui_input(_action_event(&"ui_right"))
			assert_ne(r.value_text(), before, "%s/%s changes with the D-pad" % [p, id])
			await wait_process_frames(1)  # the page rebuilds; take the new row
			r = scr.row(id)
			if r != null:
				r._gui_input(_action_event(&"ui_left"))
				await wait_process_frames(1)
		scr.open_page(p)


func test_tabs_switch_with_l1_r1_and_b_goes_back() -> void:
	var scr: SettingsScreen = _screen()
	var backs: Array[int] = [0]
	scr.back_requested.connect(func() -> void: backs[0] += 1)
	assert_eq(scr.page, &"graphics")
	scr._input(_action_event(&"ui_tab_next"))
	assert_eq(scr.page, &"display")
	scr._input(_action_event(&"ui_tab_prev"))
	scr._input(_action_event(&"ui_tab_prev"))
	assert_eq(scr.page, &"gameplay", "wraps")
	scr._input(_action_event(&"ui_cancel"))
	assert_eq(backs[0], 1)


func test_controls_tab_opens_on_the_list_for_the_device_in_use() -> void:
	var scr: SettingsScreen = _screen()
	var key := InputEventKey.new()
	key.physical_keycode = KEY_E
	key.pressed = true
	InputRouter._track_device(key)
	scr.open_page(&"hud")
	scr.next_page(1)
	assert_eq(scr.page, &"controls_keys", "keyboard in use: Keyboard & mouse first")
	scr.next_page(1)
	assert_eq(scr.page, &"controls_pad")
	scr.next_page(1)
	assert_eq(scr.page, &"accessibility")
	scr.next_page(-1)
	assert_eq(scr.page, &"controls_pad", "back into the tab: its last list")
	scr._on_tab_clicked(&"controls")
	assert_eq(scr.page, &"controls_keys", "a click on the tab: the keyboard list")
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_A
	pad.pressed = true
	InputRouter._track_device(pad)
	scr._on_tab_clicked(&"controls")
	assert_eq(scr.page, &"controls_pad", "pad in use: Gamepad first")
	scr.deck = true
	InputRouter._track_device(key)
	assert_eq(scr.controls_order()[0], &"controls_pad", "a Deck always starts on Gamepad")


func test_picking_a_preset_on_the_screen_writes_every_key() -> void:
	var scr: SettingsScreen = _screen()
	var preset := scr.row(&"preset") as SettingsRows.Option
	preset.select_value("low")
	assert_eq(String(Settings.current_preset()), "low")
	assert_eq(Settings.get_or_default("graphics", "shadow_size"), 0)
	await wait_process_frames(1)
	var msaa := scr.row(&"msaa") as SettingsRows.Option
	msaa.step(1)
	await wait_process_frames(1)
	assert_eq(String(Settings.current_preset()), "custom")
	assert_eq((scr.row(&"preset") as SettingsRows.Option).value(), "custom", "the row shows Custom")


func test_deck_hides_window_rows() -> void:
	var scr := SCREEN_SCENE.instantiate() as SettingsScreen
	scr.deck = true
	scr.page = &"display"
	add_child_autofree(scr)
	assert_eq(scr.row_ids(), [&"frame_cap"] as Array[StringName])
	scr.deck = false
	scr.open_page(&"display")
	assert_eq(scr.row_ids(), [&"frame_cap", &"window_mode", &"resolution"] as Array[StringName])


func test_show_hints_again() -> void:
	Settings.set_value(Hints.SECTION, String(Hints.IDS[0]), true)
	var scr: SettingsScreen = _screen()
	scr.open_page(&"gameplay")
	scr.row(&"hints_reset").activate()
	assert_false(Hints.seen(Hints.IDS[0]))


func test_main_menu_opens_settings() -> void:
	var m := MENU_SCENE.instantiate() as MainMenu
	m.background_enabled = false
	add_child_autofree(m)
	await wait_process_frames(1)
	var b := m.list.item(&"settings") as Button
	assert_false(b.disabled, "Settings is no longer Coming soon")
	b.pressed.emit()
	assert_true(m.screen is SettingsScreen)
	(m.screen as SettingsScreen).back_requested.emit()
	assert_null(m.screen)


func test_pause_menu_settings_and_controls() -> void:
	var pm := PAUSE_SCENE.instantiate() as PauseMenu
	add_child_autofree(pm)
	pm.open()
	assert_true(pm.item_ids().has(&"settings"))
	assert_false(pm.item_ids().has(&"controls"), "no Controls item: Settings has the page")
	pm.open_settings()
	assert_not_null(pm.settings_screen)
	assert_false(pm.panel_visible(), "the panel hides under the screen")
	pm._process(0.016)
	assert_true(Clock.paused, "the clocks stay paused")
	pm.settings_screen.back_requested.emit()
	assert_null(pm.settings_screen)
	assert_true(pm.panel_visible())
	assert_true(pm.is_open(), "B comes back to the pause menu")
	pm.open_settings(&"controls_pad", true)
	assert_true(String(pm.settings_screen.page).begins_with("controls"))
	assert_true(pm.settings_screen.button_map)
	pm.close()
	assert_null(pm.settings_screen)


func test_auto_mode_not_allowed_hides_the_toggle() -> void:
	Settings.set_value("gameplay", "auto_mode_allowed", false)
	var pm := PAUSE_SCENE.instantiate() as PauseMenu
	add_child_autofree(pm)
	pm.autopilot = Autopilot.new()
	add_child_autofree(pm.autopilot)
	pm.open()
	assert_false(pm.page_item_ids(PauseMenu.PAGE_BOAT).has(&"autosail"))
	pm.close()
	Settings.set_value("gameplay", "auto_mode_allowed", true)
	pm.open()
	assert_true(pm.page_item_ids(PauseMenu.PAGE_BOAT).has(&"autosail"))
	pm.close()
