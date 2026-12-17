extends QualityScript
## warp_x4 (#16): auto-sail toward Palm Cay's dock from 3 km off, at ×4 time warp in the 3D
## view for 5 sim minutes (the `warp_hud` still at 2 sim minutes shows the ×4 chip next to the
## clock). At 4 sim minutes a squall is spawned ahead of the boat: warp must drop to ×1 before
## the cell's edge is within 1,200 m (warp_drop_squall 1 = it did, the drop reason squall).
## result() then builds the same start in a second World and sails it at ×1 for the ×4 run's
## steps up to the squall: warp_end_diff is the largest difference of the two end states
## (position m, heading rad, sim and game s); warp_wall_s is the ×4 run's wall time.
## Markers: start, hud, squall, end.

const PALM: StringName = &"palm_cay_dock"
const LEG_M: float = 3000.0
const BEARINGS_DEG: Array[float] = [340.0, 350.0, 330.0, 10.0, 235.0, 250.0, 220.0]
const RUN_S: float = 300.0
const HUD_S: float = 120.0
const SQUALL_S: float = 240.0
const DT: float = 1.0 / 60.0

var _warp: TimeWarp
var _start: Vector2 = Vector2.INF
var _refused: String = ""
var _wall0: int = 0
var _wall_ms: int = -1
var _at_squall: Dictionary = {}
var _squall_steps: int = 0
var _cell: SquallCell
var _drop_reason: String = ""
var _drop_edge_m: float = -1.0


func setup(parent: Node) -> void:
	_build(parent)
	_warp = world.get("time_warp") as TimeWarp
	_warp.dropped.connect(_on_dropped)
	_warp.set_factor(4)
	_refused = _warp.last_message if _warp.factor() != 4 else ""
	_wall0 = Time.get_ticks_msec()  # wall time for the report only
	mark("start")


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
	return dest + Vector2(0.0, -LEG_M)


func tick(t: float) -> void:
	if t >= HUD_S and not has_mark("hud"):
		mark("hud")
	if t >= SQUALL_S and _cell == null and _at_squall.is_empty():
		_at_squall = _state()
		_squall_steps = roundi(Clock.sim_time / DT)
		var sq: Squalls = world.get("squalls")
		var b: BoatPhysics = boat.physics
		_cell = sq.spawn_now(2000.0)
		_cell.center = b.pos + b.forward() * (1800.0 + _cell.radius)
		mark("squall")
	if t >= RUN_S and not has_mark("end"):
		_wall_ms = Time.get_ticks_msec() - _wall0
		mark("end")
		finish()


func _on_dropped(reason: StringName, _text: String) -> void:
	if _drop_reason == "":
		_drop_reason = String(reason)
		if _cell != null:
			_drop_edge_m = boat.physics.pos.distance_to(_cell.center) - _cell.radius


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
	var ok: bool = _drop_reason == "squall" and _drop_edge_m >= 1200.0
	var out: Dictionary = {
		"warp_start": [snappedf(_start.x, 0.1), snappedf(_start.y, 0.1)],
		"warp_refused": _refused,
		"warp_wall_s": float(_wall_ms) / 1000.0 if _wall_ms >= 0 else -1.0,
		"warp_drop_reason": _drop_reason,
		"warp_drop_edge_m": _drop_edge_m,
		"warp_drop_squall": 1.0 if ok else 0.0,
		"end_x4": _at_squall,
	}
	var x1: Dictionary = _run_x1()
	out["end_x1"] = x1
	var d: float = -1.0
	if not _at_squall.is_empty():
		var a: Dictionary = _at_squall
		d = Vector2(a["x"], a["z"]).distance_to(Vector2(x1["x"], x1["z"]))
		d = maxf(d, absf(angle_difference(float(a["heading"]), float(x1["heading"]))))
		d = maxf(d, absf(float(a["sim_time"]) - float(x1["sim_time"])))
		d = maxf(d, absf(float(a["game_time"]) - float(x1["game_time"])))
	out["warp_end_diff"] = d
	print(
		"WARP x4: %.2f s wall, end state diff %s, drop %s" % [out["warp_wall_s"], d, _drop_reason]
	)
	return out


## The same start sailed at ×1 for the ×4 run's steps up to the squall.
func _run_x1() -> Dictionary:
	var parent: Node = world.get_parent()
	parent.remove_child(world)
	world.free()
	_build(parent)
	world.set_physics_process(false)
	runner.set("world", world)
	for i: int in _squall_steps:
		Clock.paused = false
		world.call("sim_step", DT)
	return _state()
