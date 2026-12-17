extends GutTest

const MENU_SCENE := preload("res://ui/menus/pause_menu.tscn")
const WORLD_SCENE := preload("res://world/world.tscn")
const DT: float = 1.0 / 60.0
const TEST_IDS: Array[StringName] = [&"test_save", &"settings", &"test_tow", &"test_debug"]

var _menu: PauseMenu
var _calls: int = 0


func before_all() -> void:
	InputSetup.apply_defaults()


func before_each() -> void:
	InputRouter.reset()
	Clock.paused = false
	Game.mode = &"cruise"
	_calls = 0
	_menu = MENU_SCENE.instantiate() as PauseMenu
	add_child_autofree(_menu)


func after_each() -> void:
	if is_instance_valid(_menu) and _menu.is_open():
		_menu.close()
	if InputRouter.help_open():
		InputRouter.hide_help()
	for id: StringName in TEST_IDS:
		PauseMenu.unregister_item(id)
	Game.mode = &"cruise"
	InputRouter.reset()
	Clock.paused = false


static func _pad_x() -> InputEventJoypadButton:
	var ev := InputEventJoypadButton.new()
	ev.button_index = JOY_BUTTON_X
	ev.pressed = true
	return ev


func _count() -> void:
	_calls += 1


func _press_key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = code
		ev.keycode = code
		ev.pressed = pressed
		Input.parse_input_event(ev)
		Input.flush_buffered_events()


func _top_button(id: StringName) -> Button:
	return _menu.current_page().item(id) as Button


func test_open_and_close_pause_the_clock_and_take_menus() -> void:
	_menu.open()
	assert_true(_menu.is_open())
	assert_true(_menu.visible)
	assert_true(Clock.paused)
	assert_eq(InputRouter.context(), InputRouter.Context.MENUS)
	assert_false(InputRouter.boat_input_active())
	_menu.close()
	assert_false(_menu.is_open())
	assert_false(Clock.paused)
	assert_eq(InputRouter.context(), InputRouter.Context.SAILING)


func test_already_paused_stays_paused_after_close() -> void:
	Clock.paused = true
	_menu.open()
	_menu.close()
	assert_true(Clock.paused)


func test_pause_command_opens_and_esc_closes() -> void:
	InputRouter.command.emit(&"pause")
	assert_true(_menu.is_open())
	_press_key(KEY_ESCAPE)
	assert_false(_menu.is_open())
	assert_false(Clock.paused)


func test_sim_step_while_open_moves_no_clock() -> void:
	var world: Node = WORLD_SCENE.instantiate()
	add_child_autofree(world)
	var menu: PauseMenu = world.get_node("PauseMenu") as PauseMenu
	menu.open()
	var sim0: float = Clock.sim_time
	var game0: float = Clock.game_time
	for i: int in 3600:
		world.call(&"sim_step", DT)
	assert_eq(Clock.sim_time, sim0)
	assert_eq(Clock.game_time, game0)
	menu.close()
	world.call(&"sim_step", DT)
	assert_gt(Clock.sim_time, sim0)


func test_registered_item_sorts_by_order_and_greys_when_disabled() -> void:
	PauseMenu.register_item(&"settings", "PAUSE_SETTINGS", 40, _count)
	PauseMenu.register_item(
		&"test_save",
		"PAUSE_RESUME",
		25,
		_count,
		func() -> bool: return false,
		Callable(),
		func() -> String: return "Not while under way"
	)
	_menu.open()
	var ids: Array[StringName] = _menu.item_ids()
	var i_resume: int = ids.find(&"resume")
	var i_save: int = ids.find(&"test_save")
	var i_settings: int = ids.find(&"settings")
	assert_eq(i_resume, 0)
	assert_eq(i_save, i_resume + 1)
	assert_gt(i_settings, i_save)
	var b: Button = _top_button(&"test_save")
	assert_true(b.disabled, "greyed")
	var reason: Label = b.get_parent().get_node("Reason") as Label
	assert_eq(reason.text, "Not while under way")
	assert_false(reason.visible, "no reason under the row")
	var footer: Label = _menu.get_node("Root/Center/Panel/Box/Reason") as Label
	_top_button(&"resume").grab_focus()
	assert_eq(footer.text, "", "no reason while an enabled item has focus")
	b.grab_focus()
	assert_eq(get_viewport().gui_get_focus_owner(), b, "a greyed item still takes focus")
	assert_eq(footer.text, "Not while under way", "the reason under the list")
	_press_key(KEY_ENTER)
	assert_eq(_calls, 0, "A on a greyed item does nothing")
	_top_button(&"settings").grab_focus()
	_press_key(KEY_ENTER)
	assert_eq(_calls, 1, "A on an enabled item runs it")


func _walk(list: MenuList, side: Side) -> Array[Control]:
	var seen: Array[Control] = []
	var c: Control = list.items()[0]
	for i: int in list.items().size():
		seen.append(c)
		c = c.find_valid_focus_neighbor(side)
		if c == null:
			break
	seen.append(c)
	return seen


func _assert_no_dead_ends(list: MenuList) -> void:
	var items: Array[Control] = list.items()
	assert_gt(items.size(), 0)
	for side: Side in [SIDE_BOTTOM, SIDE_TOP]:
		var seen: Array[Control] = _walk(list, side)
		assert_eq(seen.back(), items[0], "wraps back to the first item")
		for c: Control in items:
			assert_true(seen.has(c), "%s reachable" % c.name)
	for c: Control in items:
		assert_ne(c.focus_mode, Control.FOCUS_NONE)
		assert_eq(c.find_valid_focus_neighbor(SIDE_LEFT), c)
		assert_eq(c.find_valid_focus_neighbor(SIDE_RIGHT), c)


func test_every_page_has_no_focus_dead_ends() -> void:
	PauseMenu.register_item(&"test_save", "PAUSE_RESUME", 25, _count, func() -> bool: return false)
	var ap := Autopilot.new()
	add_child_autofree(ap)
	_menu.autopilot = ap
	_menu.open()
	assert_eq(get_viewport().gui_get_focus_owner(), _menu.current_page().items()[0])
	_assert_no_dead_ends(_menu.current_page())
	_menu.open_auto_sail()
	_assert_no_dead_ends(_menu.current_page())
	_menu.back()
	_menu.open_quit_confirm(_count)
	_assert_no_dead_ends(_menu.current_page())
	assert_eq(get_viewport().gui_get_focus_owner(), _menu.current_page().item(&"no"), "No focused")


func test_auto_sail_page_trim_toggle() -> void:
	var ap := Autopilot.new()
	add_child_autofree(ap)
	_menu.autopilot = ap
	_menu.open()
	_top_button(&"boat").pressed.emit()
	(_menu.current_page().item(&"autosail") as Button).pressed.emit()
	assert_eq(_menu.page_depth(), 3)
	var trim: CheckButton = _menu.current_page().item(&"auto_trim") as CheckButton
	assert_true(trim.button_pressed)
	trim.grab_focus()
	_press_key(KEY_ENTER)
	assert_false(ap.assist_trim)
	assert_true(ap.assist_helm)
	assert_true(ap.assist_reef)
	assert_true(ap.auto_anchor)
	assert_false(ap.enabled)
	ap.hand_tasks[&"main"] = true
	ap.hand_tasks[&"jib"] = true
	assert_eq(AutoSailPage.hand_tasks_text(ap.hand_tasks), "Main and jib: you")
	(_menu.current_page().item(&"auto_give_back") as Button).pressed.emit()
	assert_true(ap.hand_tasks.is_empty())
	_press_key(KEY_ESCAPE)
	assert_eq(_menu.page_depth(), 2, "B goes back a page")
	assert_true(_menu.is_open())


func test_auto_sail_hidden_in_learn_and_learn_items_exact() -> void:
	# Stand-ins for items later tickets register: Settings (#77) shows in Learn, Save (#57) and
	# Call for a tow (#81) do not.
	PauseMenu.register_item(&"settings", "PAUSE_SETTINGS", 40, _count)
	PauseMenu.register_item(&"test_save", "PAUSE_RESUME", 20, _count)
	PauseMenu.register_item(&"test_tow", "PAUSE_RESUME", 80, _count)
	Game.mode = &"learn"
	_menu.open()
	assert_eq(
		_menu.item_ids(),
		[&"resume", &"retry", &"brief", &"settings", &"quit_lesson"] as Array[StringName]
	)
	_menu.close()
	Game.mode = &"cruise"
	_menu.open()
	var ids: Array[StringName] = _menu.item_ids()
	assert_true(_menu.page_item_ids(PauseMenu.PAGE_BOAT).has(&"autosail"))
	assert_true(ids.has(&"quit"))
	assert_false(ids.has(&"retry"))


func test_boat_and_debug_pages() -> void:
	PauseMenu.register_item(
		&"test_tow",
		"PAUSE_TOW",
		40,
		_count,
		func() -> bool: return false,
		Callable(),
		func() -> String: return "Not now",
		PauseMenu.PAGE_BOAT
	)
	var ap := Autopilot.new()
	add_child_autofree(ap)
	_menu.autopilot = ap
	_menu.open()
	var ids: Array[StringName] = _menu.item_ids()
	assert_false(ids.has(&"test_tow"), "boat items are not on the top page")
	assert_false(ids.has(&"autosail"))
	assert_true(ids.has(&"boat"))
	assert_false(ids.has(&"debug"), "no Debug entry without debug items")
	assert_false(ids.has(&"controls"), "Settings has the controls page")
	_top_button(&"boat").pressed.emit()
	assert_eq(_menu.page_depth(), 2)
	assert_eq(_menu.current_page().ids()[0], &"test_tow", "order 40 before Auto-sail (60)")
	_assert_no_dead_ends(_menu.current_page())
	_menu.back()
	assert_eq(_menu.page_depth(), 1)
	_menu.close()
	PauseMenu.register_item(
		&"test_debug",
		"DEBUG_WEATHER",
		90,
		_count,
		Callable(),
		Callable(),
		Callable(),
		PauseMenu.PAGE_DEBUG
	)
	_menu.open()
	assert_true(_menu.item_ids().has(&"debug"))
	_top_button(&"debug").pressed.emit()
	assert_eq(_menu.current_page().ids(), [&"test_debug"] as Array[StringName])
	_menu.close()


func test_no_boat_entry_in_learn() -> void:
	Game.mode = &"learn"
	_menu.open()
	assert_false(_menu.item_ids().has(&"boat"))


func test_controls_page_opens_help_and_close_releases_it() -> void:
	_menu.open()
	_menu.open_settings(&"controls_pad", true)
	assert_not_null(_menu.settings_screen, "#77: Settings > Controls")
	assert_true(_menu.settings_screen.button_map)
	_menu.settings_screen._input(_pad_x())
	assert_true(InputRouter.help_open(), "X: the button map (help overlay)")
	_menu.close()
	assert_null(_menu.settings_screen)
	assert_false(InputRouter.help_open())
	assert_false(Clock.paused)
	assert_eq(InputRouter.context(), InputRouter.Context.SAILING)


func test_quit_confirm_no_goes_back() -> void:
	_menu.open()
	_top_button(&"quit").pressed.emit()
	assert_eq(_menu.page_depth(), 2)
	(_menu.current_page().item(&"no") as Button).pressed.emit()
	assert_eq(_menu.page_depth(), 1)
	assert_true(_menu.is_open())


func test_focus_out_opens_the_menu() -> void:
	_menu.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	assert_true(_menu.is_open())
	assert_true(Clock.paused)
