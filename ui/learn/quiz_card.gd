class_name QuizCard
extends Control
## The quiz card (ticket 63): a centred 760 x 560 modal in the menu style. Header "Question 3 of
## 20" over a progress bar, the stem (20 px), the picture (480 x 270, QuizImage) when the
## question has one, four options as a vertical list (D-pad / arrows and A / Enter, keys 1-4, or
## a click). After an answer the chosen option turns green ("Correct") or red ("Not quite"),
## the right one is always green, the explanation shows under the options (16 px) and A goes
## on. The end screen: "16 of 20: passed" or "14 of 20: you need 16", the missed questions with
## their right answers, A to continue. QuizHost owns the state; this is its view.

const W: float = 760.0
const H: float = 560.0
const STEM_PX: int = 20
const OPTION_PX: int = 18
const EXPLAIN_PX: int = 16
const OPTION_H: float = 40.0
const RIGHT := Color("#6fcf97")
const WRONG := Color("#eb5757")
const EXPLAIN := Color("#dfe6ea")
const SHORT := Color("#f2c94c")
const MISSED_MAX_H: float = 360.0
const OPTION_KEYS: Array[Key] = [KEY_1, KEY_2, KEY_3, KEY_4]

var host: Node  # QuizHost
var header: Label
var bar: ProgressBar
var stem_label: Label
var picture_box: CenterContainer
var picture: Control
var options: Array[Button] = []
var result_label: Label
var explain_label: Label
var next_button: Button
var end_title: Label

var _box: VBoxContainer
var _question_nodes: Array[Control] = []
var _end_box: VBoxContainer


func _ready() -> void:
	theme = load("res://ui/menus/menu_theme.tres") as Theme
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var parts: Array = LearnUi.centred_card(W)
	var root: Control = parts[0]
	_box = parts[1]
	add_child(root)
	var panel: Control = _box.get_parent() as Control
	panel.custom_minimum_size = Vector2(W, H)
	_box.add_theme_constant_override(&"separation", 8)
	header = LearnUi.heading("")
	header.name = "Header"
	_box.add_child(header)
	bar = ProgressBar.new()
	bar.name = "Progress"
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0.0, 6.0)
	_box.add_child(bar)
	stem_label = LearnUi.label("")
	stem_label.name = "Stem"
	stem_label.add_theme_font_size_override(&"font_size", STEM_PX)
	stem_label.add_theme_font_override(&"font", HudStyle.font(&"semibold"))
	_box.add_child(stem_label)
	picture_box = CenterContainer.new()
	picture_box.name = "Picture"
	_box.add_child(picture_box)
	var col := VBoxContainer.new()
	col.name = "Options"
	col.add_theme_constant_override(&"separation", 6)
	_box.add_child(col)
	for i: int in 4:
		var b := Button.new()
		b.name = "Option%d" % (i + 1)
		b.theme_type_variation = &"MenuItem"
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(0.0, OPTION_H)
		b.focus_mode = Control.FOCUS_ALL
		b.add_theme_font_size_override(&"font_size", OPTION_PX)
		b.pressed.connect(_on_option.bind(i))
		b.mouse_entered.connect(_on_hover.bind(b))
		col.add_child(b)
		options.append(b)
	LearnUi.wire(options)
	result_label = LearnUi.label("")
	result_label.name = "Result"
	result_label.add_theme_font_override(&"font", HudStyle.font(&"semibold"))
	result_label.add_theme_font_size_override(&"font_size", OPTION_PX)
	_box.add_child(result_label)
	explain_label = LearnUi.label("")
	explain_label.name = "Explain"
	explain_label.add_theme_font_size_override(&"font_size", EXPLAIN_PX)
	explain_label.add_theme_color_override(&"font_color", EXPLAIN)
	_box.add_child(explain_label)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_box.add_child(spacer)
	next_button = LearnUi.button(&"Next", tr("QUIZ_NEXT"), JOY_BUTTON_A, KEY_ENTER)
	next_button.pressed.connect(_on_next)
	_box.add_child(next_button)
	_question_nodes = [header, bar, stem_label, picture_box, col, result_label, explain_label]
	if host != null and host.call(&"is_open"):
		show_question()


## Fills the card for the host's current question.
func show_question() -> void:
	if _box == null:
		return
	_clear_end()
	for n: Control in _question_nodes:
		n.visible = true
	var q: QuizQuestion = host.call(&"current")
	var i: int = int(host.get(&"index"))
	var n_total: int = int(host.call(&"total"))
	header.text = tr("QUIZ_PROGRESS") % [i + 1, n_total]
	bar.max_value = float(n_total)
	bar.value = float(i + 1)
	stem_label.text = q.stem()
	_set_picture(q)
	var order: PackedInt32Array = (host.get(&"orders") as Array)[i]
	for k: int in options.size():
		var b: Button = options[k]
		b.visible = k < order.size()
		if not b.visible:
			continue
		b.text = "%d   %s" % [k + 1, q.option(order[k])]
		b.disabled = false
		_tint(b, Color.TRANSPARENT)
	result_label.visible = false
	explain_label.visible = false
	next_button.visible = false
	next_button.text = tr("QUIZ_NEXT")
	_focus.call_deferred(options[0])


## After an answer: chosen (shown position) green or red, the right one green, the explanation.
func show_feedback(chosen_pos: int, right_pos: int, right: bool) -> void:
	for k: int in options.size():
		var b: Button = options[k]
		b.disabled = true
		if k == right_pos:
			_tint(b, RIGHT)
		elif k == chosen_pos:
			_tint(b, WRONG)
	var cb: Button = options[chosen_pos]
	cb.text += "   ·   " + tr("QUIZ_CORRECT" if right else "QUIZ_NOT_QUITE")
	result_label.text = tr("QUIZ_CORRECT" if right else "QUIZ_NOT_QUITE")
	result_label.add_theme_color_override(&"font_color", RIGHT if right else WRONG)
	result_label.visible = true
	var q: QuizQuestion = host.call(&"current")
	explain_label.text = q.explain()
	explain_label.visible = explain_label.text != ""
	var last: bool = int(host.get(&"index")) + 1 >= int(host.call(&"total"))
	next_button.text = tr("QUIZ_SEE_RESULT" if last else "QUIZ_NEXT")
	next_button.visible = true
	_focus.call_deferred(next_button)


## The end screen: the score line, the missed questions (stem and right answer), Continue.
func show_end() -> void:
	for n: Control in _question_nodes:
		n.visible = false
	_set_picture(null)
	_clear_end()
	var c: int = int(host.get(&"correct"))
	var t: int = int(host.call(&"total"))
	var pm: int = int(host.get(&"pass_mark"))
	_end_box = VBoxContainer.new()
	_end_box.name = "End"
	_end_box.add_theme_constant_override(&"separation", 10)
	_box.add_child(_end_box)
	_box.move_child(_end_box, 0)
	var bank: QuizBank = host.get(&"bank")
	if bank != null and bank.title_key != "":
		_end_box.add_child(LearnUi.heading(tr(bank.title_key)))
	var ok: bool = c >= pm
	end_title = LearnUi.label(
		tr("QUIZ_PASSED") % [c, t] if ok else tr("QUIZ_SHORT") % [c, t, pm], &"MenuTitle"
	)
	end_title.name = "Score"
	end_title.add_theme_color_override(&"font_color", RIGHT if ok else SHORT)
	_end_box.add_child(end_title)
	var missed: Array = host.call(&"missed")
	if missed.is_empty():
		_end_box.add_child(LearnUi.label(tr("QUIZ_ALL_RIGHT")))
	else:
		_end_box.add_child(LearnUi.heading(tr("QUIZ_MISSED")))
		var scroll := ScrollContainer.new()
		scroll.name = "Missed"
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.custom_minimum_size = Vector2(0.0, minf(MISSED_MAX_H, 58.0 * missed.size()))
		_end_box.add_child(scroll)
		var list := VBoxContainer.new()
		list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		list.add_theme_constant_override(&"separation", 8)
		scroll.add_child(list)
		for q: QuizQuestion in missed:
			list.add_child(LearnUi.label(q.stem()))
			var a := LearnUi.label(tr("QUIZ_ANSWER") % q.option(0))
			a.add_theme_color_override(&"font_color", RIGHT)
			a.add_theme_font_size_override(&"font_size", EXPLAIN_PX)
			list.add_child(a)
	next_button.text = tr("QUIZ_CONTINUE")
	next_button.visible = true
	_focus.call_deferred(next_button)


func _clear_end() -> void:
	if _end_box != null:
		_box.remove_child(_end_box)
		_end_box.queue_free()
		_end_box = null
		end_title = null


func _set_picture(q: QuizQuestion) -> void:
	if picture != null:
		picture_box.remove_child(picture)
		picture.queue_free()
		picture = null
	if q == null or q.image_kind == &"":
		picture_box.visible = false
		return
	picture = QuizImage.make(q, host.get(&"ctx") as Dictionary)
	picture_box.visible = picture != null
	if picture != null:
		picture_box.add_child(picture)


func _tint(b: Button, c: Color) -> void:
	for s: StringName in [&"font_color", &"font_disabled_color", &"font_focus_color"]:
		if c.a > 0.0:
			b.add_theme_color_override(s, c)
		else:
			b.remove_theme_color_override(s)
	if c.a > 0.0:
		var box := StyleBoxFlat.new()
		box.bg_color = Color(c, 0.16)
		box.border_color = c
		box.set_border_width_all(2)
		box.set_corner_radius_all(6)
		box.content_margin_left = 16.0
		box.content_margin_right = 16.0
		box.content_margin_top = 8.0
		box.content_margin_bottom = 8.0
		b.add_theme_stylebox_override(&"disabled", box)
	else:
		b.remove_theme_stylebox_override(&"disabled")


func _on_hover(b: Button) -> void:
	if not b.disabled:
		b.grab_focus()


func _focus(c: Control) -> void:
	if c != null and is_instance_valid(c) and c.is_visible_in_tree():
		c.grab_focus()


func _on_option(i: int) -> void:
	if host == null or host.call(&"blocked"):
		return
	host.call(&"choose", i)


func _on_next() -> void:
	if host == null or host.call(&"blocked"):
		return
	host.call(&"next")


func _input(event: InputEvent) -> void:
	if host == null or not is_visible_in_tree() or host.call(&"blocked"):
		return
	if int(host.get(&"state")) != 1:  # QuizHost.State.QUESTION
		return
	if event is InputEventKey:
		var k := event as InputEventKey
		if not k.pressed or k.echo:
			return
		var i: int = OPTION_KEYS.find(k.keycode)
		if i >= 0 and i < options.size() and options[i].visible:
			get_viewport().set_input_as_handled()
			host.call(&"choose", i)
