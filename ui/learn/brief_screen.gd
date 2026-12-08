class_name BriefScreen
extends Control
## A lesson's brief (ticket 57): a centred card 640 px wide (menu theme): course and id
## ("Keelboat · K3"), the title, the brief paragraphs, "What you need to do" (the checker's
## steps, the same list as the HUD checklist), the time limit, "Buttons you'll use" (with the
## active device's glyphs), and Start (A) / Back (B). From the pause menu (or the results card)
## only a Close button; the clocks are stopped while it is open.

signal start_requested
signal back_requested
signal close_requested

const W: float = 640.0
const MAX_TEXT_H: float = 520.0

var runner: LessonRunner
var from_pause: bool = false
var start_button: Button
var back_button: Button
var close_button: Button

var _buttons: Array[Button] = []


func _ready() -> void:
	theme = load("res://ui/menus/menu_theme.tres") as Theme
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var parts: Array = LearnUi.centred_card(W)
	var root: Control = parts[0]
	var box: VBoxContainer = parts[1]
	add_child(root)
	var l: LessonData = runner.lesson
	var course: CourseData = LearnProgress.course_data(l.course)
	var course_name: String = tr(course.title_key) if course != null else String(l.course)
	box.add_child(LearnUi.heading("%s · %s" % [course_name, l.id]))
	var title := LearnUi.label(tr(l.title_key), &"MenuTitle")
	title.name = "Title"
	box.add_child(title)
	var scroll := ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(W - 48.0, 0.0)
	box.add_child(scroll)
	var body := VBoxContainer.new()
	body.name = "Body"
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override(&"separation", 8)
	scroll.add_child(body)
	for k: String in l.brief_keys:
		body.add_child(LearnUi.label(tr(k)))
	body.add_child(LearnUi.heading(tr("LEARN_BRIEF_TODO")))
	for i: int in runner.checker.steps.size():
		body.add_child(LearnUi.label("%d.  %s" % [i + 1, runner.checker.step_text(i)]))
	var limit: String = (
		tr("LEARN_TIME_LIMIT") % LearnUi.time_text(l.limit_s)
		if l.limit_s > 0.0
		else tr("LEARN_NO_TIME_LIMIT")
	)
	var lim := LearnUi.label(limit)
	lim.name = "Limit"
	body.add_child(lim)
	if not l.controls_keys.is_empty():
		body.add_child(LearnUi.heading(tr("LEARN_BRIEF_BUTTONS")))
		for k: String in l.controls_keys:
			body.add_child(LearnUi.glyph_text(tr(k)))
	var row := VBoxContainer.new()
	row.name = "Buttons"
	box.add_child(row)
	if from_pause:
		close_button = LearnUi.button(&"close", tr("LEARN_CLOSE"), JOY_BUTTON_B, KEY_ESCAPE)
		close_button.pressed.connect(func() -> void: close_requested.emit())
		_buttons = [close_button]
	else:
		start_button = LearnUi.button(&"start", tr("LEARN_START"), JOY_BUTTON_A, KEY_ENTER)
		start_button.pressed.connect(func() -> void: start_requested.emit())
		back_button = LearnUi.button(&"back", tr("LEARN_BACK"), JOY_BUTTON_B, KEY_ESCAPE)
		back_button.pressed.connect(func() -> void: back_requested.emit())
		_buttons = [start_button, back_button]
	for b: Button in _buttons:
		row.add_child(b)
	LearnUi.wire(_buttons)
	_fit_scroll.call_deferred(scroll, body)
	_focus_first.call_deferred()


func _fit_scroll(scroll: ScrollContainer, body: Control) -> void:
	if is_instance_valid(scroll):
		scroll.custom_minimum_size.y = minf(body.get_combined_minimum_size().y, MAX_TEXT_H)


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"pause"):
		get_viewport().set_input_as_handled()
		if from_pause:
			close_requested.emit()
		else:
			back_requested.emit()


func _focus_first() -> void:
	if is_inside_tree():
		_buttons[0].grab_focus()
