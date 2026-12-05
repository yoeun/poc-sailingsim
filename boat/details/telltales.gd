class_name Telltales
extends RefCounted
## Telltale behaviour from a sail's angle of attack (ticket 27, refining ticket 05): both
## stream aft in the 8-18 deg groove; the windward one lifts and flutters below 6 deg; the
## leeward one stalls (droops and curls) above 22 deg. Between those bands they still stream,
## with more flutter. SailRig draws them.

enum State { STREAMING, WINDWARD_LIFTED, LEEWARD_STALLED }

const LIFT_BELOW_DEG: float = 6.0
const GROOVE_DEG := Vector2(8.0, 18.0)
const STALL_ABOVE_DEG: float = 22.0
const EDGE_FLUTTER: float = 3.0  # flutter multiplier just outside the groove


static func state(aoa_deg: float) -> State:
	if aoa_deg < LIFT_BELOW_DEG:
		return State.WINDWARD_LIFTED
	if aoa_deg > STALL_ABOVE_DEG:
		return State.LEEWARD_STALLED
	return State.STREAMING


## Flutter amplitude multiplier for streaming telltales: 1 in the groove, up to EDGE_FLUTTER
## at the lift and stall edges.
static func flutter(aoa_deg: float) -> float:
	if aoa_deg < GROOVE_DEG.x:
		return lerpf(EDGE_FLUTTER, 1.0, inverse_lerp(LIFT_BELOW_DEG, GROOVE_DEG.x, aoa_deg))
	if aoa_deg > GROOVE_DEG.y:
		return lerpf(1.0, EDGE_FLUTTER, inverse_lerp(GROOVE_DEG.y, STALL_ABOVE_DEG, aoa_deg))
	return 1.0
