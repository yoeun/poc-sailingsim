class_name TriangleRun
extends RefCounted
## One condition of the triangle course test (#44): builds a World, puts auto-sail on a
## looped route M1 -> M2 (1 nm upwind) -> M3 (1 nm west of M2) -> M1, steps it headless with
## SimRunner, applies the fail rules, and writes the 10 Hz telemetry CSV and a JSON summary.
## Used by tests/triangle.gd (all four conditions, --ci) and tests/test_triangle.gd (GUT).

const KN: float = 0.514444
const NM: float = 1852.0
const LEG3_M: float = 2619.0  # M3 -> M1, sqrt(2) nm
const WORLD_SCENE: String = "res://world/world.tscn"
const OUT_DIR: String = "res://tests/quality/out/"
const OPEN_DEPTH_M: float = 50.0
const START_HEADING_DEG: float = 45.0
## Gustiness by weather kind until #45 sets the wind from the weather plan.
const GUSTINESS: Dictionary = {
	&"sunny": 0.6,
	&"partly_cloudy": 0.8,
	&"cloudy": 0.9,
	&"stormy": 1.3,
}
const SQUALL_UPWIND_M: float = 3000.0  # where a scripted squall forms (#49)
const SQUALL_ACROSS_M: float = 500.0  # ... alternately to the left and the right of the boat
const IRONS_MAX_S: float = 15.0
const HEEL_MAX_DEG: float = 35.0
const HEEL_MAX_S: float = 3.0
const SNAP_LAP: int = 2  # snapshot in this lap (1-based) ...
const SNAP_LEG_M: float = 900.0  # ... the first time the boat is this far into leg 2
const SAVE_LOAD_TOL_M: float = 1.0
const REEF1_SHARE: float = 0.5  # 18 kn: reef 1 or more for over this share after lap 1
const REEF2_SHARE: float = 0.9  # 23 kn: reef 2 and furl <= 0.5 for this share after lap 1
const FURL_TOL: float = 0.02
const AT_M3_M: float = 100.0  # a jibe this close to M3 on leg 2 counts as "at M3"
const TACK_ZONE_DEG: float = 30.0  # turn duration: time |twa| spends inside these zones
const JIBE_ZONE_DEG: float = 160.0

var scenario: Scenario
var laps: int
var save_load: bool = true
var write_files: bool = true
var failures: PackedStringArray = PackedStringArray()
var result: Dictionary = {}
var real_s: float = 0.0

var _parent: Node
var _world: Node
var _boat: PlayerBoat
var _telemetry: Telemetry
var _marks: Array[Vector2] = []
var _polar_leg_s: Array[float] = []
var _polar_lap_s: float = 0.0
var _cfg_auto: AutoConfig
var _polar: PolarTable
# progress
var _arrivals: int = 0
var _done: bool = false
var _abort: bool = false
var _run_b: bool = false
var _lap_start_t: float = 0.0
var _leg_start_t: float = 0.0
var _lap_times: Array[float] = []
var _legs: Array[Dictionary] = []
var _leg_n: int = 0
var _leg_stw: float = 0.0
var _leg_twa: float = 0.0
var _leg_tws: float = 0.0
# events and checks
var _tacks: Array[Dictionary] = []  # {lap, leg, t}
var _jibes: Array[Dictionary] = []
var _crash_jibes: int = 0
var _groundings: int = 0  # Events.grounded emissions (#51): any one fails the run
var _contacts: int = 0  # Events.hull_contact emissions (#90): any one fails the run
var _irons_t: float = 0.0
var _irons_total: float = 0.0
var _heel_t: float = 0.0
var _max_heel: float = 0.0
var _zone: int = 0  # 0 none, 1 tack zone, 2 jibe zone
var _zone_t: float = 0.0
var _zone_sign: float = 0.0
var _tack_s: Array[float] = []
var _jibe_s: Array[float] = []
var _reef_hist: Array = []  # [t, reef, furl] on every reef change
var _last_reef: int = -1
var _after_n: int = 0
var _after_r1: int = 0
var _after_r2: int = 0
var _snap: Dictionary = {}
var _snap_arrivals: int = 0
var _prev_t: float = 0.0
var _squall_key: int = -1  # sim time / squall_every_s at the last tick


func _init(sc: Scenario, lap_count: int = -1) -> void:
	scenario = sc
	laps = lap_count if lap_count > 0 else sc.laps
	_cfg_auto = load(Autopilot.CONFIG_PATH) as AutoConfig
	var from: float = deg_to_rad(sc.wind_from_deg)
	var up := Vector2(sin(from), -cos(from))  # toward the wind
	var west: Vector2 = up.rotated(-PI * 0.5)  # 90 degrees left of upwind (west for a north wind)
	_marks = [Vector2.ZERO, up * NM, up * NM + west * NM]
	var tws: float = sc.wind_kn
	_polar = BoatTypes.get_type(sc.boat_type).polar  # issue #7: this type's table
	var best_up: float = _polar.best_upwind_twa(tws)
	var v_up: float = _polar.speed_kn(tws, best_up) * KN
	_polar_leg_s = [
		NM / (v_up * cos(deg_to_rad(best_up))),
		NM / (_polar.speed_kn(tws, 90.0) * KN),
		LEG3_M / (_polar.speed_kn(tws, 135.0) * KN),
	]
	_polar_lap_s = _polar_leg_s[0] + _polar_leg_s[1] + _polar_leg_s[2]


## Issue #7: the scenario's boat type for a World not yet in the tree (the default type is what
## the World builds without this).
static func apply_boat_type(world: Node, id: StringName) -> void:
	if id == BoatTypes.DEFAULT_ID:
		return
	(world.get_node(^"PlayerBoat") as PlayerBoat).setup(BoatTypes.get_type(id), null)


static func gustiness_for(weather: StringName) -> float:
	return float(GUSTINESS.get(weather, 0.8))


## Scenarios fix the weather (#45): the scenario's kind at once, no plan steps. The
## caller sets the scenario's own wind afterwards.
static func lock_weather(world: Node, kind: StringName) -> void:
	var wx: Weather = world.get("weather") as Weather
	if wx == null:
		return
	wx.set_kind_now(kind)
	wx.locked = true


## Puts a fresh World under parent with the scenario's seed, wind, open water and the boat at
## M1 heading 45 degrees, auto-sail on and looping the triangle.
static func setup_world(parent: Node, sc: Scenario, marks: Array[Vector2]) -> Node:
	Game.set_seed(sc.seed)
	Game.mode = &"cruise"
	InputRouter.reset()
	Clock.paused = false
	Clock.passage_factor = 1
	Clock.set_start(0, sc.time_of_day_h)
	Seabed.depth_override = func(_p: Vector2) -> float: return OPEN_DEPTH_M
	Waves.time = 0.0
	var w: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	w.set("region_path", "")  # open water: the course crosses where Port Calder stands
	apply_boat_type(w, sc.boat_type)
	parent.add_child(w)
	lock_weather(w, sc.weather)
	var from: float = deg_to_rad(sc.wind_from_deg)
	var tws: float = sc.wind_kn * KN
	Wind.main.set_now(from, tws, gustiness_for(sc.weather))
	# The sea starts fully built for this wind.
	var wc: WaterConfig = Waves.cfg()
	Waves.sea_scale = clampf(
		pow(tws / wc.ref_wind_mps, wc.wind_exponent), wc.sea_scale_min, wc.sea_scale_max
	)
	Waves.sea_dir = Vector2(sin(from + PI), -cos(from + PI))
	var boat: PlayerBoat = w.call("boat")
	boat.physics.pos = marks[0]
	boat.physics.heading = wrapf(from + deg_to_rad(START_HEADING_DEG), 0.0, TAU)
	boat.snap_visual()
	if not boat.autopilot.enabled:
		boat.autopilot.toggle()
	var route: Array[Vector2] = [marks[1], marks[2], marks[0]]
	boat.autopilot.set_route(route, true)
	return w


func marks() -> Array[Vector2]:
	return _marks


## Runs the condition under parent; true when every fail rule passed.
func run(parent: Node) -> bool:
	var t0: int = Time.get_ticks_msec()  # real time, for the report only
	_parent = parent
	_world = setup_world(parent, scenario, _marks)
	_attach()
	_boat.physics.visuals = false  # visual-only filters; the outcome does not depend on them
	if write_files:
		_telemetry = Telemetry.new(OUT_DIR + String(scenario.id) + ".csv")
		_telemetry.weather = String(scenario.weather)
	Events.tacked.connect(_on_tacked)
	Events.jibed.connect(_on_jibed)
	Events.crash_jibe.connect(_on_crash_jibe)
	Events.grounded.connect(_on_grounded)
	Events.hull_contact.connect(_on_hull_contact)
	_lap_start_t = Clock.sim_time
	_leg_start_t = Clock.sim_time
	_prev_t = Clock.sim_time
	var max_s: float = _polar_lap_s * scenario.lap_time_factor * float(laps) + 60.0
	if scenario.duration_s > 0.0:
		max_s = scenario.duration_s
	SimRunner.new(_world).run_until(_tick, max_s)
	Events.tacked.disconnect(_on_tacked)
	Events.jibed.disconnect(_on_jibed)
	Events.crash_jibe.disconnect(_on_crash_jibe)
	Events.grounded.disconnect(_on_grounded)
	Events.hull_contact.disconnect(_on_hull_contact)
	if _telemetry != null:
		_telemetry.close()
	if not _done and not _abort and scenario.duration_s <= 0.0:
		_fail("ran out of time after %d of %d laps" % [_lap_times.size(), laps])
	if _done:
		_check_course()
	var end_pos: Vector2 = _boat.physics.pos
	var sim_s: float = Clock.sim_time
	if _done and save_load and laps * 3 > _snap_arrivals and not _snap.is_empty():
		_check_save_load(end_pos)
	elif _done and save_load and laps >= SNAP_LAP:
		_fail("save/load: no snapshot was taken")
	_free_world()
	Seabed.depth_override = Callable()
	real_s = float(Time.get_ticks_msec() - t0) / 1000.0
	_build_result(sim_s)
	if write_files:
		_write_json()
	return failures.is_empty()


func _attach() -> void:
	_boat = _world.call("boat")
	_boat.autopilot.arrived.connect(_on_arrived)


func _free_world() -> void:
	if _world != null:
		_parent.remove_child(_world)
		_world.free()
		_world = null


# --- per tick ---


func _tick() -> bool:
	_place_squalls(Clock.sim_time)
	if _run_b:
		return _arrivals >= laps * 3
	var t: float = Clock.sim_time
	var dt: float = t - _prev_t
	_prev_t = t
	var p: BoatPhysics = _boat.physics
	if _telemetry != null:
		_telemetry.sample(_world)
	var reason: String = _check_state(t, dt, p)
	if reason != "":
		return _fail(reason)
	_leg_n += 1
	_leg_stw += p.stw
	_leg_twa += absf(rad_to_deg(p.twa))
	_leg_tws += p.tws
	_track_turns(t, rad_to_deg(p.twa))
	_track_reef(t, p)
	_maybe_snapshot()
	if _done:
		return true
	if t - _lap_start_t > _polar_lap_s * scenario.lap_time_factor:
		return _fail(
			(
				"lap %d not finished within %.1f x polar time (%s)"
				% [
					_lap_times.size() + 1,
					scenario.lap_time_factor,
					_hms(_polar_lap_s * scenario.lap_time_factor)
				]
			)
		)
	return false


## Issue #49: a scenario with squall_every_s forms a squall every that many sim seconds, in the
## World's own Squalls (a restored run B has the snapshot's cells and continues the schedule).
func _place_squalls(t: float) -> void:
	var every: float = scenario.squall_every_s
	var sq: Squalls = Squalls.main
	if every <= 0.0 or sq == null:
		return
	var key: int = floori(t / every)
	if _squall_key < 0:  # the first tick of this world: the last tick's interval is the baseline
		_squall_key = maxi(floori((t - SimRunner.DT + 1e-6) / every), 0)
	if key > _squall_key:
		_squall_key = key
		var side: float = 1.0 if key % 2 == 0 else -1.0
		sq.spawn_now(SQUALL_UPWIND_M, side * SQUALL_ACROSS_M)


## The per-tick fail rules; the reason, or "" when all is well.
func _check_state(t: float, dt: float, p: BoatPhysics) -> String:
	var reason: String = ""
	var heel: float = absf(rad_to_deg(p.heel))
	_max_heel = maxf(_max_heel, heel)
	_heel_t = _heel_t + dt if heel > HEEL_MAX_DEG else 0.0
	var bc: BoatConfig = p.cfg
	var irons: bool = absf(p.twa) < deg_to_rad(bc.irons_twa_deg) and p.stw < bc.irons_stw_mps
	_irons_t = _irons_t + dt if irons else 0.0
	_irons_total += dt if irons else 0.0
	if is_nan(p.pos.x) or is_nan(p.pos.y) or is_nan(p.stw) or is_nan(p.heel):
		reason = "NaN in position, speed or heel"
	elif _heel_t >= HEEL_MAX_S:
		reason = "heel over %.0f deg for %.0f s" % [HEEL_MAX_DEG, HEEL_MAX_S]
	elif _irons_t > IRONS_MAX_S:
		reason = "in irons for over %.0f s" % IRONS_MAX_S
	elif _groundings > 0:
		reason = "grounded at (%.0f, %.0f)" % [p.pos.x, p.pos.y]
	elif _contacts > 0:
		reason = "hull contact at (%.0f, %.0f)" % [p.pos.x, p.pos.y]
	return reason if reason == "" else "%s at t=%.1f s" % [reason, t]


func _track_turns(t: float, twa_deg: float) -> void:
	var a: float = absf(twa_deg)
	if _zone == 0:
		if a < TACK_ZONE_DEG or a > JIBE_ZONE_DEG:
			_zone = 1 if a < TACK_ZONE_DEG else 2
			_zone_t = t
			_zone_sign = signf(twa_deg)
		return
	var left: bool = a >= TACK_ZONE_DEG if _zone == 1 else a <= JIBE_ZONE_DEG
	if not left:
		return
	if signf(twa_deg) != _zone_sign:
		(_tack_s if _zone == 1 else _jibe_s).append(t - _zone_t)
	_zone = 0


func _track_reef(t: float, p: BoatPhysics) -> void:
	if p.reef != _last_reef:
		_last_reef = p.reef
		_reef_hist.append([snappedf(t, 0.1), p.reef, snappedf(p.jib_furl, 0.01)])
	if _lap_times.is_empty():
		return
	_after_n += 1
	if p.reef >= 1:
		_after_r1 += 1
	if p.reef >= 2 and p.jib_furl <= _cfg_auto.jib_half_furl_at_reef2 + FURL_TOL:
		_after_r2 += 1


func _maybe_snapshot() -> void:
	if not save_load or not _snap.is_empty():
		return
	if _lap_times.size() != SNAP_LAP - 1 or _arrivals % 3 != 1:
		return
	if _boat.physics.pos.distance_to(_marks[1]) >= SNAP_LEG_M:
		_snap = SimSnapshot.capture(_world)
		_snap_arrivals = _arrivals


func _fail(reason: String) -> bool:
	failures.append(reason)
	_abort = true
	return true


# --- events ---


func _on_arrived(_kind: StringName, _id: StringName) -> void:
	_arrivals += 1
	if _run_b:
		return
	var t: float = Clock.sim_time
	var leg: int = (_arrivals - 1) % 3
	var n: float = maxf(float(_leg_n), 1.0)
	var stw_kn: float = _leg_stw / n / KN
	var twa: float = _leg_twa / n
	var tws_kn: float = _leg_tws / n / KN
	var polar_kn: float = _polar.speed_kn(tws_kn, twa)
	(
		_legs
		. append(
			{
				"lap": _lap_times.size() + 1,
				"leg": leg + 1,
				"time_s": snappedf(t - _leg_start_t, 0.1),
				"polar_time_s": snappedf(_polar_leg_s[leg], 0.1),
				"mean_stw_kn": snappedf(stw_kn, 0.01),
				"mean_twa_deg": snappedf(twa, 0.1),
				"mean_tws_kn": snappedf(tws_kn, 0.01),
				"polar_kn": snappedf(polar_kn, 0.01),
			}
		)
	)
	_leg_start_t = t
	_leg_n = 0
	_leg_stw = 0.0
	_leg_twa = 0.0
	_leg_tws = 0.0
	if leg == 2:
		_lap_times.append(t - _lap_start_t)
		_lap_start_t = t
		if _lap_times.size() >= laps:
			_done = true


func _on_tacked() -> void:
	if not _run_b:
		_tacks.append(_event_at())


func _on_jibed() -> void:
	if not _run_b:
		var e: Dictionary = _event_at()
		e["at_m3"] = (
			int(e["leg"]) == 3
			or (int(e["leg"]) == 2 and _boat.physics.pos.distance_to(_marks[2]) < AT_M3_M)
		)
		_jibes.append(e)


func _on_crash_jibe() -> void:
	if not _run_b:
		_crash_jibes += 1


func _on_grounded(_severity: float) -> void:
	if not _run_b:
		_groundings += 1


func _on_hull_contact(_speed: float, _hard: bool, _damage: float) -> void:
	if not _run_b:
		_contacts += 1


func _event_at() -> Dictionary:
	return {
		"lap": _lap_times.size() + 1,
		"leg": _arrivals % 3 + 1,
		"t": snappedf(Clock.sim_time, 0.1),
	}


# --- end of run checks ---


func _check_course() -> void:
	if _crash_jibes > 0:
		_fail("%d crash jibe(s)" % _crash_jibes)
	for lap in range(1, laps + 1):
		if _count(_tacks, lap, 1) < 1:
			_fail("lap %d: no tack on leg 1" % lap)
		if _count(_jibes, lap, 1) > 0:
			_fail("lap %d: jibe on leg 1" % lap)
		if _count(_tacks, lap, 3) > 0:
			_fail("lap %d: tack on leg 3" % lap)
		var at_m3: int = 0
		for e: Dictionary in _jibes:
			if int(e["lap"]) == lap and bool(e["at_m3"]):
				at_m3 += 1
		if at_m3 < 1:
			_fail("lap %d: no jibe at or after M3" % lap)
	for leg: Dictionary in _legs:
		var v: float = float(leg["mean_stw_kn"])
		var polar: float = float(leg["polar_kn"])
		if absf(v - polar) > scenario.leg_speed_tol * polar:
			_fail(
				(
					"lap %d leg %d: mean speed %.2f kn vs polar %.2f kn at TWA %.0f (over %d%%)"
					% [
						leg["lap"],
						leg["leg"],
						v,
						polar,
						leg["mean_twa_deg"],
						roundi(scenario.leg_speed_tol * 100.0)
					]
				)
			)
	_check_reef()


func _check_reef() -> void:
	if laps < 2 or _after_n == 0:
		return
	var w: float = scenario.wind_kn
	var share1: float = float(_after_r1) / float(_after_n)
	var share2: float = float(_after_r2) / float(_after_n)
	if w >= _cfg_auto.reef2_kn:
		if share2 < REEF2_SHARE:
			_fail(
				"reef 2 with jib furled to 0.5 only %.0f%% of the time after lap 1" % (share2 * 100)
			)
	elif w >= _cfg_auto.reef1_kn and share1 <= REEF1_SHARE:
		_fail("reef 1 in only %.0f%% of the time after lap 1" % (share1 * 100.0))


## Run B: a fresh World restored from the mid-lap-2 snapshot must end lap 3 where run A did.
func _check_save_load(end_a: Vector2) -> void:
	_free_world()
	_run_b = true
	_squall_key = -1
	_world = setup_world(_parent, scenario, _marks)
	SimSnapshot.restore(_world, _snap)
	_attach()
	_arrivals = _snap_arrivals
	var max_s: float = _polar_lap_s * scenario.lap_time_factor * float(laps)
	if not SimRunner.new(_world).run_until(_tick, max_s):
		_fail("save/load: the restored run did not finish lap %d" % laps)
		return
	var d: float = _boat.physics.pos.distance_to(end_a)
	result["save_load_m"] = d
	if d > SAVE_LOAD_TOL_M:
		_fail("save/load: final positions differ by %.2f m" % d)


static func _count(events: Array[Dictionary], lap: int, leg: int) -> int:
	var n: int = 0
	for e: Dictionary in events:
		if int(e["lap"]) == lap and int(e["leg"]) == leg:
			n += 1
	return n


# --- output ---


func _build_result(sim_s: float) -> void:
	result["scenario"] = String(scenario.id)
	result["wind_kn"] = scenario.wind_kn
	result["pass"] = failures.is_empty()
	result["failures"] = Array(failures)
	result["laps_done"] = _lap_times.size()
	result["sim_s"] = snappedf(sim_s, 0.1)
	result["real_s"] = snappedf(real_s, 0.1)
	result["lap_times_s"] = _lap_times.map(func(x: float) -> float: return snappedf(x, 0.1))
	result["polar_lap_s"] = snappedf(_polar_lap_s, 0.1)
	result["polar_leg_s"] = _polar_leg_s.map(func(x: float) -> float: return snappedf(x, 0.1))
	result["legs"] = _legs
	result["tacks"] = _tacks.size()
	result["jibes"] = _jibes.size()
	result["tack_events"] = _tacks
	result["jibe_events"] = _jibes
	result["tack_durations_s"] = _tack_s.map(func(x: float) -> float: return snappedf(x, 0.1))
	result["jibe_durations_s"] = _jibe_s.map(func(x: float) -> float: return snappedf(x, 0.1))
	result["max_heel_deg"] = snappedf(_max_heel, 0.1)
	result["crash_jibes"] = _crash_jibes
	result["grounding_events"] = _groundings
	result["irons_s"] = snappedf(_irons_total, 0.1)
	result["reef_history"] = _reef_hist
	if _after_n > 0:
		result["reef1_share"] = snappedf(float(_after_r1) / float(_after_n), 0.001)
		result["reef2_share"] = snappedf(float(_after_r2) / float(_after_n), 0.001)


func summary_line() -> String:
	var laps_txt: PackedStringArray = PackedStringArray()
	for x: float in _lap_times:
		laps_txt.append(_hms(x))
	var per_lap: PackedStringArray = PackedStringArray()
	for lap in range(1, _lap_times.size() + 1):
		per_lap.append(str(_count(_tacks, lap, 1)))
	return (
		"%s: %d laps, %s sim, %.1f s real, lap times %s (polar %s), tacks %s, jibes %d, max heel %.1f, %s"
		% [
			scenario.id,
			_lap_times.size(),
			_hms(float(result.get("sim_s", 0.0))),
			real_s,
			" ".join(laps_txt),
			_hms(_polar_lap_s),
			"/".join(per_lap),
			_jibes.size(),
			_max_heel,
			"PASS" if failures.is_empty() else "FAIL",
		]
	)


func _write_json() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var f := FileAccess.open(OUT_DIR + String(scenario.id) + ".json", FileAccess.WRITE)
	if f == null:
		push_error("TriangleRun: cannot write the JSON summary")
		return
	f.store_string(JSON.stringify(result, "  "))
	f.close()


static func _hms(s: float) -> String:
	var t: int = roundi(s)
	if t >= 3600:
		return "%dh%02dm" % [t / 3600, (t % 3600) / 60]
	return "%dm%02ds" % [t / 60, t % 60]
