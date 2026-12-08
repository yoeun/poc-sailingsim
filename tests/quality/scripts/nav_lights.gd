extends QualityScript
## nav_lights (ticket 30): the boat's navigation lights at night. (1) Sailing on a beam reach
## (sidelights and stern light) for SAIL_S: stills from ahead, each beam and astern; (2) sails
## down, motoring (adds the steaming light): a still from ahead; (3) the engine backs the boat
## to a stop, the anchor goes down in ANCHOR_DEPTH_M of water and the engine stops (only the
## all-round anchor light): a still once rode is out. Markers: sailing, motoring, anchored.

const SAIL_S: float = 70.0
const MOTOR_S: float = 110.0
const ANCHOR_DEPTH_M: float = 6.0
const REACH_TWA_DEG: float = 90.0
const HALF_AHEAD: int = 4
const NEUTRAL: int = 2
const FULL_ASTERN: int = 0


func setup(parent: Node) -> void:
	open_water(parent, sc.wind_from_deg - REACH_TWA_DEG)
	target_heading = heading_for_twa(REACH_TWA_DEG)
	helm_on = true


func tick(t: float) -> void:
	if t < SAIL_S:
		if not has_mark("sailing"):
			mark("sailing")
	elif t < MOTOR_S:
		if not has_mark("motoring"):
			mark("motoring")
			boat.controls.cmd_furl_tap()
			boat.controls.main_hoist = 0.0
			boat.controls.main_state = BoatControls.MainState.DOWN
			main_aoa_deg = NAN
			jib_aoa_deg = NAN
			boat.motor.cmd_toggle()
		elif boat.motor.state == Motor.State.RUNNING and boat.motor.step_index != HALF_AHEAD:
			boat.motor.cmd_set_step(HALF_AHEAD)
	elif not has_mark("anchored"):
		# Back the engine to stop the boat, then drop the anchor and stop the engine.
		Seabed.depth_override = func(_p: Vector2) -> float: return ANCHOR_DEPTH_M
		helm_on = false
		if boat.physics.sog >= boat.anchor.cfg.max_speed_to_drop_mps * 0.5:
			boat.motor.cmd_set_step(FULL_ASTERN)
		else:
			boat.motor.cmd_set_step(NEUTRAL)
			boat.anchor.cmd_tap()
			if boat.anchor.state != Anchor.State.UP:
				boat.motor.cmd_toggle()
				mark("anchored")
	drive()
