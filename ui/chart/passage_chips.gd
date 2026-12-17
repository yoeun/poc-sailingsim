class_name PassageChips
extends Control
## Passage mode's chips on the full chart (#80). The row (bottom centre, in FullChart's
## chips_row): the start button's glyph and "Passage", then one chip per speed (×2 ×4 ×8 ×16),
## the selected one filled purple. The factor chip (top centre, `top` true): "×8", 15 px bold,
## white on purple, shown only while a passage runs. Hidden outside Cruise and when
## TimeConfig.passage_allowed is false (Learn never shows the row). #16: while no passage runs
## the row lights the live time warp factor instead.

const PURPLE := Color("#7a4fd0")
const CHIP_H: float = 30.0
const CHIP_PAD: float = 10.0
const GAP: float = 6.0
const FONT_PX: int = 15
const TOP_FONT_PX: int = 15
const TOP_PAD := Vector2(14.0, 6.0)
const OFF_BG := Color(0.063, 0.125, 0.173, 0.85)

var top: bool = false  # the factor chip at the top instead of the row
var passage: Passage


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	refresh()


## Visibility and size from the passage's state; called every frame while in the tree.
func refresh() -> void:
	var allowed: bool = Game.mode == &"cruise" and Clock.config.passage_allowed and passage != null
	visible = allowed and (passage.active if top else true)
	var s: Vector2 = _size_wanted()
	if custom_minimum_size != s:
		custom_minimum_size = s
		size = s
	queue_redraw()


func factor_text(f: int) -> String:
	return tr("PASSAGE_FACTOR") % f


func _label() -> String:
	var g: String = HudStyle.chip_text(&"reef_in", InputRouter.last_device())
	var t: String = tr("CMD_PASSAGE")
	return "%s  %s" % [g, t] if g != "" else t


func _size_wanted() -> Vector2:
	var f: Font = HudStyle.font(&"bold")
	if top:
		var f_now: int = passage.factor if passage != null else 8
		var w: float = (
			f.get_string_size(factor_text(f_now), HORIZONTAL_ALIGNMENT_LEFT, -1, TOP_FONT_PX).x
		)
		return Vector2(w, TOP_FONT_PX) + TOP_PAD * 2.0
	var x: float = (
		f.get_string_size(_label(), HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_PX).x + CHIP_PAD * 2.0
	)
	for sp: int in Clock.config.passage_speeds:
		x += (
			GAP
			+ f.get_string_size(factor_text(sp), HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_PX).x
			+ CHIP_PAD * 2.0
		)
	return Vector2(x, CHIP_H)


func _draw() -> void:
	if passage == null:
		return
	var f: Font = HudStyle.font(&"bold")
	if top:
		draw_style_box(HudStyle.box_panel(PURPLE, int(size.y * 0.5)), Rect2(Vector2.ZERO, size))
		var base := Vector2(TOP_PAD.x, TOP_PAD.y + TOP_FONT_PX * 0.82)
		draw_string(
			f,
			base,
			factor_text(passage.factor),
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			TOP_FONT_PX,
			Color.WHITE
		)
		return
	var x: float = 0.0
	x = _chip(f, x, _label(), OFF_BG, HudStyle.TEXT)
	# #16: with no passage running the live warp factor is lit (none at ×1)
	var lit: int = passage.factor if passage.active else Clock.warp_factor
	for sp: int in Clock.config.passage_speeds:
		var on: bool = sp == lit
		x = _chip(f, x + GAP, factor_text(sp), PURPLE if on else OFF_BG, Color.WHITE)


func _chip(f: Font, x: float, s: String, bg: Color, fg: Color) -> float:
	var w: float = f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_PX).x + CHIP_PAD * 2.0
	draw_style_box(HudStyle.box_panel(bg, int(CHIP_H * 0.5)), Rect2(x, 0.0, w, CHIP_H))
	var base := Vector2(x + CHIP_PAD, (CHIP_H + FONT_PX * 0.72) * 0.5)
	draw_string(f, base, s, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_PX, fg)
	return x + w
