extends QualityScript
## passage_x16 (ticket 55, spec M25): a 10-minute (sim) passage toward Palm Cay's dock through
## the real Passage path (the full chart open, X), at ×16 in the headless telemetry run (×8 in
## the render run, for the `passage_chart` still at the `mid` marker). The start is the first
## point LEG_M from the dock, on a bearing from the list, where a passage may start and the
## straight leg stays deeper than 10 m. After the run, result() frees the World, builds the same
## start again and sails it at ×1 for the same number of 1/60 s steps; the JSON holds both end
## states, their largest difference (end_state_diff: position m, heading rad, sim and game
## seconds), the passage's wall time (passage_wall_s) and how it ended (passage_completed 1 =
## still running at PASSAGE_S, else passage_stop names the reason).
## Markers: start, mid, end.

const PALM: StringName = &"palm_cay_dock"
const LEG_M: float = 2500.0  # ticket 100: was 3 km; still over 10 min at 6 kn
## Ticket 100: west of Palm Cay is now among the islands; the open sea to its north-north-west
## (the last four) is where a clear straight line to the dock fits.
const BEARINGS_DEG: Array[float] = [
	235.0, 250.0, 220.0, 265.0, 205.0, 190.0, 280.0, 340.0, 350.0, 330.0, 10.0
]
const PASSAGE_S: float = 600.0
const MID_S: float = 300.0
const DT: float = 1.0 / 60.0

var _passage: Passage
var _start: Vector2 = Vector2.INF
var _refused: String = ""
var _stop: String = ""
var _wall0: int = 0
var _wall_ms: int = -1
var _end: Dictionary = {}
var _steps: int = 0


func setup(parent: Node) -> void:
	_build(parent)
	_passage = world.get("passage") as Passage
	_passage.stopped.connect(func(r: StringName) -> void: _stop = String(r))
	var render: bool = str(runner.get("mode")) == "render"
	_passage.set_factor(8 if render else 16)
	(world.get("full_chart") as FullChart).open()
	_refused = _passage.can_start()
	_passage.start()
	_wall0 = Time.get_ticks_msec()  # wall time for the report only
	mark("start")


## The World, the boat at the start with auto-sail on toward Palm Cay (both runs).
func _build(parent: Node) -> void:
	open_water(parent, 0.0, true)
	var dest: Vector2 = FullChart.dock_target(PALM, Vector2.ZERO)
	if _start == Vector2.INF:
		_start = _pick_start(dest)
	teleport(_start, bearing(_start, dest))
	boat.physics.u = 3.0
	main_aoa_deg = NAN
	jib_aoa_deg = NAN
	var ap: Autopilot = boat.autopilot
	if not ap.enabled:
		ap.toggle()
	ap.set_destination(dest, &"dock", PALM)


func _pick_start(dest: Vector2) -> Vector2:
	for b: float in BEARINGS_DEG:
		var r: float = deg_to_rad(b)
		var p: Vector2 = dest + Vector2(sin(r), -cos(r)) * LEG_M
		if (
			not Passage.shallow_near(p, Clock.config.passage_stop_shoal_m)
			and min_depth(p, dest + (p - dest).normalized() * Passage.ARRIVE_M) > 10.0
		):
			return p
	return dest + Vector2(-LEG_M, 0.0)


func tick(t: float) -> void:
	if t >= MID_S and not has_mark("mid"):
		mark("mid")
	if (t >= PASSAGE_S or not _passage.active) and _end.is_empty():
		_wall_ms = Time.get_ticks_msec() - _wall0
		_steps = roundi(Clock.sim_time / DT)
		_end = _state()
		mark("end")
		finish()


func _state() -> Dictionary:
	var p: BoatPhysics = boat.physics
	return {
		"x": p.pos.x,
		"z": p.pos.y,
		"heading": p.heading,
		"sim_time": Clock.sim_time,
		"game_time": Clock.game_time,
	}


func result() -> Dictionary:
	var out: Dictionary = {
		"passage_start": [snappedf(_start.x, 0.1), snappedf(_start.y, 0.1)],
		"passage_refused": _refused,
		"passage_stop": _stop,
		"passage_completed": 1.0 if _stop == "" and _refused == "" else 0.0,
		"passage_wall_s": float(_wall_ms) / 1000.0 if _wall_ms >= 0 else -1.0,
		"passage_steps": _steps,
		"end_x16": _end,
	}
	var x1: Dictionary = _run_x1()
	out["end_x1"] = x1
	var d: float = -1.0
	if not _end.is_empty():
		var dp: float = Vector2(_end["x"], _end["z"]).distance_to(Vector2(x1["x"], x1["z"]))
		d = maxf(dp, absf(angle_difference(float(_end["heading"]), float(x1["heading"]))))
		d = maxf(d, absf(float(_end["sim_time"]) - float(x1["sim_time"])))
		d = maxf(d, absf(float(_end["game_time"]) - float(x1["game_time"])))
	out["end_state_diff"] = d
	print(
		(
			"PASSAGE x16: %.2f s wall for %d steps, end state diff %s"
			% [out["passage_wall_s"], _steps, d]
		)
	)
	return out


## The same start sailed at ×1 (no passage) for the ×16 run's number of steps.
func _run_x1() -> Dictionary:
	var parent: Node = world.get_parent()
	parent.remove_child(world)
	world.free()
	_build(parent)
	world.set_physics_process(false)
	runner.set("world", world)
	for i: int in _steps:
		Clock.paused = false
		world.call("sim_step", DT)
	return _state()
