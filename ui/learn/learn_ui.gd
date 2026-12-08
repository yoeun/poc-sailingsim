class_name LearnUi
extends RefCounted
## Shared pieces of the Learn screens (ticket 57): the centred card on a dim, section headings,
## text with button glyphs ({action} placeholders, as the hints use), and buttons that show the
## pad button they answer to.

const DIM := Color(0.0, 0.0, 0.0, 0.45)
const HEAD := Color("#f2c14e")
const GLYPH_PX: int = 22
const BUTTON_GLYPH_PX: int = 28
const BUTTON_H: float = 44.0
const TICK_PX: int = 20

static var _tick_tex: Texture2D


## A full-rect Control holding a dim and a centred panel `width` px wide; returns [root, box]
## (box: the panel's VBoxContainer). The caller adds root.
static func centred_card(width: float, dim: bool = true) -> Array:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	if dim:
		var bg := ColorRect.new()
		bg.name = "Dim"
		bg.color = DIM
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(bg)
	var centre := CenterContainer.new()
	centre.name = "Center"
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(centre)
	var panel := PanelContainer.new()
	panel.name = "Panel"
	panel.theme_type_variation = &"MenuPanel"
	panel.custom_minimum_size = Vector2(width, 0.0)
	centre.add_child(panel)
	var box := VBoxContainer.new()
	box.name = "Box"
	box.add_theme_constant_override(&"separation", 10)
	panel.add_child(box)
	return [root, box]


static func label(text: String, variation: StringName = &"MenuText") -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = variation
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


static func heading(text: String) -> Label:
	var l := label(text, &"MenuReason")
	l.add_theme_color_override(&"font_color", HEAD)
	l.add_theme_font_override(&"font", HudStyle.font(&"semibold"))
	l.add_theme_font_size_override(&"font_size", 15)
	return l


## A RichTextLabel showing text with every {action} as that action's glyph on the active device.
static func glyph_text(text: String, size_px: int = 16) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.fit_content = true
	r.scroll_active = false
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.add_theme_font_size_override(&"normal_font_size", size_px)
	fill_glyphs(r, text)
	return r


static func fill_glyphs(r: RichTextLabel, text: String) -> void:
	r.clear()
	var device: StringName = InputRouter.last_device()
	var re := RegEx.create_from_string("\\{([a-z_]+)\\}")
	var at: int = 0
	for m: RegExMatch in re.search_all(text):
		r.add_text(text.substr(at, m.get_start() - at))
		_add_glyph(r, StringName(m.get_string(1)), device)
		at = m.get_end()
	r.add_text(text.substr(at))


static func _add_glyph(r: RichTextLabel, action: StringName, device: StringName) -> void:
	var names: Array[StringName] = Glyphs.names_for_action(action, device)
	if names.is_empty():
		r.add_text(String(action))
		return
	var tex: Texture2D = Glyphs.texture(names[0])
	if tex != null:
		r.add_image(tex, GLYPH_PX, GLYPH_PX, Color.WHITE, INLINE_ALIGNMENT_CENTER)
	else:
		r.add_text(HudStyle.glyph_label(names[0], device))


## A menu button (the main menu's style: a gold bar marks focus) "text" with the glyph of a pad
## button (or key) on its left.
static func button(id: StringName, text: String, pad: JoyButton, key: Key) -> Button:
	var b := Button.new()
	b.name = String(id)
	b.text = text
	b.theme_type_variation = &"MainMenuItem"  # the gold focus bar
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(0.0, BUTTON_H)
	b.focus_mode = Control.FOCUS_ALL
	b.icon = button_glyph(pad, key)
	b.expand_icon = false
	b.add_theme_constant_override(&"icon_max_width", BUTTON_GLYPH_PX)
	b.mouse_entered.connect(func() -> void: b.grab_focus())
	return b


## The glyph texture of a pad button on the active pad, or of a key on the keyboard (null when
## there is no SVG for it).
static func button_glyph(pad: JoyButton, key: Key) -> Texture2D:
	var device: StringName = InputRouter.last_device()
	var n: StringName = &""
	if device == Glyphs.DEVICE_KEYBOARD:
		var k := InputEventKey.new()
		k.keycode = key
		n = Glyphs.glyph_name(k, device)
	else:
		var e := InputEventJoypadButton.new()
		e.button_index = pad
		n = Glyphs.glyph_name(e, device)
	return Glyphs.texture(n) if n != &"" else null


## Up / down focus neighbours (wrapping) for a column of buttons.
static func wire(buttons: Array[Button]) -> void:
	var n: int = buttons.size()
	for i: int in n:
		var b: Button = buttons[i]
		b.focus_neighbor_top = b.get_path_to(buttons[(i - 1 + n) % n])
		b.focus_neighbor_bottom = b.get_path_to(buttons[(i + 1) % n])
		b.focus_neighbor_left = b.get_path_to(b)
		b.focus_neighbor_right = b.get_path_to(b)


## Is event this pad button (or keyboard key) pressed?
static func pressed(event: InputEvent, pad: JoyButton, key: Key) -> bool:
	if event is InputEventJoypadButton:
		var j := event as InputEventJoypadButton
		return j.pressed and j.button_index == pad
	if event is InputEventKey:
		var k := event as InputEventKey
		return k.pressed and not k.echo and k.keycode == key
	return false


## A checklist row: the lesson card's box or green tick, then the step text.
static func step_row(text: String, done: bool) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 10)
	var tick := LessonCard.StepTick.new()
	tick.done = done
	tick.custom_minimum_size = Vector2(16.0, 16.0)
	tick.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(tick)
	var l := label(text)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	return row


## A green tick in a rounded square (the course screen's passed rows), drawn once in code.
static func tick_texture() -> Texture2D:
	if _tick_tex != null:
		return _tick_tex
	var n: int = TICK_PX
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var green: Color = LessonCard.DONE
	for y: int in n:
		for x: int in n:
			var cx: float = clampf(float(x), 3.0, n - 4.0)
			var cy: float = clampf(float(y), 3.0, n - 4.0)
			if Vector2(x, y).distance_to(Vector2(cx, cy)) <= 3.0:
				img.set_pixel(x, y, green)
	var a := Vector2(n * 0.22, n * 0.52)
	var b := Vector2(n * 0.42, n * 0.72)
	var c := Vector2(n * 0.78, n * 0.28)
	for y: int in n:
		for x: int in n:
			var p := Vector2(x + 0.5, y + 0.5)
			if _seg_dist(p, a, b) <= 1.4 or _seg_dist(p, b, c) <= 1.4:
				img.set_pixel(x, y, Color("#0b2233"))
	_tick_tex = ImageTexture.create_from_image(img)
	return _tick_tex


static func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	return p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))


## "6:41" from seconds.
static func time_text(s: float) -> String:
	return LessonCard.clock_text(s)
