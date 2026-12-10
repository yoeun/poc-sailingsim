extends GutTest
## Issue #100: moon icons while the sun is down, and a visible edge on every HUD box at night.
## Headless runs have no pixels, so the edge test composites the style boxes' colours by hand.

const SCENE_NIGHT := Color(0.02, 0.03, 0.05)
const MIN_EDGE_LUMA_DIFF: float = 0.08
const NOON: float = 12.0 * 3600.0
const TEN_PM: float = 22.0 * 3600.0

var _saved_time: float


func before_each() -> void:
	_saved_time = Clock.game_time


func after_each() -> void:
	Clock.game_time = _saved_time


func _pill(kind: StringName) -> WeatherPill:
	var p := WeatherPill.new()
	add_child_autofree(p)
	p.kind_id = kind
	return p


func _luma(c: Color) -> float:
	return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b


func _over(top: Color, below: Color) -> Color:
	return below.lerp(Color(top, 1.0), top.a)


func test_icons_day_and_night() -> void:
	var expect_day: Dictionary = {
		&"sunny": &"sunny", &"partly_cloudy": &"partly_cloudy", &"cloudy": &"cloudy"
	}
	var expect_night: Dictionary = {
		&"sunny": &"moon", &"partly_cloudy": &"partly_cloudy_moon", &"cloudy": &"cloudy"
	}
	for k: StringName in expect_day:
		Clock.game_time = NOON
		assert_eq(_pill(k).shown_icon(), expect_day[k], "%s at 12:00" % k)
		Clock.game_time = TEN_PM
		assert_eq(_pill(k).shown_icon(), expect_night[k], "%s at 22:00" % k)
	for k: StringName in [&"rain", &"stormy", &"hurricane"]:
		Clock.game_time = TEN_PM
		assert_eq(_pill(k).shown_icon(), k, "%s unchanged at night" % k)


func test_icon_flips_at_sunset_and_sunrise() -> void:
	var p: WeatherPill = _pill(&"sunny")
	var sunset: float = SunCalc.next_event_game_time(NOON, &"sunset")
	Clock.game_time = sunset - 60.0
	assert_eq(p.shown_icon(), &"sunny", "a minute before sunset")
	Clock.game_time = sunset + 60.0
	assert_eq(p.shown_icon(), &"moon", "a minute after sunset")
	var rise: float = SunCalc.next_event_game_time(sunset, &"sunrise")
	Clock.game_time = rise - 60.0
	assert_eq(p.shown_icon(), &"moon", "a minute before sunrise")
	Clock.game_time = rise + 60.0
	assert_eq(p.shown_icon(), &"sunny", "a minute after sunrise")


func test_day_boxes_have_no_edge() -> void:
	Clock.game_time = NOON
	var sb: StyleBoxFlat = HudStyle.box_panel()
	assert_eq(sb.border_width_left, 0)
	assert_same(sb, HudStyle.panel(), "day: the plain cached panel")


func test_night_edge_contrast() -> void:
	Clock.game_time = TEN_PM
	var fills: Array[Color] = [HudStyle.PANEL, HudStyle.RED]
	for fill: Color in fills:
		var sb: StyleBoxFlat = HudStyle.box_panel(fill)
		assert_eq(sb.border_width_left, HudStyle.NIGHT_EDGE_PX)
		var inside: Color = _over(fill, SCENE_NIGHT)
		var edge: Color = _over(sb.border_color, inside)
		var diff: float = _luma(edge) - _luma(SCENE_NIGHT)
		assert_gte(diff, MIN_EDGE_LUMA_DIFF, "edge vs scene for fill %s" % fill.to_html())


func test_night_boxes_use_the_edge() -> void:
	## Every box that draws its panel through box_panel() gets the edge at night.
	Clock.game_time = TEN_PM
	assert_gt(HudStyle.box_panel(HudStyle.PANEL, 16).border_color.a, 0.19)
	Clock.game_time = NOON
	assert_eq(HudStyle.box_panel(HudStyle.PANEL, 16).border_width_top, 0)
