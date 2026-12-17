class_name DebugRoot
extends CanvasLayer
## Debug builds only (#92): created by world.gd when Game.debug_build is true. Holds the
## F3 performance overlay (PerfPanel), the F4 time editor (TimePanel), the F5 physics editor
## (PhysicsPanel) and the F2 debug menu (DebugMenu); T jumps to the next of 06:00, 09:00,
## 12:00, 17:30, 21:00; F3 also draws the hull contact shapes and outline (#90);
## registers the pause menu's Debug weather (#9) and Debug time (#12)
## pages. While a field in here has focus the InputRouter context is MENUS (no boat input);
## the clocks keep running.

const ORDER_DEBUG_WEATHER: int = 90
const ORDER_DEBUG_TIME: int = 95
const PERF_GAP_PX: float = 8.0
const THEME := preload("res://ui/theme.tres")

var world: Node  # the World; set before add_child
var perf: PerfPanel
var time_panel: TimePanel
var physics_panel: PhysicsPanel
var menu: DebugMenu
var contact_draw: ContactDebugDraw  # F3 also shows the hull contact shapes (#90)

var _menus_held: bool = false


func _ready() -> void:
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	root.name = "Root"
	root.theme = THEME
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	perf = PerfPanel.new()
	perf.world = world
	perf.visible = false
	root.add_child(perf)
	time_panel = TimePanel.new()
	time_panel.visible = false
	root.add_child(time_panel)
	physics_panel = PhysicsPanel.new()
	physics_panel.setup(_boat())
	physics_panel.visible = false
	root.add_child(physics_panel)
	menu = DebugMenu.new()
	menu.world = world
	menu.visible = false
	root.add_child(menu)
	contact_draw = ContactDebugDraw.new()
	contact_draw.name = "ContactDraw"
	var boat: PlayerBoat = _boat()
	contact_draw.physics = boat.physics if boat != null else null
	contact_draw.hull = world.get("hull_contact") as HullContact if world != null else null
	add_child(contact_draw)
	var none := Callable()
	PauseMenu.register_item(
		&"debug_weather",
		"DEBUG_WEATHER",
		ORDER_DEBUG_WEATHER,
		open_weather_page,
		none,
		none,
		none,
		PauseMenu.PAGE_DEBUG
	)
	PauseMenu.register_item(
		&"debug_time",
		"DEBUG_TIME",
		ORDER_DEBUG_TIME,
		open_time_page,
		none,
		none,
		none,
		PauseMenu.PAGE_DEBUG
	)


func _exit_tree() -> void:
	PauseMenu.unregister_item(&"debug_weather")
	PauseMenu.unregister_item(&"debug_time")
	if _menus_held:
		_menus_held = false
		InputRouter.request_context(InputRouter.Context.MENUS, false)


func toggle_perf() -> void:
	perf.visible = not perf.visible
	contact_draw.visible = perf.visible


## F4 and F5 share the right side: opening one closes the other.
func toggle_time() -> void:
	_show_side(time_panel, not time_panel.visible)


func toggle_physics() -> void:
	_show_side(physics_panel, not physics_panel.visible)


func toggle_menu() -> void:
	if menu.visible:
		menu.close()
	else:
		menu.open()


## Hides every panel and the menu (clean renders).
func hide_all() -> void:
	perf.visible = false
	contact_draw.visible = false
	_show_side(time_panel, false)
	_show_side(physics_panel, false)
	menu.close()


## Does a control in here have the GUI focus (so the boat gets no input)?
func has_focus_inside() -> bool:
	var f: Control = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	return f != null and is_ancestor_of(f) and f.is_visible_in_tree()


func open_weather_page() -> void:
	var page := DebugWeatherPage.new()
	page.build()
	_pause_menu().push_page(page, page.title_key())


func open_time_page() -> void:
	var page := DebugTimePage.new()
	page.build()
	_pause_menu().push_page(page, page.title_key())


## T: the next of TimePanel.JUMP_HOURS after the current time of day.
static func jump_next() -> void:
	var h: float = TimePanel.next_jump_hour(Clock.time_of_day())
	TimePanel.jump_to(h)
	print("Debug time: day %d %s" % [Clock.day(), TimePanel.hhmm(Clock.time_of_day())])


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo:
		match key.keycode:
			KEY_F2:
				toggle_menu()
			KEY_F3:
				toggle_perf()
			KEY_F4:
				toggle_time()
			KEY_F5:
				toggle_physics()
			_:
				key = null
		if key != null:
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed(&"ui_cancel") and has_focus_inside():
		get_viewport().gui_get_focus_owner().release_focus()
		menu.close()
		get_viewport().set_input_as_handled()


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and key.keycode == KEY_T:
		jump_next()
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	_sync_context()
	if perf.visible:
		_place_perf()


## Holds MENUS while a field in here has focus. Focus taken by another UI (the pause menu,
## which holds MENUS itself) drops the hold without releasing that UI's context.
func _sync_context() -> void:
	var want: bool = has_focus_inside()
	var menus := InputRouter.Context.MENUS
	if want and not _menus_held:
		if not InputRouter.is_context_active(menus):
			InputRouter.request_context(menus, true)
			_menus_held = true
	elif not want and _menus_held:
		_menus_held = false
		var f: Control = get_viewport().gui_get_focus_owner()
		if f == null or is_ancestor_of(f):
			InputRouter.request_context(menus, false)


func _place_perf() -> void:
	var hud: Hud = world.call("hud") as Hud if world != null else null
	if hud == null or hud.mode_chip == null:
		perf.position = Vector2(PERF_GAP_PX, PERF_GAP_PX)
		return
	var chip: Control = hud.mode_chip
	var y: float = chip.position.y + chip.size.y + PERF_GAP_PX
	var fps: FpsCounter = world.get("fps_counter") as FpsCounter
	if fps != null and fps.visible:
		y = fps.position.y + fps.size.y + PERF_GAP_PX  # below the always-on counter (#101)
	perf.position = Vector2(chip.position.x, y)


func _show_side(panel: Control, on: bool) -> void:
	if on:
		for p: Control in [time_panel, physics_panel]:
			if p != panel:
				_show_side(p, false)
	elif panel.visible:
		var f: Control = get_viewport().gui_get_focus_owner()
		if f != null and panel.is_ancestor_of(f):
			f.release_focus()
	panel.visible = on


func _boat() -> PlayerBoat:
	return world.call("boat") as PlayerBoat if world != null else null


func _pause_menu() -> PauseMenu:
	return world.call("pause_menu") as PauseMenu
