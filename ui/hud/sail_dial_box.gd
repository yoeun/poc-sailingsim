class_name SailDialBox
extends HudBox
## One sail box (Main, Reef or Jib): a 68 x 60 dial with two button chips under it, then the
## name, value and state. Main collapses to a pill when the main is down, Jib when furled.
## With merge_reef the Main box carries the reef line (text scale above 1.0).

enum Kind { MAIN, REEF, JIB }

const W: float = 160.0
const H: float = 76.0
const PILL_H: float = 30.0
const DIAL_W: float = 68.0
const DIAL_R: float = 24.0
const TEXT_X: float = 86.0
const NAME_PX: float = 14.0
const VALUE_PX: float = 20.0
const STATE_PX: float = 14.0
const ROW_GAP: float = 2.0
const PAD: float = 10.0
const AOA_HI_DEG: float = 20.0
const AOA_LO_DEG: float = 8.0
const MAIN_OFFSET_DEG: float = 5.0
const MAIN_SPAN_DEG: float = 85.0
const JIB_OFFSET_DEG: float = 8.0
const JIB_SPAN_DEG: float = 57.0
const CHIPS: Dictionary = {
	Kind.MAIN: [&"main_trim", &"main_ease"],
	Kind.REEF: [&"reef_out", &"reef_in"],
	Kind.JIB: [&"jib_trim", &"jib_ease"],
}

var kind: Kind = Kind.MAIN
var merge_reef: bool = false
var collapsed: bool = false
var needle: float = 0.0  # 0..1 along the dial
var band: Vector2 = Vector2(NAN, NAN)  # 0..1 sheet range of the green band, NAN = none
var detents: int = 0  # reef dial: 3
## Rows right of the dial: [text, font kind, px, colour].
var rows: Array = []
## Collapsed pill parts: [text, font kind, colour] or [&"chip", action].
var pill: Array = []


## The sheet range (0 in .. 1 out) that puts the sail's AoA in 8-20 degrees at this AWA.
static func trim_band(awa_rad: float, is_jib: bool) -> Vector2:
	var a: float = absf(rad_to_deg(awa_rad))
	var off: float = JIB_OFFSET_DEG if is_jib else MAIN_OFFSET_DEG
	var span: float = JIB_SPAN_DEG if is_jib else MAIN_SPAN_DEG
	var lo: float = clampf((a - AOA_HI_DEG - off) / span, 0.0, 1.0)
	var hi: float = clampf((a - AOA_LO_DEG - off) / span, 0.0, 1.0)
	return Vector2(lo, hi)


func sail_color() -> Color:
	match kind:
		Kind.MAIN:
			return HudStyle.MAIN
		Kind.JIB:
			return HudStyle.JIB
	return HudStyle.MAIN


func box_size() -> Vector2:
	if collapsed:
		return Vector2(maxf(W, _pill_width()), maxf(PILL_H, px(STATE_PX) + 16.0))
	var tw: float = 0.0
	var th: float = 0.0
	for r: Array in rows:
		tw = maxf(tw, text_w(r[0], r[1], r[2]))
		th += px(r[2]) + 4.0 + ROW_GAP
	return Vector2(maxf(W, TEXT_X + tw + PAD), maxf(H, th + 2.0 * PAD))


func refresh() -> void:
	var p: BoatPhysics = hud.physics()
	var c: BoatControls = hud.controls()
	if p == null or c == null:
		return
	match kind:
		Kind.MAIN:
			_refresh_main(p, c)
		Kind.REEF:
			_refresh_reef(c)
		Kind.JIB:
			_refresh_jib(p, c)
	redraw_if_changed()


func draw_key() -> Variant:
	return [
		collapsed,
		pill if collapsed else rows,
		angle_key(needle * 240.0),
		angle_key(band.x * 240.0),
		angle_key(band.y * 240.0),
		detents
	]


func _refresh_main(p: BoatPhysics, c: BoatControls) -> void:
	collapsed = c.main_state == BoatControls.MainState.DOWN
	if collapsed:
		pill = [
			[tr("HUD_MAIN"), &"semibold", HudStyle.MAIN],
			[" " + tr("HUD_DOWN_HOLD"), &"regular", HudStyle.MUTED],
			[&"chip", &"reef_in"],
			[" " + tr("HUD_TO_HOIST"), &"regular", HudStyle.MUTED],
		]
		return
	needle = p.main_sheet
	band = trim_band(p.awa, false) if hud.trim_bands() else Vector2(NAN, NAN)
	rows = [[tr("HUD_MAIN"), &"bold", NAME_PX, HudStyle.MAIN]]
	if hud.learn():
		rows.append(["%d%%" % roundi(p.main_sheet * 100.0), &"num", VALUE_PX, HudStyle.TEXT])
	var st: Array = _main_state(p, c)
	rows.append([st[0], &"medium", STATE_PX, st[1]])
	if merge_reef:
		rows.append([tr("HUD_REEF_LINE") % _reef_readout(c), &"medium", STATE_PX, HudStyle.TEXT])


func _main_state(p: BoatPhysics, c: BoatControls) -> Array:
	const BUSY: Dictionary = {
		BoatControls.MainState.HOISTING: "HUD_HOISTING",
		BoatControls.MainState.LOWERING: "HUD_LOWERING",
		BoatControls.MainState.REEFING: "HUD_REEFING",
	}
	if BUSY.has(c.main_state):
		return [tr(BUSY[c.main_state]), HudStyle.MUTED]
	if HelmLock.is_hove_to(c, p):  # #64 (spec I16)
		return [tr("HUD_HOVE_TO"), HudStyle.GREEN]
	if hud.hand_task(&"main"):
		return [tr("HUD_MAIN_HAND"), HudStyle.MUTED]
	if p.main_stalled:
		return [tr("HUD_STALLED"), HudStyle.AMBER]
	if p.main_luffing:
		return [tr("HUD_LUFFING"), HudStyle.AMBER]
	return [tr("HUD_DRAWING"), HudStyle.GREEN]


func _refresh_reef(c: BoatControls) -> void:
	detents = 3
	band = Vector2(NAN, NAN)
	collapsed = false
	var r: float = float(c.reef)
	if c.main_state == BoatControls.MainState.REEFING:
		r = lerpf(float(c.reef), float(c.reef_target()), c.reef_progress())
	needle = r / 2.0
	var st: String = tr("HUD_FULL_SAIL")
	if c.main_state == BoatControls.MainState.REEFING:
		st = tr("HUD_REEFING")
	elif c.reef > 0:
		st = tr("HUD_REEF_N") % c.reef
	rows = [
		[tr("HUD_REEF"), &"bold", NAME_PX, HudStyle.MAIN],
		[_reef_readout(c), &"num", VALUE_PX, HudStyle.TEXT],
		[st, &"medium", STATE_PX, HudStyle.MUTED],
	]


func _reef_readout(c: BoatControls) -> String:
	return "%d/2" % c.reef


func _refresh_jib(p: BoatPhysics, c: BoatControls) -> void:
	collapsed = p.jib_furl <= 0.001
	if collapsed:
		pill = [
			[tr("HUD_JIB"), &"semibold", HudStyle.JIB],
			[" " + tr("HUD_FURLED"), &"regular", HudStyle.MUTED],
			[&"chip", &"jib_furl"],
		]
		return
	needle = p.jib_sheet
	band = trim_band(p.awa, true) if hud.trim_bands() else Vector2(NAN, NAN)
	var st: Array = [tr("HUD_DRAWING"), HudStyle.GREEN]
	if hud.hand_task(&"jib"):
		st = [tr("HUD_JIB_HAND"), HudStyle.MUTED]
	elif p.jib_poled:
		st = [tr("HUD_POLED"), HudStyle.TEXT]
	elif c.is_backed():
		st = [tr("HUD_BACKED"), HudStyle.AMBER]
	elif p.jib_stalled:
		st = [tr("HUD_STALLED"), HudStyle.AMBER]
	elif p.jib_luffing:
		st = [tr("HUD_LUFFING"), HudStyle.AMBER]
	var value: String = "%d%%" % roundi(p.jib_furl * 100.0)
	var jib_name: String = (
		tr("HUD_STORM_JIB") if HeavyWeather.is_storm_jib(p.jib_furl) else tr("HUD_JIB")
	)
	rows = [
		[jib_name, &"bold", NAME_PX, HudStyle.JIB],
		[value, &"num", VALUE_PX, HudStyle.TEXT],
	]
	if hud.learn():
		rows.append(
			[tr("HUD_SHEET_PCT") % roundi(p.jib_sheet * 100.0), &"medium", STATE_PX, HudStyle.TEXT]
		)
	rows.append([st[0], &"medium", STATE_PX, st[1]])


func _pill_width() -> float:
	var w: float = 24.0
	for part: Array in pill:
		if part[0] is StringName and part[0] == &"chip":
			w += chip_size(part[1]).x + 4.0
		else:
			w += text_w(part[0], part[1], STATE_PX)
	return w


func _draw() -> void:
	draw_panel()
	if collapsed:
		_draw_pill()
		return
	var c := Vector2(10.0 + DIAL_W * 0.5, 8.0 + 34.0)
	var deg: float = lerpf(-120.0, 120.0, needle)
	var band_deg := Vector2(NAN, NAN)
	if not is_nan(band.x):
		band_deg = Vector2(lerpf(-120.0, 120.0, band.x), lerpf(-120.0, 120.0, band.y))
	if detents > 0:
		for i in detents:
			var d: float = lerpf(-120.0, 120.0, float(i) / float(detents - 1))
			draw_line(
				dial_point(c, DIAL_R + 6.0, d),
				dial_point(c, DIAL_R + 10.0, d),
				HudStyle.MUTED,
				2.0,
				true
			)
	draw_dial(c, DIAL_R, deg, sail_color(), band_deg)
	var chips: Array = CHIPS[kind]
	var cy: float = c.y + DIAL_R + 4.0
	var left: StringName = chips[0]
	var right: StringName = chips[1]
	draw_chip(left, Vector2(10.0, cy))
	draw_chip(right, Vector2(10.0 + DIAL_W - chip_size(right).x, cy))
	var th: float = 0.0
	for r: Array in rows:
		th += px(r[2]) + 4.0 + ROW_GAP
	var y: float = roundf((size.y - th) * 0.5)
	for r: Array in rows:
		var h: float = px(r[2]) + 4.0
		text(r[0], Vector2(TEXT_X, baseline(y, h, r[1], r[2])), r[1], r[2], r[3])
		y += h + ROW_GAP


func _draw_pill() -> void:
	var x: float = 12.0
	var h: float = size.y
	for part: Array in pill:
		if part[0] is StringName and part[0] == &"chip":
			# the furl chip sits at the right end (as the mockup), others inline
			if kind == Kind.JIB:
				var cw: float = chip_size(part[1]).x
				draw_chip(part[1], Vector2(size.x - 12.0 - cw, h * 0.5))
			else:
				x += draw_chip(part[1], Vector2(x + 2.0, h * 0.5)) + 4.0
			continue
		x = text(
			part[0], Vector2(x, baseline(0.0, h, part[1], STATE_PX)), part[1], STATE_PX, part[2]
		)
