class_name ClockPill
extends HudBox
## Top right (#46), left of the weather pill and never inside it: the game time "14:20"
## (24 h, Barlow Semi Condensed Bold 18 px) with "Day 3" under it (11 px, muted), panel style.

const TIME_PX: float = 18.0
const DAY_PX: float = 11.0
const PAD_X: float = 12.0
const PAD_Y: float = 4.0
const LINE_GAP: float = 0.0

var time_text: String = "00:00"
var day_text: String = ""


func box_size() -> Vector2:
	var w: float = maxf(text_w(time_text, &"num", TIME_PX), text_w(day_text, &"semibold", DAY_PX))
	return Vector2(roundf(w + PAD_X * 2.0), roundf(px(TIME_PX) + px(DAY_PX) + PAD_Y * 2.0 + 2.0))


func refresh() -> void:
	time_text = hhmm(Clock.time_of_day())
	day_text = tr("HUD_DAY") % Clock.day()
	var s: Vector2 = box_size()
	if custom_minimum_size != s:
		custom_minimum_size = s
		size = s
	redraw_if_changed()


func draw_key() -> Variant:
	return [time_text, day_text]


func _draw() -> void:
	draw_style_box(HudStyle.box_panel(HudStyle.PANEL, HudStyle.RADIUS), Rect2(Vector2.ZERO, size))
	var top: float = PAD_Y
	var b1: float = baseline(top, px(TIME_PX) + 2.0, &"num", TIME_PX)
	text(
		time_text,
		Vector2(0.0, b1),
		&"num",
		TIME_PX,
		HudStyle.TEXT,
		HORIZONTAL_ALIGNMENT_CENTER,
		size.x
	)
	var b2: float = baseline(top + px(TIME_PX) + 2.0, px(DAY_PX), &"semibold", DAY_PX)
	text(
		day_text,
		Vector2(0.0, b2),
		&"semibold",
		DAY_PX,
		HudStyle.MUTED,
		HORIZONTAL_ALIGNMENT_CENTER,
		size.x
	)


## "06:05" from hours (24 h; minutes truncated, as a clock shows them).
static func hhmm(hours: float) -> String:
	var m: int = int(floorf(fposmod(hours, 24.0) * 60.0 + 1e-6))
	return "%02d:%02d" % [floori(m / 60.0) % 24, m % 60]
