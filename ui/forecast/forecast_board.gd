class_name ForecastBoard
extends Control
## The harbour forecast board (#70, spec section 25): the next 24 game hours as 8 blocks
## of 3 game hours from the current block, each with the time range, a weather icon and name,
## the wind's compass word and arrow (where it blows to), its speed range in knots, the gusts and
## "squalls likely" for rain and worse. Title "Forecast · issued 15:00"; while a hurricane is
## announced (or in the forecast) a red top line gives its arrival and says to seek shelter.
##
## Values come only from the weather plan (WeatherPlan.forecast_step: the plan's kind or, seeded
## per block, one rung off), the weather table (each kind's wind and gustiness, tuning in
## WeatherConfig.forecast_*) and the region's afternoon sea breeze (#74); never from what
## actually happens beyond the plan.
##
## Issue #118: with big seas on each block also has its sea (the largest wave and where it comes from),
## the hurricane line its height, and a sea of SwellConfig.alert_height_m or more its own line.
##
## Two layouts: GRID (two rows of 4 cards; the trade screen's Services tab, 760 px modal) and
## LIST (8 rows on a panel; the full chart's right side). #89's Learn C11 start screen
## shows one and asks about blocks() (the same data the board draws).

enum Layout { GRID, LIST }

const BG := Color("#10202ccc")
const CARD_BG := Color("#1b3344")
const PAD: float = 14.0
const TITLE_PX: int = 17
const TEXT_PX: int = 14
const SMALL_PX: int = 13
const TITLE_H: float = 26.0
const ALERT_PX: int = 15
const ALERT_PAD: float = 6.0
const ICE_BOX := Color("#2a6a94")  # #18: the ice line's box (the hurricane line's is red)
const GAP: float = 8.0
const CARD_H: float = 106.0
const CARD_SEA_H: float = 112.0  # with the sea line (#118)
const ROW_H: float = 40.0
const LIST_W: float = 440.0
const ICON_PX: float = 30.0
const ARROW_PX: float = 12.0
const DIRS: Array[String] = [
	"DIR_N", "DIR_NE", "DIR_E", "DIR_SE", "DIR_S", "DIR_SW", "DIR_W", "DIR_NW"
]
const BREEZE_SAMPLES: int = 6
const BLOCKS: int = 8
const GRID_MIN_W: float = 600.0  # until the trade page has laid the board out
const L := HORIZONTAL_ALIGNMENT_LEFT

var layout: Layout = Layout.GRID
var panel: bool = false  # draw its own background panel (the chart); the trade modal has one
var issued_at: float = 0.0  # game time of the first block's start
var data: Array[Dictionary] = []
var alert: String = ""  # the red hurricane line, "" = none
var ice: String = ""  # #18: the ice line under it ("" = none: no ice, or brash only)


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	name = "ForecastBoard"


## 8 blocks starting at the current 3-hour block (Weather.main's plan); redraws.
func show_from(game_time: float) -> void:
	var w: Weather = Weather.main
	data = blocks(w, game_time)
	issued_at = block_start(game_time)
	alert = hurricane_line(w, data)
	ice = ice_line(IceField.main)
	var seas: String = high_seas_line(data, game_time)
	if seas != "":
		alert += ("\n" if alert != "" else "") + seas
	var want := Vector2(0.0 if layout == Layout.GRID else LIST_W, board_height())
	if custom_minimum_size != want:
		custom_minimum_size = want
		if layout == Layout.LIST:
			size = want
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and layout == Layout.GRID and not data.is_empty():
		var h: float = board_height()
		if custom_minimum_size.y != h:
			custom_minimum_size = Vector2(0.0, h)


func title() -> String:
	return tr("FORECAST_TITLE") % clock_hhmm(issued_at)


## The board's height for the current data and layout.
func board_height() -> float:
	var h: float = TITLE_H + alert_height()
	if layout == Layout.GRID:
		return h + card_height() * 2.0 + GAP
	return PAD * 2.0 + h + ROW_H * float(BLOCKS)


static func card_height() -> float:
	return CARD_SEA_H if Waves.swell != null else CARD_H


func alert_height() -> float:
	return _line_height(alert) + _line_height(ice)


## A red line's box (text, padding and the gap under it); 0 for no text.
func _line_height(text: String) -> float:
	if text == "":
		return 0.0
	var w: float = _inner_w() - ALERT_PAD * 4.0
	var f: Font = HudStyle.font(&"bold")
	var th: float = f.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, w, ALERT_PX).y
	return th + ALERT_PAD * 2.0 + GAP


# --- data (static: tests and Learn read it without a board) ---


static func block_start(game_time: float) -> float:
	var s: float = Weather.step_s()
	return floorf(game_time / s + 1e-6) * s


## The forecast's blocks: { start, end (game s), kind, wind_from_deg, speed_kn, speed_lo,
## speed_hi, gust_kn, squalls (bool) }, and sea_m (the largest wave) with big seas on (#118).
## Block 0 is the current block (the step in force, forecast
## the same way as when it was ahead); a block the plan does not hold (a locked lesson weather)
## repeats the block before it.
static func blocks(w: Weather, game_time: float, count: int = BLOCKS) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if w == null or w.plan == null:
		return out
	var s: float = Weather.step_s()
	var t0: float = block_start(game_time)
	var by_time: Dictionary = {}
	for st: Dictionary in w.plan.steps:
		by_time[roundi(float(st["at_game_time"]))] = st
	var wind0: float = w.step_wind_from_deg
	if not is_finite(wind0):
		wind0 = w.plan.prevailing_from_deg
	var prev: Dictionary = {"kind": w.target.id, "wind_from_deg": wind0}
	var since: float = w.target_since  # #118: when the block's spell of weather began
	for i in count:
		var start: float = t0 + float(i) * s
		var st: Dictionary = by_time.get(roundi(start), {})
		if st.is_empty():
			st = {"kind": prev["kind"], "wind_from_deg": prev["wind_from_deg"]}
		st = st.duplicate()
		if st["kind"] != prev["kind"]:
			since = start
		st["at_game_time"] = start
		prev = st
		var b: Dictionary = make_block(w, w.plan.forecast_step(st), s)
		if Waves.swell != null:
			var k: WeatherKind = w.kind(b["kind"])
			b["sea_m"] = Swell.kind_height(k, since, Waves.swell.seed_value)
		out.append(b)
	return out


## One block from a forecast step (kind and wind direction) of length s game seconds.
static func make_block(w: Weather, f: Dictionary, s: float) -> Dictionary:
	var cfg: WeatherConfig = w.plan.config
	var start: float = float(f["at_game_time"])
	var k: WeatherKind = w.kind(f["kind"])
	var speed: float = (k.wind_kn if k != null else 0.0) + breeze_kn(start, s)
	var gust_k: float = k.gustiness if k != null else 0.0
	return {
		"start": start,
		"end": start + s,
		"kind": f["kind"],
		"wind_from_deg": float(f["wind_from_deg"]),
		"speed_kn": speed,
		"speed_lo": maxf(0.0, speed - cfg.forecast_spread_kn),
		"speed_hi": speed + cfg.forecast_spread_kn,
		"gust_kn": speed * (1.0 + cfg.forecast_gust_factor * gust_k),
		"squalls": k != null and k.index >= cfg.forecast_squall_index,
	}


## The loaded region's afternoon sea breeze (#74) averaged over the block, in knots.
static func breeze_kn(start: float, s: float) -> float:
	var r: RegionData = RegionLoader.region()
	if r == null or r.diurnal_boost_kn <= 0.0:
		return 0.0
	var acc: float = 0.0
	for i in BREEZE_SAMPLES:
		var t: float = start + s * (float(i) + 0.5) / float(BREEZE_SAMPLES)
		acc += RegionLoader.sea_breeze(fposmod(t / 3600.0, 24.0))
	return r.diurnal_boost_kn * acc / float(BREEZE_SAMPLES)


## The red top line: the announced hurricane's arrival (Weather.warning_at), else the first
## hurricane block (so a hurricane is never on the board without it); "" when none.
static func hurricane_line(w: Weather, bl: Array[Dictionary]) -> String:
	if w == null:
		return ""
	if not bl.is_empty() and bl[0]["kind"] == WeatherPlan.HURRICANE:
		if bl[0].has("sea_m"):
			return tr_s("FORECAST_HURRICANE_NOW_SEA") % roundi(bl[0]["sea_m"])
		return tr_s("FORECAST_HURRICANE_NOW")
	var at: float = -1.0
	if w.warning_active():
		at = w.warning_at
	else:
		for b: Dictionary in bl:
			if b["kind"] == WeatherPlan.HURRICANE:
				at = float(b["start"])
				break
	if at < 0.0:
		return ""
	if Waves.swell != null:
		for st: Dictionary in Swell.planned(w, Waves.swell.seed_value):
			if absf(float(st["at"]) - at) < 1.0:
				var sea: int = roundi(st["height_m"])
				return (
					tr_s("FORECAST_HURRICANE_SEA") % [WeatherPlan.day_of(at), clock_hhmm(at), sea]
				)
	return tr_s("FORECAST_HURRICANE") % [WeatherPlan.day_of(at), clock_hhmm(at)]


## #18: the ice line, for a field with contact ice: "thick near the glacier", or, once the zone
## reaches past the inlet's mouth, "drifting out". It reads the field as it is now and never
## looks ahead (the board never peeks). "" for no field or brash only.
static func ice_line(f: IceField) -> String:
	if f == null or not f.contact_on:
		return ""
	var key: String = "FORECAST_ICE_OUT" if f.zone.beyond(0.0) else "FORECAST_ICE"
	return tr_s(key) % f.source_name()


## Issue #118: the first very high sea on the board and when it starts to build; "" when none.
static func high_seas_line(bl: Array[Dictionary], now: float) -> String:
	for i: int in bl.size():
		var h: float = float(bl[i].get("sea_m", 0.0))
		if h < Swell.cfg().alert_height_m:
			continue
		if i == 0:
			return tr_s("FORECAST_HIGH_SEAS_NOW") % roundi(h)
		var from: float = float(bl[i]["start"]) - Swell.cfg().lead_h * Swell.HOUR_S
		return tr_s("FORECAST_HIGH_SEAS") % [roundi(h), clock_hhmm(maxf(from, now))]
	return ""


## "Seas to 9 m from E" (#118); "" with big seas off.
static func sea_text(b: Dictionary) -> String:
	if not b.has("sea_m"):
		return ""
	var h: float = b["sea_m"]
	var m: String = "%.1f" % h if h < 5.0 else str(roundi(h))
	return tr_s("FORECAST_SEAS") % [m, tr_s(dir_key(float(b["wind_from_deg"])))]


## The 8-point compass word key ("DIR_NE") for a direction in degrees.
static func dir_key(deg: float) -> String:
	return DIRS[roundi(fposmod(deg, 360.0) / 45.0) % 8]


static func clock_hhmm(game_time: float) -> String:
	var m: int = int(floorf(fposmod(game_time / 60.0, 1440.0) + 1e-6))
	return "%02d:%02d" % [floori(m / 60.0) % 24, m % 60]


## "15–18" (hours of the block's start and end).
static func range_text(b: Dictionary) -> String:
	var h0: int = int(floorf(fposmod(float(b["start"]) / 3600.0, 24.0) + 1e-6))
	var h1: int = int(floorf(fposmod(float(b["end"]) / 3600.0, 24.0) + 1e-6))
	return "%02d–%02d" % [h0, h1]


static func kind_name(w: Weather, id: StringName) -> String:
	var k: WeatherKind = w.kind(id) if w != null else null
	return tr_s(k.label_key) if k != null else String(id)


static func speed_text(b: Dictionary) -> String:
	return tr_s("FORECAST_KN") % [roundi(b["speed_lo"]), roundi(b["speed_hi"])]


static func gust_text(b: Dictionary) -> String:
	return tr_s("FORECAST_GUSTS") % roundi(b["gust_kn"])


static func tr_s(key: String) -> String:
	return TranslationServer.translate(key)


# --- drawing ---


func _inner_w() -> float:
	return (LIST_W - PAD * 2.0) if layout == Layout.LIST else maxf(size.x, GRID_MIN_W)


func _draw() -> void:
	var w: Weather = Weather.main
	var o := Vector2.ZERO
	if layout == Layout.LIST:
		draw_style_box(HudStyle.box_panel(BG, HudStyle.RADIUS), Rect2(Vector2.ZERO, size))
		o = Vector2(PAD, PAD)
	elif panel:
		draw_style_box(HudStyle.box_panel(BG, HudStyle.RADIUS), Rect2(Vector2.ZERO, size))
	var iw: float = _inner_w()
	var bold: Font = HudStyle.font(&"bold")
	draw_string(bold, o + Vector2(0.0, TITLE_PX), title(), L, iw, TITLE_PX, HudStyle.TEXT)
	var y: float = o.y + TITLE_H
	y = _draw_alert(alert, HudStyle.RED, o.x, y, iw, bold)
	y = _draw_alert(ice, ICE_BOX, o.x, y, iw, bold)
	if layout == Layout.GRID:
		var cw: float = floorf((iw - GAP * 3.0) / 4.0)
		for i in data.size():
			var p := Vector2(
				o.x + float(i % 4) * (cw + GAP), y + float(floori(i / 4.0)) * (card_height() + GAP)
			)
			_draw_card(w, data[i], Rect2(p, Vector2(cw, card_height())))
	else:
		for i in data.size():
			_draw_row(w, data[i], Rect2(o.x, y + float(i) * ROW_H, iw, ROW_H), i % 2 == 0)


## One alert line in its box at (x, y); returns the y under it. Nothing is drawn for no text.
func _draw_alert(text: String, box: Color, x: float, y: float, iw: float, bold: Font) -> float:
	if text == "":
		return y
	var ah: float = _line_height(text) - GAP
	draw_style_box(HudStyle.panel(box, 8), Rect2(x, y, iw, ah))
	draw_multiline_string(
		bold,
		Vector2(x + ALERT_PAD * 2.0, y + ALERT_PAD + bold.get_ascent(ALERT_PX)),
		text,
		HORIZONTAL_ALIGNMENT_LEFT,
		iw - ALERT_PAD * 4.0,
		ALERT_PX,
		-1,
		HudStyle.TEXT
	)
	return y + ah + GAP


func _draw_card(w: Weather, b: Dictionary, r: Rect2) -> void:
	var bold: Font = HudStyle.font(&"bold")
	var med: Font = HudStyle.font(&"medium")
	var x: float = r.position.x + 10.0
	var top: float = r.position.y
	var tw: float = r.size.x - 20.0
	draw_style_box(HudStyle.panel(CARD_BG, 8), r)
	draw_string(bold, Vector2(x, top + 22.0), range_text(b), L, tw, 15, HudStyle.TEXT)
	WeatherIcons.draw(self, b["kind"], Vector2(r.end.x - 24.0, top + 20.0), ICON_PX)
	var sea: String = sea_text(b)
	var dy: float = 18.0 if sea == "" else 16.0  # line pitch: one line more with big seas on
	var ty: float = top + (44.0 if sea == "" else 40.0)
	draw_string(med, Vector2(x, ty), kind_name(w, b["kind"]), L, tw, TEXT_PX, HudStyle.TEXT)
	ty += dy + 2.0
	var dx: float = _draw_wind(b, Vector2(x, ty), TEXT_PX)
	draw_string(med, Vector2(dx + 8.0, ty), speed_text(b), L, -1, TEXT_PX, HudStyle.TEXT)
	ty += dy
	draw_string(med, Vector2(x, ty), gust_text(b), L, tw, SMALL_PX, HudStyle.MUTED)
	if sea != "":
		ty += dy
		draw_string(med, Vector2(x, ty), sea, L, tw, SMALL_PX, HudStyle.TEXT)
	if b["squalls"]:
		var sq: String = tr("FORECAST_SQUALLS")
		ty += dy - 1.0
		draw_string(bold, Vector2(x, ty), sq, L, tw, SMALL_PX, HudStyle.AMBER)


func _draw_row(w: Weather, b: Dictionary, r: Rect2, shade: bool) -> void:
	var bold: Font = HudStyle.font(&"bold")
	var med: Font = HudStyle.font(&"medium")
	if shade:
		draw_style_box(HudStyle.panel(Color(CARD_BG, 0.6), 6), r)
	var x: float = r.position.x
	var mid: float = r.position.y + r.size.y * 0.5
	var base: float = mid + 5.0
	draw_string(bold, Vector2(x + 6.0, base), range_text(b), L, 60.0, 15, HudStyle.TEXT)
	WeatherIcons.draw(self, b["kind"], Vector2(x + 86.0, mid), 26.0)
	var name_y: float = base - 7.0 if b["squalls"] else base
	draw_string(
		med, Vector2(x + 106.0, name_y), kind_name(w, b["kind"]), L, 104.0, 14, HudStyle.TEXT
	)
	if b["squalls"]:
		var sq: String = tr("FORECAST_SQUALLS")
		draw_string(bold, Vector2(x + 106.0, name_y + 15.0), sq, L, 110.0, 12, HudStyle.AMBER)
	var sea: String = sea_text(b)
	var wind_y: float = base if sea == "" else base - 7.0
	_draw_wind(b, Vector2(x + 218.0, wind_y), 14)
	draw_string(med, Vector2(x + 278.0, wind_y), speed_text(b), L, 70.0, 14, HudStyle.TEXT)
	draw_string(med, Vector2(x + 344.0, wind_y), gust_text(b), L, 70.0, 13, HudStyle.MUTED)
	if sea != "":
		draw_string(med, Vector2(x + 218.0, wind_y + 16.0), sea, L, 190.0, 12, HudStyle.TEXT)


## The compass word then an arrow pointing where the wind blows to; returns the end x.
func _draw_wind(b: Dictionary, pos: Vector2, px: int) -> float:
	var f: Font = HudStyle.font(&"bold")
	var word: String = tr(dir_key(float(b["wind_from_deg"])))
	draw_string(f, pos, word, L, -1, px, HudStyle.TRUE_WIND)
	var x: float = pos.x + f.get_string_size(word, L, -1, px).x + 4.0 + ARROW_PX * 0.5
	var c := Vector2(x, pos.y - px * 0.35)
	var to: float = deg_to_rad(float(b["wind_from_deg"]) + 180.0)
	var d := Vector2(sin(to), -cos(to))
	var tip: Vector2 = c + d * ARROW_PX * 0.5
	draw_line(c - d * ARROW_PX * 0.5, tip, HudStyle.TRUE_WIND, 2.0, true)
	var side := Vector2(-d.y, d.x)
	var head := PackedVector2Array([tip, tip - d * 5.0 + side * 3.5, tip - d * 5.0 - side * 3.5])
	draw_colored_polygon(head, HudStyle.TRUE_WIND)
	return x + ARROW_PX * 0.5
