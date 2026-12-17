extends QualityScript
## first_person (#63, #93, #6): 12 kn close-hauled on starboard, seen from the helm. The jib is
## correctly trimmed, then under-trimmed (sheet eased 15 deg past best: AoA 14 -> -1), then
## over-trimmed (10 deg too tight: AoA 24), 20 s each after a 20 s start; the main stays
## trimmed. Then (#6's helm stills) a beam reach on starboard, 20 s, and a tack onto port
## close-hauled, 30 s, both trimmed. Markers: right, under, over, beam, port (start of each phase).

const PHASE_S: float = 20.0
const JIB_BEST_DEG: float = 14.0
const UNDER_DEG: float = 15.0
const OVER_DEG: float = 10.0
const BEAM_TWA_DEG: float = 90.0

var _up: float = 0.0


func setup(parent: Node) -> void:
	open_water(parent, 0.0)
	_up = best_upwind_twa()
	boat.physics.heading = heading_for_twa(_up)
	boat.physics.u = Polars.speed_kn(sc.wind_kn, _up) * KN
	boat.snap_visual()
	target_heading = boat.physics.heading
	helm_on = true


func tick(t: float) -> void:
	jib_aoa_deg = JIB_BEST_DEG
	if t >= PHASE_S and t < 2.0 * PHASE_S:
		mark("right")
	elif t >= 2.0 * PHASE_S and t < 3.0 * PHASE_S:
		mark("under")
		jib_aoa_deg = JIB_BEST_DEG - UNDER_DEG
	elif t >= 3.0 * PHASE_S and t < 4.0 * PHASE_S:
		mark("over")
		jib_aoa_deg = JIB_BEST_DEG + OVER_DEG
	elif t >= 4.0 * PHASE_S and t < 5.0 * PHASE_S:
		mark("beam")
		target_heading = heading_for_twa(BEAM_TWA_DEG)
	elif t >= 5.0 * PHASE_S:
		mark("port")
		target_heading = heading_for_twa(-_up)
	drive()
