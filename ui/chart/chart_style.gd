class_name ChartStyle
extends RefCounted
## Nautical chart colours, fonts and sizes (#52). One look for the round depth chart, the
## full chart (#53) and the anchoring view.

## Depth bands by charted depth (below LAT): under 2 m, 2-5, 5-10, 10-20, over 20 m.
const BAND_LIMITS_M: Array[float] = [2.0, 5.0, 10.0, 20.0]
const BANDS: Array[Color] = [
	Color("#8cc6dc"), Color("#a1d1e3"), Color("#b5dbe8"), Color("#c2e0eb"), Color("#cfe6ee")
]
const LAND_SAND := Color("#f1e2b8")
const LAND_VEG := Color("#7fb27a")
const SAND_MAX_M: float = 2.0  # land under this height above MSL is drawn as sand
const COAST := Color("#5a4a30")
const COAST_PX: float = 1.5
const CONTOUR := Color(0x5d / 255.0, 0x8f / 255.0, 0xa8 / 255.0, 0.8)
const HAZARD := Color("#3d5560")  # coral and rock crosses
const HAZARD_GRID_PX: float = 12.0

const SOUNDING := Color("#33505e")
const SOUNDING_PX: int = 11
const SOUNDING_MIN_M: float = 0.3
const SOUNDING_CELLS_M: Array[float] = [60.0, 240.0, 960.0]
const SOUNDING_TARGET_PX: float = 60.0  # the level whose cell is closest to this many px is drawn
const LABEL := Color("#3a3020")
const LABEL_PX: int = 13
const LABEL_BIG_PX: int = 16
const LIGHT_TEXT_PX: int = 10
const LIGHT_TEXT_MAX_M_PER_PX: float = 6.0

const TRACK := Color(0xe0 / 255.0, 0x5a / 255.0, 0x2a / 255.0, 0.6)
const TRACK_DOT_PX: float = 1.5
const ANCHOR := Color("#6a3fa0")
const MOB := Color("#e8401c")  # #65: the crew-overboard symbol
const SWING_PX: float = 1.5
const SWING_DASH_PX: float = 6.0
const BOAT := Color("#1f2d3d")
const BOAT_OUTLINE := Color.WHITE
const BOAT_SIZE := Vector2(14.0, 22.0)

const RED := Color("#dd3333")
const GREEN := Color("#22aa22")
const MAGENTA := Color("#cc00cc")
const YELLOW := Color("#f2c81f")
const MOORING_RING := Color("#2a6fd0")
const DOCK := Color("#5a3a1e")
const INK := Color("#1a1a1a")

## Round depth chart (HUD).
const RING := Color("#1f2d3d")
const RING_PX: float = 2.0
const BADGE_PX: float = 18.0
const DEPTH_TEXT_PX: int = 20
const DEPTH_TEXT_UP_PX: float = 22.0  # depth number centre above the bottom edge

## Course line and destination badge (#53).
const COURSE := Color("#7a4fd0")
const COURSE_PX: float = 2.0
const COURSE_DASH_PX: float = 8.0
const DEST_BADGE_R: float = 10.0
## Wind streaks (#120). Pixels are view pixels.
const WIND_LINE := Color(0x2b / 255.0, 0x4a / 255.0, 0x6a / 255.0)
const STREAK_AREA_PX2: float = 1200.0  # one streak per this much chart ...
const STREAK_MAX: int = 1000  # ... up to this many
const STREAK_LIFE_S := Vector2(2.0, 5.0)  # shortest, longest
const STREAK_FADE_S: float = 0.4  # fading in, and out again
const STREAK_PX_S_PER_KN: float = 2.6  # for looks: the real speed would seem frozen
const STREAK_TAIL_S: float = 0.9  # a tail reaches back to where the head was this long ago
## The lightest air's streaks move as fast as the wind whose tail is drawn this long, so the turn of
## light air, as in an island's lee, still reads.
const STREAK_MIN_PX: float = 16.0
## When the main wind's own tail is longer than STREAK_LONG_PX, every tail is drawn shorter by one
## scale: the one that keeps of the main wind's tail only STREAK_LONG_PART of what is beyond
## STREAK_LONG_PX. All streaks are then also paler, by STREAK_LONG_FADE of what was cut. A gale's
## streaks stay longer than a breeze's without covering the soundings, and stronger wind stays
## longer and more opaque than the main wind beside it.
const STREAK_LONG_PX: float = 30.0
const STREAK_LONG_PART: float = 0.25
const STREAK_LONG_FADE: float = 0.8
## A streak in light air counts as less of one where new streaks look for room, down to this, so
## light air gets more streaks: they are short and thin, and would leave a lee looking empty.
const STREAK_LEAST_SHARE: float = 0.3
const STREAK_GRID_PX: float = 25.0  # spacing of the wind samples
## Local wind speed as a part of the main wind's: light, the same, strong, and how bold the head of a
## streak is there.
const STREAK_RATIO := Vector3(0.6, 1.0, 1.4)
const STREAK_OPACITY := Vector3(0.68, 0.86, 1.0)
const STREAK_HEAD_PX := Vector3(3.2, 4.0, 5.0)
const STREAK_END: float = 0.5  # width at the end of the tail, part of the head's
const WIND_GRID_PX: float = 70.0  # the current arrows' grid (#69)
const CURRENT_LINE := Color(0x12 / 255.0, 0x8a / 255.0, 0x8c / 255.0, 0.5)  # tidal current (#69)
## Ice (#18): the zone's scattered cells (pale ice blue, alpha 0.35), thick cells (denser, 0.6),
## its edge line and the "Ice" label. The chart has one look, day and night, so no night variant.
const ICE_FILL := Color(0.78, 0.91, 1.0, 0.35)
const ICE_THICK := Color(0.62, 0.82, 0.97, 0.6)
const ICE_EDGE := Color(0.80, 0.22, 0.20, 0.95)  # a toothed red limit, unlike the blue contours
const ICE_LABEL := Color("#2d5a78")
## Full chart cursor (#53).
const CURSOR := Color("#1f2d3d")
const CURSOR_PX: float = 28.0

static var _italic: FontVariation


static func font(kind: StringName) -> Font:
	return HudStyle.font(kind)


## Barlow Regular slanted for soundings (charts print soundings in italic).
static func italic() -> Font:
	if _italic == null:
		_italic = FontVariation.new()
		_italic.base_font = HudStyle.font(&"medium")
		_italic.variation_transform = Transform2D(
			Vector2(1.0, 0.2), Vector2(0.0, 1.0), Vector2.ZERO
		)
	return _italic


## Index into BANDS for a charted depth.
static func band(depth_m: float) -> int:
	for i: int in BAND_LIMITS_M.size():
		if depth_m < BAND_LIMITS_M[i]:
			return i
	return BAND_LIMITS_M.size()


## "4.2" under 10 m, "23" above.
static func sounding_text(depth_m: float) -> String:
	if depth_m < 10.0:
		return "%.1f" % depth_m
	return str(int(floorf(depth_m)))
