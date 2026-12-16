class_name CompassTape
extends HudBox
## The heading tape at the top centre: +-35 degrees shown, ticks every 5, labels every 15 with
## cardinal letters (N red), a white caret at the heading and a purple triangle at the
## destination bearing. Headings are magnetic (#53: true minus the region's variation, no
## deviation), marked with a small "M" at the right end.

const W: float = 380.0
const SPAN_DEG: float = 35.0
const LABEL_PX: float = 11.0
const FADE: float = 48.0
const STEP_DEG: float = 0.1  # half a pixel of tape: a coarser step would be seen
const M_PX: float = 10.0  # the magnetic "M"
const CARDINALS: Dictionary = {
	0: "N", 45: "NE", 90: "E", 135: "SE", 180: "S", 225: "SW", 270: "W", 315: "NW"
}

var heading_deg: float = 0.0
var dest_deg: float = NAN


func box_size() -> Vector2:
	return Vector2(W, px(LABEL_PX) + 26.0)


func refresh() -> void:
	var p: BoatPhysics = hud.physics()
	if p == null:
		return
	heading_deg = NavUtil.to_magnetic_deg(rad_to_deg(hud.heading()))
	var b: float = hud.dest_bearing()
	dest_deg = NavUtil.to_magnetic_deg(rad_to_deg(b)) if not is_nan(b) else NAN
	redraw_if_changed()


func draw_key() -> Variant:
	return [angle_key(heading_deg, STEP_DEG), angle_key(dest_deg, STEP_DEG)]


## The label for a whole-degree mark divisible by 15: a cardinal letter or three digits.
static func label_for(deg: int) -> String:
	var d: int = posmod(deg, 360)
	if CARDINALS.has(d):
		return CARDINALS[d]
	return "%03d" % d


func _x_for(deg: float) -> float:
	var off: float = wrapf(deg - heading_deg, -180.0, 180.0)
	return size.x * 0.5 + off * (size.x / (2.0 * SPAN_DEG))


func _draw() -> void:
	var bg: Color = HudStyle.PANEL
	var clear := Color(bg, 0.0)
	var h: float = size.y
	var xs: Array[float] = [0.0, FADE, size.x - FADE, size.x]
	var cs: Array[Color] = [clear, bg, bg, clear]
	for i in 3:
		draw_polygon(
			PackedVector2Array(
				[Vector2(xs[i], 0), Vector2(xs[i + 1], 0), Vector2(xs[i + 1], h), Vector2(xs[i], h)]
			),
			PackedColorArray([cs[i], cs[i + 1], cs[i + 1], cs[i]])
		)
	var lab_h: float = px(LABEL_PX) + 6.0
	var tick_top: float = lab_h + 2.0
	var first: int = int(floor((heading_deg - SPAN_DEG) / 5.0)) * 5
	var d: int = first
	while d <= heading_deg + SPAN_DEG + 5.0:
		var x: float = _x_for(float(d))
		if x >= 2.0 and x <= size.x - 2.0:
			var fade: float = clampf(minf(x, size.x - x) / FADE, 0.25, 1.0)
			var major: bool = posmod(d, 15) == 0
			var tl: float = 9.0 if major else 5.0
			draw_line(
				Vector2(x, tick_top), Vector2(x, tick_top + tl), Color(HudStyle.TEXT, fade), 1.5
			)
			if major:
				var t: String = label_for(d)
				var col: Color = HudStyle.RED if posmod(d, 360) == 0 else HudStyle.TEXT
				var kind: StringName = &"bold" if CARDINALS.has(posmod(d, 360)) else &"semibold"
				var tw: float = text_w(t, kind, LABEL_PX)
				var bl: float = baseline(2.0, lab_h, kind, LABEL_PX)
				text(t, Vector2(x - tw * 0.5, bl), kind, LABEL_PX, Color(col, fade))
		d += 5
	if not is_nan(dest_deg):
		var dx: float = _x_for(dest_deg)
		var off: float = wrapf(dest_deg - heading_deg, -180.0, 180.0)
		if absf(off) <= SPAN_DEG:
			var tri := PackedVector2Array(
				[Vector2(dx, h - 9.0), Vector2(dx + 6.0, h - 1.0), Vector2(dx - 6.0, h - 1.0)]
			)
			draw_colored_polygon(tri, HudStyle.AUTO_TAG)
	var mw: float = text_w(tr("HUD_MAGNETIC"), &"bold", M_PX)
	text(
		tr("HUD_MAGNETIC"),
		Vector2(size.x - FADE * 0.5 - mw * 0.5, h - 4.0),
		&"bold",
		M_PX,
		Color(HudStyle.MUTED, 0.9)
	)
	var cx: float = size.x * 0.5
	draw_colored_polygon(
		PackedVector2Array(
			[Vector2(cx - 7.0, tick_top), Vector2(cx + 7.0, tick_top), Vector2(cx, tick_top + 8.0)]
		),
		Color.WHITE
	)
	draw_line(Vector2(cx, tick_top + 4.0), Vector2(cx, h - 1.0), Color.WHITE, 2.5)
