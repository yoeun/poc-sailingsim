class_name AutosaveSpinner
extends Control
## The small "Saving…" mark bottom-right while an autosave is written (ticket 53): a turning arc
## and the word, no message. Autosave shows it for Autosave.SPINNER_S.

const MARGIN_PX: float = 24.0
const SIZE := Vector2(150.0, 32.0)
const ARC_R: float = 9.0
const TURN_S: float = 0.8
const FONT_PX: int = 16
const COLOR := Color(0.95, 0.96, 0.97, 0.9)

var _angle: float = 0.0
var _label: Label


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	size = SIZE
	position = get_viewport_rect().size - SIZE - Vector2(MARGIN_PX, MARGIN_PX)
	_label = Label.new()
	_label.text = tr("SAVE_SAVING")
	_label.add_theme_font_size_override("font_size", FONT_PX)
	_label.add_theme_color_override("font_color", COLOR)
	_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.6))
	_label.add_theme_constant_override("outline_size", 4)
	_label.position = Vector2(ARC_R * 2.0 + 12.0, 4.0)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_label)


func _process(delta: float) -> void:
	if not visible:
		return
	position = get_viewport_rect().size - SIZE - Vector2(MARGIN_PX, MARGIN_PX)
	_angle = wrapf(_angle + TAU * delta / TURN_S, 0.0, TAU)
	queue_redraw()


func _draw() -> void:
	var c := Vector2(ARC_R + 2.0, SIZE.y * 0.5)
	draw_arc(c, ARC_R, _angle, _angle + TAU * 0.7, 24, COLOR, 2.5, true)
