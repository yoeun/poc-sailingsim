extends GutTest
## Issue #69: tides (Tide), the tide in Seabed.depth and the sea surface, the tidal current map
## (CurrentField through Waves.current), the anchor's low tide warning and the skip time stop.

const WORLD_SCENE: String = "res://world/world.tscn"
const BOAT_CONFIG: String = "res://data/boats/sloop32_physics.tres"
const KN: float = 0.514444
const DT: float = 1.0 / 60.0
const H: float = 3600.0
const SEED: int = 7

var _r: RegionData
var _clock: Dictionary
var _rate: float
var _paused: bool
var _amp_saved: float


func before_all() -> void:
	_r = load(RegionIndex.default_path()) as RegionData
	_amp_saved = Waves.cfg().amp_scale


func after_all() -> void:
	Waves.cfg().amp_scale = _amp_saved
	RegionLoader.clear()
	Wind.main = null


func before_each() -> void:
	_clock = Clock.to_dict()
	_rate = Clock.day_rate
	_paused = Clock.paused
	Tide.set_harmonics(_r.tide_harmonics)


func after_each() -> void:
	Clock.from_dict(_clock)
	Clock.day_rate = _rate
	Clock.paused = _paused
	Seabed.depth_override = Callable()
	Seabed.tide_fn = Callable()
	Waves.tide_m = 0.0
	Waves.current_fn = Callable()
	Tide.clear()


## A tiny synthetic region (10 x 10 m, 2 x 2 pixels) charted depth_lat below LAT everywhere,
## with the default region's tide.
func _flat_region(depth_lat: float) -> void:
	var r := RegionData.new()
	r.id = &"flat"
	r.size_m = Vector2(10, 10)
	r.px_m = 5.0
	r.tide_harmonics = _r.tide_harmonics
	var cm: int = roundi((depth_lat + Seabed.DEPTH_OFFSET_M) * 100.0)
	var be := PackedByteArray()
	for i: int in 4:
		be.append_array([cm >> 8, cm & 0xff])
	Seabed.set_maps(r, 2, 2, be, PackedByteArray([1, 1, 1, 1]), 1, 1, PackedByteArray([255]))
	Seabed.tide_fn = func(t: float) -> float: return Tide.height(t)


func test_default_region_harmonics_are_m2_and_s2() -> void:
	var names: Array[String] = []
	for hd: Dictionary in _r.tide_harmonics:
		names.append(String(hd["name"]))
	assert_eq(names, ["M2", "S2"] as Array[String])
	assert_almost_eq(Tide.datum(), 0.47, 1e-6)


func test_spring_range_and_m2_period() -> void:
	# M2 and S2 are in phase at day 1 00:00: a spring high, then a spring low ~6.2 h later.
	var ex: Array[Dictionary] = Tide.extremes(1)
	assert_gte(ex.size(), 3)
	assert_eq(ex[0]["kind"], &"high")
	assert_almost_eq(float(ex[0]["game_time"]), 0.0, 1.0)
	assert_eq(ex[1]["kind"], &"low")
	var spring: float = float(ex[0]["height"]) - float(ex[1]["height"])
	assert_almost_eq(spring, 0.94, 0.01, "spring range %.3f m" % spring)
	# Highs about 12.4 game hours apart over three days (M2 dominates).
	var highs: Array[float] = []
	for day: int in [1, 2, 3]:
		for e: Dictionary in Tide.extremes(day):
			if e["kind"] == &"high":
				highs.append(float(e["game_time"]))
	assert_gte(highs.size(), 5)
	for i: int in range(1, highs.size()):
		var gap_h: float = (highs[i] - highs[i - 1]) / H
		assert_between(gap_h, 12.0, 12.8, "high to high %.2f h" % gap_h)
	var mean_h: float = (highs[-1] - highs[0]) / H / (highs.size() - 1)
	assert_almost_eq(mean_h, 12.4, 0.15, "mean high to high %.2f h" % mean_h)


func test_rate_and_norm_rate() -> void:
	var t: float = 3.0 * H
	var num: float = (Tide.height(t + 1.0) - Tide.height(t - 1.0)) / 2.0 * H
	assert_almost_eq(Tide.rate(t), num, 1e-4)
	var peak: float = 0.0
	for m: int in 24 * 60:
		peak = maxf(peak, Tide.norm_rate(m * 60.0))
	assert_between(peak, 0.99, 1.0)
	assert_lt(Tide.norm_rate(0.0), 0.01)  # slack at the spring high


func test_lowest_between() -> void:
	assert_almost_eq(Tide.lowest_between(0.0, 12.0 * H), float(Tide.extremes(1)[1]["height"]), 1e-4)
	# no low inside: the lower end
	assert_almost_eq(Tide.lowest_between(0.0, 1.0 * H), Tide.height(1.0 * H), 1e-6)


func test_depth_changes_with_the_tide() -> void:
	RegionLoader.load_region(RegionIndex.default_path())
	assert_true(Seabed.tide_fn.is_valid())
	var p := Vector2(-800.0, 300.0)
	Clock.game_time = 1.0 * H
	var d1: float = Seabed.depth(p)
	var h1: float = Tide.height(Clock.game_time)
	Clock.game_time = 7.5 * H
	var d2: float = Seabed.depth(p)
	var h2: float = Tide.height(Clock.game_time)
	assert_almost_eq(d2 - d1, h2 - h1, 1e-5)
	assert_almost_eq(d1, Seabed.depth_below_lat(p) + Tide.datum() + h1, 1e-5)
	RegionLoader.clear()
	assert_false(Seabed.tide_fn.is_valid())
	assert_false(Waves.current_fn.is_valid())


func test_drying_reef() -> void:
	_flat_region(0.2)
	var lo: Dictionary = Tide.extremes(1)[1]
	Clock.game_time = float(lo["game_time"])  # spring low
	var d_low: float = Seabed.depth(Vector2.ZERO)
	Clock.game_time = 0.0  # spring high
	var d_high: float = Seabed.depth(Vector2.ZERO)
	assert_lt(d_low, 0.3, "spring low %.3f m" % d_low)
	assert_almost_eq(d_low, 0.2, 0.02)
	assert_gt(d_high, 1.0, "spring high %.3f m" % d_high)
	assert_almost_eq(d_high, 1.14, 0.02)
	Seabed.unload()


func test_sea_surface_follows_the_tide() -> void:
	Waves.cfg().amp_scale = 0.0
	var flat: float = Waves.height(Vector2(3.0, 4.0))
	Waves.tide_m = 0.4
	assert_almost_eq(Waves.height(Vector2(3.0, 4.0)), flat + 0.4, 1e-6)
	assert_almost_eq(Waves.displacement(Vector2(3.0, 4.0)).y, flat, 1e-6)  # waves only
	Waves.cfg().amp_scale = _amp_saved


## Game time of the strongest flood on day 1 (to the minute).
func _peak_flood() -> float:
	var best: float = 0.0
	var best_t: float = 0.0
	for m: int in 24 * 60:
		var n: float = Tide.norm_rate(m * 60.0)
		if n > best:
			best = n
			best_t = m * 60.0
	return best_t


func _blue_lagoon_pass() -> Dictionary:
	for ps: Dictionary in CurrentField.atoll_passes(_r):
		if ps["island"] == &"blue_lagoon":
			return ps
	return {}


func test_current_map() -> void:
	RegionLoader.load_region(RegionIndex.default_path())
	var cf: CurrentField = RegionLoader.current_field
	assert_not_null(cf)
	var ps: Dictionary = _blue_lagoon_pass()
	assert_false(ps.is_empty(), "Blue Lagoon pass")
	var c: Vector2 = ps["centre"]
	var into: Vector2 = ps["into"]
	var f: Vector2 = cf.field(c)
	assert_almost_eq(f.length(), 0.77, 0.02, "pass centre %.3f m/s" % f.length())
	assert_gt(f.normalized().dot(into), 0.99, "flood runs into the lagoon")
	# open water: 0.15 m/s toward 300 deg
	var o: Vector2 = cf.field(Vector2(1500.0, 1800.0))
	assert_almost_eq(o.length(), 0.15, 0.005)
	assert_almost_eq(rad_to_deg(wrapf(atan2(o.x, -o.y), 0.0, TAU)), 300.0, 1.0)
	# inside the lagoon (its centre): 0.05 m/s
	var isl: IslandData = _r.island(&"blue_lagoon")
	assert_almost_eq(cf.field(isl.position).length(), 0.05, 0.005)
	# ebb reverses, slack stops
	var tp: float = _peak_flood()
	Clock.game_time = tp
	var now: Vector2 = Waves.current(c)
	assert_gt(now.dot(into), 0.7)
	Clock.game_time = tp + 12.42 * H * 0.5
	assert_lt(Waves.current(c).dot(into), -0.6)
	Clock.game_time = 0.0
	assert_lt(Waves.current(c).length(), 0.02)
	RegionLoader.clear()


func test_pass_current_drifts_the_boat() -> void:
	RegionLoader.load_region(RegionIndex.default_path())
	Waves.cfg().amp_scale = 0.0
	Waves.time = 0.0
	Clock.game_time = _peak_flood()
	var ps: Dictionary = _blue_lagoon_pass()
	var c: Vector2 = ps["centre"]
	var into: Vector2 = ps["into"]
	Wind.main = Wind.new(SEED, 0.0, 0.0, 0.0)
	var bp := BoatPhysics.new(load(BOAT_CONFIG) as BoatConfig)
	bp.main_hoist = 0.0
	bp.jib_furl = 0.0
	bp.pos = c
	bp.heading = wrapf(atan2(into.x, -into.y) + PI * 0.5, 0.0, TAU)  # beam on to the stream
	for i: int in roundi(240.0 / DT):
		bp.step(DT)
		bp.pos = c  # held at the pass centre: the drift there, not further down the jet
	var sog: Vector2 = bp.world_velocity()
	assert_almost_eq(sog.length() / KN, 1.5, 0.1, "drift %.2f kn" % (sog.length() / KN))
	assert_gt(sog.normalized().dot(into), 0.98)
	Waves.cfg().amp_scale = _amp_saved
	RegionLoader.clear()


func test_anchor_low_tide_warning() -> void:
	Seabed.tide_fn = func(t: float) -> float: return Tide.height(t)
	var bp := BoatPhysics.new(load(BOAT_CONFIG) as BoatConfig)
	var a: Anchor = autofree(Anchor.new())
	a.physics = bp
	a.state = Anchor.State.SET
	Clock.game_time = 0.0  # spring high: the next 12 h hold a spring low (−0.47 m)
	# 2.5 m now at high water = 1.56 m at low: under draft + 0.5 = 2.2 m
	Seabed.depth_override = func(_p: Vector2) -> float: return 2.5
	assert_almost_eq(a.lowest_water_m(0.0), 2.5 - 0.47 - 0.468, 0.01)
	assert_true(a.low_tide_warning())
	# 3.2 m now = 2.26 m at low: fine
	Seabed.depth_override = func(_p: Vector2) -> float: return 3.2
	assert_false(a.low_tide_warning())
	a.state = Anchor.State.UP
	Seabed.depth_override = func(_p: Vector2) -> float: return 2.5
	assert_false(a.low_tide_warning(), "only while anchored")
	Seabed.tide_fn = Callable()
	a.state = Anchor.State.SET
	assert_false(a.low_tide_warning(), "no tide, no warning")
	a.physics = null


## Real seconds from game time t0 until the next high after it, advancing the Clock.
func _real_s_to_next_high(rate: float) -> float:
	Clock.paused = false
	Clock.day_rate = rate
	Clock.passage_factor = 1
	Clock.game_time = 1.0 * H  # falling after the day 1 00:00 high
	var real: float = 0.0
	var was_rising: bool = false
	while real < 3.0 * 3600.0:
		Clock.advance(1.0)
		real += 1.0
		var rising: bool = Tide.rate(Clock.game_time) > 0.0
		if was_rising and not rising:
			return real
		was_rising = rising
	return -1.0


func test_day_rate_halves_the_real_tide_period() -> void:
	var at12: float = _real_s_to_next_high(12.0)
	var at24: float = _real_s_to_next_high(24.0)
	assert_gt(at12, 0.0)
	assert_almost_eq(at12 / at24, 2.0, 0.01, "%.0f s at 12, %.0f s at 24" % [at12, at24])


func test_skip_time_stops_before_the_keel_touches() -> void:
	Clock.day_rate = 12.0
	Clock.game_time = 24.0 * H  # day 2 00:00, near high water
	Clock.paused = true
	var world: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	world.set("region_path", "")
	add_child_autofree(world)
	await wait_process_frames(1)
	_flat_region(1.8)  # 1.8 m at LAT: a 1.70 m keel has 0.1 m left at a spring low
	Tide.set_harmonics(_r.tide_harmonics)
	var boat: PlayerBoat = world.call("boat")
	boat.physics.pos = Vector2.ZERO
	boat.anchor.state = Anchor.State.SET
	var w: Weather = world.get("weather")
	w.set_kind_now(&"sunny")
	w.plan.steps.clear()
	var target: float = Clock.game_time + 10.0 * H
	var msg: String = world.call("skip_to", target)
	assert_eq(msg, tr("SKIP_STOP_TIDE"))
	assert_lt(Clock.game_time, target)
	var left: float = Seabed.depth(Vector2.ZERO) - boat.physics.cfg.draft_m
	assert_lt(left, 0.3)
	assert_gt(left, 0.15, "stopped at the first step under 0.3 m")
	assert_almost_eq(Waves.tide_m, Tide.height(Clock.game_time), 1e-6, "skip hook")
	Seabed.unload()
