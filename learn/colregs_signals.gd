class_name ColregsSignals
extends RefCounted
## Which sound signal a vessel must give (ticket 62, COLREGs Rules 34 and 35), for the Learn
## checkers (FogSignalChecker, ManoeuvreSignalChecker) and the AI boats' fog signals.

const KN: float = 0.514444
const MAKING_WAY_KN: float = 0.5  # through the water faster than this: making way


## Rule 35 for the player's boat now: &"prolonged" power-driven and making way (engine RUNNING
## and in gear, or RUNNING and STW over 0.5 kn); &"two_prolonged" power-driven, engine RUNNING,
## in neutral and STW 0.5 kn or less (underway, not making way: Rule 35(b));
## &"one_prolonged_two_short" under sail (engine not RUNNING).
static func fog_signal_for(motor: Motor, physics: BoatPhysics) -> StringName:
	if motor == null or motor.state != Motor.State.RUNNING:
		return &"one_prolonged_two_short"
	var stw_kn: float = absf(physics.stw) / KN if physics != null else 0.0
	if in_gear(motor) or stw_kn > MAKING_WAY_KN:
		return &"prolonged"
	return &"two_prolonged"


## Rule 34(a): &"three_short" for astern propulsion, else &"short" for a turn to starboard
## (turn_deg > 0) and &"two_short" to port.
static func manoeuvre_signal_for(turn_deg: float, astern: bool) -> StringName:
	if astern:
		return &"three_short"
	return &"short" if turn_deg > 0.0 else &"two_short"


## The throttle lever out of neutral.
static func in_gear(motor: Motor) -> bool:
	return motor != null and absf(motor.lever()) > 1e-6


## The engine running and in gear (power-driven for Rule 34).
static func power_driven(motor: Motor) -> bool:
	return motor != null and motor.state == Motor.State.RUNNING and in_gear(motor)


## Every Rule 35 signal a vessel under way gives (the others are Rule 34's).
static func is_fog_signal(kind: StringName) -> bool:
	return kind in [&"prolonged", &"two_prolonged", &"one_prolonged_two_short"]
