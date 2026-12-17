class_name WarpChip
extends HudBox
## Time warp's factor chip (#16), top right, left of the clock pill: "×4" in Barlow Semi
## Condensed Bold 15 px, white on purple (passage mode's chip look), night edge as every box.
## Shown while warp is above ×1 and no passage runs (the passage has its own chip), and amber
## "×1" for TimeConfig.warp_drop_flash_s after an automatic drop.

const PURPLE := Color("#7a4fd0")
const FONT_PX: float = 15.0
const PAD := Vector2(14.0, 6.0)

var warp: TimeWarp  # null: hidden
var factor_text: String = ""
var flashing: bool = false


## Whether the chip shows now.
func wanted() -> bool:
	if warp == null or Game.mode != &"cruise" or warp.passage_active():
		return false
	return Clock.warp_factor > 1 or warp.flash_s > 0.0


func box_size() -> Vector2:
	var w: float = text_w(factor_text, &"bold", FONT_PX)
	return Vector2(roundf(w + PAD.x * 2.0), roundf(px(FONT_PX) + PAD.y * 2.0))


func refresh() -> void:
	flashing = Clock.warp_factor <= 1
	factor_text = tr("WARP_FACTOR") % Clock.warp_factor
	var s: Vector2 = box_size()
	if custom_minimum_size != s:
		custom_minimum_size = s
		size = s
	redraw_if_changed()


func draw_key() -> Variant:
	return [factor_text, flashing]


func _draw() -> void:
	var bg: Color = HudStyle.AMBER if flashing else PURPLE
	var fg: Color = HudStyle.AUTO_TAG_TEXT if flashing else Color.WHITE
	draw_style_box(HudStyle.box_panel(bg, int(size.y * 0.5)), Rect2(Vector2.ZERO, size))
	var b: float = baseline(PAD.y, px(FONT_PX), &"bold", FONT_PX)
	text(factor_text, Vector2(0.0, b), &"bold", FONT_PX, fg, HORIZONTAL_ALIGNMENT_CENTER, size.x)
