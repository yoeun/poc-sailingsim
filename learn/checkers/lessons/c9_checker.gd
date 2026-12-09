extends LessonChecker
## Lesson C9 Mooring (ticket 64): pick up a mooring (the secured event with a mooring id), lie
## to it for params "lie_s" (30) still MOORED, then cast off and motor clear (CoG params
## "clear_m" (30) from that ball). Fails: a ball under the hull with SOG over 0.3 m/s ("Ran over
## the mooring ball"); the throttle out of neutral while the prop is within 2 m of a pennant
## ("Prop in gear next to the pennant: you'd wrap it").

const OVER_SOG_MPS: float = 0.3
const PROP_M: float = 2.0
const NEAR_M: float = 30.0

var _ball: MarkData
var _lie_t: float = 0.0
var _cast: bool = false


func _setup() -> void:
	add_step("LESSON_C9_STEP_PICK_UP")
	add_step("LESSON_C9_STEP_LIE", [roundi(float(params.get("lie_s", 30.0)))])
	add_step("LESSON_C9_STEP_CLEAR")


func _docking() -> ManualDocking:
	return world.get(&"manual_docking") as ManualDocking if world != null else null


func _tick(dt: float) -> void:
	var md: ManualDocking = _docking()
	var b: PlayerBoat = boat()
	if md == null or b == null:
		return
	var p: BoatPhysics = b.physics
	var in_gear: bool = absf(b.motor.lever()) > 1e-6
	for m: MarkData in md.balls:
		if m.position.distance_squared_to(p.pos) > NEAR_M * NEAR_M:
			continue
		if p.sog > OVER_SOG_MPS and md.ball_under_hull(m):
			fail_now("LESSON_C9_FAIL_OVER_BALL")
			return
		if in_gear and md.prop_near_pennant(m, PROP_M):
			fail_now("LESSON_C9_FAIL_PROP")
			return
	match current_step():
		1:
			_lie_t = _lie_t + dt if md.state == ManualDocking.State.MOORED else 0.0
			if _lie_t >= float(params.get("lie_s", 30.0)) - 1e-6:
				complete_step(1)
		2:
			if _cast and _ball != null:
				if p.pos.distance_to(_ball.position) >= float(params.get("clear_m", 30.0)):
					complete_step(2)


func _on_event(name: StringName, data: Dictionary) -> void:
	var md: ManualDocking = _docking()
	if md == null:
		return
	if name == &"secured" and current_step() == 0:
		var id := StringName(str(data.get("id", "")))
		for m: MarkData in md.balls:
			if m.id == id:
				_ball = m
				complete_step(0)
	elif name == &"cast_off" and current_step() == 2:
		_cast = true
