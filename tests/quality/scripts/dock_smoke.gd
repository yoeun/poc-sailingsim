extends QualityScript
## dock_smoke (ticket 23): auto-sail from 1 nm off Palm Cay to its dock, automatic docking, cast
## off, auto-sail to Port Calder, through the gate to the cargo quay, cast off. Markers:
## zone_palm, docked_palm, cast_off_palm, gate_calder, docked_calder, cast_off_calder.
## Result: docks_completed, dock_time_s (Palm Cay zone entry to DOCKED), marina_dock_time_s
## (Port Calder: start of the docking to DOCKED), hull_contact_events.
## After the Palm Cay cast off the script motors MOTOR_OUT_M off the dock before auto-sail takes
## over again: auto-sail hoists head to wind at once, and from 60 m off Palm Cay that turn can
## reach the island's moored boats (an auto-sail limit, ticket 23 notes; not docking).
## Ticket 24: docked at Palm Cay the script accepts a mail contract to Port Calder's cargo quay
## (one of the day's offers, else one made the same way) and checks that docking there pays it:
## contract_delivered (1 = delivered), contract_pay_gap ($ between the money's rise and the
## pay due: the full pay, or half of it when late), contract_late_real_s (real seconds late; the
## route to the marina's gate ends in a beat, so auto-sail can arrive after the deadline).
## Ticket 25: with save_load on (dock_smoke_save), the run saves to a file right after the Palm
## Cay cast off, frees the World and loads the file into a new World (Game.pending_load), then
## carries on; the quality target save_load_gap compares its later markers with dock_smoke's.
## Ticket 53: the file is a save slot (SaveSlots, on disk, .tmp then rename) in a scratch folder.

const PALM: StringName = &"palm_cay_dock"
const CALDER: StringName = &"port_calder_cargo"
const START_M: float = 1852.0
const DOCKED_WAIT_S: float = 5.0
const MOTOR_OUT_M: float = 220.0
const HALF_AHEAD: int = 4  # MotorConfig.steps index (0.66)
const SLOT_DIR: String = "user://quality/dock_smoke_slots/"
const SLOT: StringName = &"slot1"

var save_load: bool = false  # dock_smoke_save.gd sets it

var _seq: DockingSequence
var _step: int = 0
var _t0: float = 0.0
var _zone_t: float = -1.0
var _gate_t: float = -1.0
var _times: Dictionary = {}
var _completed: int = 0
var _contacts: int = 0
var _contact_t: Array[float] = []
var _contract: Contract
var _money0: float = 0.0
var _delivered: bool = false
var _pay_gap: float = -1.0
var _late_real_s: float = 0.0


func setup(parent: Node) -> void:
	open_water(parent, 0.0, true)
	_seq = world.get("docking")
	var d: DockData = _seq.dock_by_id(PALM)
	var out: Vector2 = DockPath.heading_vec(deg_to_rad(d.heading_deg))
	var start: Vector2 = DockPath.approach_point(d) + out * START_M
	teleport(start, bearing(start, d.position))
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	Events.hull_contact.connect(_on_contact)
	_go(PALM)


func _on_contact(_speed: float, _hard: bool, _dmg: float) -> void:
	_contacts += 1
	_contact_t.append(snappedf(Clock.sim_time, 0.1))


func _go(id: StringName) -> void:
	if not boat.autopilot.enabled:
		boat.autopilot.toggle()
	boat.autopilot.set_destination(FullChart.dock_target(id, Vector2.ZERO), &"dock", id)


func tick(t: float) -> void:
	var p: BoatPhysics = boat.physics
	match _step:
		0:
			var d: DockData = _seq.dock_by_id(PALM)
			if _zone_t < 0.0 and p.pos.distance_to(DockPath.approach_point(d)) < DockZone.RADIUS:
				_zone_t = t
				mark("zone_palm")
			if _seq.state == DockingSequence.State.DOCKED:
				_docked(t, "palm", _zone_t)
		1, 4:
			if t - _t0 >= DOCKED_WAIT_S:
				if _step == 1 and boat.autopilot.enabled:
					boat.autopilot.toggle()  # the script motors out first
				_seq.cast_off()
				_step += 1
		2:
			if _seq.state == DockingSequence.State.NONE:
				mark("cast_off_palm")
				target_heading = p.heading
				helm_on = true
				_step = 7
				if save_load:
					_save_and_load()
		7:
			if boat.motor.state == Motor.State.RUNNING and boat.motor.step_index != HALF_AHEAD:
				boat.motor.cmd_set_step(HALF_AHEAD)
			if p.pos.distance_to(_seq.dock_by_id(PALM).position) > MOTOR_OUT_M:
				helm_on = false
				_go(CALDER)
				_step = 3
		3:
			if _gate_t < 0.0 and _seq.is_busy():
				_gate_t = t
				mark("gate_calder")
			if _seq.state == DockingSequence.State.DOCKED:
				_docked(t, "calder", _gate_t)
		5:
			if _seq.state == DockingSequence.State.NONE:
				mark("cast_off_calder")
				_step = 6
				_t0 = t
		6:
			if t - _t0 >= 10.0:
				finish()
	drive()


## Ticket 25: save to a file, then continue in a new World loaded from it.
func _save_and_load() -> void:
	SaveSlots.dir = SLOT_DIR
	var err: Error = SaveSlots.save(SLOT, SaveGame.capture(world), null)
	var d: Dictionary = SaveSlots.load_dict(SLOT)
	if err != OK or d.has("error"):
		push_error("dock_smoke_save: save or load failed: %s" % [d.get("error", err)])
		finish()
		return
	var parent: Node = world.get_parent()
	parent.remove_child(world)
	world.free()
	Game.pending_load = d
	world = (load(WORLD_SCENE) as PackedScene).instantiate()
	parent.add_child(world)
	world.set_physics_process(false)  # the runner steps it
	runner.set("world", world)
	boat = world.call("boat")
	_seq = world.get("docking")
	if _contract != null:
		var id: StringName = _contract.id
		_contract = null
		for c: Contract in Economy.main.active:
			if c.id == id:
				_contract = c
	mark("save_load")


func _docked(t: float, name: String, from_t: float) -> void:
	mark("docked_" + name)
	if name == "palm":
		_take_contract()
	elif _contract != null:
		var econ: Economy = Economy.main
		_delivered = not econ.active.has(_contract)
		var late_s: float = Clock.game_time - _contract.deadline
		var due: float = _contract.pay
		if late_s > 0.0:
			due = roundf(_contract.pay * (1.0 - econ.cfg.late_penalty))
			_late_real_s = late_s / Clock.day_rate
		_pay_gap = absf(econ.money - _money0 - due)
		mark("paid" if _delivered else "not_paid")
	_times[name] = snappedf(t - from_t, 0.1) if from_t >= 0.0 else -1.0
	_completed += 1
	var ts: TradeScreen = world.get("trade_screen")
	if ts != null and ts.is_open():
		ts.stay()
	_t0 = t
	_step += 1


## A mail contract from Palm Cay to Port Calder's cargo quay.
func _take_contract() -> void:
	var econ: Economy = Economy.main
	if econ == null:
		return
	for c: Contract in econ.offers_at(PALM):
		if c.good == &"mail" and c.to_dock == CALDER and not c.before_dark:
			_contract = c
	if _contract == null:
		var from: DockData = econ.dock(PALM)
		_contract = econ.make_contract(
			from, econ.dock(CALDER), &"mail", 10, econ.market_for_dock(from)
		)
		_contract.id = &"dock_smoke_mail"
	var why: String = econ.accept(_contract)
	if why != "":
		push_warning("dock_smoke: contract refused: " + why)
		_contract = null
		return
	_money0 = econ.money
	mark("contract")


func result() -> Dictionary:
	return {
		"contract_delivered": 1 if _delivered else 0,
		"contract_pay_gap": _pay_gap,
		"contract_late_real_s": snappedf(_late_real_s, 0.1),
		"docks_completed": _completed,
		"dock_time_s": _times.get("palm", -1.0),
		"marina_dock_time_s": _times.get("calder", -1.0),
		"hull_contact_events": _contacts,
		"hull_contact_t": _contact_t,
	}
