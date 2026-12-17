extends GutTest
## Issue #76: the main menu, the New game screen, the first-launch card and a new game's World.

const MENU_SCENE := preload("res://ui/menus/main_menu.tscn")
const WORLD_SCENE := preload("res://world/world.tscn")
const FIXTURE := "res://tests/fixtures/saves/v2_sailing.json"
const SLOT_DIR := "user://test_saves/menu_slots/"
const CALDER_LAT: float = 15.0
const CALDER_LON: float = -61.0

var _cfg_text: String
var _clock: Dictionary
var _start_set: bool
var _scenes: Array[String] = []
var _quits: int = 0
var _menu: MainMenu
var _old_dir: String


func before_all() -> void:
	InputSetup.apply_defaults()
	_cfg_text = Settings.cfg.encode_to_text()
	_old_dir = SaveSlots.dir
	SaveSlots.dir = SLOT_DIR


func after_all() -> void:
	Settings.cfg.clear()
	Settings.cfg.parse(_cfg_text)
	Settings.cfg.save(Settings.PATH)
	_clear_slots()
	SaveSlots.dir = _old_dir


func before_each() -> void:
	_clock = Clock.to_dict()
	_start_set = Clock.start_set
	_scenes.clear()
	_quits = 0
	_menu = null
	Settings.cfg.set_value("progress", "first_launch_done", true)
	_clear_slots()
	Game.new_game_options = {}
	Game.pending_load = {}


func after_each() -> void:
	Clock.from_dict(_clock)
	Clock.start_set = _start_set
	Game.new_game_options = {}
	Game.pending_load = {}
	Game.mode = &"cruise"
	Game.set_seed("1234")
	InputRouter.reset()
	Clock.paused = false


func _make_menu(background: bool = false) -> MainMenu:
	var m := MENU_SCENE.instantiate() as MainMenu
	m.background_enabled = background
	m.capture_loading_bg = false
	m.change_scene = func(p: String) -> void: _scenes.append(p)
	m.quit_game = func() -> void: _quits += 1
	add_child_autofree(m)
	_menu = m
	return m


func _clear_slots() -> void:
	for s: StringName in SaveSlots.SLOTS:
		for ext: String in [".json", ".json.bak", ".json.tmp", ".png"]:
			DirAccess.remove_absolute(SLOT_DIR + String(s) + ext)


func _write_save(slot: StringName = &"slot1") -> void:
	DirAccess.make_dir_recursive_absolute(SLOT_DIR)
	var f := FileAccess.open(SaveSlots.path(slot), FileAccess.WRITE)
	f.store_string(FileAccess.get_file_as_string(FIXTURE))
	f.close()


func _joy(button: JoyButton) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.button_index = button
		ev.pressed = pressed
		Input.parse_input_event(ev)
		Input.flush_buffered_events()


func _focus() -> Control:
	return get_viewport().gui_get_focus_owner()


func _menu_button(id: StringName) -> Button:
	return _menu.list.item(id) as Button


func test_every_item_reachable_with_dpad_and_a_activates() -> void:
	_write_save()
	_make_menu()
	await wait_process_frames(2)
	assert_eq(
		_menu.item_ids(),
		(
			[&"continue", &"cruise", &"learn", &"load", &"settings", &"credits", &"quit"]
			as Array[StringName]
		)
	)
	assert_eq(_focus(), _menu_button(&"continue"), "Continue is focused with a save")
	var seen: Array[Control] = []
	for i: int in _menu.item_ids().size():
		seen.append(_focus())
		_joy(JOY_BUTTON_DPAD_DOWN)
	assert_eq(_focus(), _menu_button(&"continue"), "D-pad down wraps round")
	for id: StringName in _menu.item_ids():
		assert_true(seen.has(_menu_button(id)), "%s reachable with D-pad down" % id)
	_joy(JOY_BUTTON_DPAD_UP)
	assert_eq(_focus(), _menu_button(&"quit"), "D-pad up wraps to the bottom")
	# A on each enabled item.
	_joy(JOY_BUTTON_A)
	assert_eq(_quits, 1, "A on Quit quits")
	_menu.list.focus_item(&"credits")
	_joy(JOY_BUTTON_A)
	assert_true(_menu.screen is CreditsScreen, "A on Credits opens the credits")
	_joy(JOY_BUTTON_B)
	assert_null(_menu.screen, "B closes the credits")
	assert_eq(_focus(), _menu_button(&"credits"))
	_menu.list.focus_item(&"cruise")
	_joy(JOY_BUTTON_A)
	assert_true(_menu.screen is NewGameScreen, "A on Cruise opens New game")
	_joy(JOY_BUTTON_B)
	_menu.list.focus_item(&"continue")
	_joy(JOY_BUTTON_A)
	assert_eq(_scenes, [LoadingScreen.SCENE_PATH] as Array[String], "A on Continue loads the save")
	assert_false(Game.pending_load.is_empty())
	assert_false(Game.pending_load.has("error"))
	var learn: Button = _menu_button(&"learn")
	assert_false(learn.disabled, "Learn is open (#82)")
	_menu.list.focus_item(&"learn")
	_joy(JOY_BUTTON_A)
	assert_true(_menu.screen is CourseScreen, "A on Learn opens the course screen")
	_joy(JOY_BUTTON_B)
	assert_null(_menu.screen, "B closes it")
	assert_false(_menu_button(&"settings").disabled, "Settings is no longer Coming soon")
	_menu.list.focus_item(&"settings")
	_joy(JOY_BUTTON_A)
	assert_true(_menu.screen is SettingsScreen, "A on Settings opens the settings (#77)")
	_joy(JOY_BUTTON_B)
	assert_null(_menu.screen, "B closes the settings")


func test_b_on_new_game_returns_to_the_menu() -> void:
	_make_menu()
	await wait_process_frames(2)
	_menu.list.focus_item(&"cruise")
	_joy(JOY_BUTTON_A)
	var ng := _menu.screen as NewGameScreen
	assert_not_null(ng)
	await wait_process_frames(2)
	assert_eq(_focus(), ng.region_picker, "the region row has focus")
	var seen: Array[Control] = []
	for i: int in ng.items().size():
		seen.append(_focus())
		_joy(JOY_BUTTON_DPAD_DOWN)
	assert_eq(seen.size(), 5, "region, start time, start from, seed, Start")
	assert_true(seen.has(ng.start_button))
	assert_false((_menu.get_node("Items") as Control).visible, "the item column hides")
	_joy(JOY_BUTTON_B)
	assert_null(_menu.screen)
	assert_true((_menu.get_node("Items") as Control).visible)
	assert_eq(_focus(), _menu_button(&"cruise"))


func test_continue_hidden_without_a_save_and_shown_with_one() -> void:
	_make_menu()
	assert_false(_menu.item_ids().has(&"continue"))
	assert_true(_menu_button(&"load").disabled, "Load is greyed without a save")
	_menu.free()
	_write_save()
	_make_menu()
	assert_true(_menu.item_ids().has(&"continue"))
	assert_false(_menu_button(&"continue").disabled)
	assert_false(_menu_button(&"load").disabled)


func test_home_screen_plays_the_seaside_evening_soundtrack() -> void:
	_make_menu()
	var m := _menu.get_node("MenuMusic") as MenuMusic
	assert_not_null(m)
	var p: AudioStreamPlayer = m.current()
	assert_eq(p.bus, &"Music")
	assert_eq(p.stream.resource_path, "res://audio/music/menu_seaside_evening.ogg")
	assert_false((p.stream as AudioStreamOggVorbis).loop, "MenuMusic loops it by crossfading")
	assert_true(p.playing)
	assert_lt(p.volume_db, -20.0, "it starts quiet")
	await wait_seconds(MenuMusic.FADE_IN_S + 0.3)
	assert_almost_eq(p.volume_db, 0.0, 0.01, "and fades in to full")


func test_leaving_the_menu_fades_the_soundtrack_out() -> void:
	_make_menu()
	var m := _menu.get_node("MenuMusic") as MenuMusic
	await wait_seconds(0.5)
	var start: float = m.fade
	assert_gt(start, 0.0)
	_menu._change(LoadingScreen.SCENE_PATH)
	assert_true(m.leaving())
	assert_eq(m.get_parent(), get_tree().root, "it outlives the menu's scene")
	_menu.free()
	assert_true(is_instance_valid(m))
	assert_true(m.current().playing, "still playing after the menu is gone")
	var last: float = start
	for i: int in 4:
		await wait_seconds(MenuMusic.FADE_OUT_S / 5.0)
		assert_true(is_instance_valid(m))
		assert_lt(m.fade, last, "fading out")
		last = m.fade
	await wait_seconds(MenuMusic.FADE_OUT_S / 5.0 + 0.3)
	assert_false(is_instance_valid(m), "freed once silent")


func test_soundtrack_loops_with_an_equal_power_crossfade() -> void:
	var len_s: float = MenuMusic.STREAM.get_length()
	assert_false(MenuMusic.should_crossfade(len_s - MenuMusic.XFADE_S - 0.1, len_s))
	assert_true(MenuMusic.should_crossfade(len_s - MenuMusic.XFADE_S, len_s))
	var m := MenuMusic.new()
	add_child_autofree(m)
	m.fade = 1.0
	var a: AudioStreamPlayer = m.current()
	m.crossfade()
	var b: AudioStreamPlayer = m.current()
	assert_ne(a, b, "the other player takes the next pass")
	assert_true(b.playing)
	m._process(MenuMusic.XFADE_S * 0.5)
	assert_almost_eq(db_to_linear(a.volume_db), sqrt(0.5), 0.01, "halfway: equal power")
	assert_almost_eq(db_to_linear(b.volume_db), sqrt(0.5), 0.01)
	m._process(MenuMusic.XFADE_S * 0.5)
	assert_false(m.crossfading())
	assert_false(a.playing, "the old pass stops")
	assert_almost_eq(b.volume_db, 0.0, 0.01)


func test_unreadable_save_greys_continue_with_the_reason() -> void:
	DirAccess.make_dir_recursive_absolute(SLOT_DIR)
	var f := FileAccess.open(SaveSlots.path(&"slot1"), FileAccess.WRITE)
	f.store_string("not json")
	f.close()
	_make_menu()
	assert_true(_menu_button(&"continue").disabled)
	var reason: Label = _menu.list.get_node("continueRow/Reason") as Label
	assert_eq(reason.text, SaveGame.error_text("damaged"))
	assert_false(_menu_button(&"load").disabled, "Load opens the slots (the damaged one greyed)")


## Issue #78: Continue loads the newest slot through the loading screen; Load opens the slots.
func test_continue_loads_the_newest_slot() -> void:
	_write_save(&"slot1")
	_write_save(&"slot3")
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SaveSlots.path(&"slot3")))
	d["saved_at_unix"] = int(d.get("saved_at_unix", 0)) + 100
	d["seed_text"] = "newest"
	SaveGame.write(SaveSlots.path(&"slot3"), d)
	assert_eq(SaveSlots.newest(), &"slot3")
	_make_menu()
	_menu.continue_game()
	assert_eq(_scenes, [LoadingScreen.SCENE_PATH] as Array[String])
	assert_eq(str(Game.pending_load.get("seed_text")), "newest")
	Game.pending_load = {}
	_menu.list.focus_item(&"load")
	_joy(JOY_BUTTON_A)
	assert_true(_menu.screen is SaveLoadScreen, "Load opens the slot screen")
	var scr := _menu.screen as SaveLoadScreen
	assert_eq(scr.mode, SaveLoadScreen.Mode.LOAD)
	assert_true(scr.choosable(&"slot1"))
	assert_false(scr.choosable(&"slot2"), "empty")
	scr.choose(&"slot1")
	assert_eq(_scenes.size(), 2, "no confirm from the main menu")
	assert_false(Game.pending_load.is_empty())


func test_sunset_label_is_the_computed_sunset_at_15_n() -> void:
	_make_menu()
	_menu.open_new_game()
	var ng := _menu.screen as NewGameScreen
	ng.region_picker.select(RegionIndex.default_id())
	var lat: float = GeoUtil.origin_lat_deg
	var lon: float = GeoUtil.origin_lon_deg
	GeoUtil.origin_lat_deg = CALDER_LAT
	GeoUtil.origin_lon_deg = CALDER_LON
	var h: float = SunCalc.event_hour(1, &"sunset")
	GeoUtil.origin_lat_deg = lat
	GeoUtil.origin_lon_deg = lon
	var m: int = roundi(h * 60.0)
	var expected: String = "Sunset (%02d:%02d)" % [floori(float(m) / 60.0), m % 60]
	assert_eq(ng.time_row.options[NewGameScreen.SUNSET_INDEX], expected)
	assert_eq(ng.time_row.options[0], "Morning (08:00)", "Morning is the default")
	assert_eq(ng.time_row.index, 0)
	assert_almost_eq(
		NewGameScreen.start_hour(NewGameScreen.SUNSET_INDEX, RegionIndex.default_id()), h, 1e-9
	)
	assert_eq(GeoUtil.origin_lat_deg, lat, "GeoUtil's origin is put back")


func test_typed_seed_is_hashed() -> void:
	_make_menu()
	_menu.open_new_game()
	var ng := _menu.screen as NewGameScreen
	var got: Array[Dictionary] = []
	ng.start_requested.connect(func(o: Dictionary) -> void: got.append(o))
	assert_false(ng.seed_edit.visible)
	ng.seed_row.step(1)
	assert_true(ng.seed_edit.visible, "Type a seed shows the field")
	assert_true(ng.items().has(ng.seed_edit), "and it joins the focus order")
	ng.seed_edit.text = "trade winds"
	ng.start()
	assert_eq(got.size(), 1)
	assert_eq(got[0]["seed_text"], "trade winds")
	assert_eq(Game.seed, hash("trade winds"))
	assert_eq(_scenes, [LoadingScreen.SCENE_PATH] as Array[String])
	assert_eq(Game.new_game_options["seed_text"], "trade winds")


func test_random_seed_is_unix_time_text() -> void:
	_make_menu()
	_menu.open_new_game()
	var ng := _menu.screen as NewGameScreen
	var s: String = ng.seed_text()
	assert_true(s.is_valid_int())
	assert_almost_eq(float(int(s)), Time.get_unix_time_from_system(), 5.0)


func test_start_gives_a_docked_world_at_the_chosen_hour() -> void:
	_make_menu()
	_menu.open_new_game()
	var ng := _menu.screen as NewGameScreen
	ng.time_row.select(1)  # Afternoon 15:00
	ng.start_at_row.select(NewGameScreen.START_AT.find(&"dock"))  # #126
	var opts: Dictionary = ng.options()
	assert_eq(opts["start_hour"], 15.0)
	assert_eq(opts["start_at"], &"dock")
	assert_eq(opts["region"], RegionIndex.default_id())
	_menu.start_game(opts)
	_menu.free()
	Clock.start_set = false  # as after the attract World: the new game sets it again
	var w: Node = WORLD_SCENE.instantiate()
	w.set("force_game_start", true)
	add_child_autofree(w)
	assert_almost_eq(Clock.time_of_day(), 15.0, 1e-6)
	assert_eq(Clock.day(), 1)
	assert_eq((w.get("economy") as Economy).money, 500.0)
	var docking: DockingSequence = w.get("docking")
	assert_true(docking.is_docked())
	assert_eq(docking.dock_id, &"port_calder_visitor")
	assert_false((w.get("trade_screen") as TradeScreen).is_open(), "starts on deck, not trading")
	var ap: Autopilot = (w.call("boat") as PlayerBoat).autopilot
	assert_true(ap.enabled, "auto-sail on")
	assert_true(ap.auto_anchor, "auto-anchor on")
	assert_eq(Game.mode, &"cruise")
	assert_true(Game.new_game_options.is_empty(), "the options are used once")
	assert_not_null(w.get("hints"), "a Cruise game start has hints")
	assert_false(Game.first_cruise)


## Issue #126: the Start from row defaults to Under sail and remembers the pick.
func test_start_from_row_defaults_to_sea_and_is_remembered() -> void:
	if Settings.cfg.has_section_key("progress", "new_game_start_at"):
		Settings.cfg.erase_section_key("progress", "new_game_start_at")
	_make_menu()
	_menu.open_new_game()
	var ng := _menu.screen as NewGameScreen
	assert_true(ng.items().has(ng.start_at_row), "the row is reachable")
	assert_eq(ng.options()["start_at"], &"sea")
	ng.start_at_row.select(NewGameScreen.START_AT.find(&"dock"))
	assert_eq(NewGameScreen.saved_start_at(), &"dock")
	_menu.free()
	_make_menu()
	_menu.open_new_game()
	assert_eq((_menu.screen as NewGameScreen).options()["start_at"], &"dock", "remembered")


## Issue #126: Under sail starts outside the harbour, moving, sails up, auto-sail on its heading.
func test_start_under_sail_gives_a_sailing_world() -> void:
	_make_menu()
	_menu.open_new_game()
	var ng := _menu.screen as NewGameScreen
	ng.start_at_row.select(NewGameScreen.START_AT.find(&"sea"))
	_menu.start_game(ng.options())
	_menu.free()
	Clock.start_set = false
	var w: Node = WORLD_SCENE.instantiate()
	w.set("force_game_start", true)
	add_child_autofree(w)
	var r: RegionData = w.get("region")
	var docking: DockingSequence = w.get("docking")
	assert_false(docking.is_docked(), "not docked")
	var boat: PlayerBoat = w.call("boat")
	var p: BoatPhysics = boat.physics
	assert_eq(p.pos, r.sea_start_position)
	assert_almost_eq(rad_to_deg(p.heading), r.sea_start_heading_deg, 1e-3)
	assert_almost_eq(p.u, SeaStart.START_KN * SeaStart.KN, 1e-6, "already moving")
	assert_eq(boat.controls.main_state, BoatControls.MainState.UP, "main up")
	assert_eq(boat.controls.main_hoist, 1.0)
	assert_eq(p.jib_furl, 1.0, "jib out")
	assert_eq(boat.motor.state, Motor.State.OFF)
	var ap: Autopilot = boat.autopilot
	assert_true(ap.enabled, "auto-sail on")
	assert_eq(ap.destination_kind, &"", "no destination")
	assert_almost_eq(ap.course, p.heading, 1e-3, "auto-sail holds the start heading")
	for i: int in 300:  # 5 s
		w.call("sim_step", 1.0 / 60.0)
	assert_gt(p.u, 2.0 * SeaStart.KN, "still sailing after 5 s")


func test_first_launch_appears_once() -> void:
	Settings.cfg.set_value("progress", "first_launch_done", false)
	_make_menu()
	assert_true(_menu.screen is FirstLaunchCard, "New to sailing? on first launch")
	var card := _menu.screen as FirstLaunchCard
	assert_eq(card.list.ids(), [&"teach", &"cruise"] as Array[StringName])
	card.choose(false)
	assert_true(FirstLaunchCard.done())
	assert_true(_menu.screen is NewGameScreen, "No, let me cruise: the New game screen")
	_menu.free()
	_make_menu()
	assert_null(_menu.screen, "never again")


func test_teach_me_opens_learn() -> void:
	Settings.cfg.set_value("progress", "first_launch_done", false)
	Settings.cfg.set_value(Hints.SETTINGS_SECTION, Hints.SETTINGS_KEY, false)
	_make_menu()
	(_menu.screen as FirstLaunchCard).choose(true)
	assert_true(_menu.screen is CourseScreen, "the Learn course screen")
	assert_eq((_menu.screen as CourseScreen).course, &"keelboat")
	assert_eq(_scenes, [] as Array[String])
	assert_true(Hints.enabled(), "hints on")
	assert_true(FirstLaunchCard.done())


func test_deck_preset_is_stored_on_a_deck() -> void:
	var had: bool = Settings.cfg.has_section_key("graphics", "preset")
	var saved: Variant = Settings.cfg.get_value("graphics", "preset", "")
	Settings.cfg.set_value("graphics", "preset", "high")
	FirstLaunchCard.pick_deck_preset(false)
	assert_eq(Settings.get_value("graphics", "preset", ""), "high")
	FirstLaunchCard.pick_deck_preset(true)
	assert_eq(Settings.get_value("graphics", "preset", ""), "deck")
	if had:
		Settings.cfg.set_value("graphics", "preset", saved)
	else:
		Settings.cfg.erase_section_key("graphics", "preset")


func test_attract_background() -> void:
	_make_menu(true)
	var bg: MenuBackground = _menu.background
	assert_not_null(bg)
	var w: Node = bg.world
	assert_true(w.get("attract"))
	assert_almost_eq(Clock.time_of_day(), MenuBackground.START_H, 1e-6, "17:30")
	assert_eq(Game.seed_text, "1234")
	assert_eq((w.get("weather") as Weather).target.id, &"partly_cloudy")
	assert_false((w.call("hud") as CanvasLayer).visible, "HUD hidden")
	assert_true((w.call("pause_menu") as PauseMenu).disabled)
	assert_true((w.get("audio") as AudioDirector).ambience_only)
	assert_null(w.get("save_items"), "no saving")
	assert_null(w.get("autosave"), "no autosave in attract mode")
	assert_null(w.get("hints"))
	assert_null(w.get("fps_counter"))
	var boat: PlayerBoat = w.call("boat")
	assert_true(boat.autopilot.enabled)
	assert_eq(boat.autopilot.route.size(), MenuBackground.ROUTE_POINTS)
	assert_true(boat.autopilot.route_loop)
	assert_false(boat.controls.input_enabled, "no input to the boat")
	assert_eq(InputRouter.context(), InputRouter.Context.MENUS)
	for i: int in bg.route.size():
		var a: Vector2 = bg.route[i]
		var b: Vector2 = bg.route[(i + 1) % bg.route.size()]
		assert_almost_eq(a.distance_to(bg.center), MenuBackground.ROUTE_RADIUS_M, 0.01)
		assert_gt(QualityScript.min_depth(a, b), 4.0, "leg %d stays in deep water" % i)
	var rig: CameraRig = w.get_node("CameraRig") as CameraRig
	assert_almost_eq(rig.distance(), MenuBackground.ORBIT_DISTANCE_M, 0.01)
	# No physics frames here: a World stepped in this process before test_save_game makes its
	# file round trip differ in the last digit (some unsaved global state; see #76 notes).
	Clock.game_time += 3600.0
	bg._physics_process(1.0 / 60.0)
	assert_almost_eq(Clock.time_of_day(), MenuBackground.START_H, 1e-6, "the light stays at sunset")
