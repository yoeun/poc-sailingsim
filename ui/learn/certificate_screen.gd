class_name CertificateScreen
extends Control
## A course certificate (ticket 57): a cream card with a navy border, the course ("Keelboat",
## "Coastal Cruising") as its title, "Course complete", the date it was earned (the real date,
## display only), the lessons with their best times, and A to continue. Shown when a pass
## completes a course and from the course screen's header.

signal continue_requested

const W: float = 560.0
const CREAM := Color("#f6eedb")
const NAVY := Color("#1d2f4f")
const BORDER_PX: int = 6

var course: StringName
var continue_button: Button


func _ready() -> void:
	theme = load("res://ui/menus/menu_theme.tres") as Theme
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var parts: Array = LearnUi.centred_card(W)
	var root: Control = parts[0]
	var box: VBoxContainer = parts[1]
	add_child(root)
	var panel := box.get_parent() as PanelContainer
	var sb := StyleBoxFlat.new()
	sb.bg_color = CREAM
	sb.border_color = NAVY
	sb.set_border_width_all(BORDER_PX)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(32.0)
	panel.add_theme_stylebox_override(&"panel", sb)
	var c: CourseData = LearnProgress.course_data(course)
	var title := _text(tr(c.title_key) if c != null else String(course), 34, &"bold")
	title.name = "Title"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var sub := _text(tr("LEARN_COURSE_COMPLETE"), 20, &"semibold")
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sub)
	var date := _text(display_date(LearnProgress.certificate_date(course)), 16, &"medium")
	date.name = "Date"
	date.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(date)
	if c != null:
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override(&"h_separation", 24)
		box.add_child(grid)
		for id: StringName in c.lesson_ids:
			var l: LessonData = LearnProgress.lesson(id)
			var name: String = "%s  %s" % [id, tr(l.title_key) if l != null else ""]
			var n := _text(name, 15, &"medium")
			n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(n)
			var bt: float = LearnProgress.best_time(id)
			grid.add_child(_text(LearnUi.time_text(bt) if is_finite(bt) else "", 15, &"num_medium"))
	continue_button = LearnUi.button(&"continue", tr("LEARN_CONTINUE"), JOY_BUTTON_A, KEY_ENTER)
	continue_button.add_theme_color_override(&"font_color", NAVY)
	continue_button.add_theme_color_override(&"font_focus_color", NAVY)
	continue_button.add_theme_color_override(&"font_hover_color", NAVY)
	continue_button.pressed.connect(func() -> void: continue_requested.emit())
	box.add_child(continue_button)
	_focus_first.call_deferred()


func _text(t: String, px: int, kind: StringName) -> Label:
	var l := Label.new()
	l.text = t
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override(&"font_color", NAVY)
	l.add_theme_font_override(&"font", HudStyle.font(kind))
	l.add_theme_font_size_override(&"font_size", px)
	return l


## "5 Dec 2026" from "2026-12-05" ("" stays "").
static func display_date(iso: String) -> String:
	var p: PackedStringArray = iso.split("-")
	if p.size() != 3:
		return iso
	var months: PackedStringArray = TranslationServer.translate("LEARN_MONTHS").split(",")
	var m: int = clampi(int(p[1]), 1, 12)
	var mon: String = months[m - 1] if months.size() == 12 else p[1]
	return "%d %s %s" % [int(p[2]), mon, p[0]]


func _input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		continue_requested.emit()


func _focus_first() -> void:
	if is_inside_tree():
		continue_button.grab_focus()
