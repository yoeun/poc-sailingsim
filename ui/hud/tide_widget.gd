class_name TideWidget
extends HudBox
## Under the round depth chart (#69, spec I16): an up or down arrow and "Tide 0.6 m,
## rising" (height above chart datum, one decimal); below it, while the current at the boat is
## over CURRENT_MIN_KN, an arrow pointing where the water flows (turned with the depth chart)
## and "1.2 kn". Shown only where the region has a tide.

const KN: float = 0.514444
const CURRENT_MIN_KN: float = 0.5
const TEXT_PX: float = 14.0
const PAD_X: float = 12.0
const PAD_Y: float = 5.0
const ARROW_PX: float = 12.0
const GAP_PX: float = 6.0

var tide_text: String = ""
var rising: bool = true
var current_kn: float = 0.0
var current_dir: Vector2 = Vector2.UP  # screen direction the water flows toward


## Whether the widget should show: a region with a tide is loaded.
static func wanted() -> bool:
	return Seabed.has_region() and Seabed.tide_fn.is_valid() and Tide.has_tide()


func show_current() -> bool:
	return current_kn > CURRENT_MIN_KN


func _line_h() -> float:
	return px(TEXT_PX) + 6.0


## The height with both lines: the HUD keeps this much room so the chart does not jump.
func reserved_h() -> float:
	return roundf(PAD_Y * 2.0 + _line_h() * 2.0)


func box_size() -> Vector2:
	var w: float = text_w(tide_text, &"semibold", TEXT_PX)
	if show_current():
		w = maxf(w, text_w(_current_text(), &"semibold", TEXT_PX))
	w += PAD_X * 2.0 + px(ARROW_PX) + GAP_PX
	var lines: int = 2 if show_current() else 1
	return Vector2(roundf(w), roundf(PAD_Y * 2.0 + _line_h() * lines))


func _current_text() -> String:
	return tr("HUD_CURRENT_KN") % current_kn


func refresh() -> void:
	var t: float = Clock.game_time
	rising = Tide.rate(t) >= 0.0
	var key: String = "HUD_TIDE_RISING" if rising else "HUD_TIDE_FALLING"
	tide_text = tr(key) % Tide.height_above_datum(t)
	current_kn = 0.0
	var p: BoatPhysics = hud.physics() if hud != null else null
	if p != null:
		var c: Vector2 = Waves.current(p.pos)
		current_kn = c.length() / KN
		var rot: float = 0.0
		if hud.depth_chart != null and hud.depth_chart.chart != null:
			rot = hud.depth_chart.chart.rotation_rad
		if c.length() > 1e-6:
			current_dir = c.normalized().rotated(rot)
	redraw_if_changed()


func draw_key() -> Variant:
	return [
		tide_text,
		rising,
		show_current(),
		_current_text() if show_current() else "",
		angle_key(rad_to_deg(current_dir.angle())) if show_current() else 0.0
	]


func _draw() -> void:
	draw_panel()
	var h: float = _line_h()
	var a: float = px(ARROW_PX)
	var x: float = PAD_X
	var y: float = PAD_Y
	var c := Vector2(x + a * 0.5, y + h * 0.5)
	_arrow(c, Vector2.UP if rising else Vector2.DOWN, a, HudStyle.TEXT)
	var bl: float = baseline(y, h, &"semibold", TEXT_PX)
	text(tide_text, Vector2(x + a + GAP_PX, bl), &"semibold", TEXT_PX, HudStyle.TEXT)
	if not show_current():
		return
	y += h
	c = Vector2(x + a * 0.5, y + h * 0.5)
	_arrow(c, current_dir, a, HudStyle.JIB)
	bl = baseline(y, h, &"semibold", TEXT_PX)
	text(_current_text(), Vector2(x + a + GAP_PX, bl), &"semibold", TEXT_PX, HudStyle.JIB)


## An arrow of length len centred on c pointing along dir.
func _arrow(c: Vector2, dir: Vector2, length: float, col: Color) -> void:
	var d: Vector2 = dir.normalized()
	var n := Vector2(-d.y, d.x)
	var tip: Vector2 = c + d * length * 0.5
	var tail: Vector2 = c - d * length * 0.5
	var head: float = length * 0.45
	draw_line(tail, tip - d * head * 0.5, col, 2.0, true)
	draw_colored_polygon(
		PackedVector2Array([tip, tip - d * head + n * head * 0.5, tip - d * head - n * head * 0.5]),
		col
	)
