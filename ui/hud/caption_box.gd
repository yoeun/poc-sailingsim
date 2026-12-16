class_name CaptionBox
extends HudBox
## The point-of-sail caption under the wind rose ("Close hauled · stbd tack"), with a shadow.

const TEXT_PX: float = 14.0

var caption: String = ""


func box_size() -> Vector2:
	return Vector2(text_w(caption, &"semibold", TEXT_PX) + 4.0, px(TEXT_PX) + 6.0)


func refresh() -> void:
	var p: BoatPhysics = hud.physics()
	if p == null:
		return
	caption = WindRose.caption_text(p.twa, hud.motoring_sails_down())
	redraw_if_changed()


func draw_key() -> Variant:
	return [caption]


func _draw() -> void:
	var bl: float = baseline(0.0, size.y, &"semibold", TEXT_PX)
	text(caption, Vector2(2.0, bl + 1.0), &"semibold", TEXT_PX, HudStyle.SHADOW)
	text(caption, Vector2(1.0, bl), &"semibold", TEXT_PX, HudStyle.TEXT)
