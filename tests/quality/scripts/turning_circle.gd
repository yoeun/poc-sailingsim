extends QualityScript
## turning_circle (ticket 68): no wind, sails down, flat water. Engine on; full ahead 40 s;
## rudder 35 deg for 60 s; straighten; once back up to 5 kn, full astern until stopped.
## Markers: full_ahead, turn_start, turn_end, astern_start, stopped.

const AHEAD_S: float = 40.0
const TURN_S: float = 60.0
const RUDDER_DEG: float = 35.0
const ASTERN_AT_KN: float = 5.0
const STOPPED_KN: float = 0.05
const AFTER_STOP_S: float = 5.0
const MAX_STRAIGHT_S: float = 90.0
const FULL_AHEAD: int = 5  # MotorConfig.steps index (1.0)
const FULL_ASTERN: int = 0  # (-1.0)

var _step: int = 0
var _t0: float = 0.0


func setup(parent: Node) -> void:
	open_water(parent, 0.0)
	boat.controls.cmd_furl_tap()
	boat.controls.main_hoist = 0.0
	boat.controls.main_state = BoatControls.MainState.DOWN
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	boat.motor.cmd_toggle()
	helm_on = true


func tick(t: float) -> void:
	var p: BoatPhysics = boat.physics
	match _step:
		0:
			if boat.motor.state == Motor.State.RUNNING:
				boat.motor.cmd_set_step(FULL_AHEAD)
				mark("full_ahead")
				_t0 = t
				_step = 1
		1:
			if t - _t0 >= AHEAD_S:
				mark("turn_start")
				helm_on = false
				_t0 = t
				_step = 2
		2:
			set_rudder_deg(RUDDER_DEG)
			if t - _t0 >= TURN_S:
				mark("turn_end")
				target_heading = p.heading
				helm_on = true
				_t0 = t
				_step = 3
		3:
			if p.stw >= ASTERN_AT_KN * KN or t - _t0 >= MAX_STRAIGHT_S:
				mark("astern_start")
				boat.motor.cmd_set_step(FULL_ASTERN)
				_step = 4
		4:
			if p.stw <= STOPPED_KN * KN:
				mark("stopped")
				boat.motor.cmd_set_step(2)
				_t0 = t
				_step = 5
		5:
			if t - _t0 >= AFTER_STOP_S:
				finish()
	drive()
