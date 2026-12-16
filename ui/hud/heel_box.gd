class_name HeelBox
extends HudBox
## Semicircular heel gauge (+-45 degrees) with green, amber and red bands and "Heel 14° P".

const W: float = 152.0
const GAUGE_R: float = 40.0
const GAUGE_TOP: float = 22.0  # top of the arc from the box top
const LABEL_PX: float = 14.0
const NUM_PX: float = 20.0
const PAD: float = 12.0
const GREEN_DEG: float = 20.0
const AMBER_DEG: float = 25.0
const RED_DEG: float = 30.0
const MAX_DEG: float = 45.0
const DIAL_PER_DEG: float = 2.0  # 45 degrees of heel = 90 degrees on the gauge

var heel_deg: float = 0.0


## Heel (radians, + starboard) as "14° P" / "14° S" / "0°".
static func format_heel(heel_rad: float) -> String:
	var d: int = roundi(absf(rad_to_deg(heel_rad)))
	if d == 0:
		return "0°"
	return "%d° %s" % [d, "S" if heel_rad > 0.0 else "P"]


static func heel_color(abs_deg: float) -> Color:
	if abs_deg >= RED_DEG:
		return HudStyle.RED
	if abs_deg >= AMBER_DEG:
		return HudStyle.AMBER
	return HudStyle.TEXT


func box_size() -> Vector2:
	return Vector2(maxf(W, px(W)), GAUGE_TOP + GAUGE_R + 12.0 + px(NUM_PX) + 6.0 + PAD)


func refresh() -> void:
	var p: BoatPhysics = hud.physics()
	if p == null:
		return
	heel_deg = rad_to_deg(p.heel)
	redraw_if_changed()


func draw_key() -> Variant:
	var a: float = absf(heel_deg)
	return [
		format_heel(deg_to_rad(heel_deg)),
		heel_color(a),
		a < GREEN_DEG,
		angle_key(heel_deg * DIAL_PER_DEG)
	]


func _draw() -> void:
	draw_panel()
	var c := Vector2(size.x * 0.5, GAUGE_TOP + GAUGE_R)
	var a: float = absf(heel_deg)
	var segs: Array = [
		[-GREEN_DEG, GREEN_DEG, HudStyle.GREEN, a < GREEN_DEG],
		[AMBER_DEG, RED_DEG, HudStyle.AMBER, a >= AMBER_DEG and a < RED_DEG],
		[RED_DEG, MAX_DEG, HudStyle.RED, a >= RED_DEG],
	]
	for sg: Array in segs:
		var col: Color = sg[2]
		if not sg[3]:
			col = col.darkened(0.35)
			col.a = 0.75
		var lo: float = sg[0]
		var hi: float = sg[1]
		dial_arc(c, GAUGE_R, lo * DIAL_PER_DEG, hi * DIAL_PER_DEG, col, 7.0)
		if lo > 0.0:
			dial_arc(c, GAUGE_R, -hi * DIAL_PER_DEG, -lo * DIAL_PER_DEG, col, 7.0)
	var nd: float = clampf(heel_deg, -MAX_DEG, MAX_DEG) * DIAL_PER_DEG
	draw_line(c, dial_point(c, GAUGE_R + 4.0, nd), HudStyle.TEXT, 3.0, true)
	draw_circle(c, 4.5, HudStyle.TEXT, true, -1.0, true)
	var label: String = tr("HUD_HEEL")
	var value: String = format_heel(deg_to_rad(heel_deg))
	var lw: float = text_w(label, &"regular", LABEL_PX)
	var vw: float = text_w(value, &"num", NUM_PX)
	var x: float = roundf((size.x - lw - 5.0 - vw) * 0.5)
	var row_top: float = c.y + 10.0
	var bl: float = baseline(row_top, px(NUM_PX) + 4.0, &"num", NUM_PX)
	x = text(label, Vector2(x, bl), &"regular", LABEL_PX, HudStyle.MUTED) + 5.0
	text(value, Vector2(x, bl), &"num", NUM_PX, heel_color(a))
