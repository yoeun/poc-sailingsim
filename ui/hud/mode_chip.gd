class_name ModeChip
extends HudBox
## Top-left chip: "CRUISE · Hand sailing · Boat-up", or "CRUISE · AUTO · Beating, starboard
## tack" with AUTO in a purple tag. The only place "AUTO" appears. In a Learn lesson (#82):
## "LEARN · K3 Getting out of irons · Helm view". A helm handed over by the helm lock (#64)
## adds " · Helm: hand" after the auto-sail status.

const TEXT_PX: float = 14.0
const PAD_X: float = 14.0
const TAG_PAD: float = 6.0

## Parts: [text, font kind, colour, tagged].
var parts: Array = []


static func parts_for(
	learn: bool,
	auto: bool,
	status: String,
	boat_up: bool,
	helm: bool = false,
	lesson: String = "",
	helm_hand: bool = false
) -> Array:
	var tr_s := func(k: String) -> String: return TranslationServer.translate(k)
	var out: Array = []
	var mode: String = tr_s.call("HUD_MODE_LEARN" if learn else "HUD_MODE_CRUISE")
	out.append([mode + " · ", &"regular", HudStyle.MUTED, false])
	if auto and not (learn and lesson != ""):
		out.append([tr_s.call("HUD_AUTO"), &"bold", HudStyle.AUTO_TAG_TEXT, true])
		var st: String = status if status != "" else tr_s.call("AUTO_HOLDING")
		out.append([" · " + st, &"semibold", HudStyle.TEXT, false])
		if helm_hand:  # #64: the helm lock handed the helm to the player
			out.append([" · " + tr_s.call("HUD_HELM_HAND"), &"semibold", HudStyle.MUTED, false])
	else:
		var main: String = lesson if learn and lesson != "" else tr_s.call("HUD_HAND_SAILING")
		out.append([main, &"bold", HudStyle.TEXT, false])
		var key: String = (
			"HUD_HELM_VIEW" if helm else ("HUD_BOAT_UP" if boat_up else "HUD_NORTH_UP")
		)
		var view: String = tr_s.call(key)
		out.append([" · " + view, &"regular", HudStyle.MUTED, false])
	return out


## The chip's plain text (tests).
func plain_text() -> String:
	var s: String = ""
	for p: Array in parts:
		s += p[0]
	return s


func box_size() -> Vector2:
	return Vector2(PAD_X * 2.0 + _parts_w(_fitted()), px(TEXT_PX) + 18.0)


func _parts_w(list: Array) -> float:
	var w: float = 0.0
	for p: Array in list:
		w += text_w(p[0], p[1], TEXT_PX) + (TAG_PAD * 2.0 if p[3] else 0.0)
	return w


## Issue #112: the parts shortened to fit max_w: the last plain parts lose their end (with an
## ellipsis) or drop out, the mode and the AUTO tag stay.
func _fitted() -> Array:
	var room: float = max_w - PAD_X * 2.0 if max_w != INF else INF
	if room == INF or _parts_w(parts) <= room:
		return parts
	var out: Array = parts.duplicate(true)
	for i: int in range(out.size() - 1, 0, -1):
		var p: Array = out[i]
		if p[3]:
			continue
		var rest: float = _parts_w(out.slice(0, i))
		var cut: String = fit(p[0], p[1], TEXT_PX, room - rest)
		if cut.length() > 4:  # keep a meaningful start; else drop the part
			p[0] = cut
			return out
		out.remove_at(i)
		if _parts_w(out) <= room:
			return out
	return out


func refresh() -> void:
	var ap: Autopilot = hud.autopilot()
	var auto: bool = ap != null and ap.enabled
	parts = parts_for(
		hud.learn(),
		auto,
		ap.status_text if auto else "",
		hud.boat_up(),
		hud.first_person(),
		hud.lesson_text,
		hud.hand_task(&"helm")
	)
	redraw_if_changed()


func draw_key() -> Variant:
	return parts


func _draw() -> void:
	draw_style_box(HudStyle.box_panel(HudStyle.PANEL, int(size.y * 0.5)), Rect2(Vector2.ZERO, size))
	var x: float = PAD_X
	for p: Array in _fitted():
		var bl: float = baseline(0.0, size.y, p[1], TEXT_PX)
		if p[3]:
			var tw: float = text_w(p[0], p[1], TEXT_PX)
			var r := Rect2(x, 6.0, tw + TAG_PAD * 2.0, size.y - 12.0)
			draw_style_box(HudStyle.panel(HudStyle.AUTO_TAG, HudStyle.CHIP_RADIUS), r)
			text(p[0], Vector2(x + TAG_PAD, bl), p[1], TEXT_PX, p[2])
			x += r.size.x
		else:
			x = text(p[0], Vector2(x, bl), p[1], TEXT_PX, p[2])
