class_name CreditsScreen
extends Control
## Credits (ticket 51): data/credits.txt scrolling slowly up in a panel; the D-pad or stick
## scrolls it by hand, B (or the Back button) returns.

signal back_requested

const PATH := "res://data/credits.txt"
const SCROLL_PX_S: float = 24.0  # the slow roll
const MANUAL_PX_S: float = 400.0
const START_DELAY_S: float = 2.0

var _delay: float = START_DELAY_S
var _pos: float = 0.0

@onready var _title: Label = $Center/Panel/Box/Title
@onready var _scroll: ScrollContainer = $Center/Panel/Box/Scroll
@onready var _text: Label = $Center/Panel/Box/Scroll/Text
@onready var _back: Button = $Center/Panel/Box/Back


static func text() -> String:
	if not FileAccess.file_exists(PATH):
		return ""
	return FileAccess.get_file_as_string(PATH)


func _ready() -> void:
	_title.text = tr("CREDITS_TITLE")
	_text.text = CreditsScreen.text()
	_back.text = tr("UI_BACK")
	_back.pressed.connect(_go_back)
	_back.focus_neighbor_top = NodePath(".")
	_back.focus_neighbor_bottom = NodePath(".")
	_focus_back.call_deferred()


func _focus_back() -> void:
	if is_inside_tree() and _back.is_visible_in_tree():
		_back.grab_focus()


func _process(delta: float) -> void:
	var manual: float = Input.get_axis(&"ui_up", &"ui_down")
	var bar: VScrollBar = _scroll.get_v_scroll_bar()
	var top: float = maxf(bar.max_value - _scroll.size.y, 0.0)
	if absf(manual) > 0.1:
		_delay = START_DELAY_S
		_pos += manual * MANUAL_PX_S * delta
	elif _delay > 0.0:
		_delay -= delta
	else:
		_pos += SCROLL_PX_S * delta
		if _pos > top + 120.0:
			_pos = 0.0  # back to the top after a pause at the end
	_pos = clampf(_pos, 0.0, top + 120.0)
	_scroll.scroll_vertical = int(minf(_pos, top))


func _go_back() -> void:
	Cues.play(&"ui_back")
	back_requested.emit()


func _input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		_go_back()
