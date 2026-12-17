class_name MenuList
extends VBoxContainer
## A vertical list of menu buttons, toggles, greyed rows (with the reason under them) and plain
## text lines. Every focusable control gets explicit focus neighbours (up and down wrap, left
## and right stay put), so a gamepad never reaches a dead end. Mouse hover focuses, click
## confirms. Used by the pause menu (#75), the main menu (#76) and settings (#77).

const ITEM_MIN_H: float = 44.0

## Theme type variations of buttons and their greyed reasons (the main menu uses its own, 51).
var item_variation: StringName = &"MenuItem"
var reason_variation: StringName = &"MenuReason"
var item_min_h: float = ITEM_MIN_H
## false: a greyed button's reason is kept as its "reason" meta (and a hidden Reason label) for
## the owner to show elsewhere, such as the pause menu's line under the list.
var inline_reasons: bool = true:
	set = set_inline_reasons
var _items: Array[Control] = []  # focusable controls in order
var _ids: Array[StringName] = []


func _init() -> void:
	add_theme_constant_override(&"separation", 6)


## A button that calls action when confirmed. A disabled button is greyed with reason under it
## (or only in its "reason" meta when inline_reasons is false), keeps focus (so the reason can
## be read) and does nothing on A or click.
func add_button(
	id: StringName, text: String, action: Callable, enabled: bool = true, reason: String = ""
) -> Button:
	var b := Button.new()
	b.name = String(id)
	b.text = text
	b.theme_type_variation = item_variation
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(0.0, item_min_h)
	b.disabled = not enabled
	if enabled and action.is_valid():
		b.pressed.connect(_click)
		b.pressed.connect(action)
	if enabled or reason == "":
		add_child(b)
	else:
		var row := VBoxContainer.new()
		row.name = String(id) + "Row"
		row.add_theme_constant_override(&"separation", 2)
		row.add_child(b)
		var r := Label.new()
		r.name = "Reason"
		r.text = reason
		r.theme_type_variation = reason_variation
		r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		r.visible = inline_reasons
		row.add_child(r)
		b.set_meta(&"reason", reason)
		add_child(row)
	_add_item(id, b)
	return b


func set_inline_reasons(on: bool) -> void:
	inline_reasons = on
	for c: Control in _items:
		var r: Node = c.get_parent().get_node_or_null(^"Reason") if c.get_parent() else null
		if r is Label:
			(r as Label).visible = on


## An on/off switch; on_toggled(bool) is called when the player flips it.
func add_toggle(id: StringName, text: String, value: bool, on_toggled: Callable) -> CheckButton:
	var t := CheckButton.new()
	t.name = String(id)
	t.text = text
	t.theme_type_variation = &"MenuToggle"
	t.custom_minimum_size = Vector2(0.0, ITEM_MIN_H)
	t.set_pressed_no_signal(value)
	t.toggled.connect(func(_on: bool) -> void: _click())
	if on_toggled.is_valid():
		t.toggled.connect(on_toggled)
	add_child(t)
	_add_item(id, t)
	return t


## A labelled slider (left / right moves it); on_changed(float) is called on every change.
func add_slider(
	id: StringName,
	text: String,
	min_value: float,
	max_value: float,
	step: float,
	value: float,
	on_changed: Callable
) -> HSlider:
	var row := VBoxContainer.new()
	row.name = String(id) + "Row"
	row.add_theme_constant_override(&"separation", 2)
	var l := Label.new()
	l.name = "Label"
	l.text = text
	l.theme_type_variation = &"MenuText"
	row.add_child(l)
	var s := HSlider.new()
	s.name = String(id)
	s.min_value = min_value
	s.max_value = max_value
	s.step = step
	s.value = value
	s.custom_minimum_size = Vector2(0.0, ITEM_MIN_H * 0.6)
	if on_changed.is_valid():
		s.value_changed.connect(on_changed)
	row.add_child(s)
	add_child(row)
	_add_item(id, s)
	return s


## A line of text that cannot take focus.
func add_text(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = &"MenuText"
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(l)
	return l


func clear() -> void:
	for c: Node in get_children():
		remove_child(c)
		c.queue_free()
	_items.clear()
	_ids.clear()


## The focusable controls, top to bottom.
func items() -> Array[Control]:
	return _items.duplicate()


func ids() -> Array[StringName]:
	return _ids.duplicate()


func item(id: StringName) -> Control:
	var i: int = _ids.find(id)
	return _items[i] if i >= 0 else null


func focus_first() -> void:
	if not _items.is_empty() and is_inside_tree():
		_items[0].grab_focus()


func focus_item(id: StringName) -> void:
	var c: Control = item(id)
	if c != null and is_inside_tree():
		c.grab_focus()


## Sets the focus neighbours of every item (call after adding items, once in the tree or not).
func wire_focus() -> void:
	var n: int = _items.size()
	for i: int in n:
		var c: Control = _items[i]
		var up: Control = _items[(i - 1 + n) % n]
		var down: Control = _items[(i + 1) % n]
		c.focus_neighbor_top = c.get_path_to(up)
		c.focus_neighbor_bottom = c.get_path_to(down)
		c.focus_neighbor_left = NodePath(".")
		c.focus_neighbor_right = NodePath(".")
		c.focus_previous = c.focus_neighbor_top
		c.focus_next = c.focus_neighbor_bottom


func _add_item(id: StringName, c: Control) -> void:
	c.focus_mode = Control.FOCUS_ALL
	c.mouse_entered.connect(_on_mouse_entered.bind(c))
	_items.append(c)
	_ids.append(id)
	wire_focus()


func _on_mouse_entered(c: Control) -> void:
	if c.is_inside_tree() and c.is_visible_in_tree():
		c.grab_focus()


## The UI click (#58) when a button or toggle is confirmed.
func _click() -> void:
	Cues.play(&"ui_click")
