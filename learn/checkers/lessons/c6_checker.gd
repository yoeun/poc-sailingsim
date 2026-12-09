extends LessonChecker
## Lesson C6 Sailing skills (ticket 64): from in irons, sail away on either tack (K4's rule: |TWA|
## 60 degrees or more with 2 kn), then 60 s wing-on-wing without a break (WingOnWingChecker's
## test), tuck in reef 1 while sailing over 2 kn the whole reef change, and drop the main and
## roll the jib away (any order inside that step). Irons fails from the moment the first step
## completes (runner.rules.irons_fails). A reef tucked in with the boat at 2 kn or less does not
## tick: the hint says to keep sailing.

const OUT_TWA_DEG: float = 60.0
const OUT_KN: float = 2.0
const WING_S: float = 60.0
const REEF_KN: float = 2.0
const FURLED: float = 0.05

var _wing: WindowTimer
var _reefing: bool = false
var _reef_ok: bool = true


func _setup() -> void:
	add_step("LESSON_C6_STEP_IRONS")
	add_step("LESSON_C6_STEP_WING")
	add_step("LESSON_C6_STEP_REEF")
	add_step("LESSON_C6_STEP_STOW")
	_wing = WindowTimer.new(WING_S, 1.0)


func _tick(dt: float) -> void:
	var b: PlayerBoat = boat()
	if b == null:
		return
	var p: BoatPhysics = b.physics
	var c: BoatControls = b.controls
	match current_step():
		0:
			if absf(twa_deg()) >= OUT_TWA_DEG and stw_kn() >= OUT_KN:
				complete_step(0)
				var r: LessonRunner = runner()
				if r != null and r.rules != null:
					r.rules.irons_fails = true
		1:
			_wing.feed(WingOnWingChecker.is_wing_on_wing(p), dt)
			if _wing.done():
				complete_step(1)
		2:
			_tick_reef(c)
		3:
			if c.main_state == BoatControls.MainState.DOWN and p.jib_furl <= FURLED:
				complete_step(3)


func _tick_reef(c: BoatControls) -> void:
	var reefing_in: bool = (
		c.main_state == BoatControls.MainState.REEFING and c.reef_target() > c.reef
	)
	if reefing_in and not _reefing:
		_reef_ok = true
	if reefing_in and stw_kn() <= REEF_KN:
		if _reef_ok:
			show_hint("LESSON_C6_HINT_KEEP_SAILING")
		_reef_ok = false
	if _reefing and not reefing_in and c.reef >= 1 and _reef_ok:
		complete_step(2)
	_reefing = reefing_in
