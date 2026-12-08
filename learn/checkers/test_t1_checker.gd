extends SkillChecker
## Test lesson T1 (ticket 57, course test, debug only): the framework's own lesson and the
## template for ticket 64's. Steps: "Sail at 3 kn or more for 20 s" (STW >= 3 kn held the whole
## 20 s), then "Tack" (the tacked event; then the turn finished (|TWA| >= 30 degrees on the new
## tack) with STW back at 2 kn or more within 20 s, else "Lost all speed in the tack").
## Params: speed_kn, hold_s, after_kn, within_s.

const KN: float = 0.514444
const NEW_TACK_TWA_DEG: float = 30.0

var _timer: WindowTimer
var _tacked_at: float = -1.0
var _new_side: float = 0.0


func _setup() -> void:
	var speed: float = float(params.get("speed_kn", 3.0))
	var hold: float = float(params.get("hold_s", 20.0))
	add_step("LESSON_T1_STEP_SPEED", [speed, hold])
	add_step("LESSON_T1_STEP_TACK")
	_timer = WindowTimer.new(hold, 1.0)


func _tick(dt: float) -> void:
	var p: BoatPhysics = _physics()
	if p == null:
		return
	match current_step():
		0:
			_timer.feed(p.stw >= float(params.get("speed_kn", 3.0)) * KN, dt)
			if _timer.done():
				complete_step(0)
		1:
			if _tacked_at < 0.0:
				return
			var twa_ok: bool = (
				signf(p.twa) == _new_side and absf(rad_to_deg(p.twa)) >= NEW_TACK_TWA_DEG
			)
			if twa_ok and p.stw >= float(params.get("after_kn", 2.0)) * KN:
				complete_step(1)
			elif elapsed - _tacked_at > float(params.get("within_s", 20.0)):
				fail_now("LESSON_T1_FAIL_SPEED")


func _on_event(name: StringName, _data: Dictionary) -> void:
	if name == &"tacked" and current_step() == 1 and _tacked_at < 0.0:
		_tacked_at = elapsed
		var p: BoatPhysics = _physics()
		_new_side = signf(p.twa) if p != null else 0.0


func _physics() -> BoatPhysics:
	if world == null or not world.has_method(&"boat"):
		return null
	var b: Node = world.call(&"boat")
	return b.get(&"physics") as BoatPhysics if b != null else null
