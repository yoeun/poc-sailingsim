class_name TradeScreen
extends CanvasLayer
## The trade screen shell (#55): opens when the boat docks. A centred 760 × 560 modal (it
## clears both HUD columns), dark panel #10202cee with a 1 px #e2b33c border; a header with the
## dock's name and the player's money (#56's money_text), tabs from register_tab switched
## with L1 / R1 (#56: Market, Contracts, Services; a page with applies_to(dock) returning
## false is left out, and with no page left one "Dock" tab says so), and the footer
## "Y Stay docked · B Cast off". Gamepad focus on every control; mouse and keyboard work too.
## While open the input context is MENUS but the clocks run (spec I19: the boat lies docked).

signal closed(cast_off: bool)

const SIZE := Vector2(760.0, 560.0)
const BG := Color("#10202cee")
const BORDER := Color("#e2b33c")
const GLYPH_PX: int = 22

## Registered tabs (#56: Market, Contracts, Services): {id, title_key, order, scene}.
static var _tabs: Array[Dictionary] = []

var dock: DockData
var tab_index: int = 0
## Issue #56 sets this to return the money text ("$1,240"); empty = "—".
var money_text: Callable = Callable()

var _open: bool = false
var _root: Control
var _title: Label
var _money: Label
var _tab_bar: HBoxContainer
var _content: Control
var _stay: Button
var _cast: Button
var _tab_buttons: Array[Button] = []
var _pages: Array[Control] = []


static func register_tab(id: StringName, title_key: String, order: int, scene: PackedScene) -> void:
	unregister_tab(id)
	_tabs.append({"id": id, "title_key": title_key, "order": order, "scene": scene})
	_tabs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["order"] < b["order"])


static func unregister_tab(id: StringName) -> void:
	for i: int in range(_tabs.size() - 1, -1, -1):
		if _tabs[i]["id"] == id:
			_tabs.remove_at(i)


static func tabs() -> Array[Dictionary]:
	return _tabs


func _ready() -> void:
	layer = 40
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	visible = false


func _exit_tree() -> void:
	if _open:
		_open = false
		InputRouter.request_context(InputRouter.Context.MENUS, false)


func is_open() -> bool:
	return _open


func open(d: DockData) -> void:
	dock = d
	if _open:
		return
	_open = true
	InputRouter.request_context(InputRouter.Context.MENUS, true)
	_title.text = _dock_title(d)
	refresh_header()
	_fill_tabs()
	_update_footer()
	visible = true
	_stay.call_deferred(&"grab_focus")


## The money in the header (#56 calls it when the money changes).
func refresh_header() -> void:
	if _money != null:
		_money.text = str(money_text.call()) if money_text.is_valid() else tr("TRADE_MONEY_NONE")


## Closes without casting off (the caller decides; Y / Stay docked does this).
func close() -> void:
	_finish(false)


func stay() -> void:
	_finish(false)


func cast_off() -> void:
	_finish(true)


func panel_rect() -> Rect2:
	var p: Control = _root.get_node(^"Center/Panel") as Control
	return Rect2(p.global_position, p.size)


func tab_titles() -> Array[String]:
	var out: Array[String] = []
	for b: Button in _tab_buttons:
		out.append(b.text)
	return out


func select_tab(i: int) -> void:
	if _pages.is_empty():
		return
	tab_index = posmod(i, _pages.size())
	for k: int in _pages.size():
		_pages[k].visible = k == tab_index
		_tab_buttons[k].button_pressed = k == tab_index


func _finish(cast: bool) -> void:
	if not _open:
		return
	_open = false
	visible = false
	var f: Control = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if f != null and _root.is_ancestor_of(f):
		f.release_focus()
	InputRouter.request_context(InputRouter.Context.MENUS, false)
	closed.emit(cast)


func _input(event: InputEvent) -> void:
	if not _open:
		return
	# Typing in a text field (the boatyard's boat name) must not fire the screen's own keys:
	# J would stay docked and Q / E would switch tabs. Esc still casts off.
	if event is InputEventKey and _typing() and not event.is_action_pressed(&"ui_cancel"):
		return
	if event.is_action_pressed(&"ui_tab_prev"):
		select_tab(tab_index - 1)
	elif event.is_action_pressed(&"ui_tab_next"):
		select_tab(tab_index + 1)
	elif event.is_action_pressed(&"jib_furl"):
		stay()
	elif event.is_action_pressed(&"ui_cancel"):
		cast_off()
	else:
		return
	get_viewport().set_input_as_handled()


func _typing() -> bool:
	return is_inside_tree() and get_viewport().gui_get_focus_owner() is LineEdit


func _dock_title(d: DockData) -> String:
	if d == null:
		return ""
	var place: String = NavUtil.place_name(&"dock", d.id)
	var s: String = String(d.id)
	var kind: String = ""
	if s.ends_with("_cargo"):
		kind = tr("BERTH_CARGO")
	elif s.ends_with("_fuel"):
		kind = tr("BERTH_FUEL")
	elif s.ends_with("_visitor"):
		kind = tr("BERTH_VISITOR")
	return tr("TRADE_DOCK_NAME") % [place, kind] if kind != "" else place


func _fill_tabs() -> void:
	for b: Button in _tab_buttons:
		b.queue_free()
	for p: Control in _pages:
		p.queue_free()
	_tab_buttons.clear()
	_pages.clear()
	var defs: Array[Dictionary] = []
	var made: Array[Control] = []
	for t: Dictionary in _tabs:
		var ps := t["scene"] as PackedScene
		var inst: Control = ps.instantiate() as Control if ps != null else null
		if (
			inst != null
			and inst.has_method(&"applies_to")
			and not bool(inst.call(&"applies_to", dock))
		):
			inst.free()
			continue
		defs.append(t)
		made.append(inst)
	if defs.is_empty():
		var key: String = "TRADE_SOON" if _tabs.is_empty() else "TRADE_NOTHING"
		defs.append({"id": &"dock", "title_key": "TRADE_TAB_DOCK", "order": 0, "text": key})
		made.append(null)
	for i: int in defs.size():
		var t: Dictionary = defs[i]
		var b := Button.new()
		b.text = tr(String(t["title_key"]))
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_ALL
		b.pressed.connect(select_tab.bind(i))
		_tab_bar.add_child(b)
		_tab_buttons.append(b)
		var page: Control = made[i]
		if page != null:
			if page.has_method(&"set_dock"):
				page.call(&"set_dock", dock)
		else:
			var l := Label.new()
			l.text = tr(String(t.get("text", "TRADE_SOON")))
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			l.add_theme_font_size_override(&"font_size", 22)
			l.add_theme_color_override(&"font_color", HudStyle.MUTED)
			page = l
		page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_content.add_child(page)
		_pages.append(page)
	select_tab(0)


func _update_footer() -> void:
	var device: StringName = InputRouter.last_device()
	_glyph(_stay, &"jib_furl", device)
	_glyph(_cast, &"ui_cancel", device)


func _glyph(b: Button, action: StringName, device: StringName) -> void:
	var names: Array[StringName] = Glyphs.names_for_action(action, device)
	b.icon = Glyphs.texture(names[0]) if not names.is_empty() else null
	b.expand_icon = false
	b.add_theme_constant_override(&"icon_max_width", GLYPH_PX)


func _build() -> void:
	_root = Control.new()
	_root.name = "Root"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var th: Theme = load("res://ui/theme.tres") as Theme
	_root.theme = th
	add_child(_root)
	var center := CenterContainer.new()
	center.name = "Center"
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)
	var panel := PanelContainer.new()
	panel.name = "Panel"
	panel.custom_minimum_size = SIZE
	var sb := StyleBoxFlat.new()
	sb.bg_color = BG
	sb.border_color = BORDER
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(22)
	panel.add_theme_stylebox_override(&"panel", sb)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override(&"separation", 14)
	panel.add_child(box)
	var head := HBoxContainer.new()
	box.add_child(head)
	_title = Label.new()
	_title.theme_type_variation = &"MenuTitle"
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	_money = Label.new()
	_money.add_theme_font_size_override(&"font_size", 24)
	_money.add_theme_color_override(&"font_color", BORDER)
	head.add_child(_money)
	_tab_bar = HBoxContainer.new()
	_tab_bar.add_theme_constant_override(&"separation", 8)
	box.add_child(_tab_bar)
	var rule := ColorRect.new()
	rule.color = Color(BORDER, 0.35)
	rule.custom_minimum_size = Vector2(0.0, 1.0)
	box.add_child(rule)
	_content = Control.new()
	_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(_content)
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.add_theme_constant_override(&"separation", 24)
	box.add_child(foot)
	_stay = Button.new()
	_stay.name = "Stay"
	_stay.text = tr("TRADE_STAY")
	_stay.focus_mode = Control.FOCUS_ALL
	_stay.pressed.connect(stay)
	foot.add_child(_stay)
	_cast = Button.new()
	_cast.name = "CastOff"
	_cast.text = tr("TRADE_CAST_OFF")
	_cast.focus_mode = Control.FOCUS_ALL
	_cast.pressed.connect(cast_off)
	foot.add_child(_cast)
