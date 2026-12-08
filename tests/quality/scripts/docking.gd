extends QualityScript
## docking (ticket 23), render scenario: the boat motors in at half ahead from 500 m off Palm
## Cay toward the dock zone (sails down, the ring ahead); on entering it the script asks for
## docking as auto-sail bound for the dock does, and the crew docks it (clip from dock_start).
## Once docked the trade screen shows, then closes (Stay docked) for a still of the fenders and
## lines; after the cast off the boat lies stopped 70 m off Port Calder's
## breakwater gate with the berth picker showing.
## Markers: r300, r120 (from the dock), dock_start, docked, stayed, gate_picker.

const PALM: StringName = &"palm_cay_dock"
const START_M: float = 500.0
const GATE_OFF_M: float = 70.0
const HALF_AHEAD: int = 4  # MotorConfig.steps index (0.66)
const NEUTRAL: int = 2

var _seq: DockingSequence
var _step: int = 0
var _t0: float = 0.0
var _ap: Vector2


func setup(parent: Node) -> void:
	open_water(parent, 0.0, true)
	_seq = world.get("docking")
	var d: DockData = _seq.dock_by_id(PALM)
	_ap = DockPath.approach_point(d)
	var out: Vector2 = DockPath.heading_vec(deg_to_rad(d.heading_deg))
	var start: Vector2 = _ap + out * START_M
	teleport(start, bearing(start, _ap))
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	boat.controls.cmd_lower_main(50.0)
	boat.controls.cmd_furl_all()
	boat.physics.jib_furl = 0.0
	boat.motor.cmd_toggle()
	helm_on = true


func tick(t: float) -> void:
	var p: BoatPhysics = boat.physics
	var m: Motor = boat.motor
	InputRouter.hide_help()  # a stray key in the render window must not cover the stills
	match _step:
		0:
			target_heading = bearing(p.pos, _ap)
			if m.state == Motor.State.RUNNING and m.step_index == NEUTRAL:
				m.cmd_set_step(HALF_AHEAD)
			if p.pos.distance_to(_seq.dock_by_id(PALM).position) <= 300.0:
				mark("r300")
			if p.pos.distance_to(_seq.dock_by_id(PALM).position) <= 120.0:
				mark("r120")
			if p.pos.distance_to(_ap) < DockZone.RADIUS:
				_seq.dock_at_best(_seq.dock_by_id(PALM))
				_step = 2
		2:
			if _seq.is_busy():
				helm_on = false
				mark("dock_start")
			if _seq.state == DockingSequence.State.DOCKED:
				mark("docked")
				_t0 = t
				_step = 3
		3:
			if t - _t0 >= 5.0:
				(world.get("trade_screen") as TradeScreen).stay()
				mark("stayed")
				_t0 = t
				_step = 4
		4:
			if t - _t0 >= 12.0:
				_seq.cast_off()
				_step = 5
		5:
			if _seq.state == DockingSequence.State.NONE:
				var gate: MarinaGate = null
				for z: Node in _seq.zones:
					if z is MarinaGate:
						gate = z
				var pos: Vector2 = gate.gate_c + gate.out_dir * GATE_OFF_M
				teleport(pos, bearing(pos, gate.gate_c))
				_t0 = t
				_step = 6
		6:
			if t - _t0 >= 12.0:
				mark("gate_picker")  # the cast off messages have gone by now
			if t - _t0 >= 24.0:
				finish()
	drive()
