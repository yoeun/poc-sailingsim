class_name CommandCaption
extends Control
## The spoken crew call (ticket 59, Learn): bottom centre, 120 px above the bottom edge (above the
## engine pill), italic 20 px white with a dark shadow, in quotes ("“Ready about!”"), for 2 s;
## the newest replaces the last. A horn signal shows "Horn:" and its pattern as bars and dots
## (▬ ● ●), drawn, since the HUD font has no such glyphs.

const TEXT_PX: int = 20
const SHOW_S: float = 2.0
const BOTTOM: float = 120.0  # the text's bottom, above the screen's bottom edge
const BAR := Vector2(22.0, 6.0)  # a prolonged blast
const DOT_R: float = 4.0  # a short blast
const MARK_GAP: float = 8.0
const SHADOW_OFFSET := Vector2(1.5, 1.5)

var text: String = ""
var pattern: Array = []  # horn blasts: true = prolonged, false = short; [] = a spoken call
var left_s: float = 0.0
var _font: FontVariation


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_font = FontVariation.new()
	_font.base_font = HudStyle.font(&"semibold")
	_font.variation_transform = Transform2D(Vector2(1.0, 0.0), Vector2(-0.2, 1.0), Vector2.ZERO)
	visible = false


func show_call(t: String) -> void:
	text = t
	pattern = []
	_show()


func show_horn(blasts: Array) -> void:
	text = tr("CREW_CALL_HORN")
	pattern = blasts.duplicate()
	_show()


func showing() -> bool:
	return visible and left_s > 0.0


func _show() -> void:
	left_s = SHOW_S
	visible = true
	queue_redraw()


func _process(delta: float) -> void:
	advance(delta)


func advance(dt: float) -> void:
	if left_s <= 0.0:
		return
	left_s -= dt
	if left_s <= 0.0:
		visible = false


func _pattern_w() -> float:
	var w: float = 0.0
	for b: Variant in pattern:
		w += (BAR.x if bool(b) else DOT_R * 2.0) + MARK_GAP
	return w


func _draw() -> void:
	if text == "":
		return
	var tw: float = _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT_PX).x
	var w: float = tw + _pattern_w()
	var x: float = roundf((size.x - w) * 0.5)
	var base: float = size.y - BOTTOM - _font.get_descent(TEXT_PX)
	for pass_i: int in 2:
		var off: Vector2 = SHADOW_OFFSET if pass_i == 0 else Vector2.ZERO
		var col: Color = HudStyle.SHADOW if pass_i == 0 else Color.WHITE
		draw_string(
			_font, Vector2(x, base) + off, text, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT_PX, col
		)
		var mx: float = x + tw + MARK_GAP
		var my: float = base - TEXT_PX * 0.33
		for b: Variant in pattern:
			if bool(b):
				draw_rect(Rect2(Vector2(mx, my - BAR.y * 0.5) + off, BAR), col)
				mx += BAR.x + MARK_GAP
			else:
				draw_circle(Vector2(mx + DOT_R, my) + off, DOT_R, col, true, -1.0, true)
				mx += DOT_R * 2.0 + MARK_GAP
