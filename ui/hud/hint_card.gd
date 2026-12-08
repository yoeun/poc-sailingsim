class_name HintCard
extends Control
## A first-time hint card (ticket 51) in the HUD's lesson card slot, top left under the mode chip:
## 320 px wide, dark translucent, a small gold "Hint" label over 16 px text. Below the FPS
## counter (ticket 77) when that shows, since both live under the mode chip. Hints owns when it
## shows; this only draws and fades.

const W: float = 320.0
const PAD_X: float = 14.0
const PAD_Y: float = 10.0
const LABEL_PX: int = 12
const TEXT_PX: int = 16
const GAP: float = 4.0
const FPS_GAP: float = 6.0
const FADE_S: float = 0.25
const BG := Color(0.0, 0.0, 0.0, 0.55)
const GOLD := Color("#f2c14e")

var fps_counter: Control  # ticket 77's counter, or null
var text: String = ""

var _tween: Tween

@onready var _label: Label = $Box/Label
@onready var _text: Label = $Box/Text
@onready var _box: VBoxContainer = $Box


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	modulate.a = 0.0
	_label.text = tr("HINT_LABEL")
	_label.add_theme_font_override(&"font", HudStyle.font(&"semibold"))
	_label.add_theme_font_size_override(&"font_size", LABEL_PX)
	_label.add_theme_color_override(&"font_color", GOLD)
	_text.add_theme_font_override(&"font", HudStyle.font(&"medium"))
	_text.add_theme_font_size_override(&"font_size", TEXT_PX)
	_text.add_theme_color_override(&"font_color", HudStyle.TEXT)
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_box.add_theme_constant_override(&"separation", int(GAP))
	_box.position = Vector2(PAD_X, PAD_Y)
	_box.size.x = W - 2.0 * PAD_X
	_text.custom_minimum_size.x = W - 2.0 * PAD_X


func show_text(t: String) -> void:
	text = t
	_text.text = t
	visible = true
	_fit()
	_fade(1.0)


func hide_card() -> void:
	_fade(0.0)


func is_showing() -> bool:
	return visible and text != "" and modulate.a > 0.0


func _fade(to: float) -> void:
	if _tween != null:
		_tween.kill()
	if not is_inside_tree():
		modulate.a = to
		visible = to > 0.0
		return
	_tween = create_tween()
	_tween.tween_property(self, "modulate:a", to, FADE_S)
	if to <= 0.0:
		_tween.tween_callback(func() -> void: visible = false)


func _fit() -> void:
	_box.reset_size()
	_box.size.x = W - 2.0 * PAD_X
	size = Vector2(W, _box.get_combined_minimum_size().y + 2.0 * PAD_Y)
	queue_redraw()


func _process(_delta: float) -> void:
	if not visible:
		return
	var y: float = 0.0
	if fps_counter != null and fps_counter.is_visible_in_tree() and get_parent() is Control:
		var slot: Control = get_parent() as Control
		y = maxf(0.0, fps_counter.position.y + fps_counter.size.y + FPS_GAP - slot.position.y)
	position = Vector2(0.0, y)
	_fit()


func _draw() -> void:
	draw_style_box(HudStyle.box_panel(BG, 10), Rect2(Vector2.ZERO, size))
