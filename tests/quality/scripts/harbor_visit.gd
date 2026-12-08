extends QualityScript
## harbor_visit (tickets 18, 68): the Calder Islands region, 12 kn on the beam. The boat starts 600 m
## off Palm Cay's T-head (a HARBOR island; Port Calder at the origin is the MARINA, ticket 66)
## and auto-sail takes it in. Auto-sail cannot finish a dock approach before ticket 23 (it
## circles about 120 m off), so at 150 m the sails come down and the boat motors in at half
## throttle on a straight course to the approach point 30 m off the T-head and stops there.
## Markers: d400 and d150 (distance to the T-head), thead (stopped at the approach point).

const ISLAND: StringName = &"palm_cay"
const START_M: float = 600.0
const MOTOR_M: float = 150.0
const STOP_OFF_M: float = 30.0
const END_AFTER_S: float = 20.0
const HALF_AHEAD: int = 4  # MotorConfig.steps index (0.66)
const NEUTRAL: int = 2
const FULL_ASTERN: int = 0

var _head: Vector2
var _goal: Vector2
var _step: int = 0
var _t0: float = 0.0


func setup(parent: Node) -> void:
	open_water(parent, 0.0, true)
	var isl: Island = island(ISLAND)
	var hd: Array[Vector2] = dock_head(isl)
	_head = hd[0]
	_goal = _head + hd[1] * STOP_OFF_M
	var start: Vector2 = _head + hd[1] * START_M
	teleport(start, bearing(start, _head))
	# The wind across the approach: a beam reach in.
	var across: float = rad_to_deg(bearing(start, _head)) - 90.0
	set_wind(sc.wind_kn, across, TriangleRun.gustiness_for(sc.weather))
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	boat.autopilot.toggle()
	boat.autopilot.set_destination(_goal, &"point", &"harbor_visit")


func tick(t: float) -> void:
	var p: BoatPhysics = boat.physics
	var d: float = p.pos.distance_to(_head)
	if d <= 400.0:
		mark("d400")
	match _step:
		0:
			if d <= MOTOR_M:
				mark("d150")
				boat.autopilot.toggle()  # off: the script takes the boat
				boat.controls.cmd_furl_tap()
				p.main_sheet = 1.0
				boat.motor.cmd_toggle()
				target_heading = bearing(p.pos, _goal)
				helm_on = true
				_step = 1
		1:
			target_heading = bearing(p.pos, _goal)
			if boat.motor.state == Motor.State.RUNNING and boat.motor.step_index == NEUTRAL:
				boat.motor.cmd_set_step(HALF_AHEAD)
			if p.pos.distance_to(_goal) < 25.0:
				boat.motor.cmd_set_step(FULL_ASTERN)
				_step = 2
		2:
			if p.stw <= 0.1:
				boat.motor.cmd_set_step(NEUTRAL)
				mark("thead")
				_t0 = t
				_step = 3
		3:
			if t - _t0 >= END_AFTER_S:
				finish()
	drive()
