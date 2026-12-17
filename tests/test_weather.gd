extends GutTest
## Issue #45: the weather plan (Markov roll, hurricane rules, determinism), stepping, blending,
## the wind ramp, save and load, locking, and the HUD pill and banner in a World.

const KN: float = 0.514444
const DT: float = 1.0 / 60.0
const SEED: int = 1234 + Game.RNG_WEATHER
const DAY_S: float = 86400.0
const WORLD_SCENE: String = "res://world/world.tscn"

var _clock: Dictionary
var _rate: float
var _wind: Wind


func before_each() -> void:
	_clock = Clock.to_dict()
	_rate = Clock.day_rate
	_wind = Wind.main
	Clock.paused = false
	Clock.passage_factor = 1
	Clock.day_rate = 12.0
	Clock.game_time = 8.0 * 3600.0
	Clock.sim_time = 0.0
	Wind.main = Wind.new(7, deg_to_rad(75.0), 11.0 * KN, 0.6)


func after_each() -> void:
	Clock.from_dict(_clock)
	Clock.day_rate = _rate
	Wind.main = _wind


func _weather(seed_value: int = SEED) -> Weather:
	var w := Weather.new()
	add_child_autofree(w)
	w.setup(seed_value)
	return w


## Kinds and wind directions of a plan run for n steps (each step consumed, one more rolled).
func _plan_run(seed_value: int, n: int) -> Array:
	var p := WeatherPlan.new(seed_value)
	var step: float = Weather.step_s()
	p.fill(&"sunny", step, step)
	var out: Array = []
	for i in n:
		var s: Dictionary = p.steps.pop_front()
		out.append([s["kind"], snappedf(float(s["wind_from_deg"]), 1e-4), s["at_game_time"]])
		p.append_next(step, s["kind"], float(s["at_game_time"]) + step)
	return out


func test_kinds_load_with_the_table_values() -> void:
	var w := _weather()
	assert_eq(w.kinds.size(), 6)
	var stormy: WeatherKind = w.kind(&"stormy")
	assert_eq(stormy.index, 4)
	assert_almost_eq(stormy.wind_kn, 32.0, 1e-6)
	assert_almost_eq(stormy.fog_density, 0.008, 1e-6)
	assert_almost_eq(w.kind(&"hurricane").wind_kn, 75.0, 1e-6)
	assert_almost_eq(w.kind(&"rain").rain, 0.6, 1e-6)
	assert_eq(w.plan.steps.size(), 8, "the plan reaches 24 game hours ahead")


func test_same_seed_same_plan_for_30_days() -> void:
	var n: int = 30 * 8
	var a: Array = _plan_run(SEED, n)
	var b: Array = _plan_run(SEED, n)
	var c: Array = _plan_run(SEED + 1, n)
	assert_eq(a, b, "same seed, same 30 days")
	assert_ne(a, c, "a different seed differs")


func test_long_run_follows_the_mix() -> void:
	var p := WeatherPlan.new(SEED)
	var step: float = Weather.step_s()
	var counts: Dictionary = {}
	var stays: int = 0
	var n: int = 10000
	var prev: StringName = &"sunny"
	for i in n:
		var at: float = float(i + 1) * step
		var s: Dictionary = p.roll_next(prev, at, WeatherPlan.day_of(at))
		var k: StringName = s["kind"]
		counts[k] = int(counts.get(k, 0)) + 1
		if k == prev:
			stays += 1
		prev = k
	var mix: Dictionary = p.config.mix
	for id: StringName in WeatherPlan.ORDER:
		var f: float = float(counts.get(id, 0)) / float(n)
		var want: float = float(mix[id])
		assert_between(f, want * 0.6, want * 1.4, "%s: %.3f vs the mix %.3f" % [id, f, want])
	var stay: float = float(stays) / float(n)
	assert_between(stay, 0.57, 0.63, "stay rate %.3f" % stay)


func test_hurricanes_only_after_day_3_and_always_announced() -> void:
	var w := _weather()
	var warned: Dictionary = {}  # arrival game time -> game time of the warning
	w.hurricane_warning.connect(func(at: float) -> void: warned[at] = Clock.game_time)
	var step: float = Weather.step_s()
	var hurricanes: int = 0
	for i in 200 * 8:
		var at: float = float(w.plan.steps[0]["at_game_time"])
		Clock.game_time = at
		w.tick(DT)
		if w.target.id != &"hurricane":
			continue
		hurricanes += 1
		assert_gt(WeatherPlan.day_of(at), 3, "no hurricane in game days 1-3 (step at %s)" % at)
		assert_true(warned.has(at), "hurricane at %s was announced" % at)
		if warned.has(at):
			assert_true(
				float(warned[at]) <= at - 8.0 * step + 1e-3, "announced 24 game hours ahead"
			)
	assert_gt(hurricanes, 0, "200 game days have hurricanes to check")
	gut.p("hurricane steps in 200 days: %d" % hurricanes)


## Real seconds between plan steps at a day rate.
func _step_interval(rate: float) -> float:
	Clock.day_rate = rate
	var w := _weather()
	var times: Array[float] = []
	var first: float = float(w.plan.steps[0]["at_game_time"])
	var dt: float = 0.05
	while times.size() < 3:
		Clock.advance(dt)
		w.tick(dt)
		var f: float = float(w.plan.steps[0]["at_game_time"])
		if f != first:
			times.append(Clock.sim_time)
			first = f
	return times[2] - times[1]


func test_step_interval_follows_the_day_rate() -> void:
	assert_almost_eq(_step_interval(12.0), 900.0, 0.1)
	assert_almost_eq(_step_interval(24.0), 450.0, 0.1)


func test_blend_sunny_to_stormy() -> void:
	var w := _weather()
	w.locked = true
	w.set_kind_now(&"sunny")
	w.set_kind(&"stormy")
	var t: float = 0.0
	var prev: float = w.cloud_cover
	var reached: float = -1.0
	var max_step: float = 0.0
	while t < 95.0:
		Wind.main.step(DT)
		w.tick(DT)
		t += DT
		max_step = maxf(max_step, absf(w.cloud_cover - prev))
		prev = w.cloud_cover
		if reached < 0.0 and w.cloud_cover >= 1.0 - 1e-6:
			reached = t
		if absf(t - 90.0) < DT * 0.5:
			assert_almost_eq(Wind.main.base_speed / KN, 32.0, 0.05, "wind 32 kn after 90 s")
	assert_true(max_step <= 0.03 * DT + 1e-6, "cloud cover step %.6f per tick" % max_step)
	assert_almost_eq(reached, 33.3, 0.1, "cloud cover reaches 1.0 at %.2f s" % reached)
	assert_eq(w.current.id, &"stormy")
	assert_almost_eq(w.rain, 1.0, 1e-6)
	assert_almost_eq(w.fog_density, 0.008, 1e-6)


## (target kind, wind from, cloud, rain, fog) every 10 s while 5 plan steps pass.
func _trace(w: Weather) -> Array:
	var out: Array = []
	var first: float = float(w.plan.steps[0]["at_game_time"])
	var steps: int = 0
	var n: int = 0
	while steps < 5:
		Clock.advance(DT)
		w.tick(DT)
		Wind.main.step(DT)
		n += 1
		if float(w.plan.steps[0]["at_game_time"]) != first:
			first = float(w.plan.steps[0]["at_game_time"])
			steps += 1
		if n % 600 == 0:
			(
				out
				. append(
					[
						w.target.id,
						snappedf(Wind.main.base_from, 1e-5),
						snappedf(w.cloud_cover, 1e-5),
						snappedf(w.rain, 1e-5),
						snappedf(w.fog_density, 1e-7),
					]
				)
			)
	return out


func test_save_and_load_mid_blend_matches_an_unbroken_run() -> void:
	var a := _weather()
	for i in roundi(1000.0 / DT):  # past the first step
		Clock.advance(DT)
		a.tick(DT)
		Wind.main.step(DT)
	a.set_kind(&"rain")  # mid-blend
	for i in 300:
		Clock.advance(DT)
		a.tick(DT)
		Wind.main.step(DT)
	var saved: String = JSON.stringify(
		{"weather": a.to_dict(), "clock": Clock.to_dict(), "wind": Wind.main.to_dict()}
	)
	var unbroken: Array = _trace(a)
	var d: Dictionary = JSON.parse_string(saved)
	Clock.from_dict(d["clock"])
	Wind.main = Wind.new(7, 0.0, 1.0, 0.6)
	Wind.main.from_dict(d["wind"])
	var b := _weather(99)  # a different seed: everything must come from the save
	b.from_dict(d["weather"])
	var loaded: Array = _trace(b)
	assert_eq(loaded, unbroken, "the next 5 steps and the blend match")


func test_locked_weather_does_not_change() -> void:
	var w := _weather()
	w.set_kind_now(&"cloudy")
	w.locked = true
	var changes: Array[int] = [0]
	w.kind_changed.connect(func(_k: WeatherKind) -> void: changes[0] += 1)
	for i in 2 * 8 * 4:
		Clock.game_time += 0.25 * Weather.step_s()
		w.tick(DT)
	assert_eq(changes[0], 0)
	assert_eq(w.target.id, &"cloudy")


func test_forecast_is_seeded_and_mostly_right() -> void:
	var w := _weather()
	var f1: Array[Dictionary] = w.plan.forecast(0)
	var f2: Array[Dictionary] = w.plan.forecast(0)
	assert_eq(f1, f2)
	assert_eq(f1.size(), 8)
	var off: int = 0
	var p := WeatherPlan.new(SEED)
	var step: float = Weather.step_s()
	p.fill(&"sunny", step, step)
	for k in 200:
		p.append_next(step, &"sunny", 0.0)
	var f: Array[Dictionary] = p.forecast(0)
	for i in f.size():
		if f[i]["kind"] != p.steps[i]["kind"]:
			off += 1
			var d: int = absi(
				WeatherPlan.index_of(f[i]["kind"]) - WeatherPlan.index_of(p.steps[i]["kind"])
			)
			assert_eq(d, 1, "one rung off")
		if p.steps[i]["kind"] == &"hurricane":
			assert_eq(f[i]["kind"], &"hurricane", "a hurricane is always forecast")
	assert_between(float(off) / float(f.size()), 0.04, 0.17, "about 10%% off (%d)" % off)


func test_region_mix_replaces_the_config() -> void:
	var r := RegionData.new()
	r.weather_mix = {"sunny": 1.0}
	r.prevailing_from_deg = 200.0
	var w := Weather.new()
	add_child_autofree(w)
	w.setup(SEED, r)
	for s: Dictionary in w.plan.steps:
		assert_eq(s["kind"], &"sunny", "a sunny-only region stays sunny")
		assert_between(float(s["wind_from_deg"]), 180.0, 220.0)


func test_world_pill_and_hurricane_banner() -> void:
	var world: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	world.set("region_path", "")
	add_child_autofree(world)
	await wait_process_frames(2)
	var w: Weather = Weather.main
	assert_not_null(w, "the World creates the weather")
	assert_eq(world.get("weather"), w)
	var hud: Hud = world.call("hud")
	assert_true(hud.weather_pill.visible)
	assert_eq(hud.weather_pill.label, tr("WX_SUNNY"))
	assert_false(hud.shelter_banner.visible)
	var msgs: Array = []
	var on_msg := func(t: String, k: StringName) -> void: msgs.append([t, k])
	Events.message.connect(on_msg)
	w.force_hurricane_warning()
	w.set_kind(&"rain")
	await wait_process_frames(2)
	Events.message.disconnect(on_msg)
	assert_true(hud.shelter_banner.visible, "Seek shelter from the warning")
	assert_eq(hud.weather_pill.label, tr("WX_RAIN"), "the pill shows the kind it changes to")
	assert_true(hud.box_rect(&"shelter").has_area())
	var kinds: Array = msgs.map(func(m: Array) -> StringName: return m[1])
	assert_has(kinds, &"alarm", "the hurricane warning is an alarm")
	assert_has(kinds, &"info", "Weather: Rain is info")
	assert_true(String(msgs[0][0]).contains("Day 2"), "warning names the day: %s" % msgs[0][0])
	Events.docked.emit(&"test")
	hud.call("_update")
	assert_false(hud.shelter_banner.visible, "no banner while docked")
	Events.cast_off.emit()
	assert_true(world.get_node("Birds").get("stormy_source").call() == false)
	w.set_kind_now(&"stormy")
	assert_true(world.get_node("Birds").get("stormy_source").call(), "birds see the storm")


## wind_varies() of a World with this mode and these flags. Where it varies, the pattern is the
## first layer with the weather's kind; where not, neither the pattern nor the islands' flow is on,
## so velocity_at is the wind from before #120 (test_wind's test_no_pattern_is_todays_wind). One
## World at a time (they share the Seabed).
func _varies(mode: StringName, region: bool, flags: Dictionary) -> bool:
	Game.mode = mode
	var world: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	world.set("region_path", RegionIndex.default_path() if region else "")
	for k: String in flags:
		world.set(k, flags[k])
	add_child(world)
	var varies: bool = world.call("wind_varies")
	var pat: WindPattern = Wind.main.pattern
	assert_eq(pat != null, varies, "a pattern exactly when the wind varies")
	assert_eq(world.get("island_flow") != null, varies, "the islands' flow too")
	if pat != null:
		assert_eq(Wind.main.extra_fields[0], pat.field, "the pattern is the first layer")
		assert_eq(pat.kind(), Weather.main.target.id, "and has the weather's kind")
	world.queue_free()
	await wait_process_frames(1)
	return varies


## #120: on in the player's Cruise game; off in Learn, the menu, open water and test Worlds.
func test_wind_varies_only_where_it_should() -> void:
	var mode: StringName = Game.mode
	var game: Dictionary = {"force_game_start": true}
	assert_true(await _varies(&"cruise", true, game), "Cruise in a region")
	assert_false(await _varies(&"learn", true, game), "Learn")
	var menu: Dictionary = {"force_game_start": true, "attract": true}
	assert_false(await _varies(&"cruise", true, menu), "the menu's background sail")
	assert_false(await _varies(&"cruise", false, game), "open water")
	assert_false(await _varies(&"cruise", true, {}), "a plain scenario or test World")
	Game.mode = mode
