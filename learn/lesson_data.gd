class_name LessonData
extends Resource
## One Learn lesson (#82): its brief, its checker and the start state of the World. Lesson
## files are data/lessons/<course>/<id>.tres; #89 writes the real ones, T1 (course test)
## is the framework's own test lesson.

@export var id: StringName  # &"K1".. &"K9", &"C1".. &"C15", &"T1"
@export var course: StringName  # &"keelboat", &"coastal", &"test"
@export var order: int  # position in its course list
@export var title_key: String  # tr key, e.g. "LESSON_K3_TITLE"
@export var brief_keys: Array[String] = []  # 2-4 paragraphs, tr keys
@export var controls_keys: Array[String] = []  # "Buttons you'll use" lines, tr keys ({action})
@export var checker: Script  # extends SkillChecker
@export var checker_params: Dictionary = {}
@export var limit_s: float = 0.0  # real seconds from Start; 0 = no limit
@export var irons_fails: bool = false  # K3, C6
## K1 (3D boat orbit), K9 and C15 (quiz only): no sailing World needed (lesson_menu_stage.tscn).
@export var menu_only: bool = false
@export var seed: String = "lesson"  # fixed, so every attempt is the same
## Issue #89: a child lesson's parent (C13's scenarios: &"C13"). Children show in a sub-list under
## their parent row (CourseData.sub_lessons); the parent passes when every child has passed.
@export var parent: StringName = &""
# start state (ignored when menu_only)
## A RegionIndex id (set in each lesson file: code never names a region id, #74);
## &"" = open water with no islands (the test course).
@export var region: StringName = &""
@export var start_pos: Vector2  # world x, z; ignored when start_berth is set
## Issue #89: a LessonSpots id (data/lessons/spots.tres): its position and heading replace
## start_pos and start_heading_deg. Ignored when start_berth is set.
@export var start_spot: StringName = &""
@export var start_heading_deg: float = 0.0
@export var start_stw_kn: float = 0.0
## "<dock_id>#<berth index>" or a mooring mark id: the boat starts secured there (#83,
## ManualDocking.place_at_berth).
@export var start_berth: StringName = &""
@export var time_of_day_h: float = 10.0
@export var weather_kind: StringName = &"sunny"
@export var fog: bool = false  # #87: starts in full fog (World.fog, FogOverlay)
@export var wind_kn: float = 12.0
## If set (not NAN), the wind comes from the start heading + this; else wind_from_deg.
@export var wind_twa_deg: float = NAN
@export var wind_from_deg: float = 90.0
@export var gustiness: float = 0.3
@export var main_state: int = 2  # BoatControls.MainState (DOWN 0, UP 2)
@export var reef: int = 0
@export var main_sheet: float = 0.4
@export var jib_furl: float = 1.0
@export var jib_sheet: float = 0.4
@export var engine_running: bool = false
@export var throttle_step: int = 2  # MotorConfig.steps index, 2 = neutral
@export var ai_traffic: bool = false  # region AI boats (#66); encounters come from checkers
@export var leg_encounters: bool = false  # #17: the leg planner runs in this lesson
@export var ice: bool = false  # #18: contact ice (bergy bits, growlers) in this lesson; none sets it
@export var big_seas: bool = false  # #118: the weather sets the wave height, as in Cruise
@export var view: StringName = &"first_person"  # or &"boat_up" (K1's orbit uses its own camera)


## The wind's true direction (degrees, from) at the start.
func start_wind_from_deg() -> float:
	if is_nan(wind_twa_deg):
		return wind_from_deg
	return fposmod(start_heading() + wind_twa_deg, 360.0)


## The start position: the spot's when start_spot is set, else start_pos.
func start_position() -> Vector2:
	return LessonSpots.pos(start_spot) if start_spot != &"" else start_pos


## The start heading (degrees): the spot's when start_spot is set, else start_heading_deg.
func start_heading() -> float:
	return LessonSpots.heading_deg(start_spot) if start_spot != &"" else start_heading_deg


## Whether this lesson can be played yet (a berth start needs #83's Secure).
func playable() -> bool:
	return start_berth == &"" or LessonData.berths_supported()


## True since #83: a boat can start secured at a berth or on a mooring (ManualDocking).
static func berths_supported() -> bool:
	return true
