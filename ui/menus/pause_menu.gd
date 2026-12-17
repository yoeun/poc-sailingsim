class_name PauseMenu
extends CanvasLayer
## The pause menu (Menu tap / Esc). Pauses the Clock, takes the MENUS input context and shows a
## gamepad-first list over a dimmed game. Items come from a static registry, so other tickets add
## theirs (save, load, settings, skip time, tow, debug) without this file knowing about them.
## Also opens itself when the window loses focus (Deck suspend) or the controller is lost.
## The top page stays short: boat actions live on a Boat page and debug tools on a Debug page
## (register_item's page), each opened by one top-page entry that shows when its page has items.
## A greyed item's reason shows on one line under the list while that item has focus.

signal opened
signal closed

const ORDER_RESUME: int = 10
const ORDER_RETRY: int = 13
const ORDER_BRIEF: int = 15
const ORDER_BOAT: int = 38
const ORDER_SETTINGS: int = 40  # #77
const ORDER_AUTOSAIL: int = 60  # on the Boat page
const ORDER_DEBUG: int = 85
const ORDER_QUIT: int = 99
const ORDER_QUIT_MAIN: int = 90  # #76: Quit to main menu
## Learn mode shows exactly these items (when registered), in order.
const LEARN_IDS: Array[StringName] = [&"resume", &"retry", &"brief", &"settings", &"quit_lesson"]
## register_item pages: the top page, and the sub-pages its Boat and Debug entries open.
const PAGE_TOP: StringName = &""
const PAGE_BOAT: StringName = &"boat"
const PAGE_DEBUG: StringName = &"debug"
const MAIN_MENU_SCENE := "res://ui/menus/main_menu.tscn"  # #76
const HINT_GLYPH_PX: int = 22
const SETTINGS_SCENE := preload("res://ui/menus/settings_screen.tscn")  # #77

## id -> { id, label_key, order, action, enabled, visible, disabled_reason, page }
static var _registry: Dictionary = {}

var autopilot: Autopilot  # set by World; null hides nothing but disables the Auto-sail page
var pause_on_focus_out: bool = true
## Issue #76: the main menu's background World (attract mode) never opens its pause menu.
var disabled: bool = false
## Issue #77: the settings screen open over the menu (the panel hides under it), or null.
var settings_screen: SettingsScreen
## Issue #78: another full screen over the menu (the save / load slots), or null.
var overlay: Control
## Issue #78: awaited before Quit to the main menu changes the scene (the autosave).
var before_quit: Callable = Callable()

var _open: bool = false
var _was_paused: bool = false
var _pages: Array[MenuList] = []
var _page_titles: Array[String] = []
var _help_focus: Control = null  # focus owner while the help overlay covers the menu
var _lost_seen: bool = false

@onready var _title: Label = $Root/Center/Panel/Box/Title
@onready var _page_host: VBoxContainer = $Root/Center/Panel/Box/Pages
@onready var _hint: RichTextLabel = $Root/Center/Panel/Box/Hint
@onready var _reason: Label = $Root/Center/Panel/Box/Reason
@onready var _panel: PanelContainer = $Root/Center/Panel


## Adds or replaces a menu item. enabled, visible and disabled_reason (all -> bool / String)
## are evaluated each time its page opens; a disabled item shows greyed, and its reason shows
## under the list while it has focus. page puts it on the top page (PAGE_TOP), the Boat page
## (PAGE_BOAT) or the Debug page (PAGE_DEBUG).
static func register_item(
	id: StringName,
	label_key: String,
	order: int,
	action: Callable,
	enabled: Callable = Callable(),
	visible: Callable = Callable(),
	disabled_reason: Callable = Callable(),
	page: StringName = PAGE_TOP
) -> void:
	_registry[id] = {
		"id": id,
		"label_key": label_key,
		"order": order,
		"action": action,
		"enabled": enabled,
		"visible": visible,
		"disabled_reason": disabled_reason,
		"page": page,
	}


static func unregister_item(id: StringName) -> void:
	_registry.erase(id)


static func is_registered(id: StringName) -> bool:
	return _registry.has(id)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_register_builtins()
	if not InputRouter.command.is_connected(_on_command):
		InputRouter.command.connect(_on_command)
	if not InputRouter.device_changed.is_connected(_on_device_changed):
		InputRouter.device_changed.connect(_on_device_changed)
	get_viewport().gui_focus_changed.connect(_on_focus_changed)


func _exit_tree() -> void:
	if _open:
		close()


func open() -> void:
	if _open or disabled:
		return
	if InputRouter.help_open():
		InputRouter.hide_help()  # its own pause is released first, so ours records the player's
	_open = true
	# The controller-lost screen's pause is not the player's: closing the menu resumes.
	_was_paused = Clock.paused and not InputRouter.controller_lost_shown()
	Clock.paused = true
	InputRouter.request_context(InputRouter.Context.MENUS, true)
	visible = true
	_panel.visible = true
	_pages.clear()
	_page_titles.clear()
	for c: Node in _page_host.get_children():
		_page_host.remove_child(c)
		c.queue_free()
	_push_page(_build_page(PAGE_TOP), "PAUSE_TITLE")
	_update_hint()
	opened.emit()


func close() -> void:
	if not _open:
		return
	if InputRouter.help_open():
		InputRouter.hide_help()
	_close_settings(false)
	close_overlay(false)
	_open = false
	_help_focus = null
	var f: Control = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if f != null and is_ancestor_of(f):
		f.release_focus()
	visible = false
	InputRouter.request_context(InputRouter.Context.MENUS, false)
	Clock.paused = _was_paused
	closed.emit()


func is_open() -> bool:
	return _open


## Visible item ids of the top page, in order (as built at the last open).
func item_ids() -> Array[StringName]:
	if _pages.is_empty():
		return []
	return _pages[0].ids()


## Visible item ids of a sub-page (PAGE_BOAT, PAGE_DEBUG), in order, as it would open now.
func page_item_ids(page: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for it: Dictionary in _visible_items(page):
		out.append(it["id"])
	return out


## The page on top (the one shown).
func current_page() -> MenuList:
	return _pages.back() if not _pages.is_empty() else null


func page_depth() -> int:
	return _pages.size()


## B / Esc / Menu: one page back, or close on the top page.
func back() -> void:
	Cues.play(&"ui_back")
	if _pages.size() <= 1:
		close()
		return
	var p: MenuList = _pages.pop_back()
	_page_titles.pop_back()
	_page_host.remove_child(p)
	p.queue_free()
	var top: MenuList = _pages.back()
	top.visible = true
	_title.text = tr(_page_titles.back())
	top.focus_item(StringName(top.get_meta(&"return_focus", &"")))
	if top.get_viewport() != null and top.get_viewport().gui_get_focus_owner() == null:
		top.focus_first()


## Opens the Boat page (systems, auto-sail, skip time, tow, crew-overboard drill).
func open_boat_page() -> void:
	var page: MenuList = _build_page(PAGE_BOAT)
	page.name = "Boat"
	_push_page(page, "PAUSE_BOAT")


## Opens the Debug page (debug builds only: its items are registered by DebugRoot).
func open_debug_page() -> void:
	var page: MenuList = _build_page(PAGE_DEBUG)
	page.name = "Debug"
	_push_page(page, "PAUSE_DEBUG")


## Opens the Auto-sail page (Cruise only).
func open_auto_sail() -> void:
	var page := AutoSailPage.new(autopilot)
	page.build()
	_push_page(page, page.title_key())


## The "Quit? Unsaved progress is lost." page (to the main menu: "Unsaved progress since your
## last save will be lost."): Yes / No, No focused.
func open_quit_confirm(on_yes: Callable, text_key: String = "PAUSE_QUIT_CONFIRM") -> void:
	var page := MenuList.new()
	page.name = "QuitConfirm"
	page.add_text(tr(text_key))
	page.add_button(&"yes", tr("UI_YES"), on_yes)
	page.add_button(&"no", tr("UI_NO"), back)
	_push_page(page, _page_titles.back() if not _page_titles.is_empty() else "PAUSE_TITLE")
	page.focus_item(&"no")


## Shows page on top of the current one (B goes back); for pages other tickets build.
func push_page(page: MenuList, title_key: String) -> void:
	_push_page(page, title_key)


func _push_page(page: MenuList, title_key: String) -> void:
	if not _pages.is_empty():
		var prev: MenuList = _pages.back()
		var f: Control = get_viewport().gui_get_focus_owner()
		for id: StringName in prev.ids():
			if prev.item(id) == f:
				prev.set_meta(&"return_focus", id)
		prev.visible = false
	page.inline_reasons = false
	_pages.append(page)
	_page_titles.append(title_key)
	_page_host.add_child(page)
	page.wire_focus()
	_title.text = tr(title_key)
	page.focus_first()


func _build_page(page: StringName) -> MenuList:
	var list := MenuList.new()
	list.name = "Top"
	for it: Dictionary in _visible_items(page):
		var enabled: bool = _call_bool(it["enabled"], true)
		var reason: String = ""
		if not enabled and (it["disabled_reason"] as Callable).is_valid():
			reason = str((it["disabled_reason"] as Callable).call())
		var b: Button = list.add_button(
			it["id"], tr(String(it["label_key"])), it["action"], enabled, reason
		)
		if it.get("opens_page", false):
			_add_chevron(b)
	return list


## The "›" at the right end of an entry that opens a page.
static func _add_chevron(b: Button) -> void:
	var c := Label.new()
	c.name = "Chevron"
	c.text = "\u203a"
	c.theme_type_variation = &"MenuReason"
	c.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	c.offset_left = -32.0
	c.offset_right = -16.0
	c.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	c.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(c)


## Registered items of page that are visible now, sorted by order (then id).
func _visible_items(page: StringName = PAGE_TOP) -> Array[Dictionary]:
	var learn: bool = Game.mode == &"learn"
	var out: Array[Dictionary] = []
	for it: Dictionary in _registry.values():
		if StringName(it.get("page", PAGE_TOP)) != page:
			continue
		if learn and not LEARN_IDS.has(it["id"]):
			continue
		if not _call_bool(it["visible"], true):
			continue
		out.append(it)
	out.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			if a["order"] != b["order"]:
				return int(a["order"]) < int(b["order"])
			return String(a["id"]) < String(b["id"])
	)
	return out


static func _call_bool(c: Callable, default: bool) -> bool:
	if not c.is_valid():
		return default
	return bool(c.call())


static func _is_learn() -> bool:
	return Game.mode == &"learn"


static func _is_cruise() -> bool:
	return Game.mode != &"learn"


func _register_builtins() -> void:
	register_item(&"resume", "PAUSE_RESUME", ORDER_RESUME, close)
	register_item(
		&"autosail",
		"PAUSE_AUTOSAIL",
		ORDER_AUTOSAIL,
		open_auto_sail,
		func() -> bool: return autopilot != null,
		func() -> bool: return _is_cruise() and PlayerBoat.auto_allowed(),
		Callable(),
		PAGE_BOAT
	)
	register_item(&"settings", "PAUSE_SETTINGS", ORDER_SETTINGS, open_settings)
	_register_page_entry(&"boat", "PAUSE_BOAT", ORDER_BOAT, open_boat_page, PAGE_BOAT)
	_register_page_entry(&"debug", "PAUSE_DEBUG", ORDER_DEBUG, open_debug_page, PAGE_DEBUG)
	var to_main: bool = ResourceLoader.exists(MAIN_MENU_SCENE)
	var quit_key: String = "PAUSE_QUIT_MAIN" if to_main else "PAUSE_QUIT_GAME"
	var order: int = ORDER_QUIT_MAIN if to_main else ORDER_QUIT
	register_item(&"quit", quit_key, order, _on_quit, Callable(), _is_cruise)
	# Learn mode: #82 re-registers these with the real actions.
	_register_placeholder(&"retry", "PAUSE_RETRY", ORDER_RETRY, close)
	_register_placeholder(&"brief", "PAUSE_BRIEF", ORDER_BRIEF, close)
	_register_placeholder(&"quit_lesson", "PAUSE_QUIT_LESSON", ORDER_QUIT, _on_quit)


## Registers a learn-mode stand-in unless another ticket has registered the real item.
func _register_placeholder(id: StringName, label_key: String, order: int, action: Callable) -> void:
	if is_registered(id) and not (_registry[id] as Dictionary).get("placeholder", false):
		return
	register_item(id, label_key, order, action, Callable(), _is_learn)
	_registry[id]["placeholder"] = true


## A top-page entry that opens a sub-page; it shows only while that page has a visible item.
func _register_page_entry(
	id: StringName, label_key: String, order: int, action: Callable, page: StringName
) -> void:
	register_item(
		id, label_key, order, action, Callable(), func() -> bool: return _page_has_items(page)
	)
	_registry[id]["opens_page"] = true


func _page_has_items(page: StringName) -> bool:
	return not _visible_items(page).is_empty()


## Opens the settings screen over the menu (#77); B on it comes back here.
func open_settings(page: StringName = &"graphics", button_map: bool = false) -> void:
	if settings_screen != null:
		return
	var f: Control = get_viewport().gui_get_focus_owner()
	var top: MenuList = current_page()
	if top != null:
		for id: StringName in top.ids():
			if top.item(id) == f:
				top.set_meta(&"return_focus", id)
	if f != null:
		f.release_focus()
	settings_screen = SETTINGS_SCENE.instantiate() as SettingsScreen
	settings_screen.page = page
	settings_screen.button_map = button_map
	settings_screen.back_requested.connect(_close_settings.bind(true))
	_panel.visible = false
	$Root.add_child(settings_screen)


func _close_settings(refocus: bool) -> void:
	if settings_screen == null:
		return
	var s: SettingsScreen = settings_screen
	settings_screen = null
	s.get_parent().remove_child(s)
	s.queue_free()
	_panel.visible = true
	if refocus and current_page() != null:
		var top: MenuList = current_page()
		top.focus_item(StringName(top.get_meta(&"return_focus", &"")))
		if get_viewport().gui_get_focus_owner() == null:
			top.focus_first()


## Issue #78: shows c (a full-screen Control with its own B handling) over the menu; the panel
## hides under it until close_overlay.
func open_overlay(c: Control) -> void:
	if overlay != null:
		close_overlay(false)
	var f: Control = get_viewport().gui_get_focus_owner()
	var top: MenuList = current_page()
	if top != null:
		for id: StringName in top.ids():
			if top.item(id) == f:
				top.set_meta(&"return_focus", id)
	if f != null:
		f.release_focus()
	overlay = c
	_panel.visible = false
	$Root.add_child(c)


func close_overlay(refocus: bool = true) -> void:
	if overlay == null:
		return
	var c: Control = overlay
	overlay = null
	if c.get_parent() != null:
		c.get_parent().remove_child(c)
	c.queue_free()
	_panel.visible = true
	if refocus and current_page() != null:
		var top: MenuList = current_page()
		top.focus_item(StringName(top.get_meta(&"return_focus", &"")))
		if get_viewport().gui_get_focus_owner() == null:
			top.focus_first()


## Is the pause panel shown (false while the help overlay covers the menu)?
func panel_visible() -> bool:
	return _panel.visible


func _on_quit() -> void:
	var to_main: bool = ResourceLoader.exists(MAIN_MENU_SCENE) and Game.mode != &"learn"
	open_quit_confirm(_quit_now, "PAUSE_QUIT_MAIN_CONFIRM" if to_main else "PAUSE_QUIT_CONFIRM")


func _quit_now() -> void:
	close()
	if before_quit.is_valid():
		await before_quit.call()
	if ResourceLoader.exists(MAIN_MENU_SCENE):
		get_tree().change_scene_to_file(MAIN_MENU_SCENE)
	else:
		get_tree().quit()


func _on_command(name: StringName) -> void:
	if name == &"pause" and not _open and not disabled:
		open()


## Shows the focused item's greyed reason (if any) under the list.
func _on_focus_changed(c: Control) -> void:
	if _reason == null:
		return
	var text: String = ""
	if c != null and is_ancestor_of(c):
		text = str(c.get_meta(&"reason", ""))
	_reason.text = text


func _on_device_changed(_kind: StringName) -> void:
	if _open:
		_update_hint()


func _process(_delta: float) -> void:
	var lost: bool = InputRouter.controller_lost_shown()
	if lost and not _lost_seen and not _open and not disabled:
		open()
	_lost_seen = lost
	if not _open:
		return
	Clock.paused = true  # the help overlay or the controller-lost screen may release it
	if settings_screen == null and overlay == null:
		_sync_help()


## While the help overlay is open the pause panel is hidden (the two never draw on top of each
## other) and its focus is parked; when help closes the panel returns with that focus.
func _sync_help() -> void:
	if InputRouter.help_open():
		if _panel.visible:
			if _help_focus == null:
				_help_focus = get_viewport().gui_get_focus_owner()
			if _help_focus != null:
				_help_focus.release_focus()
			_panel.visible = false
	elif not _panel.visible:
		_panel.visible = true
		if (
			_help_focus != null
			and is_instance_valid(_help_focus)
			and _help_focus.is_visible_in_tree()
		):
			_help_focus.grab_focus()
		_help_focus = null


func _input(event: InputEvent) -> void:
	if not _open or InputRouter.help_open() or InputRouter.controller_lost_shown():
		return
	if settings_screen != null or overlay != null:
		return  # the settings screen and the slot screen handle their own B
	if event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"pause"):
		get_viewport().set_input_as_handled()
		back()


func _notification(what: int) -> void:
	if (
		what == NOTIFICATION_APPLICATION_FOCUS_OUT
		and pause_on_focus_out
		and not disabled
		and is_inside_tree()
	):
		open()


## "A Select · B Back" with the glyphs of the active device.
func _update_hint() -> void:
	_hint.clear()
	var device: StringName = InputRouter.last_device()
	var text: String = tr("HINT_SELECT_BACK")
	var parts: PackedStringArray = (
		text
		. replace("{cancel}", "\u0001{cancel}\u0001")
		. replace("{accept}", "\u0001{accept}\u0001")
		. split("\u0001")
	)
	_hint.push_paragraph(HORIZONTAL_ALIGNMENT_CENTER)
	for part: String in parts:
		if part == "{accept}" or part == "{cancel}":
			var action: StringName = &"ui_accept" if part == "{accept}" else &"ui_cancel"
			_add_glyph(action, device)
		elif part != "":
			_hint.add_text(part)
	_hint.pop()


func _add_glyph(action: StringName, device: StringName) -> void:
	var names: Array[StringName] = Glyphs.names_for_action(action, device)
	if names.is_empty():
		return
	var tex: Texture2D = Glyphs.texture(names[0])
	if tex != null:
		_hint.add_image(tex, HINT_GLYPH_PX, HINT_GLYPH_PX, Color.WHITE, INLINE_ALIGNMENT_CENTER)
	else:
		_hint.add_text(Glyphs.fallback_text(names[0]))
