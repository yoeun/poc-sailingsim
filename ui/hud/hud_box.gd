class_name HudBox
extends Control
## Base of every HUD box: draws itself, reports its size for the frame's layout and reads the
## boat through the Hud on refresh(). #117: a box whose draw_key() has not changed keeps the
## picture it has; only a changed one is drawn again.

const NO_ANGLE: float = 999.0  # angle_key() of NAN (NAN never equals itself)

var hud: Hud
var text_scale: float = 1.0
## Issue #112: the widest the frame lets this box be (INF = no limit); boxes with free text
## shorten it with an ellipsis to stay inside.
var max_w: float = INF
## Issue #112: how much the box leaves out to fit a short column (0 = nothing; see
## compact_levels()).
var compact: int = 0

var _drawn_key: Array = []  # what the last drawing showed; empty = draw at the next refresh


## How many compact levels the box has (0: it cannot shrink).
func compact_levels() -> int:
	return 0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## The box's size at the current text scale and state (the frame lays it out with this).
func box_size() -> Vector2:
	return Vector2.ZERO


## Reads the boat and redraws if what the box shows changed. Called every frame by the Hud.
func refresh() -> void:
	redraw_if_changed()


## Everything the box draws, rounded to what can be seen: the text as shown, angles to
## 0.5° (angle_key()), flags, and the value of anything that animates. The size, text
## scale, night edge, input device and width limit are added to it. null = redraw every time.
func draw_key() -> Variant:
	return null


## The end of every box's refresh().
func redraw_if_changed() -> void:
	var k: Variant = draw_key()
	if k == null:
		queue_redraw()
		return
	var key: Array = [k, size, text_scale, max_w, compact, HudStyle.is_night(), _device()]
	if key == _drawn_key:
		return
	_drawn_key = key
	queue_redraw()


## Draws at the next refresh whatever the key (the settings or the language changed).
func invalidate() -> void:
	_drawn_key = []


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		invalidate()


## An angle (degrees) as a draw key holds it.
static func angle_key(deg: float, step: float = 0.5) -> float:
	return NO_ANGLE if is_nan(deg) else snappedf(deg, step)


## A reference size scaled by the text scale.
func px(v: float) -> float:
	return roundf(v * text_scale)


func fsize(v: float) -> int:
	return roundi(v * text_scale)


func text_w(s: String, kind: StringName, size_px: float) -> float:
	return HudStyle.font(kind).get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize(size_px)).x


## s shortened with an ellipsis to at most w px wide ("" when not even "…" fits).
func fit(s: String, kind: StringName, size_px: float, w: float) -> String:
	if w == INF or text_w(s, kind, size_px) <= w:
		return s
	var ell: String = "…"
	var lo: int = 0
	var hi: int = s.length()
	while lo < hi:  # the longest prefix that fits with the ellipsis
		var mid: int = (lo + hi + 1) / 2
		if text_w(s.substr(0, mid).strip_edges(false, true) + ell, kind, size_px) <= w:
			lo = mid
		else:
			hi = mid - 1
	if lo == 0 and text_w(ell, kind, size_px) > w:
		return ""
	return s.substr(0, lo).strip_edges(false, true) + ell


## Draws text with its baseline at pos; returns the end x.
func text(
	s: String,
	pos: Vector2,
	kind: StringName,
	size_px: float,
	color: Color,
	align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT,
	width: float = -1.0
) -> float:
	draw_string(HudStyle.font(kind), pos, s, align, width, fsize(size_px), color)
	return pos.x + text_w(s, kind, size_px)


func draw_panel(rect: Rect2 = Rect2(Vector2.ZERO, size), color: Color = HudStyle.PANEL) -> void:
	var r: int = mini(HudStyle.RADIUS, int(rect.size.y * 0.5))
	draw_style_box(HudStyle.box_panel(color, r), rect)


func chip_size(action: StringName) -> Vector2:
	var t: String = HudStyle.chip_text(action, _device())
	if t == "":
		return Vector2.ZERO
	var h: float = px(HudStyle.CHIP_PX) + 6.0
	return Vector2(maxf(h, text_w(t, &"bold", HudStyle.CHIP_PX) + 8.0), h)


## Draws a button chip for an action centred vertically on pos.y, starting at pos.x; returns
## its width (0 when the action is unbound on the active device).
func draw_chip(action: StringName, pos: Vector2) -> float:
	var t: String = HudStyle.chip_text(action, _device())
	if t == "":
		return 0.0
	var sz: Vector2 = chip_size(action)
	var r := Rect2(Vector2(pos.x, pos.y - sz.y * 0.5), sz)
	draw_style_box(HudStyle.panel(HudStyle.CHIP_BG, HudStyle.CHIP_RADIUS), r)
	var f: Font = HudStyle.font(&"bold")
	var fs: int = fsize(HudStyle.CHIP_PX)
	var base: float = r.position.y + (sz.y + f.get_ascent(fs) - f.get_descent(fs)) * 0.5
	draw_string(
		f, Vector2(r.position.x, base), t, HORIZONTAL_ALIGNMENT_CENTER, sz.x, fs, HudStyle.CHIP_TEXT
	)
	return sz.x


## Baseline y that centres a line of text of size_px in a row starting at top with height h.
func baseline(top: float, h: float, kind: StringName, size_px: float) -> float:
	var f: Font = HudStyle.font(kind)
	var fs: int = fsize(size_px)
	return roundf(top + (h + f.get_ascent(fs) - f.get_descent(fs)) * 0.5)


## A point on a dial: angle in degrees, 0 = up, clockwise positive.
static func dial_point(center: Vector2, r: float, deg: float) -> Vector2:
	var a: float = deg_to_rad(deg)
	return center + r * Vector2(sin(a), -cos(a))


## An arc between two dial angles (degrees, 0 = up, clockwise).
func dial_arc(
	center: Vector2, r: float, from_deg: float, to_deg: float, color: Color, w: float
) -> void:
	if absf(to_deg - from_deg) < 0.01:
		return
	var a0: float = deg_to_rad(from_deg) - PI * 0.5
	var a1: float = deg_to_rad(to_deg) - PI * 0.5
	var n: int = maxi(4, int(absf(to_deg - from_deg) / 6.0))
	draw_arc(center, r, a0, a1, n, color, w, true)


## The dial used by the sail boxes and the throttle box: track from -120 to +120 degrees, an
## optional band (degrees) and a needle at needle_deg.
func draw_dial(
	center: Vector2, r: float, needle_deg: float, color: Color, band: Vector2 = Vector2(NAN, NAN)
) -> void:
	dial_arc(center, r, -120.0, 120.0, HudStyle.TRACK, 9.0)
	if not is_nan(band.x):
		dial_arc(center, r, band.x, band.y, HudStyle.GREEN, 9.0)
	draw_line(center, dial_point(center, r + 2.0, needle_deg), color, 3.0, true)
	draw_circle(center, 4.0, color)


func _device() -> StringName:
	return InputRouter.last_device()
