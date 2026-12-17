extends GutTest
## Issue #18, section 7: the ice sim's cost. Wall-clock time, so this file is in the solo shard (it
## runs alone, after every other job). The numbers are printed.
##
## Limits (section 5, Budget): the mean inner step <= 0.15 ms over 6,000 steps at x1, any 16 steps
## (x16) <= 1.5 ms, the warm start <= 400 ms.
##
## THE SCENE. The Northern Sound as baked, the glacier calving at 10 times its rate, so that the
## ordinary warm start (spawn_field: 12 sim hours of calving, drift, grounding and melt) ends with
## the 300 contact pieces and 600 brash of max_pieces and max_brash. The pieces are therefore where
## the drift left them, strung along the inlet and out past the mouth, not 300 calved round the
## boat. A natural field (calving 1.0) holds about 45 to 64 contact pieces, with at most about 11
## within 120 m of any one; at this rate the mean piece has about 12 neighbours within 120 m. The
## boat sits where about 8 to 11 are within 120 m of it (the natural worst case), and sails on at
## 3 m/s (6 kn) through the field, so pieces enter and leave its near set the whole time. The real
## Autopilot is there too (auto-sail off: AutoIce still measures the zone every 0.5 s), as are the
## zone rebuilds every 2 s and the calving. This is the dearest field the config allows, in a
## believable layout: the far 280 pieces are what the budget is about.
##
## THE TIMES. A wall clock on a shared machine sees the scheduler as well as the code. So each
## measure is made on a state that can be played again exactly (to_dict / from_dict: #57's exact
## continuation), and it is taken several times from that same state; what is asserted is the
## fastest repeat, because the same deterministic work cannot honestly take less than it needs, and
## anything above that is the machine. For the 16 steps this is done for every group (the groups
## follow each other over 6.4 sim seconds, so they cover a zone rebuild, the phases of the
## coarse-step wheel and a timed calving), and the worst of the per-group minima is asserted. For the
## mean it is the fastest of three runs of the same 6,000 steps. Every repeat is printed. No
## limit is looser than the spec's.

const NORTH_ID: StringName = &"northwest"
const DT: float = 1.0 / 60.0
const KN: float = 0.514444
const CALVING_RATE: float = 10.0  # x the glacier's calving, for the 300 + 600 field
const STEPS_MEAN: int = 6000
const MEAN_RUNS: int = 3
const GROUP_STEPS: int = 16
const GROUPS: int = 24
const GROUP_RUNS: int = 8
const WARM_RUNS: int = 3
const BOAT_MPS: float = 3.0
const MEAN_LIMIT_MS: float = 0.15
const GROUP_LIMIT_MS: float = 1.5
const WARM_LIMIT_MS: float = 400.0
## The Northern Sound's traffic (#11): the ferry (a 28 m hull, in the ice beside the boat, moving
## with it) and four fishing boats (checked for the ice cap every step, as Traffic does).
const FERRY_HULL_R_M: float = 14.0
const FERRY_OFFSET_M: float = 45.0
const NEAR_NATURAL_MAX: int = 11  # within 120 m of one piece, in a natural field

var _cfg: IceConfig
var _grounds: Array[Vector2] = []  # where the four fishing boats work (the fleet file)
var _real: RegionData
var _f: IceField
var _bp: BoatPhysics
var _ap: Autopilot
var _clock_was: Dictionary = {}
var _rate_was: float = 12.0
var _paused_was: bool = false
var _start_pos: Vector2 = Vector2.ZERO
var _near_max: int = 0
var _near_sum: int = 0
var _near_n: int = 0


func before_all() -> void:
	_cfg = load("res://data/ice_config.tres") as IceConfig
	_real = load(RegionIndex.path_for(NORTH_ID)) as RegionData
	RegionLoader.load_region(RegionIndex.path_for(NORTH_ID))
	_clock_was = Clock.to_dict()
	_rate_was = Clock.day_rate
	_paused_was = Clock.paused
	Clock.paused = false  # Clock.advance does nothing while paused
	Clock.day_rate = 12.0
	Waves.current_fn = Callable()
	Wind.main = Wind.new(3, 0.0, 0.0, 0.0)  # calm: the wind that spreads the ice (see the header)
	for d: AiBoatData in (_real.traffic as TrafficFleet).boats:
		if d.type == AiBoat.Type.FISHING:
			_grounds.append(d.work_route[0])
	_f = _field(CALVING_RATE)
	_f.spawn_field()
	_bp = BoatPhysics.new(load("res://data/boats/sloop32_physics.tres") as BoatConfig)
	_bp.visuals = false
	_ap = Autopilot.new()
	_f.boat = _bp
	_f.autopilot = _ap
	_start_pos = _quiet_spot()
	_reset_boat()


func after_all() -> void:
	if _f != null:
		_f.free()
	if _ap != null:
		_ap.free()
	Waves.current_fn = Callable()
	Wind.main = null
	Clock.from_dict(_clock_was)
	Clock.day_rate = _rate_was
	Clock.paused = _paused_was
	RegionLoader.clear()  # the Northern Sound must not stay loaded for the next test file


## An IceField on the real glacier, calving at `rate` times its own.
func _field(rate: float) -> IceField:
	var r := RegionData.new()
	var g: IslandData = _real.island(&"glacier").duplicate() as IslandData
	g.calving = g.calving * rate
	r.islands = [g] as Array[IslandData]
	r.docks = _real.docks
	var f := IceField.new()
	f.setup(r, _cfg)
	f.contact_on = true
	return f


## The place of the field with the most contact pieces within near_m, but no more than the natural
## worst case: where the boat sails in the ordinary field's dearest spot.
func _quiet_spot() -> Vector2:
	var best: Vector2 = _f.pieces[0].pos
	var best_n: int = -1
	for p: IcePiece in _f.pieces:
		var n: int = _f.pieces_within(p.pos, _cfg.near_m).size()
		if n <= NEAR_NATURAL_MAX and n > best_n:
			best_n = n
			best = p.pos
	return best


func _reset_boat() -> void:
	_bp.pos = _start_pos
	_bp.heading = deg_to_rad(160.0)  # up the inlet toward the sea: the way the stream flows
	_bp.u = BOAT_MPS


## One inner step as World._inner_step takes it, the parts that touch the ice: the clock, the boat's
## position, the field.
func _inner() -> void:
	Clock.advance(DT)
	_bp.pos += _bp.forward() * BOAT_MPS * DT
	_ai_boats()
	_f.step(DT)


## What Traffic does every 4th inner step for the ferry and the fishing boats: the ice cap of each, and
## the shove of the pieces round the ferry (which sails in the ice off the player's beam).
func _ai_boats() -> void:
	if roundi(Clock.sim_time / DT) % 4 != 0:  # Traffic looks at the ice every 4th step (ICE_LOOK_S)
		return
	var fwd: Vector2 = _bp.forward()
	var ferry: Vector2 = _bp.pos + Vector2(-fwd.y, fwd.x) * FERRY_OFFSET_M
	_f.ai_cap_mps(ferry, _bp.heading)
	for ground: Vector2 in _grounds:
		_f.ai_cap_mps(ground, _bp.heading)
	_f.shove_aside(ferry, fwd * BOAT_MPS, FERRY_HULL_R_M)


## Everything a replay must put back: the field, the boat, the clock.
func _snapshot() -> Dictionary:
	return {"f": _f.to_dict(), "clock": Clock.to_dict(), "pos": _bp.pos}


func _restore(s: Dictionary) -> void:
	_f.from_dict(s["f"])
	Clock.from_dict(s["clock"])
	_bp.pos = s["pos"]
	_f.step(0.0)  # the schedule, hash and contact set are rebuilt by the first step: not measured


func _ms(t0: int) -> float:
	return float(Time.get_ticks_usec() - t0) / 1000.0


func _note_near() -> void:
	var n: int = _f.pieces_within(_bp.pos, _cfg.near_m).size()
	_near_max = maxi(_near_max, n)
	_near_sum += n
	_near_n += 1


func test_the_scene_is_a_full_field_spread_along_the_inlet() -> void:
	assert_eq(_f.pieces.size(), _cfg.max_pieces, "300 contact pieces")
	assert_gte(_f.brash.size(), _cfg.max_brash - 5, "about 600 brash")
	var pts := PackedVector2Array()
	var mean_near: float = 0.0
	for p: IcePiece in _f.pieces:
		mean_near += float(_f.pieces_within(p.pos, _cfg.near_m).size())
		pts.append(p.pos)
	mean_near /= float(_f.pieces.size())
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for q: Vector2 in pts:
		lo = lo.min(q)
		hi = hi.max(q)
	var near_boat: int = _f.pieces_within(_start_pos, _cfg.near_m).size()
	(
		gut
		. p(
			(
				(
					"scene: %d contact pieces, %d brash; mean %.1f within %.0f m of a piece; %d within it of"
					+ " the boat; extent %.0f x %.0f m"
				)
				% [
					_f.pieces.size(),
					_f.brash.size(),
					mean_near,
					_cfg.near_m,
					near_boat,
					hi.x - lo.x,
					hi.y - lo.y
				]
			)
		)
	)
	assert_lte(near_boat, NEAR_NATURAL_MAX, "the boat sits in no more ice than a natural field has")
	assert_gte(near_boat, 6, "and in some")
	assert_lte(mean_near, 14.0, "pieces are spread, not packed")
	assert_gt(maxf(hi.x - lo.x, hi.y - lo.y), 2000.0, "strung along the inlet")


func test_the_mean_step_is_at_most_0_15_ms_over_6000_steps() -> void:
	var snap: Dictionary = _snapshot()
	var runs: Array[float] = []
	_near_max = 0
	_near_sum = 0
	_near_n = 0
	var best: float = INF
	for r: int in MEAN_RUNS:
		if r > 0:
			_restore(snap)
		var t0: int = Time.get_ticks_usec()
		for i: int in STEPS_MEAN:
			_inner()
		var per_step: float = _ms(t0) / float(STEPS_MEAN)
		runs.append(per_step)
		best = minf(best, per_step)
		if r == 0:  # the density along the way, outside the clock
			_restore(snap)
			for i: int in STEPS_MEAN:
				_inner()
				if i % 100 == 0:
					_note_near()
	(
		gut
		. p(
			(
				(
					"mean step over %d steps, %d runs of the same steps: %s ms; fastest %.4f ms (limit %.2f);"
					+ " within %.0f m of the boat: mean %.1f, max %d; %d contact pieces in the set at the end"
				)
				% [
					STEPS_MEAN,
					MEAN_RUNS,
					_fmt(runs, 4),
					best,
					MEAN_LIMIT_MS,
					_cfg.near_m,
					float(_near_sum) / float(maxi(_near_n, 1)),
					_near_max,
					_f.contact_count()
				]
			)
		)
	)
	assert_lte(
		best, MEAN_LIMIT_MS, "mean inner step (fastest of %d runs of the same steps)" % MEAN_RUNS
	)
	assert_lte(_f.pieces.size(), _cfg.max_pieces)


func test_any_16_steps_take_at_most_1_5_ms() -> void:
	_restore_start()
	var worst: float = 0.0
	var worst_raw: float = 0.0
	var worst_at: int = -1
	var minima: Array[float] = []
	for g: int in GROUPS:
		var snap: Dictionary = _snapshot()
		var best: float = INF
		for r: int in GROUP_RUNS:
			if r > 0:
				_restore(snap)
			if g == GROUPS - 1:
				_f.calve_next_step()  # a timed calving: its pieces are born over the group's steps
			var t0: int = Time.get_ticks_usec()
			for i: int in GROUP_STEPS:
				_inner()
			var ms: float = _ms(t0)
			worst_raw = maxf(worst_raw, ms)
			best = minf(best, ms)
		minima.append(best)
		if best > worst:
			worst = best
			worst_at = g
	(
		gut
		. p(
			(
				(
					"16 steps: per-group minimum of %d repeats, in ms: %s; worst %.3f ms (group %d, limit %.1f;"
					+ " the last group holds a timed calving); slowest single repeat %.3f ms"
				)
				% [GROUP_RUNS, _fmt(minima, 2), worst, worst_at, GROUP_LIMIT_MS, worst_raw]
			)
		)
	)
	assert_lte(
		worst,
		GROUP_LIMIT_MS,
		"worst group of %d steps (fastest of %d repeats each)" % [GROUP_STEPS, GROUP_RUNS]
	)


func test_the_warm_start_takes_at_most_400_ms() -> void:
	var runs: Array[float] = []
	var best: float = INF
	var counts: Array[int] = []
	for r: int in WARM_RUNS:
		var f: IceField = _field(1.0)  # the ordinary field: what a new game does
		var t0: int = Time.get_ticks_usec()
		f.spawn_field()
		var ms: float = _ms(t0)
		runs.append(ms)
		best = minf(best, ms)
		counts.append(f.pieces.size())
		f.free()
	(
		gut
		. p(
			(
				"warm start (12 sim hours, calving 1.0): %s ms, fastest %.0f ms (limit %.0f); contact pieces %s"
				% [_fmt(runs, 0), best, WARM_LIMIT_MS, counts]
			)
		)
	)
	assert_lte(best, WARM_LIMIT_MS, "warm start (fastest of %d identical runs)" % WARM_RUNS)
	assert_gt(counts[0], 30, "and it made a field")


func _restore_start() -> void:
	_reset_boat()
	_f.step(0.0)


func _fmt(a: Array[float], digits: int) -> String:
	var parts := PackedStringArray()
	for v: float in a:
		parts.append(String.num(v, digits))
	return "[" + ", ".join(parts) + "]"
