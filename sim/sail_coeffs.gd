class_name SailCoeffs
extends RefCounted
## Sail lift and profile drag against angle of attack. Breakpoints are in degrees.

const LUFF_DEG: float = 4.0
const ATTACHED_DEG: float = 20.0
const STALL_DEG: float = 30.0
const LUFF_CL_SHARE: float = 0.25
const CD_LUFF: float = 0.08
const CD_ATTACHED: float = 0.03
const STALL_CL: float = 1.05
const STALL_CD: float = 1.25
const BACKED_CL_SHARE: float = 0.5


## Vector2(C_L, C_Dp) for angle of attack alpha (rad). Negative alpha = backed.
static func cl_cd(alpha_rad: float, cl_max: float) -> Vector2:
	var a: float = rad_to_deg(alpha_rad)
	if a < 0.0:
		return Vector2(-BACKED_CL_SHARE * cl_cd(-alpha_rad, cl_max).x, CD_LUFF)
	if a < LUFF_DEG:
		return Vector2(cl_max * LUFF_CL_SHARE * a / LUFF_DEG, CD_LUFF)
	if a <= ATTACHED_DEG:
		var cl: float = (
			cl_max
			* (LUFF_CL_SHARE + (1.0 - LUFF_CL_SHARE) * (a - LUFF_DEG) / (ATTACHED_DEG - LUFF_DEG))
		)
		return Vector2(cl, CD_ATTACHED)
	var s2: float = sin(alpha_rad) * sin(alpha_rad)
	var flat: float = STALL_CL * sin(2.0 * alpha_rad)
	if a < STALL_DEG:
		var t: float = (a - ATTACHED_DEG) / (STALL_DEG - ATTACHED_DEG)
		return Vector2(lerpf(cl_max, flat, t), CD_ATTACHED + STALL_CD * s2 * t)
	return Vector2(flat, CD_ATTACHED + STALL_CD * s2)


static func is_luffing(alpha_rad: float) -> bool:
	return alpha_rad >= 0.0 and rad_to_deg(alpha_rad) < LUFF_DEG


static func is_stalled(alpha_rad: float) -> bool:
	return rad_to_deg(alpha_rad) > ATTACHED_DEG
