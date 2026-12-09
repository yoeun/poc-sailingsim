class_name PointsOfSailChecker
extends LogbookChecker
## Logbook rule "points_of_sail" (ticket 42, spec 34.1 K2): hold close-hauled (TWA 40-55 deg),
## close reach (55-80), beam reach (80-100), broad reach (100-150) and run (150-180) for hold_s
## (params, default 30 s) each, by hand, with the trim held: both sails' angle of attack within 5
## deg of best (LearnMath.trim_ok) for trim_fraction (default 80%) of the window. The points may
## come in any order, all in one session (the checker lives as long as the World). Leaving the
## band, or handing the helm or the sheets to auto-sail, starts that point's 30 s again.

const SKILL_ID: StringName = &"points_of_sail"
const DEFAULT_HOLD_S: float = 30.0
const DEFAULT_TRIM_FRACTION: float = 0.8
const POINTS: Array[StringName] = [
	&"close_hauled", &"close_reach", &"beam_reach", &"broad_reach", &"run"
]
const POINT_KEYS: Dictionary = {
	&"close_hauled": "HUD_CLOSE_HAULED",
	&"close_reach": "HUD_CLOSE_REACH",
	&"beam_reach": "HUD_BEAM_REACH",
	&"broad_reach": "HUD_BROAD_REACH",
	&"run": "HUD_RUNNING",
}

var point_steps: Dictionary = {}  # point -> step index
var point: StringName = &""  # the point being held now (&"" = none counts)
var _timer: WindowTimer


func skill_id() -> StringName:
	return SKILL_ID


func _setup() -> void:
	any_order = true
	var hold: int = roundi(_hold_s())
	for pt: StringName in POINTS:
		var name: String = TranslationServer.translate(String(POINT_KEYS[pt]))
		point_steps[pt] = add_step("SKILL_POINT_STEP", [name, hold])


func _hold_s() -> float:
	return float(params.get("hold_s", DEFAULT_HOLD_S))


func _tick(dt: float) -> void:
	if not resolve():
		return
	var pt: StringName = LearnMath.point_of_sail(rad_to_deg(physics.twa))
	if not (helm_by_hand() and trim_by_hand()) or not point_steps.has(pt):
		pt = &""
	elif bool(steps[int(point_steps[pt])]["done"]):
		pt = &""
	if pt != point or _timer == null:
		point = pt
		_timer = WindowTimer.new(
			_hold_s(), float(params.get("trim_fraction", DEFAULT_TRIM_FRACTION))
		)
	if point == &"":
		return
	_timer.feed(LearnMath.trim_ok(physics, &"main") and LearnMath.trim_ok(physics, &"jib"), dt)
	if _timer.done():
		var done: StringName = point
		point = &""
		_timer = null
		complete_step(int(point_steps[done]))
