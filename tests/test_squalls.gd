extends GutTest
## Issue #49: squall cells (wind jump and veer, spawn rules and intervals, rain and darkness
## boost, the warning), the gust pill, auto-sail's pre-emptive reef, skip time and save / load.

const KN: float = 0.514444
const DT: float = 1.0 / 60.0
const SEED: int = 7
const CONFIG_PATH: String = "res://data/boats/sloop32_physics.tres"
const WORLD_SCENE: String = "res://world/world.tscn"

var _clock: Dictionary
var _rate: float
var _wind: Wind
var _squalls: Squalls
var _messages: Array[String] = []


## One boat with auto-sail, ticked like PlayerBoat does (see tests/test_autopilot.gd).
class Rig:
	extends RefCounted
	var physics: BoatPhysics
	var controls: BoatControls
	var motor: Motor
	var anchor: Anchor
	var ap: Autopilot
	var t: float = 0.0

	func _init(cfg: BoatConfig) -> void:
		physics = BoatPhysics.new(cfg)
		controls = BoatControls.new()
		controls.physics = physics
		motor = Motor.new()
		motor.physics = physics
		anchor = Anchor.new()
		anchor.physics = physics
		ap = Autopilot.new()
		ap.setup(physics, controls, motor, anchor)

	func step() -> void:
		ap.tick(DT)
		controls.tick(DT)
		motor.tick(DT)
		anchor.tick(DT)
		physics.step(DT)
		t += DT

	func free_nodes() -> void:
		for n: Node in [ap, controls, motor, anchor]:
			n.free()


func before_each() -> void:
	_clock = Clock.to_dict()
	_rate = Clock.day_rate
	_wind = Wind.main
	Clock.paused = false
	Clock.passage_factor = 1
	Clock.day_rate = 12.0
	Clock.game_time = 8.0 * 3600.0
	Clock.sim_time = 0.0
	_messages.clear()
	Events.message.connect(_on_message)


func after_each() -> void:
	Events.message.disconnect(_on_message)
	Clock.from_dict(_clock)
	Clock.day_rate = _rate
	Wind.main = _wind
	Seabed.depth_override = Callable()


func _on_message(text: String, _kind: StringName) -> void:
	_messages.append(text)


## Wind from north at tws_kn (no gustiness: the base wind is the same everywhere) and a Squalls
## node hooked into it, the boat at the origin.
func _make(tws_kn: float = 18.0, gustiness: float = 0.0) -> Squalls:
	Wind.main = Wind.new(SEED, 0.0, tws_kn * KN, gustiness)
	_squalls = Squalls.new()
	add_child_autofree(_squalls)
	_squalls.setup(Wind.main)
	_squalls.visuals_on = false
	return _squalls


func _weather(kind: StringName, locked: bool = false) -> Weather:
	var w := Weather.new()
	add_child_autofree(w)
	w.setup(1234 + Game.RNG_WEATHER)
	w.set_kind_now(kind)
	w.locked = locked
	return w


## Wind speed (kn) and compass direction it blows from (deg) at p.
func _kn_from(p: Vector2) -> Vector2:
	var sf: Vector2 = Wind.main.speed_from_at(p)
	return Vector2(sf.x / KN, rad_to_deg(sf.y))


# --- the cell ---


func test_cell_wind_jump_and_veer_at_the_minimums() -> void:
	for radius: float in [200.0, 400.0, 600.0]:  # the smallest to the largest cell
		var sq: Squalls = _make(18.0)
		var c: SquallCell = sq.spawn_now(2000.0)
		c.boost = 0.4
		c.veer = deg_to_rad(20.0)
		c.radius = radius
		var base: float = _kn_from(Vector2(5000.0, 5000.0)).x
		assert_almost_eq(base, 18.0, 0.01, "base wind")
		var max_ratio: float = 1.0
		var max_shift: float = 0.0
		for i in 6000:  # the cell crosses the stopped boat (0.1 s steps, 600 s)
			sq.tick(0.1)
			var kf: Vector2 = _kn_from(Vector2.ZERO)
			max_ratio = maxf(max_ratio, kf.x / base)
			max_shift = maxf(max_shift, absf(angle_difference(0.0, deg_to_rad(kf.y))))
		gut.p("radius %d: TWS x %.3f, shift %.2f deg" % [radius, max_ratio, rad_to_deg(max_shift)])
		assert_gte(max_ratio, 1.4 - 1e-4, "TWS up at least 40%% (radius %d)" % radius)
		assert_gte(rad_to_deg(max_shift), 20.0 - 1e-3, "shifts at least 20 degrees (%d)" % radius)
		assert_lte(max_ratio, 1.4 + 1e-3, "and no more than the cell's boost")
		sq.queue_free()


func test_veer_is_clockwise_and_downwind_front_only() -> void:
	var c := SquallCell.new()
	c.center = Vector2.ZERO
	c.radius = 500.0
	c.velocity = Vector2(0.0, 5.0)  # travels south
	c.boost = 0.5
	c.veer = deg_to_rad(30.0)
	var front: Vector2 = c.factor_at(Vector2(0.0, 300.0))  # the leading (south) half
	var rear: Vector2 = c.factor_at(Vector2(0.0, -300.0))
	assert_almost_eq(front.x, 1.5, 1e-4, "inside: x (1 + boost)")
	assert_almost_eq(front.y, deg_to_rad(30.0), 1e-4, "veer at the front")
	assert_almost_eq(rear.x, 1.5, 1e-4, "the rear half is as strong")
	assert_almost_eq(rear.y, 0.0, 1e-4, "but does not veer")
	assert_eq(c.factor_at(Vector2(0.0, 501.0)), Vector2(1.0, 0.0), "outside: nothing")
	var edge: Vector2 = c.factor_at(Vector2(0.0, 500.0 - 75.0))  # half way up the 150 m front
	assert_between(edge.x, 1.2, 1.3, "the speed ramps across the front")
	# a wind going south, veered 30 degrees clockwise: it now blows from 30 deg (north-east)
	var sq: Squalls = _make(10.0)
	sq.cells.append(c)
	var kf: Vector2 = _kn_from(Vector2(0.0, 300.0))
	assert_almost_eq(kf.y, 30.0, 0.01, "blows from 030")


func test_front_jump_takes_under_30_s_at_6_kn() -> void:
	var sq: Squalls = _make(18.0)
	var c: SquallCell = sq.spawn_now(1500.0)
	c.boost = 0.4
	c.radius = 300.0
	var pos := Vector2.ZERO
	var t: float = 0.0
	var t_start: float = -1.0
	var t_full: float = -1.0
	while t < 400.0 and t_full < 0.0:
		pos += Vector2(0.0, -6.0 * KN * DT)  # sailing north, into the squall
		sq.boat_pos = pos
		sq.tick(DT)
		t += DT
		var m: float = c.factor_at(pos).x
		if t_start < 0.0 and m > 1.0005:
			t_start = t
		if t_start >= 0.0 and m >= 1.0 + 0.4 * 0.999:
			t_full = t
	assert_gt(t_start, 0.0, "the boat met the front")
	gut.p("front jump took %.1f s" % (t_full - t_start))
	assert_gt(t_full, 0.0)
	assert_lt(t_full - t_start, 30.0, "the jump takes under 30 s")


func test_spawn_geometry_and_travel() -> void:
	var sq: Squalls = _make(10.0)
	sq.boat_pos = Vector2(100.0, 200.0)
	var c: SquallCell = sq.spawn_now(2000.0)
	assert_eq(sq.cells.size(), 1)
	assert_almost_eq(c.center.x, 100.0, 1e-3, "straight upwind (north)")
	assert_almost_eq(c.center.y, 200.0 - 2000.0, 1e-3)
	assert_between(c.radius, 200.0, 600.0, "diameter 400-1200")
	assert_between(c.boost, 0.4, 0.8)
	assert_between(rad_to_deg(c.veer), 20.0, 40.0)
	assert_almost_eq(c.velocity.length(), 0.8 * 10.0 * KN, 1e-4, "0.8 x the wind speed")
	assert_gt(c.velocity.y, 0.0, "it moves south, with the wind")
	var t: float = 0.0
	while not sq.cells.is_empty() and t < 3600.0:
		sq.tick(0.5)
		t += 0.5
	assert_true(sq.cells.is_empty(), "it ends")
	var want: float = (2000.0 + 4000.0) / (0.8 * 10.0 * KN)
	assert_between(t, want - 1.0, want + c.radius / (0.8 * 10.0 * KN) + 2.0, "4 km past the boat")


func test_random_spawns_stay_upwind_in_range() -> void:
	var sq: Squalls = _make(10.0)
	for i in 50:
		var c: SquallCell = sq.spawn_now(sq._rng.randf_range(2500.0, 4000.0), 0.0)
		assert_lte(c.center.y, -2500.0 + 1e-3)
		sq.cells.clear()
	sq.cells.clear()
	var wx: Weather = _weather(&"rain")
	wx.locked = false
	sq.boat_pos = Vector2.ZERO
	var n: int = sq.spawned
	for i in 20000:
		sq.tick(1.0)
		if sq.spawned > n:
			n = sq.spawned
			var c: SquallCell = sq.cells[-1]
			var d: float = c.center.length()
			assert_between(d, 2500.0 - 1.0, 4200.0, "forms 2.5-4 km (+- 1 km across) out")
			assert_lt(c.center.y, 0.0, "upwind")
	assert_gt(n, 53)


## #16: the intervals doubled with the day rate (Rain 120-240, Stormy 60-120 game minutes), so
## 20 game days give as many squalls as 10 did.
func test_spawn_intervals_over_20_game_days() -> void:
	var sq: Squalls = _make(10.0)
	var wx: Weather = _weather(&"rain")
	var tick_s: float = 0.5  # 6 game seconds
	var step_min: float = tick_s * Clock.day_rate / 60.0
	var game_min: float = 0.0
	var last: float = 0.0
	var gaps: Array[float] = []
	var count: int = 0
	var total: float = 20.0 * 24.0 * 60.0
	while game_min < total:
		sq.tick(tick_s)
		game_min += step_min
		if sq.spawned > count:
			count = sq.spawned
			gaps.append(game_min - last)
			last = game_min
	assert_gt(gaps.size(), 100, "squalls formed: %d" % gaps.size())
	var lo: float = 1e9
	var hi: float = 0.0
	for g in gaps.slice(1):  # the first gap includes the first roll as well
		lo = minf(lo, g)
		hi = maxf(hi, g)
	gut.p("rain: %d squalls, gaps %.1f-%.1f game min" % [gaps.size(), lo, hi])
	assert_gte(lo, 120.0 - 1e-6, "Rain: not under 120 game minutes")
	assert_lte(hi, 240.0 + step_min + 1e-6, "Rain: not over 240 game minutes (one tick)")
	# Stormy: 60-120
	wx.set_kind_now(&"stormy")
	sq._next_in = -1.0
	gaps.clear()
	count = sq.spawned
	game_min = 0.0
	last = 0.0
	while game_min < 10.0 * 24.0 * 60.0:
		sq.tick(tick_s)
		game_min += step_min
		if sq.spawned > count:
			count = sq.spawned
			gaps.append(game_min - last)
			last = game_min
	lo = 1e9
	hi = 0.0
	for g in gaps.slice(1):
		lo = minf(lo, g)
		hi = maxf(hi, g)
	gut.p("stormy: %d squalls, gaps %.1f-%.1f game min" % [gaps.size(), lo, hi])
	assert_gte(lo, 60.0 - 1e-6, "Stormy: not under 60 game minutes")
	assert_lte(hi, 120.0 + step_min + 1e-6, "Stormy: not over 120")


func test_none_in_sunny_or_when_locked() -> void:
	var sq: Squalls = _make(10.0)
	var wx: Weather = _weather(&"sunny")
	for i in 20000:
		sq.tick(1.0)
	assert_eq(sq.spawned, 0, "none in Sunny")
	wx.set_kind_now(&"stormy")
	wx.locked = true
	for i in 20000:
		sq.tick(1.0)
	assert_eq(sq.spawned, 0, "none while the weather is locked")
	assert_not_null(sq.spawn_now(2000.0), "spawn_now still works")


# --- rain, darkness, warning ---


func test_rain_and_darkness_boost_inside() -> void:
	var sq: Squalls = _make(18.0)
	var wx: Weather = _weather(&"cloudy", true)
	var c: SquallCell = sq.spawn_now(1000.0)
	c.radius = 300.0
	var base_dark: float = wx.darkness
	assert_eq(sq.rain_boost_at(Vector2.ZERO), 0.0, "outside")
	sq.boat_pos = c.center
	assert_eq(sq.rain_boost_at(c.center), 1.0, "inside")
	assert_almost_eq(sq.darkness_boost_at(c.center), 0.25, 1e-6)
	wx.tick(DT)
	assert_almost_eq(wx.rain, 1.0, 1e-6, "rain = max(weather, 1.0 x inside)")
	assert_almost_eq(wx.darkness, minf(base_dark + 0.25, 1.0), 1e-6, "darkness + 0.25")
	sq.boat_pos = Vector2(5000.0, 5000.0)
	wx.tick(DT)
	assert_almost_eq(wx.rain, wx.target.rain, 1e-6, "back to the weather's rain")
	assert_almost_eq(wx.darkness, base_dark, 1e-6)
	wx.set_kind_now(&"rain")
	assert_gt(wx.rain, 0.5)


func test_nearest_ahead_and_the_warning_once() -> void:
	var sq: Squalls = _make(10.0)
	var c: SquallCell = sq.spawn_now(1800.0)
	c.radius = 300.0
	c.center = Vector2(0.0, -1700.0)  # edge 1400 m north
	assert_eq(sq.nearest_ahead(Vector2.ZERO, 0.0), c, "ahead, 1.4 km")
	assert_eq(sq.nearest_ahead(Vector2.ZERO, deg_to_rad(40.0)), c, "within 45 deg")
	assert_null(sq.nearest_ahead(Vector2.ZERO, deg_to_rad(60.0)), "not off to the side")
	assert_null(sq.nearest_ahead(Vector2.ZERO, PI), "not behind")
	c.center = Vector2(0.0, -2000.0)  # edge 1700 m
	assert_null(sq.nearest_ahead(Vector2.ZERO, 0.0), "beyond 1.5 km")
	c.center = Vector2(0.0, -1700.0)
	sq.boat_pos = Vector2.ZERO
	sq.boat_heading = 0.0
	sq.tick(DT)
	sq.tick(DT)
	sq.tick(DT)
	assert_eq(_messages.size(), 1, "one warning: %s" % [_messages])
	assert_eq(_messages[0], "Squall approaching from 000°")
	c.center = Vector2(1000.0, -1000.0)
	c.radius = 300.0
	c.warned = false
	sq.boat_heading = deg_to_rad(45.0)
	_messages.clear()
	sq.tick(0.0)
	assert_eq(_messages.size(), 1)
	assert_eq(_messages[0], "Squall approaching from 045°")


func test_incoming_boost_covers_ahead_upwind_and_inside() -> void:
	var sq: Squalls = _make(10.0)
	var c: SquallCell = sq.spawn_now(1500.0)
	c.radius = 300.0
	c.center = Vector2(0.0, -1200.0)  # edge 900 m north
	var near: float = sq.config.reef_distance_m
	assert_eq(sq.incoming_boost(Vector2.ZERO, deg_to_rad(20.0), near), c.boost, "ahead")
	assert_eq(sq.incoming_boost(Vector2.ZERO, deg_to_rad(120.0), near), c.boost, "upwind, boat off")
	c.center = Vector2(0.0, 1200.0)
	assert_eq(sq.incoming_boost(Vector2.ZERO, deg_to_rad(120.0), near), 0.0, "downwind of it")
	c.center = Vector2(0.0, -1500.0)  # edge 1200 m: too far
	assert_eq(sq.incoming_boost(Vector2.ZERO, 0.0, near), 0.0, "not within 1 km")
	c.center = Vector2(0.0, -100.0)
	assert_eq(sq.incoming_boost(Vector2.ZERO, deg_to_rad(120.0), near), c.boost, "inside it")


# --- gust pill ---


func test_gust_pill_shows_10_s_before_the_gust_arrives() -> void:
	var sq: Squalls = _make(12.0)
	var w: Wind = Wind.main
	var speed: float = 12.0 * KN
	var front_at: float = -1500.0  # along the wind (south) at t = 0
	var length: float = 400.0
	w.extra_fields.append(
		func(p: Vector2, t: float, v: Vector2) -> Vector2:
			var f: float = front_at + speed * t
			return v * 1.3 if p.y <= f and p.y > f - length else v
	)
	var pill := GustPill.new()
	add_child_autofree(pill)
	var t: float = 0.0
	var shown_at: float = -1.0
	var arrive: float = -front_at / speed
	var seen: Array[int] = []
	while t < arrive + 5.0:
		w.step(0.1)
		t += 0.1
		pill.update_from(w, Vector2.ZERO, sq.config)
		if pill.shown and shown_at < 0.0:
			shown_at = t
		if pill.shown and t < arrive:
			seen.append(pill.seconds)
	gut.p("pill first shown %.1f s before the gust (%s)" % [arrive - shown_at, seen.slice(0, 3)])
	assert_gt(shown_at, 0.0, "the pill showed")
	assert_between(arrive - shown_at, 9.0, 11.0, "10 s +- 1 before the gust")
	assert_eq(seen[0], 10, "reads 10 s first")
	assert_between(float(pill.kn), 12.0 * 1.29, 12.0 * 1.31, "its speed is the gust's (kn)")
	assert_false(pill.shown, "hidden when the gust has arrived")


func test_gust_pill_hysteresis() -> void:
	var sq: Squalls = _make(10.0)
	var w: Wind = Wind.main
	var gain: Array[float] = [1.12]
	w.extra_fields.append(
		func(p: Vector2, _t: float, v: Vector2) -> Vector2: return v * gain[0] if p.y < -20.0 else v
	)
	var pill := GustPill.new()
	add_child_autofree(pill)
	pill.update_from(w, Vector2.ZERO, sq.config)
	assert_false(pill.shown, "1.12 is under the 1.15 show ratio")
	gain[0] = 1.2
	pill.update_from(w, Vector2.ZERO, sq.config)
	assert_true(pill.shown)
	gain[0] = 1.12
	pill.update_from(w, Vector2.ZERO, sq.config)
	assert_true(pill.shown, "stays above 1.10")
	gain[0] = 1.08
	pill.update_from(w, Vector2.ZERO, sq.config)
	assert_false(pill.shown, "hides under 1.10")


# --- auto-sail ---


func test_autosail_reefs_before_the_front_arrives() -> void:
	var cfg := load(CONFIG_PATH) as BoatConfig
	Seabed.depth_override = func(_p: Vector2) -> float: return 50.0
	var amp: float = Waves.cfg().amp_scale
	Waves.cfg().amp_scale = 0.0
	Waves.time = 0.0
	Waves.sea_scale = 1.0
	Waves.sea_dir = Vector2(0, 1)
	Game.mode = &"cruise"
	InputRouter.reset()
	var sq: Squalls = _make(12.0)
	var r := Rig.new(cfg)
	r.physics.heading = deg_to_rad(120.0)
	r.physics.u = 4.0 * KN
	r.ap.toggle()
	var steps: int = 0
	for i in 60 * 70:  # hoist and settle in 12 kn: full sail
		r.step()
		Wind.main.step(DT)
		sq.tick(DT)
		r.physics.pos = Vector2.ZERO
		steps += 1
	assert_eq(r.controls.reef, 0, "no reef at 12 kn")
	var c: SquallCell = sq.spawn_now(1800.0)
	c.boost = 0.4  # 12 x 1.4 = 16.8 kn: over the 16 kn reef 1 line
	c.radius = 500.0
	var arrive: float = -1.0
	var reef_at: float = -1.0
	var t0: float = r.t
	while r.t - t0 < 700.0 and arrive < 0.0:
		r.step()
		Wind.main.step(DT)
		sq.tick(DT)
		r.physics.pos = Vector2.ZERO
		sq.boat_pos = r.physics.pos
		sq.boat_heading = r.physics.heading
		if reef_at < 0.0 and r.controls.reef >= 1:
			reef_at = r.t - t0
		if c.factor_at(Vector2.ZERO).x > 1.0001:
			arrive = r.t - t0
	r.free_nodes()
	Waves.cfg().amp_scale = amp
	gut.p("front at %.0f s, reefed at %.0f s" % [arrive, reef_at])
	assert_gt(arrive, 0.0, "the front reached the boat")
	assert_gt(reef_at, 0.0, "reefed")
	assert_lt(reef_at, arrive - 5.0, "reef 1 is in before the front arrives")


# --- skip time ---


func test_a_squall_close_stops_a_skip() -> void:
	var sq: Squalls = _make(10.0)
	Clock.game_time = 1000.0
	sq.tick(0.0)
	assert_eq(sq.skip_check(), "", "none about")
	sq.spawn_now(2000.0)
	var msg: String = sq.skip_check()
	assert_eq(msg, "Skip stopped: a squall is close")
	sq.cells.clear()
	sq.spawn_now(3900.0).radius = 200.0
	assert_eq(sq.skip_check(), "", "3.7 km off: no stop")
	# a skip step moves it in: 600 game s = 50 real s at 4 m/s = 200 m per step
	var steps: int = 0
	while sq.skip_check() == "" and steps < 100:
		Clock.skip_game_seconds(600.0)
		steps += 1
	assert_between(steps, 3, 10, "the squall closes in while the game time skips")


func test_world_has_squalls_and_the_gust_pill() -> void:
	Clock.paused = false
	Game.set_seed("1234")
	var w: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	w.set("region_path", "")
	add_child_autofree(w)
	await wait_process_frames(2)
	var sq: Squalls = w.get("squalls")
	assert_not_null(sq)
	assert_eq(Squalls.main, sq)
	assert_true(Wind.main.extra_fields.size() >= 1, "the wind layer is in")
	assert_true(
		(w.get("skip_checks") as Array[Callable]).has(sq.skip_check), "the skip check is in"
	)
	var hud: Hud = w.call("hud")
	assert_not_null(hud.gust_pill)
	assert_eq(hud.gust_pill.get_parent(), hud.slot_gust)
	var cell: SquallCell = sq.spawn_now(1000.0)
	cell.radius = 300.0
	await wait_process_frames(3)
	assert_eq(sq._visuals.size(), 1, "a cell has its visual")
	var sv: SquallVisual = sq._visuals[cell]
	assert_not_null(sv.base)
	assert_not_null(sv.curtain)
	assert_almost_eq(sv.position.z, cell.center.y, 5.0, "the visual follows the cell")


# --- save and load ---


func test_save_and_load_mid_crossing() -> void:
	var rec_a: Array[float] = []
	var rec_b: Array[float] = []
	var sq: Squalls = _make(18.0, 0.8)
	var c: SquallCell = sq.spawn_now(700.0)
	c.radius = 400.0
	for i in 30 * 60:
		Wind.main.step(DT)
		sq.tick(DT)
	assert_gt(sq.rain_boost_at(Vector2.ZERO) + c.factor_at(Vector2.ZERO).x, 0.0)
	var wind_d: Dictionary = Wind.main.to_dict()
	var sq_d: Dictionary = sq.to_dict()
	var json: Dictionary = JSON.parse_string(JSON.stringify(sq_d)) as Dictionary  # JSON-safe
	for i in 120 * 60:
		Wind.main.step(DT)
		sq.tick(DT)
		if i % 6 == 0:
			rec_a.append(Wind.main.speed_from_at(Vector2.ZERO).x)
	# a fresh run restored from the save
	Wind.main = Wind.new(SEED, 0.0, 18.0 * KN, 0.8)
	var sq2 := Squalls.new()
	add_child_autofree(sq2)
	sq2.visuals_on = false
	sq2.setup(Wind.main)
	Wind.main.from_dict(wind_d)
	sq2.from_dict(json)
	for i in 120 * 60:
		Wind.main.step(DT)
		sq2.tick(DT)
		if i % 6 == 0:
			rec_b.append(Wind.main.speed_from_at(Vector2.ZERO).x)
	assert_eq(rec_a.size(), rec_b.size())
	var worst: float = 0.0
	for i in rec_a.size():
		worst = maxf(worst, absf(rec_a[i] - rec_b[i]))
	gut.p("save/load: worst difference %.6f m/s over 120 s" % worst)
	assert_lt(worst, 1e-4, "the wind at the boat matches an unbroken run")
	assert_eq(sq2.cells.size(), sq.cells.size())
