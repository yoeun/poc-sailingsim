class_name WingOnWingChecker
extends LogbookChecker
## Logbook rule "wing_on_wing" (ticket 42, spec 34.1 C6): hold_s (params, default 60 s) without a
## break with the jib poled out on the windward side (BoatPhysics.jib_poled, jib_side_mode on the
## wind's side) at |TWA| 150-180 deg, steering and trimming the jib by hand. Within
## DEAD_RUN_DEG of dead downwind either side counts (the wind's side flips there).

const SKILL_ID: StringName = &"wing_on_wing"
const DEFAULT_HOLD_S: float = 60.0
const MIN_TWA_DEG: float = 150.0
const DEAD_RUN_DEG: float = 175.0

var wing_step: int = -1
var _timer: WindowTimer


func skill_id() -> StringName:
	return SKILL_ID


func _setup() -> void:
	var hold: float = float(params.get("hold_s", DEFAULT_HOLD_S))
	wing_step = add_step("SKILL_WING_STEP", [roundi(hold)])
	_timer = WindowTimer.new(hold, 1.0)


## The jib is poled out to windward on a run.
static func is_wing_on_wing(p: BoatPhysics) -> bool:
	if p == null or not p.jib_poled or p.jib_side_mode == 0:
		return false
	var twa_deg: float = absf(rad_to_deg(p.twa))
	if twa_deg < MIN_TWA_DEG:
		return false
	return twa_deg >= DEAD_RUN_DEG or signi(p.jib_side_mode) == int(signf(p.twa))


func _tick(dt: float) -> void:
	if not resolve():
		return
	var ok: bool = is_wing_on_wing(physics) and helm_by_hand() and task_by_hand(&"jib")
	if not ok:
		_timer.reset()
		return
	_timer.feed(true, dt)
	if _timer.done():
		complete_step(wing_step)
