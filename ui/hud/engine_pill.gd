class_name EnginePill
extends HudBox
## Bottom centre: "Engine off · A start" while the engine is off; while STARTING or RUNNING a
## throttle box: dial from full astern (-120) through neutral (top) to full ahead (+120) with the
## lever detents, the needle at the actual throttle, D-pad chips, "Ahead 66%", rpm and fuel.

const PILL_H: float = 28.0
const BOX_W: float = 200.0
const BOX_H: float = 76.0
const DIAL_W: float = 68.0
const DIAL_R: float = 24.0
const TEXT_X: float = 86.0
const TEXT_PX: float = 14.0
const NAME_PX: float = 15.0
const PAD: float = 10.0
const EPS: float = 0.005

var running: bool = false  # STARTING or RUNNING: throttle box
var throttle: float = 0.0
var steps: PackedFloat32Array = PackedFloat32Array()
var throttle_text: String = ""
var info_text: String = ""
var state_text: String = ""


## "Ahead 66%", "Neutral" or "Astern 50%" for a throttle (-1..1).
static func throttle_label(t: float) -> String:
	if t > EPS:
		return TranslationServer.translate("HUD_AHEAD") % roundi(t * 100.0)
	if t < -EPS:
		return TranslationServer.translate("HUD_ASTERN") % roundi(-t * 100.0)
	return TranslationServer.translate("HUD_NEUTRAL")


## "2,250 rpm · 74 L".
static func info_label(rpm: float, fuel_l: float) -> String:
	return (
		TranslationServer.translate("HUD_RPM_FUEL")
		% [HudStyle.thousands(roundi(rpm)), roundi(fuel_l)]
	)


func box_size() -> Vector2:
	if not running:
		var w: float = 2.0 * 14.0
		w += text_w(tr("HUD_ENGINE"), &"semibold", TEXT_PX)
		w += text_w(" " + tr("HUD_OFF") + "  ", &"regular", TEXT_PX)
		w += chip_size(&"engine").x + text_w("  " + tr("HUD_START"), &"regular", TEXT_PX)
		return Vector2(w, maxf(PILL_H, px(TEXT_PX) + 14.0))
	var tw: float = maxf(
		text_w(info_text, &"regular", TEXT_PX), text_w(throttle_text, &"medium", TEXT_PX)
	)
	var th: float = px(NAME_PX) + px(TEXT_PX) * 2.0 + 20.0
	return Vector2(maxf(BOX_W, TEXT_X + tw + PAD), maxf(BOX_H, th + 2.0 * PAD))


func refresh() -> void:
	var m: Motor = hud.motor()
	if m == null:
		return
	running = m.state == Motor.State.RUNNING or m.state == Motor.State.STARTING
	throttle = m.throttle
	steps = m.cfg.steps
	throttle_text = throttle_label(m.throttle)
	if m.state == Motor.State.STARTING:
		throttle_text = tr("HUD_STARTING")
	info_text = info_label(m.rpm(), m.fuel_l)
	redraw_if_changed()


func draw_key() -> Variant:
	if not running:
		return [false]
	return [running, angle_key(throttle * 120.0), steps, throttle_text, info_text]


func _draw() -> void:
	if not running:
		_draw_pill()
		return
	draw_panel()
	var c := Vector2(10.0 + DIAL_W * 0.5, 8.0 + 34.0)
	for s: float in steps:
		var d: float = s * 120.0
		var col: Color = Color.WHITE if absf(s) < EPS else HudStyle.MUTED
		var w: float = 2.5 if absf(s) < EPS else 1.5
		draw_line(dial_point(c, DIAL_R + 6.0, d), dial_point(c, DIAL_R + 11.0, d), col, w, true)
	draw_dial(c, DIAL_R, clampf(throttle, -1.0, 1.0) * 120.0, HudStyle.AMBER)
	var cy: float = c.y + DIAL_R + 4.0
	draw_chip(&"throttle_down", Vector2(10.0, cy))
	draw_chip(&"throttle_up", Vector2(10.0 + DIAL_W - chip_size(&"throttle_up").x, cy))
	var rows_h: float = px(NAME_PX) + px(TEXT_PX) * 2.0 + 20.0
	var y: float = roundf((size.y - rows_h) * 0.5)
	var h: float = px(NAME_PX) + 6.0
	var x: float = text(
		tr("HUD_ENGINE"),
		Vector2(TEXT_X, baseline(y, h, &"bold", NAME_PX)),
		&"bold",
		NAME_PX,
		HudStyle.AMBER
	)
	draw_chip(&"engine", Vector2(x + 5.0, y + h * 0.5))
	y += h + 1.0
	h = px(TEXT_PX) + 6.0
	text(
		throttle_text,
		Vector2(TEXT_X, baseline(y, h, &"medium", TEXT_PX)),
		&"medium",
		TEXT_PX,
		HudStyle.AMBER
	)
	y += h + 1.0
	text(
		info_text,
		Vector2(TEXT_X, baseline(y, h, &"regular", TEXT_PX)),
		&"regular",
		TEXT_PX,
		HudStyle.MUTED
	)


func _draw_pill() -> void:
	draw_style_box(HudStyle.box_panel(HudStyle.PANEL, int(size.y * 0.5)), Rect2(Vector2.ZERO, size))
	var h: float = size.y
	var x: float = 14.0
	var bl: float = baseline(0.0, h, &"semibold", TEXT_PX)
	x = text(tr("HUD_ENGINE"), Vector2(x, bl), &"semibold", TEXT_PX, HudStyle.AMBER)
	x = text(" " + tr("HUD_OFF") + "  ", Vector2(x, bl), &"regular", TEXT_PX, HudStyle.MUTED)
	x += draw_chip(&"engine", Vector2(x, h * 0.5))
	text("  " + tr("HUD_START"), Vector2(x, bl), &"regular", TEXT_PX, HudStyle.MUTED)
