extends QualityScript
## tack_jibe (ticket 68): 12 kn. Close-hauled on starboard 120 s; tack with 25 deg of rudder held
## until the bow is well through the wind, then close-hauled on port 90 s; bear away to TWA 150,
## 60 s; jibe, 60 s. Close-hauled is the polar's best beat angle (45 deg at 12 kn, ticket 71).
## The coast measurement moved to its own scenario, coast.gd (8 kn, ticket 71).
## Markers: tack_start, tack_through, turn_end (heading within 5 deg of the new close-hauled
## course), bear_away, jibe_start, end.

const CLOSE_S: float = 120.0
const PORT_S: float = 90.0
const RUN_S: float = 60.0
const AFTER_JIBE_S: float = 60.0
const TACK_RUDDER_DEG: float = 25.0
## The rudder is held until TWA is this far short of the new close-hauled angle.
const THROUGH_MARGIN_DEG: float = 10.0
const RUN_TWA_DEG: float = 150.0
const TURN_END_DEG: float = 5.0

var _step: int = 0
var _t0: float = 0.0
var _up: float = 45.0


func setup(parent: Node) -> void:
	open_water(parent, 0.0)
	_up = best_upwind_twa()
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
				mark("end")
				finish()
	drive()


func result() -> Dictionary:
	return {"close_hauled_twa_deg": _up, "tack_rudder_deg": TACK_RUDDER_DEG}
