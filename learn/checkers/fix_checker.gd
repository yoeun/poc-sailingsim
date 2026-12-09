class_name FixChecker
extends SkillChecker
## Logbook rule "fix" (ticket 38; spec section 25 lists chart plotting as a skill, the proposed
## rule): plot a two-bearing fix within MAX_ERROR_M (params "max_error_m", default 100 m) of the
## boat's true position at the time of the second bearing. Hears Events.fix_plotted (FixTool,
## through PlotLayer.add_fix) as the event fix_plotted { fix_p, true_p }; the Logbook (ticket
## 42) forwards it in Cruise (mode logbook: the pass ticks LearnProgress "fix"), LessonRunner in
## Learn (C3/C4, ticket 64: fix_step completes). A fix further out shows a hint and the checker
## keeps waiting.

const SKILL_ID: StringName = &"fix"
const MAX_ERROR_M: float = 100.0

var fix_step: int = -1
var last_error_m: float = INF  # the newest fix's distance from the truth (tests, hints)


func _setup() -> void:
	fix_step = add_step("SKILL_FIX_STEP", [roundi(max_error_m())])


func max_error_m() -> float:
	return float(params.get("max_error_m", MAX_ERROR_M))


func _on_event(name: StringName, data: Dictionary) -> void:
	if name != &"fix_plotted":
		return
	var p: Vector2 = data.get("fix_p", Vector2.INF)
	var t: Vector2 = data.get("true_p", Vector2.ZERO)
	on_fix(p, t)


## A fix plotted at fix_p while the boat was at true_p.
func on_fix(fix_p: Vector2, true_p: Vector2) -> void:
	if result != Result.RUNNING:
		return
	last_error_m = fix_p.distance_to(true_p)
	if last_error_m > max_error_m():
		hint.emit("SKILL_FIX_OFF")
		return
	if mode == &"logbook":
		LearnProgress.tick_skill(SKILL_ID)
	complete_step(fix_step)
