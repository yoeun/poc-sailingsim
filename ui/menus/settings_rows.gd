class_name SettingsRows
extends RefCounted
## Row widgets of the settings screen (ticket 52): label left, control right, and a one-line
## description under the row while it has focus. D-pad / arrow keys left and right change an
## option, slider or toggle (sliders step 5%), A / Enter changes it too (or starts a rebind, or
## presses a button row). Mouse: hover focuses, a click changes. A gold bar marks focus (the
## menu theme's MenuRowFocus, as OptionRow).

const ROW_MIN_H: float = 40.0
const SLIDER_W: float = 220.0
const VALUE_MIN_W: float = 240.0
const GLYPH_PX: int = 30
const CLASH_COLOR := Color(1.0, 0.69, 0.25)


## Base row: name, a value area on the right, the description under it while focused.
class Row:
	extends PanelContainer

	signal value_changed(value: Variant)
	signal activated

	var id: StringName
	var description: String = ""
	var name_label: Label
	var value_box: HBoxContainer
	var desc_label: Label

	func _init(row_id: StringName, text: String, desc: String) -> void:
		id = row_id
		name = String(row_id).to_pascal_case()
		description = desc
		focus_mode = Control.FOCUS_ALL
		theme_type_variation = &"MenuRow"
		mouse_filter = Control.MOUSE_FILTER_STOP
		custom_minimum_size = Vector2(0.0, ROW_MIN_H)
		var box := VBoxContainer.new()
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_theme_constant_override(&"separation", 0)
		add_child(box)
		var line := HBoxContainer.new()
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_theme_constant_override(&"separation", 12)
		box.add_child(line)
		name_label = Label.new()
		name_label.name = "Name"
		name_label.text = text
		name_label.theme_type_variation = &"SettingsRowName"
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		name_label.clip_text = true
		name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		line.add_child(name_label)
		value_box = HBoxContainer.new()
		value_box.name = "Value"
		value_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		value_box.alignment = BoxContainer.ALIGNMENT_END
		value_box.custom_minimum_size = Vector2(VALUE_MIN_W, 0.0)
		value_box.add_theme_constant_override(&"separation", 8)
		line.add_child(value_box)
		desc_label = Label.new()
		desc_label.name = "Description"
		desc_label.text = desc
		desc_label.theme_type_variation = &"MenuReason"
		desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc_label.visible = false
		box.add_child(desc_label)
		focus_entered.connect(_on_focus.bind(true))
		focus_exited.connect(_on_focus.bind(false))
		mouse_entered.connect(
			func() -> void:
				if is_visible_in_tree() and focus_mode != Control.FOCUS_NONE:
					grab_focus()
		)

	## Left / right (dir -1 / +1).
	func step(_dir: int) -> void:
		pass

	## A / Enter / click.
	func activate() -> void:
		step(1)

	## The value shown, as text (tests).
	func value_text() -> String:
		return ""

	func _on_focus(on: bool) -> void:
		theme_type_variation = &"MenuRowFocus" if on else &"MenuRow"
		desc_label.visible = on and description != ""

	func _gui_input(event: InputEvent) -> void:
		if event.is_action_pressed(&"ui_left", true):
			step(-1)
			accept_event()
		elif event.is_action_pressed(&"ui_right", true):
			step(1)
			accept_event()
		elif event.is_action_pressed(&"ui_accept"):
			activate()
			accept_event()
		elif event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
				_click(mb.position)
				accept_event()

	func _click(_at: Vector2) -> void:
		activate()

	static func value_label(text: String) -> Label:
		var l := Label.new()
		l.text = text
		l.theme_type_variation = &"SettingsRowValue"
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		return l


## A choice between texts: "‹ High ›". Values are any Variants; value_changed sends the value.
class Option:
	extends Row

	var options: Array[String] = []
	var values: Array = []
	var index: int = 0
	## Values left out when stepping (the graphics preset's Custom).
	var skip: Array = []
	var _label: Label

	func _init(row_id: StringName, text: String, desc: String) -> void:
		super(row_id, text, desc)
		_label = Row.value_label("")
		value_box.add_child(_label)

	func setup(texts: Array[String], vals: Array, current: Variant) -> Option:
		options = texts.duplicate()
		values = vals.duplicate()
		index = maxi(find_value(current), 0)
		_show()
		return self

	func find_value(v: Variant) -> int:
		for i: int in values.size():
			var w: Variant = values[i]
			if typeof(w) == TYPE_FLOAT or typeof(v) == TYPE_FLOAT:
				if typeof(v) in [TYPE_INT, TYPE_FLOAT] and typeof(w) in [TYPE_INT, TYPE_FLOAT]:
					if is_equal_approx(float(w), float(v)):
						return i
			elif w == v or str(w) == str(v):
				return i
		return -1

	func value() -> Variant:
		return values[index] if index < values.size() else null

	## Picks a value as if the player stepped to it (mouse, tests).
	func select_value(v: Variant) -> void:
		var i: int = find_value(v)
		if i < 0 or i == index:
			return
		index = i
		_show()
		value_changed.emit(value())

	func step(dir: int) -> void:
		if values.size() < 2:
			return
		var i: int = index
		for _n: int in values.size():
			i = posmod(i + dir, values.size())
			if not values[i] in skip:
				break
		if i == index:
			return
		index = i
		_show()
		Cues.play(&"ui_click")
		value_changed.emit(value())

	func value_text() -> String:
		return options[index] if index < options.size() else ""

	## A click on the left half of the value ("‹") steps back, anywhere else forward.
	func _click(at: Vector2) -> void:
		var v0: float = value_box.position.x
		var mid: float = v0 + value_box.size.x * 0.5
		step(-1 if at.x >= v0 and at.x < mid else 1)

	func _show() -> void:
		_label.text = "‹  %s  ›" % value_text()


## On / Off.
class Toggle:
	extends Row

	var on: bool = false
	var _label: Label

	func _init(row_id: StringName, text: String, desc: String) -> void:
		super(row_id, text, desc)
		_label = Row.value_label("")
		value_box.add_child(_label)

	func setup(value: bool) -> Toggle:
		on = value
		_show()
		return self

	func step(_dir: int) -> void:
		on = not on
		_show()
		Cues.play(&"ui_click")
		value_changed.emit(on)

	func value_text() -> String:
		return tr("SET_ON") if on else tr("SET_OFF")

	func _show() -> void:
		_label.text = "‹  %s  ›" % value_text()


## A slider: left / right move it 5% of its range (or `step_size`); the number beside it.
class SliderRow:
	extends Row

	var min_value: float = 0.0
	var max_value: float = 100.0
	var step_size: float = 5.0
	var value: float = 0.0
	## value -> text ("80", "1.25x"); empty = the integer.
	var format: Callable = Callable()
	var slider: HSlider
	var _label: Label

	func _init(row_id: StringName, text: String, desc: String) -> void:
		super(row_id, text, desc)
		slider = HSlider.new()
		slider.name = "Slider"
		slider.focus_mode = Control.FOCUS_NONE
		slider.custom_minimum_size = Vector2(SLIDER_W, 24.0)
		slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		slider.mouse_filter = Control.MOUSE_FILTER_STOP
		value_box.add_child(slider)
		_label = Row.value_label("")
		_label.custom_minimum_size = Vector2(64.0, 0.0)
		value_box.add_child(_label)
		slider.value_changed.connect(_on_slider)

	func setup(
		lo: float, hi: float, step_by: float, v: float, fmt: Callable = Callable()
	) -> SliderRow:
		min_value = lo
		max_value = hi
		step_size = step_by
		format = fmt
		slider.min_value = lo
		slider.max_value = hi
		slider.step = step_by
		value = clampf(v, lo, hi)
		slider.set_value_no_signal(value)
		_show()
		return self

	func step(dir: int) -> void:
		set_slider_value(value + float(dir) * step_size)

	func activate() -> void:
		pass

	func set_slider_value(v: float) -> void:
		var nv: float = clampf(snappedf(v, step_size), min_value, max_value)
		if is_equal_approx(nv, value):
			return
		value = nv
		slider.set_value_no_signal(value)
		_show()
		value_changed.emit(value)

	func value_text() -> String:
		return str(format.call(value)) if format.is_valid() else str(roundi(value))

	func _on_slider(v: float) -> void:
		if not has_focus() and is_visible_in_tree():
			grab_focus()
		set_slider_value(v)

	func _show() -> void:
		_label.text = value_text()


## A row that does something on A (Show hints again, Reset to default).
class Action:
	extends Row

	func _init(row_id: StringName, text: String, desc: String, shown_text: String = "") -> void:
		super(row_id, text, desc)
		if shown_text != "":
			value_box.add_child(Row.value_label(shown_text))

	func step(_dir: int) -> void:
		pass

	func activate() -> void:
		Cues.play(&"ui_click")
		activated.emit()


## One action's binding in one list: the name, its tap / hold note, the bound input's glyph and
## the amber clash mark. A starts a rebind (the screen listens to `activated`).
class Binding:
	extends Row

	var action: StringName
	var list: StringName
	var clashing: bool = false
	var glyph: StringName = &""
	var _note: Label
	var _glyph_host: HBoxContainer
	var _clash: Control

	func _init(row_id: StringName, text: String, desc: String) -> void:
		super(row_id, text, desc)
		_note = Label.new()
		_note.name = "Note"
		_note.theme_type_variation = &"MenuReason"
		_note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		value_box.add_child(_note)
		_clash = ClashMark.new()
		_clash.name = "Clash"
		_clash.visible = false
		value_box.add_child(_clash)
		_glyph_host = HBoxContainer.new()
		_glyph_host.name = "Glyph"
		_glyph_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_glyph_host.custom_minimum_size = Vector2(72.0, GLYPH_PX)
		_glyph_host.alignment = BoxContainer.ALIGNMENT_CENTER
		value_box.add_child(_glyph_host)

	func setup(
		act: StringName, lst: StringName, note: String, glyph_name: StringName, clash: bool
	) -> Binding:
		action = act
		list = lst
		_note.text = note
		glyph = glyph_name
		clashing = clash
		_clash.visible = clash
		for c: Node in _glyph_host.get_children():
			_glyph_host.remove_child(c)
			c.queue_free()
		_glyph_host.add_child(SettingsRows.chip(glyph_name))
		return self

	func step(_dir: int) -> void:
		pass

	func activate() -> void:
		Cues.play(&"ui_click")
		activated.emit()

	func value_text() -> String:
		return String(glyph)


## The amber warning triangle with "Clash" (drawn, so no font needs the ⚠ glyph).
class ClashMark:
	extends HBoxContainer

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_theme_constant_override(&"separation", 4)
		var tri := Control.new()
		tri.custom_minimum_size = Vector2(18.0, 18.0)
		tri.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		tri.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tri.draw.connect(
			func() -> void:
				var s: Vector2 = tri.size
				var pts := PackedVector2Array(
					[Vector2(s.x * 0.5, 0.0), Vector2(s.x, s.y), Vector2(0.0, s.y)]
				)
				tri.draw_colored_polygon(pts, CLASH_COLOR)
				tri.draw_rect(Rect2(s.x * 0.5 - 1.0, s.y * 0.3, 2.0, s.y * 0.38), Color.BLACK)
				tri.draw_rect(Rect2(s.x * 0.5 - 1.0, s.y * 0.76, 2.0, 2.0), Color.BLACK)
		)
		add_child(tri)
		var l := Label.new()
		l.text = "SET_CLASH"
		l.theme_type_variation = &"SettingsClash"
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		add_child(l)


## A glyph picture, or its text in a small box when there is no picture.
static func chip(g: StringName) -> Control:
	var tex: Texture2D = Glyphs.texture(g) if g != &"" else null
	if tex != null:
		var r := TextureRect.new()
		r.texture = tex
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		r.custom_minimum_size = Vector2(GLYPH_PX, GLYPH_PX)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return r
	var l := Label.new()
	l.text = Glyphs.fallback_text(g) if g != &"" else "—"
	l.theme_type_variation = &"SettingsRowValue"
	l.custom_minimum_size = Vector2(GLYPH_PX, GLYPH_PX)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l
