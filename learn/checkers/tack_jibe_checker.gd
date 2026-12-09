class_name TackJibeChecker
extends LogbookChecker
## Logbook rule "tack_jibe" (ticket 42, spec 34.1 K3): tacks (default 4) and jibes (default 4)
## steered by hand with no crash jibe, in one session. A crash jibe is the boom crossing while the
## wind is aft of the beam with the main sheet eased more than crash_sheet (default 0.5): it
## starts both counts again (the jibe it belongs to does not count). Hears the tacked, jibed and
## boom_crossed { angular_speed, main_sheet } events (Logbook in Cruise, LessonRunner in Learn).

const SKILL_ID: StringName = &"tack_jibe"
const DEFAULT_COUNT: int = 4
const DEFAULT_CRASH_SHEET: float = 0.5
## A jibe event this close to a crash jibe (either order: the apparent wind crosses before the
## boom does) is that crash's jibe.
const CRASH_PAIR_S: float = 3.0

var tacks: int = 0
var jibes: int = 0
var crashes: int = 0
var tack_step: int = -1
var jibe_step: int = -1
var _crash_t: float = -INF


func skill_id() -> StringName:
	return SKILL_ID


func _setup() -> void:
	any_order = true
	tack_step = add_step("SKILL_TACKS_STEP", [_needed()])
	jibe_step = add_step("SKILL_JIBES_STEP", [_needed()])


func _needed() -> int:
	return int(params.get("count", DEFAULT_COUNT))


func _on_event(name: StringName, data: Dictionary) -> void:
	match name:
		&"tacked":
			if _by_hand():
				tacks += 1
		&"jibed":
			if _by_hand() and elapsed - _crash_t > CRASH_PAIR_S:
				jibes += 1
		&"boom_crossed":
			_on_boom(float(data.get("main_sheet", 0.0)))
	if tacks >= _needed() and jibes >= _needed():
		complete_step(tack_step)
		complete_step(jibe_step)


func _on_boom(main_sheet: float) -> void:
	if not resolve() or absf(physics.twa) <= PI * 0.5:
		return
	if main_sheet <= float(params.get("crash_sheet", DEFAULT_CRASH_SHEET)):
		return
	crashes += 1
	_crash_t = elapsed
	tacks = 0
	jibes = 0
	hint.emit("LEARN_FAIL_CRASH_JIBE")


func _by_hand() -> bool:
	resolve()
	return helm_by_hand()
