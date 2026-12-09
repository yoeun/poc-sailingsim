class_name CourseScreen
extends Control
## The Learn course screen (ticket 57), opened from the main menu's Learn: tabs "Keelboat" and
## "Coastal Cruising" (LB / RB; the hidden test course is a third tab with the debug menu on).
## A header per course ("6 of 9 lessons passed"; once complete "Certificate earned 5 Dec 2026",
## A on it shows the certificate), then one row per lesson in the recommended order: id, title,
## a tick when passed and the best time; "Coming later" greyed while its file does not exist yet.
## Every lesson is open from the start. A on a row opens its brief (LearnProgress.open_lesson).
## B goes back. Footer: the ASA standards line.

signal back_requested

const PANEL_W: float = 620.0
const LIST_MAX_H: float = 470.0

var course: StringName = &"keelboat"
var list: MenuList
var tabs: Array[StringName] = []
## Opens a lesson (tests record the call instead).
var open_lesson: Callable = Callable()
var certificate: CertificateScreen

var _tab_bar: HBoxContainer
var _header: Label
var _scroll: ScrollContainer
var _hint: RichTextLabel


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	tabs = visible_courses()
	if not tabs.has(course):
		course = tabs[0]
	var panel := PanelContainer.new()
	panel.name = "Panel"
	panel.theme_type_variation = &"MenuPanel"
	panel.position = Vector2(72.0, 120.0)
	panel.custom_minimum_size = Vector2(PANEL_W, 0.0)
	add_child(panel)
	var box := VBoxContainer.new()
	box.name = "Box"
	box.add_theme_constant_override(&"separation", 10)
	panel.add_child(box)
	var title := LearnUi.label(tr("LEARN_TITLE"), &"MenuTitle")
	box.add_child(title)
	_tab_bar = HBoxContainer.new()
	_tab_bar.name = "Tabs"
	_tab_bar.add_theme_constant_override(&"separation", 8)
	box.add_child(_tab_bar)
	_header = LearnUi.heading("")
	_header.name = "Header"
	box.add_child(_header)
	_scroll = ScrollContainer.new()
	_scroll.name = "Scroll"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	box.add_child(_scroll)
	var foot := LearnUi.label(tr("LEARN_FOOTER"), &"MenuReason")
	foot.name = "Footer"
	foot.custom_minimum_size.x = PANEL_W - 48.0
	box.add_child(foot)
	_hint = RichTextLabel.new()
	_hint.name = "Hint"
	_hint.fit_content = true
	_hint.scroll_active = false
	_hint.autowrap_mode = TextServer.AUTOWRAP_OFF
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_hint)
	MainMenu.fill_hint(_hint, "HINT_SELECT_BACK")
	build()


## Course ids shown as tabs (the test course only with the debug menu).
static func visible_courses() -> Array[StringName]:
	var out: Array[StringName] = []
	for id: StringName in CourseData.IDS:
		var c: CourseData = LearnProgress.course_data(id)
		if c != null and (not c.hidden or Game.debug_build):
			out.append(id)
	return out


## Rebuilds the tabs, header and lesson rows for `course`.
func build() -> void:
	for c: Node in _tab_bar.get_children():
		_tab_bar.remove_child(c)
		c.queue_free()
	var lt := TextureRect.new()
	lt.texture = LearnUi.button_glyph(JOY_BUTTON_LEFT_SHOULDER, KEY_Q)
	lt.custom_minimum_size = Vector2(24, 24)
	lt.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	lt.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_tab_bar.add_child(lt)
	for id: StringName in tabs:
		var c: CourseData = LearnProgress.course_data(id)
		var b := Button.new()
		b.name = "Tab_" + String(id)
		b.text = tr(c.title_key)
		b.toggle_mode = true
		b.button_pressed = id == course
		b.focus_mode = Control.FOCUS_NONE
		b.theme_type_variation = &"SettingsTab"
		b.pressed.connect(select_course.bind(id))
		_tab_bar.add_child(b)
	var rt := TextureRect.new()
	rt.texture = LearnUi.button_glyph(JOY_BUTTON_RIGHT_SHOULDER, KEY_E)
	rt.custom_minimum_size = Vector2(24, 24)
	rt.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rt.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_tab_bar.add_child(rt)
	var cd: CourseData = LearnProgress.course_data(course)
	_header.text = header_text(course)
	if list != null:
		_scroll.remove_child(list)
		list.queue_free()
	list = MenuList.new()
	list.name = "List"
	list.item_min_h = 40.0
	list.item_variation = &"MainMenuItem"
	list.reason_variation = &"MainMenuReason"
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if LearnProgress.certificate_date(course) != "":
		var cert_text: String = (
			tr("LEARN_CERT_EARNED")
			% CertificateScreen.display_date(LearnProgress.certificate_date(course))
		)
		list.add_button(&"certificate", cert_text, show_certificate)
	for id: StringName in cd.lesson_ids:
		var l: LessonData = LearnProgress.lesson(id)
		if l == null or not l.playable():
			list.add_button(id, String(id), Callable(), false, tr("LEARN_COMING_LATER"))
			continue
		var b: Button = list.add_button(id, row_text(l), _open.bind(id))
		if LearnProgress.is_passed(id):
			b.icon = LearnUi.tick_texture()
			b.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		for kid: StringName in cd.children_of(id):  # ticket 64: C13's scenarios, indented
			var k: LessonData = LearnProgress.lesson(kid)
			if k == null:
				continue
			var kb: Button = list.add_button(kid, child_row_text(k), _open.bind(kid))
			if LearnProgress.is_passed(kid):
				kb.icon = LearnUi.tick_texture()
				kb.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_scroll.add_child(list)
	list.wire_focus()
	_scroll.custom_minimum_size = Vector2(
		PANEL_W - 48.0, minf(LIST_MAX_H, 44.0 * list.ids().size())
	)
	list.focus_first()


## "K3  Getting out of irons · Best 4:12".
static func row_text(l: LessonData) -> String:
	var t: String = "%s   %s" % [l.id, TranslationServer.translate(l.title_key)]
	var best: float = LearnProgress.best_time(l.id)
	if is_finite(best):
		t += "  ·  " + TranslationServer.translate("LEARN_BEST") % LearnUi.time_text(best)
	return t


## A child lesson's row under its parent: indented title and best time, no id.
static func child_row_text(l: LessonData) -> String:
	var t: String = "        " + TranslationServer.translate(l.title_key)
	var best: float = LearnProgress.best_time(l.id)
	if is_finite(best):
		t += "  ·  " + TranslationServer.translate("LEARN_BEST") % LearnUi.time_text(best)
	return t


## "6 of 9 lessons passed".
static func header_text(course_id: StringName) -> String:
	var c: CourseData = LearnProgress.course_data(course_id)
	var n: int = c.lesson_ids.size() if c != null else 0
	return (
		TranslationServer.translate("LEARN_PASSED_OF") % [LearnProgress.passed_count(course_id), n]
	)


func select_course(id: StringName) -> void:
	course = id
	build()


func next_tab(dir: int) -> void:
	var i: int = tabs.find(course)
	select_course(tabs[posmod(i + dir, tabs.size())])


func show_certificate() -> void:
	certificate = (
		load("res://ui/learn/certificate_screen.tscn").instantiate() as CertificateScreen
	)
	certificate.course = course
	certificate.continue_requested.connect(close_certificate)
	add_child(certificate)


func close_certificate() -> void:
	if certificate == null:
		return
	remove_child(certificate)
	certificate.queue_free()
	certificate = null
	list.focus_item(&"certificate")


func _open(id: StringName) -> void:
	if open_lesson.is_valid():
		open_lesson.call(id)
	else:
		LearnProgress.open_lesson(id)


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or certificate != null:
		return
	if event.is_action_pressed(&"ui_tab_prev"):
		get_viewport().set_input_as_handled()
		next_tab(-1)
	elif event.is_action_pressed(&"ui_tab_next"):
		get_viewport().set_input_as_handled()
		next_tab(1)
	elif event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		back_requested.emit()
