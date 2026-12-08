class_name SailCoeffs
extends RefCounted
## Sail lift and profile drag against angle of attack. Breakpoints are in degrees.
## Camber (ticket 71): a sheeted sail keeps its curved shape, so it still draws at AoA 0 and its
## zero-lift angle is negative (-camber_deg). `camber_deg` (0..ATTACHED_DEG / 2) remaps the
## attached range: AoA a >= 0 reads as a + camber_deg * (1 - a / ATTACHED_DEG)^2, so lift at
## ATTACHED_DEG and above is unchanged and a trimmed sail (AoA ~15) gains little; below AoA 0
## it reads as a + camber_deg (backed below -camber_deg). A sail free to weathervane (sheet
## slack, flogging) has no shape: pass camber_deg 0 (see camber_for_slack).
const LUFF_DEG: float = 4.0
const ATTACHED_DEG: float = 20.0
const STALL_DEG: float = 30.0
const LUFF_CL_SHARE: float = 0.25
const CD_LUFF: float = 0.08
const CD_ATTACHED: float = 0.03
const STALL_CL: float = 1.05
const STALL_CD: float = 1.25
const BACKED_CL_SHARE: float = 0.5


## Vector2(C_L, C_Dp) for angle of attack alpha (rad). Negative alpha = backed. camber_deg >= 0
## is the sail's camber shift (0 = flat or free sail).
static func cl_cd(alpha_rad: float, cl_max: float, camber_deg: float = 0.0) -> Vector2:
	var a: float = rad_to_deg(alpha_rad)
	if camber_deg > 0.0 and a < ATTACHED_DEG:
		var c: float = minf(camber_deg, 0.5 * ATTACHED_DEG)  # keeps the remap monotonic
		var k: float = 1.0 - a / ATTACHED_DEG
		a = a + c * k * k if a >= 0.0 else a + c
		alpha_rad = deg_to_rad(a)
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


## Zero-lift angle of attack (deg, <= 0) of a sail with this camber shift.
static func zero_lift_deg(camber_deg: float) -> float:
	return -minf(maxf(camber_deg, 0.0), 0.5 * ATTACHED_DEG)


## Camber (deg) a sail keeps for a sheet slack (deg: how far the sheet would let the boom or
## clew swing past the apparent wind; <= 0 = the sheet holds the sail): full camber when held,
## none (a free, weathervaning sail) once the slack reaches fade_deg.
static func camber_for_slack(camber_deg: float, slack_deg: float, fade_deg: float) -> float:
	if fade_deg <= 0.0:
		return camber_deg if slack_deg <= 0.0 else 0.0
	return camber_deg * (1.0 - clampf(slack_deg / fade_deg, 0.0, 1.0))


## Ticket 34: a sail held on the windward side (the jib held aback). The wind meets its windward
## face at window_rad, the apparent wind angle plus the sail's angle off the centreline, and
## pushes it to leeward. An inside-out sail has no suction side, so it acts as a flat plate: the
## force (the size of a leeward sail's at that angle, the attached range keeping only
## BACKED_CL_SHARE of the lift) stands normal to the sail. Lift and drag in the leeward sail's
## sense (positive lift = forward and to leeward); held a little to windward of the centreline,
## the sail pushes the bow off and holds the boat back. The plain negative-alpha branch of cl_cd
## is a sail on its own side caught aback (wind on its lee face).
static func held_backed_cl_cd(window_rad: float, cl_max: float) -> Vector2:
	var a: float = clampf(window_rad, 0.0, PI)
	var c: Vector2 = cl_cd(a, cl_max)
	if rad_to_deg(a) <= STALL_DEG:
		c.x *= BACKED_CL_SHARE
	var cn: float = c.length()
	return Vector2(cn * cos(a), cn * sin(a))
