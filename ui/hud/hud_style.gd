class_name HudStyle
extends RefCounted
## HUD colours, sizes and fonts (spec section I, ticket 11). Sizes are px at the 1280 x 800
## reference canvas and text scale 1.0.

const KN: float = 0.514444

const PANEL := Color(6.0 / 255.0, 24.0 / 255.0, 36.0 / 255.0, 0.62)
const TEXT := Color("#f2f5f7")
const MUTED := Color("#b8c7d1")
const TRUE_WIND := Color("#7fb6ff")
const APP_WIND := Color("#ffd76a")
const GREEN := Color("#9ee6a6")
const AMBER := Color("#ffd76a")
const MAIN := Color("#ff7a66")
const JIB := Color("#4fd2e0")
const DEST := Color("#8a4fd8")
const AUTO_TAG := Color("#c9a2ff")
const AUTO_TAG_TEXT := Color("#2a1450")
const RED := Color("#e0463a")
const CHIP_BG := Color("#23394a")
const CHIP_TEXT := Color("#d8e0e6")
const TRACK := Color("#23394a")
const ROSE_FACE := Color("#e8f1f5")
const ROSE_BEZEL := Color("#0b2233")
const ROSE_TICK := Color("#9fb3c0")
const NO_GO := Color(0.55, 0.56, 0.6, 0.35)
## The wind colours darkened for legibility on the rose's light face (the mockup does the same).
const TRUE_WIND_ON_FACE := Color("#2f6fd0")
const APP_WIND_ON_FACE := Color("#c98a00")
const SHADOW := Color(0.0, 0.0, 0.0, 0.55)

const RADIUS: int = 14
const CHIP_RADIUS: int = 4
const CHIP_PX: float = 10.0
const EDGE: float = 24.0  # left / right / top margin
const LEFT_BOTTOM: float = 40.0
const RIGHT_BOTTOM: float = 16.0
const ENGINE_BOTTOM: float = 24.0
const COL_W: float = 216.0
const GAP: float = 12.0
const DEPTH_CHART_PX: float = 200.0
const COMPASS_TOP: float = 16.0
const OBJECTIVE_TOP: float = 60.0
const EVENTS_TOP: float = 112.0
const REF_SIZE := Vector2(1280.0, 800.0)
## The middle third that must stay clear (x 427-853, y 160-680 at 1280 x 800).
const MIDDLE := Rect2(427.0, 160.0, 426.0, 520.0)

const FONT_DIR := "res://ui/fonts/"
const FONTS: Dictionary = {
	&"regular": "Barlow-Regular.ttf",
	&"medium": "Barlow-Medium.ttf",
	&"semibold": "Barlow-SemiBold.ttf",
	&"bold": "Barlow-Bold.ttf",
	&"num_medium": "BarlowSemiCondensed-Medium.ttf",
	&"num_semibold": "BarlowSemiCondensed-SemiBold.ttf",
	&"num": "BarlowSemiCondensed-Bold.ttf",
}

static var _fonts: Dictionary = {}
static var _panels: Dictionary = {}


## A HUD font by kind (&"regular", &"medium", &"semibold", &"bold", &"num_medium",
## &"num_semibold", &"num" = Semi Condensed Bold for numbers).
static func font(kind: StringName) -> Font:
	if _fonts.has(kind):
		return _fonts[kind]
	var f: Font = null
	if FONTS.has(kind):
		f = load(FONT_DIR + String(FONTS[kind])) as Font
	if f == null:
		f = ThemeDB.fallback_font
	_fonts[kind] = f
	return f


## A rounded panel style box (cached per colour and radius).
static func panel(color: Color = PANEL, radius: int = RADIUS) -> StyleBoxFlat:
	var key: String = "%s/%d" % [color.to_html(), radius]
	if _panels.has(key):
		return _panels[key]
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(radius)
	sb.anti_aliasing = true
	_panels[key] = sb
	return sb


## The chip text of an action's first glyph on a device ("R2", "A", "UP"), or "" if unbound.
static func chip_text(action: StringName, device: StringName) -> String:
	var names: Array[StringName] = Glyphs.names_for_action(action, device)
	if names.is_empty():
		return ""
	return glyph_label(names[0], device)


static func glyph_label(glyph: StringName, device: StringName) -> String:
	var s: String = String(glyph)
	var short: String = s.substr(s.find("_") + 1) if s.find("_") >= 0 else s
	if s.begins_with("key_"):
		return Glyphs.fallback_text(glyph)
	var xbox: bool = device == Glyphs.DEVICE_XBOX
	match short:
		"rt":
			return "RT" if xbox else "R2"
		"rb":
			return "RB" if xbox else "R1"
		"lt":
			return "LT" if xbox else "L2"
		"lb":
			return "LB" if xbox else "L1"
		"dpad_up":
			return "U"
		"dpad_down":
			return "D"
		"dpad_left":
			return "L"
		"dpad_right":
			return "R"
		"cross":
			return "×"
		"circle":
			return "○"
		"square":
			return "□"
		"triangle":
			return "△"
	return Glyphs.fallback_text(glyph)


## 2250 -> "2,250".
static func thousands(n: int) -> String:
	var s: String = str(absi(n))
	var out: String = ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out
