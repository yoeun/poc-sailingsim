class_name RoadBot
extends LessonBot
## Tests only (ticket 64): shared driving for the rules-of-the-road bots (K5, C12): hold the base
## course with the sails trimmed; when the running EncounterJudge makes us give way, alter 35
## degrees at once (to starboard under power, AutoTraffic's sail_give_way under sail) and hold
## it until the encounter resolves; as stand-on hold course and trim.

const ALTER_DEG: float = 35.0
const FOG_ALTER_DEG: float = 60.0

var base_deg: float = 165.0
var _alter_for: EncounterJudge = null
var _alter_h: float = 0.0


func judge() -> EncounterJudge:
	var rc := checker as RoadChecker
	return rc.judge if rc != null else null


func encounter_index() -> int:
	var rc := checker as RoadChecker
	return rc.index if rc != null else 0


## The heading the rules want now (radians).
func road_heading() -> float:
	var j: EncounterJudge = judge()
	if j == null or j.role == Colregs.Role.NONE and not j.force_give_way or not j.is_give_way():
		_alter_for = null
		return deg_to_rad(base_deg)
	if _alter_for != j:
		_alter_for = j
		_alter_h = give_way_heading(j)
	return _alter_h


func give_way_heading(j: EncounterJudge) -> float:
	var h: float = deg_to_rad(base_deg)
	var deg: float = FOG_ALTER_DEG if j.force_give_way else ALTER_DEG  # slow in fog: turn more
	if motor.state == Motor.State.RUNNING or j.force_give_way:  # fog (Rule 19): to starboard
		return wrapf(h + deg_to_rad(deg), 0.0, TAU)
	var rel: float = Colregs.rel_bearing_deg(p.pos, p.heading, j.other.pos)
	return AutoTraffic.sail_give_way(h, wrapf(wind_from() - h, -PI, PI), rel, deg)


## Engine on in gear at step index (or off with step < 0), one command at a time.
func engine(on_step: int) -> void:
	if not queue_empty():
		return
	if on_step >= 0:
		if motor.state == Motor.State.OFF:
			if motor.step_index != 2:
				throttle_to(2)
			else:
				cmd("engine_toggle")
		elif motor.state == Motor.State.RUNNING:
			throttle_to(on_step)
	else:
		if motor.state == Motor.State.RUNNING:
			if motor.step_index != 2:
				throttle_to(2)
			else:
				cmd("engine_toggle")
