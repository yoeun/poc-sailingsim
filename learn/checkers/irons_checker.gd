class_name IronsChecker
extends LogbookChecker
## Logbook rule "irons" (ticket 42, spec 34.1 K4): after being in irons (LearnMath.in_irons: STW
## under 0.5 kn and |TWA| under 35 deg) for irons_s (params, default 15 s), reach STW speed_kn
## (default 2 kn) within within_s (default 60 s) of last being in irons, steering by hand the
## whole time. Too slow, or auto-sail taking the helm, waits for the next time in irons.

const SKILL_ID: StringName = &"irons"
const DEFAULT_IRONS_S: float = 15.0
const DEFAULT_SPEED_KN: float = 2.0
const DEFAULT_WITHIN_S: float = 60.0

var irons_t: float = 0.0  # s in irons by hand
var armed: bool = false  # in irons long enough: the way out counts
var since_irons: float = 0.0  # s since last in irons (while armed)
var out_step: int = -1


func skill_id() -> StringName:
	return SKILL_ID


func _setup() -> void:
	out_step = add_step(
		"SKILL_IRONS_STEP",
		[_p(&"speed_kn", DEFAULT_SPEED_KN), roundi(_p(&"within_s", DEFAULT_WITHIN_S))]
	)


func _p(key: StringName, default: float) -> float:
	return float(params.get(key, default))


func _tick(dt: float) -> void:
	if not resolve():
		return
	if not helm_by_hand():
		irons_t = 0.0
		armed = false
		return
	if LearnMath.in_irons(physics):
		irons_t += dt
		if irons_t >= _p(&"irons_s", DEFAULT_IRONS_S) - 1e-6:
			armed = true
			since_irons = 0.0
		return
	irons_t = 0.0
	if not armed:
		return
	since_irons += dt
	if physics.stw >= _p(&"speed_kn", DEFAULT_SPEED_KN) * LearnMath.KN:
		armed = false
		complete_step(out_step)
	elif since_irons > _p(&"within_s", DEFAULT_WITHIN_S) + 1e-6:
		armed = false
