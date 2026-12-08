class_name TradePage
extends Control
## Base of the trade screen's tabs (ticket 24): the dock, Economy.main, focusable buttons in the
## menu style (a visible focus ring), a status line for refusals, and the hold-to-repeat of A
## (and X, the page's alt action) on a focused button marked with set_repeat().

const FONT_PX: int = 16
const SMALL_PX: int = 14
const ALT_ACTION: StringName = &"reef_in"  # X / R: sell on the Market tab
const REFRESH_S: float = 1.0  # stock drifts and deadlines count down while the page shows

var dock: DockData
var econ: Economy

var _status: Label
var _held: StringName = &""
var _held_t: float = 0.0
var _next_t: float = 0.0
var _refresh_t: float = 0.0


## The trade screen calls this after applies_to; the page builds itself.
func set_dock(d: DockData) -> void:
	dock = d
	econ = Economy.main
	_build()
	if econ != null:
		econ.money_changed.connect(_on_money)
		econ.hold_changed.connect(refresh)
		econ.contracts_changed.connect(refresh)
	refresh()


func applies_to(_d: DockData) -> bool:
	return Economy.main != null


func refresh() -> void:
	pass


func _on_money(_m: float) -> void:
	refresh()


func _build() -> void:
	pass


## Shows a refusal ("" = success clears the line); refusals also go to the message bar.
func show_result(reason: String) -> void:
	if _status != null:
		_status.text = reason
	if reason != "":
		Events.message.emit(reason, &"warning")


func make_status() -> Label:
	_status = label("", SMALL_PX, HudStyle.AMBER)
	return _status


static func label(text: String, px: int = FONT_PX, color: Color = HudStyle.TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override(&"font_size", px)
	l.add_theme_color_override(&"font_color", color)
	return l


static func button(text: String, min_w: float = 0.0) -> Button:
	var b := Button.new()
	b.theme_type_variation = &"MenuItem"
	b.text = text
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_font_size_override(&"font_size", FONT_PX)
	b.custom_minimum_size = Vector2(min_w, 0.0)
	return b


## Holding A on this button presses it again every repeat_s; holding X calls `alt`.
static func set_repeat(b: Button, alt: Callable = Callable()) -> void:
	b.set_meta(&"repeat", true)
	if alt.is_valid():
		b.set_meta(&"alt", alt)


func _focused_button() -> Button:
	if not is_inside_tree():
		return null
	var f := get_viewport().gui_get_focus_owner() as Button
	return f if f != null and is_ancestor_of(f) and is_visible_in_tree() else null


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event.is_action_pressed(ALT_ACTION):
		return
	var b: Button = _focused_button()
	if b != null and b.has_meta(&"alt"):
		(b.get_meta(&"alt") as Callable).call()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_refresh_t += delta
	if _refresh_t >= REFRESH_S and is_visible_in_tree():
		_refresh_t = 0.0
		refresh()
	var b: Button = _focused_button()
	var action: StringName = &""
	if b != null and b.has_meta(&"repeat"):
		if Input.is_action_pressed(&"ui_accept"):
			action = &"ui_accept"
		elif b.has_meta(&"alt") and Input.is_action_pressed(ALT_ACTION):
			action = ALT_ACTION
	if action != _held:
		_held = action
		_held_t = 0.0
		_next_t = econ.cfg.repeat_delay_s if econ != null else 0.4
		return
	if action == &"":
		return
	_held_t += delta
	if _held_t >= _next_t:
		_next_t += econ.cfg.repeat_s if econ != null else 0.15
		if action == &"ui_accept":
			b.pressed.emit()
		else:
			(b.get_meta(&"alt") as Callable).call()
