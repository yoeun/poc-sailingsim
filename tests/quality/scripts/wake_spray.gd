extends QualityScript
## wake_spray (tickets 27, 68): (1) flat calm, no wind, the engine at full ahead (about 6 kn)
## for 60 s: stills of the wake; (2) from 60 s, 20 kn on a beat with the sea built for it
## (Hs about 1.5 m), sails trimmed, the engine off: spray; (3) the same at night (a still with
## the game clock at 22:00). Markers: calm_motoring, beat.

const CALM_S: float = 60.0
const BEAT_KN: float = 20.0
const FULL_AHEAD: int = 5
const BEAT_TWA_DEG: float = 50.0


func setup(parent: Node) -> void:
	# Motor on the heading that will be the beat (TWA 50 to the coming wind), so the sails
	# fill when the wind arrives instead of leaving the boat head to wind in irons.
	open_water(parent, sc.wind_from_deg - BEAT_TWA_DEG)
	set_wind(0.0, sc.wind_from_deg, 0.6)
	Waves.sea_scale = Waves.cfg().sea_scale_min
	boat.controls.cmd_furl_tap()
	boat.controls.main_hoist = 0.0
	boat.controls.main_state = BoatControls.MainState.DOWN
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	boat.motor.cmd_toggle()
	helm_on = true


func tick(t: float) -> void:
	if t < CALM_S:
		if boat.motor.state == Motor.State.RUNNING and boat.motor.step_index != FULL_AHEAD:
			boat.motor.cmd_set_step(FULL_AHEAD)
			mark("calm_motoring")
	elif not has_mark("beat"):
		mark("beat")
		boat.motor.cmd_set_step(2)
		boat.motor.cmd_toggle()
		set_wind(BEAT_KN, sc.wind_from_deg, TriangleRun.gustiness_for(&"cloudy"))
		boat.controls.cmd_hoist_or_drop()
		boat.controls.cmd_furl_tap()
		main_aoa_deg = 15.0
		jib_aoa_deg = 14.0
		target_heading = heading_for_twa(BEAT_TWA_DEG)
	drive()
