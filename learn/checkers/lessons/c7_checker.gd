extends HoveToChecker
## Lesson C7 Heaving to (ticket 64): tack with the jib held aback (L2), ease the main to 0.4 or
## more, lock the helm 15 degrees or more to windward, stay hove to for 2 minutes (HoveToChecker's
## hove_step: HelmLock.is_hove_to and under 2 kn without a break), then get going again: over 3
## kn within 60 s of unlocking the helm. Fail: a jibe while the hove-to step is current.

const KN: float = 0.514444
const EASE_SHEET: float = 0.4
const LOCK_DEG: float = 15.0
const GO_KN: float = 3.0
const GO_S: float = 60.0
const SETTLE_S: float = 1.0  # spurious wind flips while the start state settles

const BACKED_WITHIN_S: float = 5.0  # the jib shows as backed within this of the tack

var unlocked_t: float = -1.0  # seconds since the helm was unlocked in the last step, -1 = locked
var _tack_t: float = -INF


func _setup() -> void:
	add_step("LESSON_C7_STEP_TACK")
	add_step("LESSON_C7_STEP_EASE")
	add_step("LESSON_C7_STEP_LOCK")
	super()
	add_step("LESSON_C7_STEP_GO")


func _boat_node() -> PlayerBoat:
	return (
		world.call(&"boat") as PlayerBoat if world != null and world.has_method(&"boat") else null
	)


func _on_event(name: StringName, _data: Dictionary) -> void:
	var b: PlayerBoat = _boat_node()
	if b == null or elapsed < SETTLE_S:
		return
	match name:
		&"tacked":
			_tack_t = elapsed
		&"jibed":
			if current_step() == hove_step:
				fail_now("LESSON_C7_FAIL_JIBE")


func _tick(dt: float) -> void:
	var b: PlayerBoat = _boat_node()
	if b == null:
		return
	var p: BoatPhysics = b.physics
	var lock: HelmLock = b.controls.helm_lock
	match current_step():
		0:  # the jib shows as backed once the apparent wind has crossed too
			if b.controls.is_backed() and elapsed - _tack_t <= BACKED_WITHIN_S:
				complete_step(0)
		1:
			if p.main_sheet >= EASE_SHEET - 1e-4:
				complete_step(1)
		2:
			if lock.locked and lock.angle * signf(p.twa) >= deg_to_rad(LOCK_DEG) - 1e-4:
				complete_step(2)
	if current_step() == steps.size() - 1:
		if lock.locked:
			unlocked_t = -1.0
		else:
			unlocked_t = 0.0 if unlocked_t < 0.0 else unlocked_t + dt
			if p.stw > GO_KN * KN and unlocked_t <= GO_S:
				complete_step(steps.size() - 1)
	super(dt)
