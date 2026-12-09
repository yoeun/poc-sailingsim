class_name AnchorPanel
extends HudBox
## Anchor panel (in the left column's panel slot while the anchor is not UP): state, rode out,
## scope with a bar against the target, a 2-minute depth trend under the boat and the hint.

const W: float = 216.0
const MAX_W: float = 330.0
const PAD: float = 12.0
const TITLE_PX: float = 15.0
const TEXT_PX: float = 14.0
const BAR_H: float = 6.0
const GRAPH := Vector2(152.0, 40.0)
const SAMPLE_S: float = 2.0
const SAMPLES: int = 60  # 2 minutes
## Inside a Control "Anchor" names Control.Anchor, so the boat's Anchor class goes by this.
const BoatAnchor := preload("res://boat/anchor.gd")

var depths: PackedFloat32Array = PackedFloat32Array()
var state_text: String = ""
var state_color: Color = HudStyle.TEXT
var rode_text: String = ""
var scope_text: String = ""
var scope_frac: float = 0.0  # scope / target, 0..1.2
var hint_text: String = ""
var _sample_t: float = 0.0


## Ticket 93: 1 leaves the depth trend out, 2 also cuts the hint to one line (larger HUD text
## with the tide line, when the left column would otherwise run into the mode chip).
func compact_levels() -> int:
	return 2


func box_size() -> Vector2:
	var w: float = clampf(px(W), W, MAX_W)
	var h: float = PAD * 2.0 + _line_h(TITLE_PX) + _line_h(TEXT_PX) + BAR_H + 8.0
	if compact < 1:
		h += GRAPH.y + 6.0
	if hint_text != "":
		h += (_hint_lines(w) if compact < 2 else 1) * _line_h(TEXT_PX)
	return Vector2(w, h)


func _line_h(px_size: float) -> float:
	return px(px_size) + 6.0


func _hint_lines(w: float) -> int:
	var f: Font = HudStyle.font(&"regular")
	var sz: Vector2 = f.get_multiline_string_size(
		hint_text,
		HORIZONTAL_ALIGNMENT_LEFT,
		w - 2.0 * PAD,
		fsize(TEXT_PX),
		-1,
		TextServer.BREAK_WORD_BOUND
	)
	return maxi(1, roundi(sz.y / f.get_height(fsize(TEXT_PX))))


## Adds a depth sample every 2 s (real time while the panel shows).
func sample(dt: float) -> void:
	var p: BoatPhysics = hud.physics()
	if p == null:
		return
	_sample_t -= dt
	if _sample_t > 0.0 and not depths.is_empty():
		return
	_sample_t = SAMPLE_S
	depths.append(Seabed.depth(p.pos))
	if depths.size() > SAMPLES:
		depths = depths.slice(depths.size() - SAMPLES)


func clear_history() -> void:
	depths.clear()
	_sample_t = 0.0


func refresh() -> void:
	var a: BoatAnchor = hud.anchor()
	if a == null:
		return
	state_color = HudStyle.TEXT
	match a.state:
		BoatAnchor.State.DROPPING:
			state_text = tr("HUD_ANCHOR_DROPPING")
		BoatAnchor.State.SET:
			state_text = tr("HUD_ANCHOR_SET")
			state_color = HudStyle.GREEN
		BoatAnchor.State.RAISING:
			state_text = tr("HUD_ANCHOR_RAISING")
		_:
			state_text = ""
	if a.dragging:
		state_text = tr("HUD_ANCHOR_DRAGGING")
		state_color = HudStyle.RED
	rode_text = tr("HUD_RODE") % [roundi(a.rode_out), roundi(a.cfg.rode_total_m)]
	var sc: float = a.scope() if a.depth_at_anchor() > 0.0 else 0.0
	scope_text = "%.1f:1" % sc
	scope_frac = clampf(sc / maxf(a.cfg.target_scope, 0.1), 0.0, 1.2)
	hint_text = tr(a.hint) if a.hint != "" else ""
	if hint_text == "" and a.low_tide_warning():
		hint_text = tr("MSG_LOW_TIDE_WARN")  # ticket 39
	queue_redraw()


func _draw() -> void:
	draw_panel()
	var x0: float = PAD
	var x1: float = size.x - PAD
	var y: float = PAD
	var h: float = _line_h(TITLE_PX)
	text(
		tr("HUD_ANCHOR"),
		Vector2(x0, baseline(y, h, &"bold", TITLE_PX)),
		&"bold",
		TITLE_PX,
		HudStyle.TEXT
	)
	var sw: float = text_w(state_text, &"semibold", TITLE_PX)
	var st_bl: float = baseline(y, h, &"semibold", TITLE_PX)
	text(state_text, Vector2(x1 - sw, st_bl), &"semibold", TITLE_PX, state_color)
	y += h
	h = _line_h(TEXT_PX)
	var bl: float = baseline(y, h, &"regular", TEXT_PX)
	text(rode_text, Vector2(x0, bl), &"regular", TEXT_PX, HudStyle.MUTED)
	var scw: float = text_w(scope_text, &"num", TEXT_PX + 2.0)
	text(scope_text, Vector2(x1 - scw, bl), &"num", TEXT_PX + 2.0, HudStyle.TEXT)
	y += h + 2.0
	var bar := Rect2(x0, y, x1 - x0, BAR_H)
	draw_style_box(HudStyle.panel(HudStyle.TRACK, 3), bar)
	var fill: float = minf(scope_frac, 1.0) * bar.size.x
	if fill > 1.0:
		var col: Color = HudStyle.GREEN if scope_frac >= 1.0 else HudStyle.AMBER
		draw_style_box(HudStyle.panel(col, 3), Rect2(bar.position, Vector2(fill, BAR_H)))
	var tx: float = bar.position.x + bar.size.x / 1.2  # the target mark sits at 1/1.2
	draw_line(Vector2(tx, y - 2.0), Vector2(tx, y + BAR_H + 2.0), Color.WHITE, 2.0)
	y += BAR_H + 8.0
	if compact < 1:
		_draw_graph(Rect2(Vector2(roundf((size.x - GRAPH.x) * 0.5), y), GRAPH))
		y += GRAPH.y + 6.0
	if hint_text != "" and compact >= 2:
		var one: String = fit(hint_text, &"regular", TEXT_PX, x1 - x0)
		var hb: float = y + HudStyle.font(&"regular").get_ascent(fsize(TEXT_PX))
		text(one, Vector2(x0, hb), &"regular", TEXT_PX, HudStyle.AMBER)
	elif hint_text != "":
		draw_multiline_string(
			HudStyle.font(&"regular"),
			Vector2(x0, y + HudStyle.font(&"regular").get_ascent(fsize(TEXT_PX))),
			hint_text,
			HORIZONTAL_ALIGNMENT_LEFT,
			x1 - x0,
			fsize(TEXT_PX),
			-1,
			HudStyle.AMBER
		)


func _draw_graph(r: Rect2) -> void:
	draw_rect(r, Color(HudStyle.TRACK, 0.6))
	if depths.size() < 2:
		return
	var lo: float = depths[0]
	var hi: float = depths[0]
	for d: float in depths:
		lo = minf(lo, d)
		hi = maxf(hi, d)
	var span: float = maxf(hi - lo, 1.0)
	var mid: float = (hi + lo) * 0.5
	var pts := PackedVector2Array()
	for i in depths.size():
		var fx: float = float(SAMPLES - depths.size() + i) / float(SAMPLES - 1)
		var fy: float = 0.5 + (depths[i] - mid) / span * 0.8  # deeper = lower
		pts.append(Vector2(r.position.x + fx * r.size.x, r.position.y + fy * r.size.y))
	draw_polyline(pts, HudStyle.JIB, 2.0, true)
