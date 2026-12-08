class_name ResultsCard
extends Control
## The end of a lesson (ticket 57). Pass: "Passed" (green), every step ticked, "Time 6:41 · Best
## 5:58", Next lesson (A; hidden after the course's last), Retry (X), Lessons (B). Fail: "Not
## yet" (amber), the reason in large type, the steps with their ticks so far, Retry (A),
## Brief (Y), Lessons (B); behind it the replay of the last 10 s from above (ReplayView) with a
## "Replay" label and a 10 s progress bar. Gamepad: A, B, X, Y; keyboard: Enter, R / F, Esc; the
## buttons also take focus.

signal next_requested
signal retry_requested
signal lessons_requested
signal brief_requested

const W: float = 560.0
const PASS_COLOR := Color("#6fcf97")
const FAIL_COLOR := Color("#f2c94c")
const REASON_PX: int = 24
const REPLAY_BAR_W: float = 320.0

var runner: LessonRunner
var replay_view: ReplayView  # null on a pass
var title_label: Label
var reason_label: Label
var time_label: Label
var buttons: Dictionary = {}  # id -> Button

var _order: Array[Button] = []
var _bar: ProgressBar


func _ready() -> void:
	theme = load("res://ui/menus/menu_theme.tres") as Theme
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var passed: bool = runner.passed
	var parts: Array = LearnUi.centred_card(W, passed)
	var root: Control = parts[0]
	var box: VBoxContainer = parts[1]
	add_child(root)
	var l: LessonData = runner.lesson
	box.add_child(LearnUi.heading("%s  %s" % [l.id, tr(l.title_key)]))
	title_label = LearnUi.label(tr("LEARN_PASSED" if passed else "LEARN_NOT_YET"), &"MenuTitle")
	title_label.name = "Result"
	title_label.add_theme_color_override(&"font_color", PASS_COLOR if passed else FAIL_COLOR)
	box.add_child(title_label)
	if not passed:
		reason_label = LearnUi.label(runner.reason_text())
		reason_label.name = "Reason"
		reason_label.add_theme_font_size_override(&"font_size", REASON_PX)
		reason_label.add_theme_font_override(&"font", HudStyle.font(&"semibold"))
		box.add_child(reason_label)
	var c: SkillChecker = runner.checker
	for i: int in c.steps.size():
		var done: bool = bool(c.steps[i]["done"])
		box.add_child(LearnUi.step_row(c.step_text(i), done))
	if passed:
		var best: float = LearnProgress.best_time(l.id)
		time_label = LearnUi.label(
			(
				tr("LEARN_TIME_BEST")
				% [LearnUi.time_text(runner.finish_time_s), LearnUi.time_text(best)]
			)
		)
		time_label.name = "Time"
		box.add_child(time_label)
	var col := VBoxContainer.new()
	col.name = "Buttons"
	box.add_child(col)
	if passed:
		if runner.next_lesson_id() != &"":
			_add(col, &"next", "LEARN_NEXT", JOY_BUTTON_A, KEY_ENTER, next_requested)
		_add(col, &"retry", "LEARN_RETRY", JOY_BUTTON_X, KEY_R, retry_requested)
	else:
		_add(col, &"retry", "LEARN_RETRY", JOY_BUTTON_A, KEY_ENTER, retry_requested)
		_add(col, &"brief", "LEARN_BRIEF", JOY_BUTTON_Y, KEY_F, brief_requested)
	_add(col, &"lessons", "LEARN_LESSONS", JOY_BUTTON_B, KEY_ESCAPE, lessons_requested)
	LearnUi.wire(_order)
	if replay_view != null:
		_add_replay_bar()
	focus_default.call_deferred()


func _add(col: Control, id: StringName, key: String, pad: JoyButton, k: Key, sig: Signal) -> void:
	var b: Button = LearnUi.button(id, tr(key), pad, k)
	b.set_meta(&"pad", pad)
	b.set_meta(&"key", k)
	b.pressed.connect(func() -> void: sig.emit())
	col.add_child(b)
	buttons[id] = b
	_order.append(b)


func _add_replay_bar() -> void:
	var box := VBoxContainer.new()
	box.name = "ReplayBox"
	box.position = Vector2(24.0, 24.0)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	var lbl := LearnUi.label(tr("LEARN_REPLAY"))
	lbl.add_theme_font_override(&"font", HudStyle.font(&"semibold"))
	box.add_child(lbl)
	_bar = ProgressBar.new()
	_bar.name = "ReplayBar"
	_bar.show_percentage = false
	_bar.custom_minimum_size = Vector2(REPLAY_BAR_W, 8.0)
	_bar.max_value = 1.0
	box.add_child(_bar)


func focus_default() -> void:
	if not _order.is_empty() and is_inside_tree():
		_order[0].grab_focus()


## Visible button ids, top to bottom.
func button_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for b: Button in _order:
		out.append(StringName(b.name))
	return out


func _process(_delta: float) -> void:
	if _bar != null and replay_view != null:
		_bar.value = replay_view.progress()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not _top():
		return
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		lessons_requested.emit()
		return
	for b: Button in _order:
		var pad: JoyButton = b.get_meta(&"pad")
		if pad in [JOY_BUTTON_X, JOY_BUTTON_Y] and LearnUi.pressed(event, pad, b.get_meta(&"key")):
			get_viewport().set_input_as_handled()
			b.pressed.emit()
			return


## Nothing (a brief) is open over the card.
func _top() -> bool:
	var p: Node = get_parent()
	return p == null or p.get_child(p.get_child_count() - 1) == self
