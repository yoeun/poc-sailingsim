class_name TideTable
extends Control
## The full chart's tide table panel (ticket 39; ticket 38 moves it into the chart tool wheel as
## "Tide table"): today's highs and lows with their game times and heights above chart datum.
## Bottom right of the chart, shown while the region has a tide.

const W: float = 220.0
const BG := Color("#10202ccc")
const PAD: float = 14.0
const TITLE_PX: int = 17
const ROW_PX: int = 15
const LINE: float = 21.0


## Whether the table has anything to show (a region with a tide).
static func wanted() -> bool:
	return TideWidget.wanted()


## [title, one row per high or low today]: "High  12:18  0.9 m".
static func lines(day: int) -> Array[String]:
	var out: Array[String] = ["%s · %s" % [tr_s("CHART_TIDE_TABLE"), tr_s("CHART_TIDE_DAY") % day]]
	for e: Dictionary in Tide.extremes(day):
		var kind: String = tr_s("CHART_TIDE_HIGH" if e["kind"] == &"high" else "CHART_TIDE_LOW")
		var hd: float = float(e["height"]) + Tide.datum()
		out.append(tr_s("CHART_TIDE_ROW") % [kind, _clock(float(e["game_time"])), hd])
	return out


static func tr_s(key: String) -> String:
	return TranslationServer.translate(key)


static func _clock(game_time: float) -> String:
	var m: int = int(floorf(fposmod(game_time / 60.0, 1440.0) + 1e-6))
	return "%02d:%02d" % [floori(m / 60.0) % 24, m % 60]


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func panel_size() -> Vector2:
	return Vector2(W, PAD * 2.0 + TITLE_PX + 6.0 + LINE * 4.0)


func _draw() -> void:
	draw_style_box(HudStyle.box_panel(BG, HudStyle.RADIUS), Rect2(Vector2.ZERO, size))
	var rows: Array[String] = lines(Clock.day())
	var y: float = PAD + TITLE_PX * 0.85
	var w: float = size.x - PAD * 2.0
	var bold: Font = HudStyle.font(&"bold")
	var reg: Font = HudStyle.font(&"medium")
	for i: int in rows.size():
		var f: Font = bold if i == 0 else reg
		var px: int = TITLE_PX if i == 0 else ROW_PX
		draw_string(f, Vector2(PAD, y), rows[i], HORIZONTAL_ALIGNMENT_LEFT, w, px, Color.WHITE)
		y += (TITLE_PX + 6.0) if i == 0 else LINE
