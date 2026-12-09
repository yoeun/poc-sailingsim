class_name LogbookScreen
extends Control
## The Cruise skills logbook screen (ticket 42), over the pause menu (Logbook, order 35): the
## header "Logbook" with "12 of 15 skills"; one row per skill (Logbook.rows()): a tick box (gold
## tick when earned), the title, its one-line description, and on the right the game day and time
## it was earned and "Practise in Learn (C7)". Rows whose feature is not built yet are greyed
## with "Coming later". A on a row whose lesson exists asks "Leave this game? Unsaved progress
## will be lost" (A yes, B no) and then opens that lesson in Learn (LearnProgress.open_lesson);
## the pause menu closes first (leaving). B goes back to the menu (back_requested).

signal back_requested
signal leaving  # the player confirmed: the game is about to be left for Learn

const ROW_H: float = 62.0
const BOX_PX: float = 26.0
const RIGHT_W: float = 220.0
const GOLD := Color(0.949, 0.757, 0.306)
const DIM_ALPHA: float = 0.5

## Logbook.rows(): { id, title, description, ticked, lesson_id, available, earned }.
var rows: Array[Dictionary] = []
## Opens a lesson by id (tests record the call instead).
var open_lesson: Callable = LearnProgress.open_lesson
## Whether a lesson can be opened yet (id -> bool); default: its file exists and is playable.
var lesson_ready: Callable = LogbookScreen.default_lesson_ready

var _buttons: Dictionary = {}  # skill id -> Button
var _pending: Dictionary = {}  # the row waiting for the confirm

@onready var _title: Label = $Center/Panel/Box/Header/Title
@onready var _count: Label = $Center/Panel/Box/Header/Count
@onready var _scroll: ScrollContainer = $Center/Panel/Box/Scroll
@onready var _list: VBoxContainer = $Center/Panel/Box/Scroll/List
@onready var _confirm: VBoxContainer = $Center/Panel/Box/Confirm
@onready var _heading: Label = $Center/Panel/Box/Confirm/Heading
@onready var _text: Label = $Center/Panel/Box/Confirm/Text
@onready var _yes: Button = $Center/Panel/Box/Confirm/Yes
@onready var _no: Button = $Center/Panel/Box/Confirm/No
@onready var _hint: RichTextLabel = $Center/Panel/Box/Hint


## A tick box drawn in code (no font glyph needed): an outlined square, a gold tick when earned.
class TickBox:
	extends Control
	var ticked: bool = false

	func _draw() -> void:
		var r := Rect2(Vector2(1.0, 1.0), size - Vector2(2.0, 2.0))
		draw_rect(r, Color(1.0, 1.0, 1.0, 0.08), true)
		draw_rect(r, Color(0.85, 0.9, 0.93, 0.8) if not ticked else GOLD, false, 2.0)
		if not ticked:
			return
		var s: float = size.x
		var pts := PackedVector2Array(
			[Vector2(0.22, 0.52) * s, Vector2(0.42, 0.72) * s, Vector2(0.8, 0.28) * s]
		)
		draw_polyline(pts, GOLD, 3.5, true)


func _ready() -> void:
	_title.text = tr("LOGBOOK_TITLE")
	_text.text = tr("LOGBOOK_LEAVE_CONFIRM")
	_yes.text = tr("UI_YES")
	_no.text = tr("UI_NO")
	_yes.pressed.connect(_on_yes)
	_no.pressed.connect(cancel_confirm)
	for b: Button in [_yes, _no]:
		var other: Button = _no if b == _yes else _yes
		b.focus_neighbor_top = b.get_path_to(other)
		b.focus_neighbor_bottom = b.get_path_to(other)
	MainMenu.fill_hint(_hint, "HINT_LOGBOOK")
	refresh()
	focus_default.call_deferred()


static func default_lesson_ready(id: StringName) -> bool:
	var l: LessonData = LearnProgress.lesson(id)
	return l != null and l.playable()


## Rebuilds the rows and the header from `rows`.
func refresh() -> void:
	for c: Node in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	_buttons.clear()
	var order: Array[Button] = []
	for r: Dictionary in rows:
		var b: Button = _make_row(r)
		_buttons[r["id"]] = b
		_list.add_child(b)
		order.append(b)
	for i: int in order.size():
		var b: Button = order[i]
		b.focus_neighbor_top = b.get_path_to(order[maxi(i - 1, 0)])
		b.focus_neighbor_bottom = b.get_path_to(order[mini(i + 1, order.size() - 1)])
		b.focus_neighbor_left = NodePath(".")
		b.focus_neighbor_right = NodePath(".")
	_count.text = count_text()


## "12 of 15 skills".
func count_text() -> String:
	var n: int = 0
	for r: Dictionary in rows:
		if bool(r["ticked"]):
			n += 1
	return tr("LOGBOOK_COUNT") % [n, rows.size()]


func row_button(id: StringName) -> Button:
	return _buttons.get(id) as Button


func is_confirming() -> bool:
	return _confirm.visible


func focus_default() -> void:
	if not is_inside_tree() or rows.is_empty():
		return
	(_buttons[rows[0]["id"]] as Button).grab_focus()


## The row can open its lesson: available and the lesson playable.
func can_practise(id: StringName) -> bool:
	var r: Dictionary = _row(id)
	if r.is_empty() or not bool(r["available"]):
		return false
	return bool(lesson_ready.call(StringName(r["lesson_id"])))


## A on a row (also the tests' way in): asks before leaving the game.
func choose(id: StringName) -> void:
	if is_confirming() or not can_practise(id):
		return
	Cues.play(&"ui_accept")
	_pending = _row(id)
	_heading.text = tr("LOGBOOK_PRACTISE_TITLE") % [_pending["title"], _pending["lesson_id"]]
	_scroll.visible = false
	_confirm.visible = true
	_no.grab_focus()


func cancel_confirm() -> void:
	if not is_confirming():
		return
	var id: StringName = StringName(_pending.get("id", &""))
	_pending = {}
	_confirm.visible = false
	_scroll.visible = true
	if _buttons.has(id):
		(_buttons[id] as Button).grab_focus()


## The confirm's Yes: leave the game for the row's lesson.
func confirm() -> void:
	_on_yes()


func _on_yes() -> void:
	if _pending.is_empty():
		return
	var lesson_id: StringName = StringName(_pending["lesson_id"])
	_pending = {}
	_confirm.visible = false
	_scroll.visible = true
	leaving.emit()
	open_lesson.call(lesson_id)


func _row(id: StringName) -> Dictionary:
	for r: Dictionary in rows:
		if r["id"] == id:
			return r
	return {}


func _make_row(r: Dictionary) -> Button:
	var id: StringName = r["id"]
	var b := Button.new()
	b.name = String(id)
	b.theme_type_variation = &"MenuItem"
	b.custom_minimum_size = Vector2(0.0, ROW_H)
	b.focus_mode = Control.FOCUS_ALL
	b.pressed.connect(choose.bind(id))
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	b.add_child(margin)
	var h := HBoxContainer.new()
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_theme_constant_override("separation", 14)
	margin.add_child(h)
	var box := TickBox.new()
	box.ticked = bool(r["ticked"])
	box.custom_minimum_size = Vector2(BOX_PX, BOX_PX)
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(box)
	var v := _column(Control.SIZE_EXPAND_FILL)
	h.add_child(v)
	v.add_child(_label(str(r["title"]), &"MenuText", 19))
	v.add_child(_label(str(r["description"]), &"MenuReason", 15))
	var right := _column(Control.SIZE_FILL)
	right.custom_minimum_size = Vector2(RIGHT_W, 0.0)
	h.add_child(right)
	for line: Dictionary in right_lines(r):
		var l: Label = _label(str(line["text"]), &"MenuReason", 15)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		if line.has("color"):
			l.add_theme_color_override("font_color", line["color"])
		right.add_child(l)
	if not bool(r["available"]):
		margin.modulate = Color(1.0, 1.0, 1.0, DIM_ALPHA)
	return b


## The right column: the date earned (gold) and the Learn link, or "Coming later".
func right_lines(r: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not bool(r["available"]):
		out.append({"text": tr("LEARN_COMING_LATER")})
		return out
	if str(r["earned"]) != "":
		out.append({"text": str(r["earned"]), "color": GOLD})
	var lesson: String = str(r["lesson_id"])
	if can_practise(r["id"]):
		out.append({"text": tr("LOGBOOK_PRACTISE") % lesson})
	else:
		out.append({"text": tr("LOGBOOK_LESSON_LATER") % lesson, "color": Color(1, 1, 1, 0.45)})
	return out


func _column(flags: int) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.size_flags_horizontal = flags
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 0)
	return v


func _label(text: String, variation: StringName, px: int) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.theme_type_variation = variation
	l.add_theme_font_size_override("font_size", px)
	l.text = text
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return l


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		Cues.play(&"ui_back")
		if is_confirming():
			cancel_confirm()
		else:
			back_requested.emit()
