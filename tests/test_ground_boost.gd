extends GutTest
## Issue #135: the ground boost. In open water a boosted boat covers twice the ground with the
## same physics, and what the screens show (speedo, plotting, the stop rules' look-ahead) agrees
## with where it really goes.

const WORLD_SCENE: String = "res://world/world.tscn"
const KN: float = 0.514444
const DT: float = 1.0 / 60.0
const OPEN_DEPTH_M: float = 50.0
const SETTLE_S: float = 15.0
const RUN_S: float = 30.0

var _world: Node
var _mode: StringName
var _seed: String
var _clock: Dictionary


func before_each() -> void:
	_mode = Game.mode
	_seed = Game.seed_text
	_clock = Clock.to_dict()
	Game.pending_load = {}


func after_each() -> void:
	if is_instance_valid(_world):
		_world.free()
	Seabed.depth_override = Callable()
	InputRouter.reset()
	Game.mode = _mode
	Game.set_seed(_seed)
	Clock.from_dict(_clock)
	Clock.paused = false
	Clock.warp_factor = 1


func test_fade() -> void:
	assert_eq(GroundBoost.fade(-5.0, 150.0, 2.0), 1.0, "inside the zone")
	assert_eq(GroundBoost.fade(0.0, 150.0, 2.0), 1.0, "at its edge")
	assert_almost_eq(GroundBoost.fade(75.0, 150.0, 2.0), 1.5, 1e-6, "half way out")
	assert_eq(GroundBoost.fade(150.0, 150.0, 2.0), 2.0, "full at the fade distance")
	assert_eq(GroundBoost.fade(900.0, 150.0, 2.0), 2.0, "and beyond")


## Open water, wind 12 kn from the east, auto-sail holding north: first unboosted, then
## boosted. The boat covers 2x the ground per second while its speed through the water, the
## forces' result, stays the same.
func test_boost_doubles_ground_and_keeps_physics() -> void:
	Game.set_seed("1234")
	Game.mode = &"cruise"
	InputRouter.reset()
	Clock.paused = false
	Clock.warp_factor = 1
	Clock.set_start(1, 10.0)
	Seabed.depth_override = func(_p: Vector2) -> float: return OPEN_DEPTH_M
	_world = (load(WORLD_SCENE) as PackedScene).instantiate()
	_world.set("region_path", "")
	_world.set("ground_boost_on", true)
	add_child(_world)
	_world.set_physics_process(false)
	TriangleRun.lock_weather(_world, &"sunny")
	Wind.main.set_now(deg_to_rad(90.0), 12.0 * KN, 0.0)
	var b: PlayerBoat = _world.call("boat")
	var p: BoatPhysics = b.physics
	var gb: GroundBoost = _world.get("ground_boost")
	assert_true(gb.on, "ground_boost_on switches it on")
	p.pos = Vector2.ZERO
	p.heading = 0.0
	p.u = 3.0
	b.snap_visual()
	b.autopilot.toggle()
	b.autopilot.clear_destination()
	gb.on = false
	_run(SETTLE_S)
	var real: Array = _run(RUN_S)
	assert_eq(p.boost, 1.0, "off: no boost")
	gb.on = true
	_world.call("sim_step", DT)
	var fc: FullChart = _world.get("full_chart")
	fc.set_tool(DrTool.new())
	var fix: Dictionary = fc.plot.add_fix(p.pos, Clock.sim_time, Clock.game_time, p.pos)
	fc.tool.press()
	var boosted: Array = _run(RUN_S)
	assert_eq(p.boost, 2.0, "open water: the full boost")
	var dr: Vector2 = fc.plot.dr_position(Clock.sim_time)
	var run: float = p.pos.distance_to(fix["p"])
	gut.p(
		(
			"DR %.1f m along, the boat %.1f m, %.1f m apart"
			% [dr.distance_to(fix["p"]), run, dr.distance_to(p.pos)]
		)
	)
	assert_almost_eq(dr.distance_to(fix["p"]), run, run * 0.03, "the DR runs as far as the boat")
	assert_lt(dr.distance_to(p.pos), run * 0.08, "and lands near it")
	var hud: Hud = _world.get_node("Hud")
	hud.speed_box.refresh()
	assert_eq(hud.speed_box.sog_text, hud.speed_box.format_kn(p.shown_sog), "the speedo")
	var reasons: StopReasons = (_world.get("time_warp") as TimeWarp).reasons
	var c: Array = reasons._corridor(Clock.config.passage_stop_shoal_m)
	assert_almost_eq(float(c[1]), Clock.config.passage_stop_shoal_m * 2.0, 1e-3, "shoals 2x ahead")
	var ratio: float = float(boosted[0]) / float(real[0])
	gut.p(
		(
			"unboosted %.1f m at %.2f kn STW, boosted %.1f m at %.2f kn STW (%.3fx)"
			% [real[0], real[1] / KN, boosted[0], boosted[1] / KN, ratio]
		)
	)
	assert_between(ratio, 1.9, 2.1, "2x the ground")
	assert_almost_eq(float(boosted[1]), float(real[1]), float(real[1]) * 0.02, "same STW")
	assert_almost_eq(p.shown_sog, 2.0 * p.sog, 1e-6, "the shown SOG is the boosted one")


## Steps for `s` seconds; returns [ground covered, mean STW].
func _run(s: float) -> Array:
	var p: BoatPhysics = (_world.call("boat") as PlayerBoat).physics
	var from: Vector2 = p.pos
	var stw: float = 0.0
	var n: int = roundi(s / DT)
	for i: int in n:
		_world.call("sim_step", DT)
		stw += p.stw
	return [p.pos.distance_to(from), stw / float(n)]
