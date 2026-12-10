extends QualityScript
## birds (tickets 28, 68): the Calder Islands region at 10:00, sunny, 10 kn. (1) The boat lies 60 m
## off Palm Cay's T-head, sails down (still "dock" at 20 s); (2) at 30 s it is moved 200 m off
## Little Cay (a booby cay), facing it (still "booby_cay" at 45 s); (3) at 50 s it motors away
## along the cay's shore, within 2 km of land, so the followers join (clip over the stern).
## Markers: at_dock, at_cay, motoring.

const DOCK_OFF_M: float = 60.0  # ticket 100: 40 m sat on the 40 m dock zone's edge and docked
const CAY: StringName = &"cay_a"
const CAY_OFF_M: float = 200.0
const CAY_AT_S: float = 30.0
const MOTOR_AT_S: float = 50.0
const FULL_AHEAD: int = 5

var _cay_heading: float = 0.0


func setup(parent: Node) -> void:
	open_water(parent, 0.0, true)
	var hd: Array[Vector2] = dock_head(island(&"palm_cay"))
	var p: Vector2 = hd[0] + hd[1] * DOCK_OFF_M
	teleport(p, bearing(p, hd[0]))
	boat.controls.cmd_furl_tap()
	boat.controls.main_hoist = 0.0
	boat.controls.main_state = BoatControls.MainState.DOWN
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	helm_on = true
	mark("at_dock")


func tick(t: float) -> void:
	if t >= CAY_AT_S and not has_mark("at_cay"):
		var cay: Island = island(CAY)
		var c: Vector2 = cay.data.position
		var from: Vector2 = c + Vector2(0.0, 1.0) * (cay.data.radius_m + CAY_OFF_M)
		teleport(from, bearing(from, c))
		_cay_heading = bearing(from, c)
		mark("at_cay")
	if t >= MOTOR_AT_S and not has_mark("motoring"):
		mark("motoring")
		boat.motor.cmd_toggle()
		target_heading = wrapf(_cay_heading + PI * 0.5, 0.0, TAU)  # along the shore
	if has_mark("motoring") and boat.motor.state == Motor.State.RUNNING:
		if boat.motor.step_index != FULL_AHEAD:
			boat.motor.cmd_set_step(FULL_AHEAD)
	drive()
