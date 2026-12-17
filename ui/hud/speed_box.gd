class_name SpeedBox
extends HudBox
## Speed over ground in knots and VMG toward the destination ("—" with the instruments off).

const W: float = 152.0
const NUM_PX: float = 44.0
const UNIT_PX: float = 14.0
const VMG_PX: float = 18.0
const PAD: float = 14.0

var sog_text: String = "0.0"
var vmg_text: String = "—"


## SOG (m/s) as knots with one decimal: 3.004 -> "5.8".
static func format_kn(mps: float) -> String:
	var kn: float = snappedf(mps / HudStyle.KN, 0.1)
	return "%.1f" % (kn if absf(kn) >= 0.05 else 0.0)  # never "-0.0"


## VMG text: "—" with no destination.
static func format_vmg(vmg_mps: float, has_dest: bool) -> String:
	return format_kn(vmg_mps) if has_dest else "—"


func box_size() -> Vector2:
	return Vector2(maxf(W, px(W)), PAD * 2.0 + px(NUM_PX) + 8.0 + px(VMG_PX) + 12.0)


func refresh() -> void:
	var p: BoatPhysics = hud.physics()
	if p == null:
		return
	var has_dest: bool = hud.has_destination()
	if not hud.instruments_on():  # #85: the instruments breaker is off
		sog_text = "—"
		vmg_text = "—"
	else:
		sog_text = format_kn(p.shown_sog)  # #135: the speed over the ground the boat covers
		vmg_text = format_vmg(p.vmg_to(hud.destination()) * p.boost if has_dest else 0.0, has_dest)
	redraw_if_changed()


func draw_key() -> Variant:
	return [sog_text, vmg_text]


func _draw() -> void:
	draw_panel()
	var num_w: float = text_w(sog_text, &"num", NUM_PX)
	var unit: String = tr("HUD_KN")
	var unit_w: float = text_w(unit, &"regular", UNIT_PX)
	var x0: float = roundf((size.x - num_w - 6.0 - unit_w) * 0.5)
	var f: Font = HudStyle.font(&"num")
	var base: float = PAD + f.get_ascent(fsize(NUM_PX)) - px(6.0)
	text(sog_text, Vector2(x0, base), &"num", NUM_PX, HudStyle.TEXT)
	text(unit, Vector2(x0 + num_w + 6.0, base), &"regular", UNIT_PX, HudStyle.MUTED)
	# VMG row: purple destination icon, "VMG", value, "kn"
	var row_top: float = size.y - PAD - px(VMG_PX) - 4.0
	var row_h: float = px(VMG_PX) + 4.0
	var label: String = tr("HUD_VMG")
	var icon_d: float = px(14.0)
	var lw: float = text_w(label, &"regular", UNIT_PX)
	var vw: float = text_w(vmg_text, &"num", VMG_PX)
	var total: float = icon_d + 6.0 + lw + 5.0 + vw + 4.0 + unit_w
	var x: float = roundf((size.x - total) * 0.5)
	var cy: float = row_top + row_h * 0.5
	draw_dest_icon(self, Vector2(x + icon_d * 0.5, cy), icon_d * 0.5)
	x += icon_d + 6.0
	var bl: float = baseline(row_top, row_h, &"regular", UNIT_PX)
	x = text(label, Vector2(x, bl), &"regular", UNIT_PX, HudStyle.MUTED) + 5.0
	x = text(vmg_text, Vector2(x, bl), &"num", VMG_PX, HudStyle.TEXT) + 4.0
	text(unit, Vector2(x, bl), &"regular", UNIT_PX, HudStyle.MUTED)


## The purple destination badge: a circle with a white chevron pointing up.
static func draw_dest_icon(ci: CanvasItem, c: Vector2, r: float, angle: float = 0.0) -> void:
	ci.draw_circle(c, r, HudStyle.DEST, true, -1.0, true)
	ci.draw_circle(c, r, Color(1, 1, 1, 0.85), false, 1.2, true)
	var s: float = r * 0.5
	var pts := PackedVector2Array(
		[Vector2(-s, s * 0.7), Vector2(0.0, -s * 0.8), Vector2(s, s * 0.7), Vector2(0.0, s * 0.2)]
	)
	var xf := Transform2D(angle, c)
	ci.draw_colored_polygon(xf * pts, Color.WHITE)
