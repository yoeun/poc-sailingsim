extends GutTest
## Issue #109: after a cast off with auto-sail on, it motors clear (AutoClear) before it turns head
## to wind to hoist. Every dock and mooring of the default region (test_auto_clear_north: the
## Northern Sound) is cast off from for real (DockingSequence dock_now or a mooring pickup, then
## cast_off) in a steady 12 kn from four directions: no hull contact, no grounding, the main up
## within AutoConfig.hoist_limit_s, and it hoists at least clear_water_m from every contact
## shape. A dock's berths share one cast-off end (marinas: the entrance point; T-docks: off the
## T-head), so the four winds take the dock's berths in turn.

const KN: float = 0.514444
const DT: float = 1.0 / 60.0
const WORLD_SCENE: String = "res://world/world.tscn"
const WINDS_DEG: Array[float] = [0.0, 90.0, 180.0, 270.0]
const WIND_KN: float = 12.0
const AFTER_HOIST_S: float = 20.0  # keep sailing this long after the main is up
const BOW_X: float = 4.87

var region_id: StringName = &""  # "" = the default region (the index's first)

var _mode: StringName
var _clock: Dictionary
var _world: Node
var _seq: DockingSequence
var _boat: PlayerBoat
var _p: BoatPhysics
var _cfg: AutoConfig
var _contacts: int = 0
var _groundings: int = 0
var _grounded_at: String = ""


func before_all() -> void:
	_mode = Game.mode
	_clock = Clock.to_dict()
	Game.mode = &"cruise"
	InputRouter.reset()
	Waves.sea_scale = 1.0
	Clock.paused = false
	Clock.set_start(1, 10.0)
	_world = (load(WORLD_SCENE) as PackedScene).instantiate()
	var path: String = (
		RegionIndex.path_for(region_id) if region_id != &"" else RegionIndex.default_path()
	)
	_world.set("region_path", path)
	add_child(_world)
	_world.set_physics_process(false)
	_seq = _world.get("docking")
	_boat = _world.call("boat")
	_p = _boat.physics
	_cfg = _boat.autopilot.cfg
	Events.hull_contact.connect(_on_contact)
	Events.grounded.connect(_on_grounded)


func after_all() -> void:
	Events.hull_contact.disconnect(_on_contact)
	Events.grounded.disconnect(_on_grounded)
	if is_instance_valid(_world):
		_world.free()
	InputRouter.reset()
	Game.mode = _mode
	Clock.from_dict(_clock)
	Clock.paused = false


func _on_contact(_speed: float, _hard: bool, _dmg: float) -> void:
	_contacts += 1


func _on_grounded(_severity: float) -> void:
	_groundings += 1
	if _grounded_at == "":
		_grounded_at = (
			"at %s heading %.0f phase %d main %d depth %.1f"
			% [
				_p.pos.round(),
				rad_to_deg(_p.heading),
				_boat.autopilot.phase,
				_boat.controls.main_state,
				Seabed.depth(_p.pos)
			]
		)


func _step_until(cond: Callable, max_s: float) -> float:
	var t: float = 0.0
	while t < max_s:
		_world.call("sim_step", DT)
		t += DT
		if bool(cond.call()):
			return t
	return -1.0


func _wind(deg: float) -> void:
	Wind.main.set_now(deg_to_rad(deg), WIND_KN * KN, 0.0)


## Auto-sail on, no destination, every task its own.
func _auto_on() -> void:
	var ap: Autopilot = _boat.autopilot
	if ap.enabled:
		ap.toggle()
	ap.clear_destination()
	ap.toggle()


## After the cast off: the main up in time, no contact, no grounding, hoisted clear.
func _sail_away(label: String) -> void:
	var ap: Autopilot = _boat.autopilot
	_contacts = 0
	_groundings = 0
	_grounded_at = ""
	var hoist_at: Array[float] = [INF]
	var t: float = _step_until(
		func() -> bool:
			if ap.phase == Autopilot.Phase.HOIST and not _clear_active(ap) and hoist_at[0] >= INF:
				hoist_at[0] = AutoClear.nearest_shape_m(_p.pos, _cfg.clear_water_m * 2.0)
			return _boat.controls.main_state == BoatControls.MainState.UP,
		_cfg.hoist_limit_s
	)
	var why: String = (
		"phase %d main %d fuel %.1f motor %d paused %s hand %s clear %s seq %d"
		% [
			ap.phase,
			_boat.controls.main_state,
			_boat.motor.fuel_l,
			_boat.motor.state,
			ap.paused_by_sequence,
			ap.hand_tasks.keys(),
			(ap.get("_clear") as AutoClear).to_dict(),
			_seq.state
		]
	)
	assert_gt(t, 0.0, "%s: main up within %.0f s (%s)" % [label, _cfg.hoist_limit_s, why])
	_step_until(func() -> bool: return false, AFTER_HOIST_S)
	assert_eq(_contacts, 0, "%s: no hull contact" % label)
	assert_eq(_groundings, 0, "%s: no grounding %s" % [label, _grounded_at])
	assert_gte(
		hoist_at[0], _cfg.clear_water_m, "%s: turned to hoist %.0f m clear" % [label, hoist_at[0]]
	)


## Sailing on after a case, the boat can come slowly past a ball and pick it up (the pickup's own
## 2 s prompt): give the boat back before the next case.
func _free_boat() -> void:
	if _seq.is_busy():
		_seq.cancel()
		_step_until(func() -> bool: return not _seq.is_busy(), 30.0)
	if _seq.state != DockingSequence.State.NONE:
		_seq.cast_off()
		_step_until(func() -> bool: return _seq.state == DockingSequence.State.NONE, 30.0)
	assert_eq(_seq.state, DockingSequence.State.NONE, "boat free for the next case")
	(_world.get("grounding") as Grounding).reset()  # a failed case may have left it aground
	_boat.motor.fuel_l = _boat.motor.cfg.tank_l  # a hundred cast offs would empty the tank


## The crew stows the main when the sequence takes the boat; a few seconds where it glides none.
func _main_down() -> void:
	var down: Callable = func() -> bool:
		return _boat.controls.main_state == BoatControls.MainState.DOWN
	assert_gt(_step_until(down, 60.0), 0.0, "main down")


func _clear_active(ap: Autopilot) -> bool:
	return (ap.get("_clear") as AutoClear).active


func test_cast_off_from_every_dock() -> void:
	var n: int = 0
	for d: DockData in _seq.docks:
		if d.berths.is_empty():
			continue
		for k: int in WINDS_DEG.size():
			var i: int = k % d.berths.size()
			_free_boat()
			_wind(WINDS_DEG[k])
			_auto_on()
			_seq.dock_now(d, i, false)
			assert_eq(_seq.state, DockingSequence.State.DOCKED, "%s docked" % d.id)
			_main_down()
			_seq.cast_off()
			var t: float = _step_until(
				func() -> bool: return _seq.state == DockingSequence.State.NONE, 400.0
			)
			assert_gt(t, 0.0, "%s berth %d: cast off done" % [d.id, i])
			_sail_away("%s berth %d wind %03d" % [d.id, i, int(WINDS_DEG[k])])
			n += 1
	gut.p("%d dock cast offs" % n)
	assert_gt(n, 0)


func test_cast_off_from_every_mooring() -> void:
	var n: int = 0
	for ball: MarkData in _seq.pickup.balls:
		for deg: float in WINDS_DEG:
			_free_boat()
			_wind(deg)
			_auto_on()
			# Lying to the ball: the pickup's end pose, so its glide is a few centimetres.
			var into: float = deg_to_rad(deg)
			var end: Vector2 = (
				ball.position - DockPath.heading_vec(into) * (_seq.cfg.mooring_bow_off_m + BOW_X)
			)
			_p.sleeping = false
			_p.pos = end
			_p.heading = into
			_p.u = 0.0
			_p.v = 0.0
			_p.yaw_rate = 0.0
			_boat.snap_visual()
			_seq.start_mooring(ball)
			var tm: float = _step_until(
				func() -> bool: return _seq.state == DockingSequence.State.MOORED, 60.0
			)
			assert_gt(tm, 0.0, "%s moored" % ball.id)
			_main_down()
			_seq.cast_off()
			var t: float = _step_until(
				func() -> bool: return _seq.state == DockingSequence.State.NONE, 30.0
			)
			assert_gt(t, 0.0, "%s: cast off done" % ball.id)
			_sail_away("%s wind %03d" % [ball.id, int(deg)])
			n += 1
	gut.p("%d mooring cast offs" % n)
	if n == 0:
		pass_test("no mooring balls in this region")
