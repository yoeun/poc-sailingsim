extends GutTest
## Issue #55: Port Calder's entrance gate, the berth picker, fairway paths and the basin limit.

const KN: float = 0.514444
const DT: float = 1.0 / 60.0
const WORLD_SCENE: String = "res://world/world.tscn"

var _mode: StringName
var _clock: Dictionary
var _world: Node
var _seq: DockingSequence
var _boat: PlayerBoat
var _p: BoatPhysics
var _gate: MarinaGate
var _messages: Array[String] = []
var _fresh: Dictionary  # the World as built: each test starts from it


## One World for the file (#130); before_each restores it as built.
func before_all() -> void:
	_mode = Game.mode
	_clock = Clock.to_dict()
	_set_globals()
	_world = (load(WORLD_SCENE) as PackedScene).instantiate()
	_world.set("region_path", RegionIndex.default_path())
	add_child(_world)
	_world.set_physics_process(false)
	_seq = _world.get("docking")
	_boat = _world.call("boat")
	_p = _boat.physics
	for z: Node in _seq.zones:
		if z is MarinaGate:
			_gate = z
	_fresh = SimSnapshot.capture(_world)


func after_all() -> void:
	if is_instance_valid(_world):
		_world.free()
	InputRouter.reset()
	Game.mode = _mode
	Clock.from_dict(_clock)
	Clock.paused = false


func before_each() -> void:
	_set_globals()
	SimSnapshot.restore(_world, _fresh)
	var ts: TradeScreen = _world.get("trade_screen")
	if ts.is_open():
		ts.close()
	InputRouter.reset()
	Wind.main.set_now(deg_to_rad(75.0), 12.0 * KN, 0.0)
	_messages.clear()
	Events.message.connect(_on_message)


func after_each() -> void:
	Events.message.disconnect(_on_message)
	InputRouter.reset()


func _set_globals() -> void:
	Game.mode = &"cruise"
	InputRouter.reset()
	Clock.paused = false
	Clock.set_start(1, 10.0)


func _on_message(text: String, _kind: StringName) -> void:
	_messages.append(text)


func _place(pos: Vector2, psi: float, kn: float) -> void:
	_p.sleeping = false
	_p.pos = pos
	_p.heading = wrapf(psi, 0.0, TAU)
	_p.u = kn * KN
	_p.v = 0.0
	_p.yaw_rate = 0.0
	_p.sog = kn * KN
	_boat.controls.cmd_lower_main(50.0)
	_boat.controls.cmd_furl_all()
	_p.jib_furl = 0.0
	_boat.snap_visual()


## Just outside the gate, heading in.
func _at_gate(kn: float) -> void:
	var pos: Vector2 = _gate.gate_c + _gate.out_dir * 6.0
	_place(pos, DockPath.bearing(pos, _gate.gate_c), kn)


func _run_until(cond: Callable, max_s: float) -> float:
	var t: float = 0.0
	while t < max_s:
		_world.call("sim_step", DT)
		t += DT
		if bool(cond.call()):
			return t
	return -1.0


func _docked() -> bool:
	return _seq.state == DockingSequence.State.DOCKED


func test_picker_within_300_m() -> void:
	assert_not_null(_gate, "a gate at Port Calder")
	_place(_gate.gate_c + _gate.out_dir * 250.0, 0.0, 0.0)
	_world.call("sim_step", DT)
	assert_eq(InputRouter.context(), InputRouter.Context.MARINA_APPROACH)
	assert_eq(_seq.banner_kind(), &"picker")
	var names: Array[String] = _gate.choice_names()
	assert_eq(names, [tr("BERTH_CARGO"), tr("BERTH_FUEL"), tr("BERTH_VISITOR")] as Array[String])
	assert_eq(_gate.choice, 0, "Cargo quay by default (no economy yet)")
	InputRouter.command.emit(&"next_berth")
	assert_eq(_gate.choice, 1, "Fuel dock")
	InputRouter.command.emit(&"next_berth")
	assert_eq(_gate.choice, 2, "Visitor slip")
	InputRouter.command.emit(&"next_berth")
	assert_eq(_gate.choice, 0, "back to Cargo quay")
	InputRouter.command.emit(&"prev_berth")
	assert_eq(_gate.choice, 2)
	var hud: Hud = _world.call("hud")
	hud.docking_banner.refresh()
	assert_eq(hud.docking_banner.row_count(), 1)
	assert_string_contains(hud.docking_banner.plain_text(), tr("BERTH_VISITOR"))
	_place(_gate.gate_c + _gate.out_dir * 320.0, 0.0, 0.0)
	_world.call("sim_step", DT)
	assert_eq(InputRouter.context(), InputRouter.Context.SAILING, "beyond 300 m")


func test_crossing_at_2_kn_docks_at_the_chosen_berth() -> void:
	_gate.choice = 2
	_at_gate(2.0)
	var t0: float = _run_until(func() -> bool: return _seq.is_busy(), 10.0)
	assert_gt(t0, 0.0, "crossing below 3 kn starts docking")
	assert_eq(_seq.dock_id, &"port_calder_visitor")
	assert_eq(_seq.picker(), _gate, "the picker stays while docking")
	assert_false(_p.sleeping and _seq.path_points.is_empty())
	var t: float = _run_until(_docked, 240.0)
	assert_gt(t, 0.0, "docked")
	var b: Transform3D = _seq.dock.berths[_seq.berth_index]
	assert_lt(_p.pos.distance_to(Vector2(b.origin.x, b.origin.z)), 0.05)
	assert_eq(_seq.dock_id, &"port_calder_visitor")


func test_crossing_fast_does_not_dock() -> void:
	_at_gate(4.0)
	for i: int in 60 * 6:
		_p.u = 4.0 * KN
		_world.call("sim_step", DT)
	assert_eq(_seq.state, DockingSequence.State.NONE)


func test_changing_the_berth_mid_way_reroutes() -> void:
	_gate.choice = 0
	_at_gate(2.0)
	_run_until(func() -> bool: return _seq.is_busy(), 10.0)
	assert_eq(_seq.dock_id, &"port_calder_cargo")
	_run_until(func() -> bool: return false, 10.0)
	InputRouter.command.emit(&"next_berth")
	assert_eq(_seq.dock_id, &"port_calder_fuel", "re-routed to the fuel dock")
	var t: float = _run_until(_docked, 240.0)
	assert_gt(t, 0.0, "still arrives")
	assert_eq(_seq.dock_id, &"port_calder_fuel")


## Every free berth's approach (from just inside the gate and from the entrance point) and every
## cast off keeps 1 m clear of the contact shapes, sampled every 0.5 m.
func test_paths_keep_clear_of_contact_shapes() -> void:
	var from: Array = [
		[
			_gate.gate_c - _gate.out_dir * 2.0,
			DockPath.bearing(_gate.gate_c, _gate.gate_c - _gate.out_dir)
		],
		[_gate.entrance, DockPath.bearing(_gate.entrance, _gate.gate_c)],
	]
	for d: DockData in _gate.marina_docks:
		for i: int in _seq.free_berths(d):
			var b: Transform3D = d.berths[i]
			for f: Array in from:
				var pts: PackedVector2Array = DockPath.sample(DockPath.approach(f[0], f[1], d, b))
				assert_gt(pts.size(), 10)
				var c: float = DockPath.clearance(pts)
				assert_gte(c, 1.0, "%s berth %d approach clear (%.2f m)" % [d.id, i, c])
			var ex: PackedVector2Array = DockPath.sample(DockPath.exit(d, b))
			var astern: Curve2D = DockPath.exit_astern(d, b)
			if astern.point_count >= 2:
				ex.append_array(DockPath.sample(astern))
			var ce: float = DockPath.clearance(ex)
			assert_gte(ce, 1.0, "%s berth %d cast off clear (%.2f m)" % [d.id, i, ce])


func test_basin_speed_limit_and_no_damage() -> void:
	var m: IslandShapes.MarinaShape = _gate.marina
	var pos: Vector2 = m.world_ab(120.0, 0.0)
	var psi: float = DockPath.bearing(pos, m.world_ab(60.0, 0.0))
	_place(pos, psi, 4.0)
	for i: int in 60 * 10:
		_p.u = 4.0 * KN
		_p.heading = psi
		_world.call("sim_step", DT)
	var n: int = _messages.count(tr("MSG_BASIN_LIMIT"))
	assert_eq(n, 1, "once in 10 s")
	var hc: HullContact = _world.get("hull_contact")
	assert_false(hc.damage_enabled, "contact does no damage inside the breakwater")
	_place(_gate.entrance, 0.0, 0.0)
	_world.call("sim_step", DT)
	assert_true(hc.damage_enabled, "outside it does")


## Issue #135: motoring out of the basin with the ground boost on, the boost is 1.0 inside the
## breakwater (already on the first step after a stale value), rises without a jump and reaches
## the full 2.0 by ground_boost_fade_m past the gate.
func test_ground_boost_fades_out_of_the_basin() -> void:
	var gb: GroundBoost = _world.get("ground_boost")
	gb.on = true
	var pos: Vector2 = _gate.gate_c - _gate.out_dir * 15.0
	var psi: float = DockPath.bearing(pos, _gate.gate_c)
	_place(pos, psi, 3.0)
	_p.boost = 2.0  # stale, as after a load
	_world.call("sim_step", DT)
	assert_true(_gate.in_basin, "starts inside the breakwater")
	assert_eq(_p.boost, 1.0, "1.0 from the first step in the basin")
	assert_almost_eq(_p.pos.distance_to(pos), 3.0 * KN * DT, 1e-3, "an unboosted first step")
	var fade_m: float = Clock.config.ground_boost_fade_m
	var last: float = 1.0
	var jump: float = 0.0
	var boosted_in_basin: bool = false
	var dropped: bool = false
	var t: float = 0.0
	while t < 120.0 and _p.pos.distance_to(_gate.gate_c) < fade_m + 20.0:
		_p.u = 5.0 * KN
		_p.heading = psi
		_world.call("sim_step", 0.1)
		t += 0.1
		boosted_in_basin = boosted_in_basin or (_gate.in_basin and _p.boost != 1.0)
		dropped = dropped or _p.boost < last - 1e-9
		jump = maxf(jump, absf(_p.boost - last))
		last = _p.boost
	gb.on = false
	gut.p("out %.0f m from the gate after %.1f s, largest step %.4f" % [fade_m + 20.0, t, jump])
	assert_false(boosted_in_basin, "1.0 inside the breakwater")
	assert_false(dropped, "never drops on the way out")
	assert_eq(last, Clock.config.ground_boost, "the full boost past the fade")
	assert_lt(jump, 0.03, "no jump")
