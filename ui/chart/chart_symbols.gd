class_name ChartSymbols
extends RefCounted
## Chart symbol drawing (#52): one function per mark kind, plus anchorage, dock, anchor and
## the boat icon. Each draws on `ci` (in its _draw) centred at `c` in view pixels, upright.

const S := 14.0  # nominal symbol size, px


## Draws a ChartData symbol entry. rot: the view's rotation (docks turn with the chart).
## numbers = false leaves the lateral marks' numbers out (ChartView places them, #112).
static func draw_symbol(
	ci: CanvasItem, e: Dictionary, c: Vector2, rot: float, numbers: bool = true
) -> void:
	var label: String = number_text(e) if numbers else ""
	match StringName(e["kind"]):
		&"red_nun":
			nun(ci, c, label)
		&"green_can":
			can(ci, c, label)
		&"safe_water":
			safe_water(ci, c)
		&"isolated_danger":
			isolated_danger(ci, c)
		&"day_beacon":
			day_beacon(ci, c)
		&"lighthouse":
			lighthouse(ci, c)
		&"mooring":
			mooring(ci, c)
		&"anchorage":
			anchor_glyph(ci, c, ChartStyle.ANCHOR, 1.0)
		&"practice":
			ci.draw_circle(c, 5.0, ChartStyle.YELLOW, true, -1.0, true)
			ci.draw_circle(c, 5.0, ChartStyle.INK, false, 1.0, true)
		&"breakwater_light":
			flare(ci, c, 0.7)
		&"special":
			special(ci, c)
		&"dock":
			dock(ci, c, float(e.get("heading", 0.0)) + rot)


## The number printed beside a lateral mark ("4"; "R4" / "G3" with colour-blind marks on), or
## "" for other symbols.
static func number_text(e: Dictionary) -> String:
	var label: String = String(e.get("label", ""))
	var kind: StringName = StringName(e["kind"])
	if label == "" or not kind in [&"red_nun", &"green_can"]:
		return ""
	if bool(Settings.get_value("accessibility", "colour_blind_marks", false)):
		return ("R" if kind == &"red_nun" else "G") + label
	return label


## The colour of a lateral mark's number.
static func number_color(kind: StringName) -> Color:
	return ChartStyle.RED if kind == &"red_nun" else ChartStyle.GREEN.darkened(0.3)


static func _number(ci: CanvasItem, c: Vector2, text: String, col: Color) -> void:
	if text == "":
		return
	var f: Font = ChartStyle.font(&"num_semibold")
	var px: int = 10
	var w: float = f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	ci.draw_string(
		f, c + Vector2(S * 0.5 + 2.0, 4.0), text, HORIZONTAL_ALIGNMENT_LEFT, w + 1.0, px, col
	)


## Red nun: a red triangle with its number.
static func nun(ci: CanvasItem, c: Vector2, label: String) -> void:
	var h: float = S * 0.5
	var pts := PackedVector2Array(
		[c + Vector2(0, -h), c + Vector2(h, h * 0.8), c + Vector2(-h, h * 0.8)]
	)
	ci.draw_colored_polygon(pts, ChartStyle.RED)
	pts.append(pts[0])
	ci.draw_polyline(pts, ChartStyle.INK, 1.0, true)
	_number(ci, c, label, ChartStyle.RED)


## Green can: a green square with its number.
static func can(ci: CanvasItem, c: Vector2, label: String) -> void:
	var h: float = S * 0.4
	var r := Rect2(c - Vector2(h, h), Vector2(h, h) * 2.0)
	ci.draw_rect(r, ChartStyle.GREEN)
	ci.draw_rect(r, ChartStyle.INK, false, 1.0)
	_number(ci, c, label, ChartStyle.GREEN.darkened(0.3))


## Safe water: a red and white circle.
static func safe_water(ci: CanvasItem, c: Vector2) -> void:
	var r: float = S * 0.4
	ci.draw_circle(c, r, Color.WHITE, true, -1.0, true)
	var half := PackedVector2Array([c])
	for i: int in 13:
		half.append(c + Vector2.from_angle(-PI * 0.5 + PI * i / 12.0) * r)
	ci.draw_colored_polygon(half, ChartStyle.RED)
	ci.draw_circle(c, r, ChartStyle.INK, false, 1.0, true)


## Isolated danger: a black circle with two dots above.
static func isolated_danger(ci: CanvasItem, c: Vector2) -> void:
	ci.draw_circle(c, S * 0.4, ChartStyle.INK, true, -1.0, true)
	ci.draw_circle(c + Vector2(-2.5, -S * 0.7), 1.8, ChartStyle.INK, true, -1.0, true)
	ci.draw_circle(c + Vector2(2.5, -S * 0.7), 1.8, ChartStyle.INK, true, -1.0, true)


## Day beacon: a small black triangle on a stick.
static func day_beacon(ci: CanvasItem, c: Vector2) -> void:
	ci.draw_line(c + Vector2(0, S * 0.5), c + Vector2(0, -S * 0.1), ChartStyle.INK, 1.5, true)
	var pts := PackedVector2Array(
		[c + Vector2(0, -S * 0.5), c + Vector2(4.0, -S * 0.1), c + Vector2(-4.0, -S * 0.1)]
	)
	ci.draw_colored_polygon(pts, ChartStyle.INK)


## Special mark (#17, the weather buoy): a yellow buoy shape with an X above, and its light
## flare.
static func special(ci: CanvasItem, c: Vector2) -> void:
	flare(ci, c, 0.7)
	var r: float = S * 0.35
	ci.draw_circle(c, r, ChartStyle.YELLOW, true, -1.0, true)
	ci.draw_circle(c, r, ChartStyle.INK, false, 1.0, true)
	var x: Vector2 = c + Vector2(0, -S * 0.75)
	var h: float = S * 0.22
	ci.draw_line(x + Vector2(-h, -h), x + Vector2(h, h), ChartStyle.INK, 1.5, true)
	ci.draw_line(x + Vector2(-h, h), x + Vector2(h, -h), ChartStyle.INK, 1.5, true)


## Lighthouse: a magenta teardrop with a star.
static func lighthouse(ci: CanvasItem, c: Vector2) -> void:
	flare(ci, c, 1.0)
	var pts := PackedVector2Array()
	for i: int in 10:
		var r: float = 4.0 if i % 2 == 0 else 1.7
		pts.append(c + Vector2.from_angle(-PI * 0.5 + TAU * i / 10.0) * r)
	ci.draw_colored_polygon(pts, ChartStyle.INK)


## A magenta light flare (teardrop) pointing up-right from c.
static func flare(ci: CanvasItem, c: Vector2, k: float) -> void:
	var tip: Vector2 = c + Vector2(S * 0.55, -S * 0.9) * k
	var dir: Vector2 = (tip - c).normalized()
	var side := Vector2(-dir.y, dir.x) * 4.0 * k
	var mid: Vector2 = c + dir * 5.0 * k
	var pts := PackedVector2Array([tip, mid + side, c + dir * 2.0 * k, mid - side])
	var col := Color(ChartStyle.MAGENTA, 0.85)
	ci.draw_colored_polygon(pts, col)
	ci.draw_circle(c, 2.0 * k, ChartStyle.MAGENTA, true, -1.0, true)


## Mooring: a small white circle with a blue ring.
static func mooring(ci: CanvasItem, c: Vector2) -> void:
	ci.draw_circle(c, 4.0, Color.WHITE, true, -1.0, true)
	ci.draw_circle(c, 4.0, ChartStyle.MOORING_RING, false, 1.5, true)


## Anchor glyph (anchorages, the drop spot): ring, shank, stock and arms, size k x 16 px.
static func anchor_glyph(ci: CanvasItem, c: Vector2, col: Color, k: float) -> void:
	var w: float = 1.6 * k
	ci.draw_circle(c + Vector2(0, -6.0) * k, 1.8 * k, col, false, w, true)
	ci.draw_line(c + Vector2(0, -4.2) * k, c + Vector2(0, 6.5) * k, col, w, true)
	ci.draw_line(c + Vector2(-3.5, -2.0) * k, c + Vector2(3.5, -2.0) * k, col, w, true)
	var arc := PackedVector2Array()
	for i: int in 9:
		var a: float = PI * 0.15 + PI * 0.7 * i / 8.0
		arc.append(c + (Vector2(0, 0.5) + Vector2.from_angle(a) * 6.0) * k)
	ci.draw_polyline(arc, col, w, true)


## Dock: a dark brown "T" along the dock heading (rad, view space: 0 = up), at its T-head.
static func dock(ci: CanvasItem, c: Vector2, heading: float) -> void:
	var out := Vector2(sin(heading), -cos(heading))
	var across := Vector2(-out.y, out.x)
	ci.draw_line(c - out * 10.0, c, ChartStyle.DOCK, 2.5, true)
	ci.draw_line(c - across * 6.0, c + across * 6.0, ChartStyle.DOCK, 3.0, true)


## Boat icon: a 14 x 22 px dark navy hull with a white outline, bow along `heading` (view rad).
static func boat(ci: CanvasItem, c: Vector2, heading: float) -> void:
	var w: float = ChartStyle.BOAT_SIZE.x * 0.5
	var l: float = ChartStyle.BOAT_SIZE.y * 0.5
	var local: Array[Vector2] = [
		Vector2(0, -l),
		Vector2(w * 0.75, -l * 0.35),
		Vector2(w, l * 0.3),
		Vector2(w * 0.7, l),
		Vector2(-w * 0.7, l),
		Vector2(-w, l * 0.3),
		Vector2(-w * 0.75, -l * 0.35),
	]
	var pts := PackedVector2Array()
	for v: Vector2 in local:
		pts.append(c + v.rotated(heading))
	ci.draw_colored_polygon(pts, ChartStyle.BOAT)
	pts.append(pts[0])
	ci.draw_polyline(pts, ChartStyle.BOAT_OUTLINE, 1.5, true)


## A dashed circle (anchor swing circle).
static func dashed_circle(ci: CanvasItem, c: Vector2, r: float, col: Color, width: float) -> void:
	if r < 2.0:
		return
	var n: int = maxi(8, int(TAU * r / ChartStyle.SWING_DASH_PX))
	if n % 2 == 1:
		n += 1
	var pts := PackedVector2Array()
	for i: int in n:
		pts.append(c + Vector2.from_angle(TAU * i / n) * r)
		pts.append(c + Vector2.from_angle(TAU * (i + 0.5) / n) * r)
	ci.draw_multiline(pts, col, width, true)


## The destination badge (the HUD's destination icon): a purple disc with a white chevron
## pointing up, radius r.
static func dest_badge(ci: CanvasItem, c: Vector2, r: float, col: Color = HudStyle.DEST) -> void:
	ci.draw_circle(c, r + 1.0, Color.WHITE, true, -1.0, true)
	ci.draw_circle(c, r, col, true, -1.0, true)
	var k: float = r / 10.0
	var pts := PackedVector2Array(
		[
			c + Vector2(0.0, -5.5) * k,
			c + Vector2(5.0, 5.0) * k,
			c + Vector2(0.0, 2.0) * k,
			c + Vector2(-5.0, 5.0) * k,
		]
	)
	ci.draw_colored_polygon(pts, Color.WHITE)


## Crew overboard (#65): a red-orange disc with a white rim and a white cross, radius r.
static func mob(ci: CanvasItem, c: Vector2, r: float) -> void:
	ci.draw_circle(c, r + 1.5, Color.WHITE, true, -1.0, true)
	ci.draw_circle(c, r, ChartStyle.MOB, true, -1.0, true)
	var k: float = r * 0.6
	ci.draw_line(c + Vector2(-k, -k), c + Vector2(k, k), Color.WHITE, 2.0, true)
	ci.draw_line(c + Vector2(-k, k), c + Vector2(k, -k), Color.WHITE, 2.0, true)
