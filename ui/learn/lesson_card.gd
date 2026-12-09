class_name LessonCard
extends Control
## The HUD lesson card and live checklist (ticket 57, spec I16): top left under the mode chip
## (below the FPS counter when it shows), 300 px wide, the HUD's dark panel. Line 1 the lesson
## id and title, line 2 the timer ("3:12 / 15:00", amber with 60 s left), then one row per step:
## an empty box, or a green tick when done; the active step white, later steps 60% grey (with
## any_order every undone row is white). More than 7 rows: the active row and its neighbours.
## A row that gets done flashes once (0.3 s). Larger text (125% / 150%) grows the card down.

const W: float = 300.0
const PAD_X: float = 14.0
const PAD_Y: float = 10.0
const TITLE_PX: float = 16.0
const TIMER_PX: float = 14.0
const ROW_PX: float = 15.0
const BOX_PX: float = 14.0
const ROW_GAP: float = 4.0
const MAX_ROWS: int = 7
const MIN_ROWS: int = 2
const FPS_GAP: float = 6.0
const FLASH_S: float = 0.3
const DONE := Color("#6fcf97")
const LATER := Color(0.6, 0.6, 0.6, 1.0)
const AMBER_LEFT_S: float = 60.0

var runner: LessonRunner
var fps_counter: Control  # ticket 77's counter, or null
var text_scale: float = 1.0

var _box: VBoxContainer
var _title: Label
var _timer: Label
var _rows: VBoxContainer
var _row_nodes: Array[Control] = []
var _was_done: Array[bool] = []
var _rows_cap: int = MAX_ROWS  # fewer when the card would reach the left column


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box = VBoxContainer.new()
	_box.name = "Box"
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_box)
	_title = _label(&"semibold", TITLE_PX, HudStyle.TEXT)
	_title.name = "Title"
	_box.add_child(_title)
	_timer = _label(&"num_semibold", TIMER_PX, HudStyle.MUTED)
	_timer.name = "Timer"
	_box.add_child(_timer)
	_rows = VBoxContainer.new()
	_rows.name = "Rows"
	_rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_child(_rows)
	_apply_scale()
	refresh_steps(false)


func _label(kind: StringName, size_px: float, color: Color) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override(&"font", HudStyle.font(kind))
	l.add_theme_font_size_override(&"font_size", int(size_px))
	l.add_theme_color_override(&"font_color", color)
	l.set_meta(&"px", size_px)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _apply_scale() -> void:
	var hud: Hud = _hud()
	text_scale = hud.text_scale if hud != null else 1.0
	for l: Label in [_title, _timer]:
		l.add_theme_font_size_override(
			&"font_size", int(round(float(l.get_meta(&"px")) * text_scale))
		)
	_box.add_theme_constant_override(&"separation", int(ROW_GAP * text_scale))
	_rows.add_theme_constant_override(&"separation", int(ROW_GAP * text_scale))


func _hud() -> Hud:
	var n: Node = get_parent()
	while n != null and not n is Hud:
		n = n.get_parent()
	return n as Hud


## Rebuilds the checklist rows from the checker; flash = a row that just got done flashes.
func refresh_steps(flash: bool) -> void:
	if _rows == null or runner == null or runner.checker == null:
		return
	var c: SkillChecker = runner.checker
	_title.text = "%s  %s" % [runner.lesson.id, tr(runner.lesson.title_key)]
	for n: Control in _row_nodes:
		_rows.remove_child(n)
		n.queue_free()
	_row_nodes.clear()
	var active: int = c.current_step()
	var first: int = 0
	var last: int = c.steps.size() - 1
	var cap: int = mini(MAX_ROWS, _rows_cap)
	if c.steps.size() > cap:
		var centre: int = active if active >= 0 else 0
		first = clampi(centre - floori(cap * 0.5), 0, c.steps.size() - cap)
		last = first + cap - 1
	# Ticket 64: a long step wraps to two lines; the window holds `cap` lines, not rows, so
	# the card never grows down into the speed box (rows drop from the end furthest from the
	# active step).
	var lines: int = 0
	for i: int in range(first, last + 1):
		lines += _lines(c.step_text(i))
	var centre_i: int = active if active >= 0 else first
	while lines > cap and last > first:
		if last - centre_i >= centre_i - first:
			lines -= _lines(c.step_text(last))
			last -= 1
		else:
			lines -= _lines(c.step_text(first))
			first += 1
	for i: int in range(first, last + 1):
		var done: bool = bool(c.steps[i]["done"])
		var color: Color = HudStyle.TEXT
		if done:
			color = HudStyle.MUTED
		elif not c.any_order and i != active:
			color = LATER
		var row := _make_row(c.step_text(i), done, color)
		row.name = "Row%d" % i
		_rows.add_child(row)
		_row_nodes.append(row)
		var was: bool = i < _was_done.size() and _was_done[i]
		if flash and done and not was and is_inside_tree():
			row.modulate = Color(1.6, 1.6, 1.6, 1.0)
			create_tween().tween_property(row, "modulate", Color.WHITE, FLASH_S)
	_was_done.clear()
	for s: Dictionary in c.steps:
		_was_done.append(bool(s["done"]))
	_fit()


func _make_row(text: String, done: bool, color: Color) -> Control:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", int(8.0 * text_scale))
	var tick := StepTick.new()
	tick.done = done
	tick.custom_minimum_size = Vector2.ONE * BOX_PX * text_scale
	tick.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(tick)
	var l := _label(&"medium", ROW_PX, color)
	l.add_theme_font_size_override(&"font_size", int(round(ROW_PX * text_scale)))
	l.text = text
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.custom_minimum_size.x = W - 2.0 * PAD_X - (BOX_PX + 8.0) * text_scale
	row.add_child(l)
	return row


## Lines a step row takes at the card's width (1, or more when it wraps).
func _lines(text: String) -> int:
	var fs: int = int(round(ROW_PX * text_scale))
	var w: float = W - 2.0 * PAD_X - (BOX_PX + 8.0) * text_scale
	var f: Font = HudStyle.font(&"medium")
	var h: float = f.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, w, fs).y
	return maxi(1, roundi(h / maxf(f.get_height(fs), 1.0)))


## Visible step rows (tests).
func row_count() -> int:
	return _row_nodes.size()


func title_text() -> String:
	return _title.text if _title != null else ""


func timer_text() -> String:
	return _timer.text if _timer != null else ""


func timer_amber() -> bool:
	return _timer != null and _timer.get_theme_color(&"font_color") == HudStyle.AMBER


static func clock_text(s: float) -> String:
	var t: int = maxi(0, floori(s + 1e-6))
	return "%d:%02d" % [floori(t / 60.0), t % 60]


func _process(_delta: float) -> void:
	if runner == null or runner.lesson == null:
		return
	var used: float = runner.time_used()
	var lim: float = runner.lesson.limit_s
	var t: String = clock_text(used)
	if lim > 0.0:
		t += " / " + clock_text(lim)
	_timer.text = t
	var amber: bool = lim > 0.0 and runner.time_left() <= AMBER_LEFT_S
	_timer.add_theme_color_override(&"font_color", HudStyle.AMBER if amber else HudStyle.MUTED)
	var hud: Hud = _hud()
	if hud != null and not is_equal_approx(hud.text_scale, text_scale):
		_apply_scale()
		refresh_steps(false)
	var y: float = 0.0
	if fps_counter != null and fps_counter.is_visible_in_tree() and get_parent() is Control:
		var slot: Control = get_parent() as Control
		y = maxf(0.0, fps_counter.position.y + fps_counter.size.y + FPS_GAP - slot.position.y)
	position = Vector2(0.0, y)
	_fit()
	_keep_above_left_column(hud)


## Ticket 64: long checklists (wrapped rows) must not run down over the speed box: show fewer
## rows (still centred on the active step) until the card ends above the left column.
func _keep_above_left_column(hud: Hud) -> void:
	var slot := get_parent() as Control
	if hud == null or slot == null or not is_finite(hud.left_column_top):
		return
	var bottom: float = slot.position.y + position.y + size.y
	if bottom > hud.left_column_top - HudStyle.GAP and _rows_cap > MIN_ROWS:
		_rows_cap = mini(_rows_cap, _row_nodes.size()) - 1
		refresh_steps(false)


func _fit() -> void:
	_box.position = Vector2(PAD_X, PAD_Y)
	_box.size = Vector2(W - 2.0 * PAD_X, 0.0)
	_box.reset_size()
	_box.size.x = W - 2.0 * PAD_X
	var h: float = _box.get_combined_minimum_size().y + 2.0 * PAD_Y
	if size != Vector2(W, h):
		size = Vector2(W, h)
		queue_redraw()


func _draw() -> void:
	draw_style_box(HudStyle.box_panel(HudStyle.PANEL, HudStyle.RADIUS), Rect2(Vector2.ZERO, size))


## A step's box: an empty square outline, or a green tick when done.
class StepTick:
	extends Control

	var done: bool = false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var s: float = minf(size.x, size.y)
		var r := Rect2(Vector2(0.0, 3.0), Vector2(s, s))
		if done:
			draw_style_box(HudStyle.panel(LessonCard.DONE, 3), r)
			var pts := PackedVector2Array(
				[
					r.position + Vector2(s * 0.22, s * 0.52),
					r.position + Vector2(s * 0.42, s * 0.72),
					r.position + Vector2(s * 0.78, s * 0.28),
				]
			)
			draw_polyline(pts, Color("#0b2233"), maxf(2.0, s * 0.14), true)
		else:
			draw_rect(r, HudStyle.MUTED, false, 1.5)
