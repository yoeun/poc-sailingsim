extends QualityScript
## first_person (tickets 33, 68): 12 kn close-hauled on starboard, seen from the helm. The jib is
## correctly trimmed, then under-trimmed (sheet eased 15 deg past best: AoA 14 -> -1), then
## over-trimmed (10 deg too tight: AoA 24), 20 s each after a 20 s start; the main stays
## trimmed. Markers: right, under, over (start of each phase).

const PHASE_S: float = 20.0
const JIB_BEST_DEG: float = 14.0
const UNDER_DEG: float = 15.0
const OVER_DEG: float = 10.0


func setup(parent: Node) -> void:
	open_water(parent, 0.0)
	var up: float = best_upwind_twa()
	boat.physics.heading = heading_for_twa(up)
	boat.physics.u = Polars.speed_kn(sc.wind_kn, up) * KN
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
	elif t >= 3.0 * PHASE_S:
		mark("over")
		jib_aoa_deg = JIB_BEST_DEG + OVER_DEG
	drive()
