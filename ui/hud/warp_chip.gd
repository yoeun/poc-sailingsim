class_name WarpChip
extends HudBox
## Time warp's factor chip (#16), top right, left of the clock pill: "×4" in Barlow Semi
## Condensed Bold 15 px, white on purple (passage mode's chip look), night edge as every box.
## Issue #135: always shown in Cruise while no passage runs (the passage has its own chip), so
## the player sees how to speed time up: the warp_down and warp_up button chips (from the
## current binding and device) either side of the factor; a pad without them shows the hold
## cam_reset chip (R3, hold: cycle warp) before it. At ×1 it is a plain HUD panel; when
## warp cannot go above ×1 the factor is greyed with TimeWarp.can_raise()'s short reason
## ("×1 · Boat nearby"). Amber "×1" for TimeConfig.warp_drop_flash_s after an automatic drop.

const PURPLE := Color("#7a4fd0")
const FONT_PX: float = 15.0
const PAD := Vector2(10.0, 6.0)
const CHIP_GAP: float = 6.0
const REASON_EVERY: int = 15  # refreshes between looks at the reason (it walks every rule)

var warp: TimeWarp  # null: hidden
var factor_text: String = ""
var reason: String = ""  # why warp cannot go above ×1 now ("" = it can)
var flashing: bool = false
var _reason_in: int = 0


## Whether the chip shows now.
func wanted() -> bool:
	return warp != null and Game.mode == &"cruise" and not warp.passage_active()


## The button chips: [left of the factor, right of it] (&"" = none) for the device in use.
func keys() -> Array[StringName]:
	if chip_size(&"warp_down").x > 0.0 or chip_size(&"warp_up").x > 0.0:
		return [&"warp_down", &"warp_up"]
	return [&"cam_reset", &""]  # a pad: hold R3 cycles the warp (#16)


func box_size() -> Vector2:
	var w: float = text_w(factor_text, &"bold", FONT_PX) + PAD.x * 2.0
	for a: StringName in keys():
		var c: Vector2 = chip_size(a) if a != &"" else Vector2.ZERO
		if c.x > 0.0:
			w += c.x + CHIP_GAP
	return Vector2(roundf(w), roundf(px(FONT_PX) + PAD.y * 2.0))


func refresh() -> void:
	flashing = Clock.warp_factor <= 1 and warp != null and warp.flash_s > 0.0
	_reason_in -= 1
	if _reason_in <= 0 or Clock.warp_factor > 1:
		_reason_in = REASON_EVERY
		reason = warp.can_raise() if warp != null and Clock.warp_factor <= 1 else ""
	factor_text = tr("WARP_FACTOR") % Clock.warp_factor
	if reason != "" and not flashing:
		factor_text = tr("WARP_CHIP_BLOCKED") % [Clock.warp_factor, reason]
	var s: Vector2 = box_size()
	if custom_minimum_size != s:
		custom_minimum_size = s
		size = s
	redraw_if_changed()


func draw_key() -> Variant:
	return [factor_text, flashing, reason, Clock.warp_factor]


func _draw() -> void:
	var bg: Color = HudStyle.PANEL
	var fg: Color = HudStyle.TEXT
	if flashing:
		bg = HudStyle.AMBER
		fg = HudStyle.AUTO_TAG_TEXT
	elif Clock.warp_factor > 1:
		bg = PURPLE
		fg = Color.WHITE
	elif reason != "":
		fg = HudStyle.MUTED
	draw_style_box(HudStyle.box_panel(bg, int(size.y * 0.5)), Rect2(Vector2.ZERO, size))
	var mid: float = size.y * 0.5
	var k: Array[StringName] = keys()
	var x: float = PAD.x
	var w: float = draw_chip(k[0], Vector2(x, mid))
	if w > 0.0:
		x += w + CHIP_GAP
	var b: float = baseline(PAD.y, px(FONT_PX), &"bold", FONT_PX)
	x = text(factor_text, Vector2(x, b), &"bold", FONT_PX, fg)
	if k[1] != &"":
		draw_chip(k[1], Vector2(x + CHIP_GAP, mid))
