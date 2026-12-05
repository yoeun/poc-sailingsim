extends QualityScript
## trim_sweep (ticket 68): 12 kn at TWA 60: both sails trimmed (angle of attack 15 / 14 deg)
## 60 s, over-trimmed by 15 deg 60 s, under-trimmed by 15 deg 60 s.

const TWA_DEG: float = 60.0
const PHASE_S: float = 60.0
const OFFSET_DEG: float = 15.0
const BASE_MAIN_DEG: float = 15.0
const BASE_JIB_DEG: float = 14.0


func setup(parent: Node) -> void:
	open_water(parent, 0.0)
	boat.physics.heading = heading_for_twa(TWA_DEG)
	boat.snap_visual()
	target_heading = boat.physics.heading
	# Start at speed so the first phase measures steady sailing.
	boat.physics.u = Polars.speed_kn(sc.wind_kn, TWA_DEG) * KN
	helm_on = true


func tick(t: float) -> void:
	var off: float = 0.0
	if t < PHASE_S:
		mark("trimmed")
	elif t < 2.0 * PHASE_S:
		mark("over")
		off = OFFSET_DEG
	else:
		mark("under")
		off = -OFFSET_DEG
	main_aoa_deg = BASE_MAIN_DEG + off
	jib_aoa_deg = BASE_JIB_DEG + off
	drive()


func result() -> Dictionary:
	return {"phase_s": PHASE_S, "twa_deg": TWA_DEG, "offset_deg": OFFSET_DEG}
