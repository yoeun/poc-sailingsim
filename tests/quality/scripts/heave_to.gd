extends QualityScript
## heave_to (ticket 34): tests/test_heave_to.gd's drift test in the World, with its sea and its
## (gusty) wind. 16 kn, close-hauled on starboard with both sails trimmed, CLOSE_S; then a tack
## with full rudder and L2 held (cmd_jib_hold_backed), the jib staying on the old side (backed);
## through the wind the main goes to MAIN_SHEET and the helm is locked RUDDER_DEG to windward.
## After SETTLE_S the boat is measured for MEASURE_S: mean STW, mean |TWA|, the heading's
## largest swing from its mean, the share of the time is_hove_to held and the drift over the
## ground. The track plot shows the slow leeward drift. Markers: tack, locked, measure, end.

const CLOSE_S: float = 30.0
const MAIN_SHEET: float = 0.4  # as test_heave_to.gd's MAIN_HOVE
const RUDDER_DEG: float = 25.0  # as test_heave_to.gd's LOCK_DEG
const LOCK_TOL_DEG: float = 0.05
const SETTLE_S: float = 90.0
const MEASURE_S: float = 120.0

var _step: int = 0
var _t0: float = 0.0
var _n: int = 0
var _stw: float = 0.0
var _twa: float = 0.0
var _hove: int = 0
var _hdg: Vector2 = Vector2.ZERO  # sum of heading unit vectors (circular mean)
var _hdgs: PackedFloat32Array = PackedFloat32Array()
var _start_pos: Vector2 = Vector2.ZERO


func setup(parent: Node) -> void:
	open_water(parent, 0.0)
	var up: float = best_upwind_twa()
	boat.physics.heading = heading_for_twa(up)
	boat.physics.u = Polars.speed_kn(sc.wind_kn, up) * KN
	boat.snap_visual()
	target_heading = boat.physics.heading
	helm_on = true


func tick(t: float) -> void:
	var p: BoatPhysics = boat.physics
	var c: BoatControls = boat.controls
	match _step:
		0:
			drive()
			if t >= CLOSE_S:
				mark("tack")
				helm_on = false
				c.cmd_jib_hold_backed(true)
				_step = 1
		1:  # full rudder to starboard: the bow through the wind from starboard
			c.cmd_steer(1.0, false)
			if p.twa < 0.0:
				p.main_sheet = MAIN_SHEET
				set_rudder_deg(-RUDDER_DEG)  # to windward on port tack
				_step = 2
		2:
			if absf(rad_to_deg(p.rudder) + RUDDER_DEG) <= LOCK_TOL_DEG:
				c.input_enabled = true  # the lock is the player's (an automated sequence drops it)
				c.cmd_helm_lock()
				mark("locked")
				_t0 = t
				_step = 3
		3:
			if t - _t0 >= SETTLE_S:
				mark("measure")
				_t0 = t
				_start_pos = p.pos
				_step = 4
		4:
			_n += 1
			_stw += p.stw / KN
			_twa += absf(rad_to_deg(p.twa))
			_hdg += Vector2(cos(p.heading), sin(p.heading))
			_hdgs.append(p.heading)
			if HelmLock.is_hove_to(c, p):
				_hove += 1
			if t - _t0 >= MEASURE_S:
				mark("end")
				finish()


func result() -> Dictionary:
	var n: float = float(maxi(_n, 1))
	var mean: float = _hdg.angle()
	var dev: float = 0.0
	for h: float in _hdgs:
		dev = maxf(dev, absf(rad_to_deg(angle_difference(mean, h))))
	var drift: Vector2 = boat.physics.pos - _start_pos
	return {
		"heave_to_stw_kn": snappedf(_stw / n, 0.01),
		"heave_to_twa_deg": snappedf(_twa / n, 0.1),
		"heave_to_heading_dev_deg": snappedf(dev, 0.1),
		"heave_to_share": snappedf(float(_hove) / n, 0.001),
		"heave_to_drift_kn": snappedf(drift.length() / MEASURE_S / KN, 0.01),
	}
