extends QualityScript
## tack_jibe (ticket 68): 12 kn. Close-hauled on starboard 120 s; tack with 25 deg of rudder held
## until the bow is well through the wind, then close-hauled on port 90 s; bear away to TWA 150,
## 60 s; jibe, 60 s; then both sheets fully eased and the bow put at TWA 35 (luffing) to coast
## down from about 6 kn: the boat first heads up to a trimmed close reach (TWA 60, about 6 kn)
## for 40 s so the coast starts with a small turn, not a 115 deg one that would brake it.
## Markers: tack_start, tack_through, turn_end (heading within 5 deg of the new close-hauled
## course), bear_away, jibe_start, reach_start, coast_start.

const CLOSE_S: float = 120.0
const PORT_S: float = 90.0
const RUN_S: float = 60.0
const AFTER_JIBE_S: float = 60.0
const REACH_S: float = 40.0
const REACH_TWA_DEG: float = 60.0
const COAST_MAX_S: float = 150.0
const TACK_RUDDER_DEG: float = 25.0
## The rudder is held until TWA is this far short of the new close-hauled angle.
const THROUGH_MARGIN_DEG: float = 10.0
const RUN_TWA_DEG: float = 150.0
const COAST_TWA_DEG: float = 35.0
const COAST_STOP_KN: float = 1.0
## Close-hauled as ticket 04's tack test sails it (the polar's best VMG angle at 12 kn is 42).
const CLOSE_TWA_DEG: float = 43.0
const TURN_END_DEG: float = 5.0

var _step: int = 0
var _t0: float = 0.0
var _up: float = 45.0


func setup(parent: Node) -> void:
	open_water(parent, 0.0)
	_up = CLOSE_TWA_DEG
	boat.physics.heading = heading_for_twa(_up)
	boat.physics.u = Polars.speed_kn(sc.wind_kn, _up) * KN
	boat.snap_visual()
	target_heading = boat.physics.heading
	helm_on = true


func tick(t: float) -> void:
	var p: BoatPhysics = boat.physics
	match _step:
		0:  # close-hauled, starboard tack
			if t >= CLOSE_S:
				mark("tack_start")
				helm_on = false
				_step = 1
		1:  # tack: rudder held to starboard (bow toward the wind from starboard)
			set_rudder_deg(TACK_RUDDER_DEG)
			if rad_to_deg(p.twa) < -(_up - THROUGH_MARGIN_DEG):
				mark("tack_through")
				target_heading = heading_for_twa(-_up)
				helm_on = true
				_t0 = t
				_step = 2
		2:  # close-hauled, port tack
			if absf(angle_difference(p.heading, target_heading)) < deg_to_rad(TURN_END_DEG):
				mark("turn_end")
			if t - _t0 >= PORT_S:
				mark("bear_away")
				target_heading = heading_for_twa(-RUN_TWA_DEG)
				_t0 = t
				_step = 3
		3:
			if t - _t0 >= RUN_S:
				mark("jibe_start")
				target_heading = heading_for_twa(RUN_TWA_DEG)
				_t0 = t
				_step = 4
		4:
			if t - _t0 >= AFTER_JIBE_S:
				mark("reach_start")
				target_heading = heading_for_twa(REACH_TWA_DEG)
				_t0 = t
				_step = 5
		5:
			if t - _t0 >= REACH_S:
				mark("coast_start")
				main_aoa_deg = NAN
				jib_aoa_deg = NAN
				p.main_sheet = 1.0
				p.jib_sheet = 1.0
				target_heading = heading_for_twa(COAST_TWA_DEG)
				_t0 = t
				_step = 6
		6:
			if t - _t0 >= COAST_MAX_S or (t - _t0 > 20.0 and p.stw < COAST_STOP_KN * KN):
				mark("end")
				finish()
	drive()


func result() -> Dictionary:
	return {"close_hauled_twa_deg": _up, "tack_rudder_deg": TACK_RUDDER_DEG}
