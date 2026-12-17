extends GutTest
## Issue #70: the forecast board's data (the plan's kinds, one rung off about 10% of the time,
## the wind from the weather table), the hurricane line and warning lead, 3-hour alignment, and
## the board's two layouts.

const KN: float = 0.514444
const SEED: int = 1234 + Game.RNG_WEATHER
const H: float = 3600.0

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
	Clock.game_time = 8.0 * H
	Clock.sim_time = 0.0
	Wind.main = Wind.new(7, deg_to_rad(75.0), 11.0 * KN, 0.6)


func after_each() -> void:
	Clock.from_dict(_clock)
	Clock.day_rate = _rate
	Wind.main = _wind


func _weather(cfg: WeatherConfig = null) -> Weather:
	var w := Weather.new()
	if cfg != null:
		w.config = cfg
	add_child_autofree(w)
	w.setup(SEED)
	return w


## Moves the game clock to the next plan step and lets the weather take it.
func _step(w: Weather) -> void:
	Clock.game_time = float(w.plan.steps[0]["at_game_time"])
	w.tick(0.0)


func test_forecast_matches_the_outcome_85_to_95_percent_one_rung_off_otherwise() -> void:
	var w := _weather()
	var said: Dictionary = {}  # block start -> forecast kind, read when the block was 21 h ahead
	var matched: int = 0
	var compared: int = 0
	var off_by_one: bool = true
	while compared < 200:
		var bl: Array[Dictionary] = ForecastBoard.blocks(w, Clock.game_time)
		var last: Dictionary = bl[-1]
		said[roundi(float(last["start"]))] = last["kind"]
		_step(w)
		var now: int = roundi(ForecastBoard.block_start(Clock.game_time))
		if said.has(now):
			compared += 1
			var f: StringName = said[now]
			if f == w.target.id:
				matched += 1
			elif absi(WeatherPlan.index_of(f) - WeatherPlan.index_of(w.target.id)) != 1:
				off_by_one = false
	var share: float = float(matched) / float(compared)
	assert_between(share, 0.85, 0.95, "forecast right %.1f%% of 200 blocks" % (share * 100.0))
	assert_true(off_by_one, "every wrong block is exactly one rung off")


func test_a_block_keeps_its_forecast_as_it_comes_closer() -> void:
	var w := _weather()
	var before: Array[Dictionary] = ForecastBoard.blocks(w, Clock.game_time)
	_step(w)
	var after: Array[Dictionary] = ForecastBoard.blocks(w, Clock.game_time)
	for i in range(1, before.size()):
		assert_eq(after[i - 1]["kind"], before[i]["kind"])
		assert_almost_eq(float(after[i - 1]["start"]), float(before[i]["start"]), 1e-3)


func test_same_seed_same_board() -> void:
	var a: Array[Dictionary] = ForecastBoard.blocks(_weather(), Clock.game_time)
	var b: Array[Dictionary] = ForecastBoard.blocks(_weather(), Clock.game_time)
	assert_eq(str(a), str(b))


func test_hurricane_never_shown_without_the_warning_line_and_warned_24_h_ahead() -> void:
	var cfg: WeatherConfig = (load(Weather.CONFIG_PATH) as WeatherConfig).duplicate()
	cfg.mix = {&"sunny": 0.3, &"rain": 0.2, &"stormy": 0.2, &"hurricane": 0.3}
	var w := _weather(cfg)
	var leads: Array[float] = []
	w.hurricane_warning.connect(func(at: float) -> void: leads.append(at - Clock.game_time))
	var shown: int = 0
	var unwarned: int = 0
	for i in 400:
		_step(w)
		var bl: Array[Dictionary] = ForecastBoard.blocks(w, Clock.game_time)
		for b: Dictionary in bl:
			if b["kind"] == WeatherPlan.HURRICANE:
				shown += 1
				if ForecastBoard.hurricane_line(w, bl) == "":
					unwarned += 1
	assert_gt(shown, 0, "the run had hurricanes on the board")
	assert_eq(unwarned, 0, "a hurricane block always comes with the red line")
	assert_gt(leads.size(), 0)
	for lead: float in leads:
		assert_true(lead >= 24.0 * H - 1e-3, "warned %.1f h ahead" % (lead / H))


func test_hurricane_line_text() -> void:
	var w := _weather()
	assert_eq(ForecastBoard.hurricane_line(w, ForecastBoard.blocks(w, Clock.game_time)), "")
	w.force_hurricane_warning()
	var bl: Array[Dictionary] = ForecastBoard.blocks(w, Clock.game_time)
	var line: String = ForecastBoard.hurricane_line(w, bl)
	assert_string_contains(line, "Hurricane warning")
	assert_string_contains(line, ForecastBoard.clock_hhmm(w.warning_at))
	# warned 24 h ahead: just past the board's 8 blocks, on it from the next block
	_step(w)
	bl = ForecastBoard.blocks(w, Clock.game_time)
	assert_eq(bl[-1]["kind"], WeatherPlan.HURRICANE)
	assert_ne(ForecastBoard.hurricane_line(w, bl), "")


func test_blocks_align_to_3_hour_game_boundaries() -> void:
	var w := _weather()
	Clock.game_time = 8.0 * H + 1234.0
	var bl: Array[Dictionary] = ForecastBoard.blocks(w, Clock.game_time)
	assert_eq(bl.size(), 8)
	assert_almost_eq(float(bl[0]["start"]), 6.0 * H, 1e-3)
	for i in bl.size():
		var s: float = float(bl[i]["start"])
		assert_almost_eq(fposmod(s, 3.0 * H), 0.0, 1e-3)
		assert_almost_eq(float(bl[i]["end"]) - s, 3.0 * H, 1e-3)
	assert_eq(ForecastBoard.range_text(bl[0]), "06–09")
	assert_eq(ForecastBoard.range_text(bl[6]), "00–03")
	var board := ForecastBoard.new()
	add_child_autofree(board)
	board.show_from(Clock.game_time)
	assert_eq(board.title(), "Forecast · issued 06:00")


func test_wind_comes_from_the_weather_table() -> void:
	var w := _weather()
	var cfg: WeatherConfig = w.plan.config
	for b: Dictionary in ForecastBoard.blocks(w, Clock.game_time):
		var k: WeatherKind = w.kind(b["kind"])
		var breeze: float = ForecastBoard.breeze_kn(float(b["start"]), 3.0 * H)
		var speed: float = k.wind_kn + breeze
		assert_almost_eq(float(b["speed_kn"]), speed, 1e-4)
		assert_almost_eq(float(b["speed_hi"]) - float(b["speed_kn"]), cfg.forecast_spread_kn, 1e-4)
		assert_almost_eq(
			float(b["gust_kn"]), speed * (1.0 + cfg.forecast_gust_factor * k.gustiness), 1e-4
		)
		assert_eq(b["squalls"], k.index >= 3)
	assert_eq(ForecastBoard.dir_key(40.0), "DIR_NE")
	assert_eq(ForecastBoard.dir_key(350.0), "DIR_N")
	assert_eq(ForecastBoard.dir_key(200.0), "DIR_S")


func test_the_current_block_shows_the_weather_in_force() -> void:
	var w := _weather()
	_step(w)
	var b: Dictionary = ForecastBoard.blocks(w, Clock.game_time)[0]
	var f: Dictionary = w.plan.forecast_step(
		{
			"at_game_time": ForecastBoard.block_start(Clock.game_time),
			"kind": w.target.id,
			"wind_from_deg": w.step_wind_from_deg
		}
	)
	assert_eq(b["kind"], f["kind"])
	assert_almost_eq(float(b["wind_from_deg"]), w.step_wind_from_deg, 1e-4)


func test_board_layouts_fit() -> void:
	var w := _weather()
	w.force_hurricane_warning()
	var grid := ForecastBoard.new()
	grid.size = Vector2(712.0, 10.0)
	add_child_autofree(grid)
	grid.show_from(Clock.game_time)
	assert_eq(grid.data.size(), 8)
	assert_ne(grid.alert, "")
	assert_lt(grid.custom_minimum_size.y, 320.0, "two rows of 4 fit under the fuel and repair rows")
	var list := ForecastBoard.new()
	list.layout = ForecastBoard.Layout.LIST
	add_child_autofree(list)
	list.show_from(Clock.game_time)
	assert_eq(list.size.x, ForecastBoard.LIST_W)
	assert_lt(list.size.y, 800.0 - 70.0 - 24.0 - 150.0, "clears the top strip and the tide table")


# --- #118: the sea line ---


func test_sea_lines_with_big_seas_on() -> void:
	var w := _weather()
	assert_eq(ForecastBoard.sea_text(ForecastBoard.blocks(w, Clock.game_time)[0]), "", "off: none")
	Waves.start_swell(w, 5)
	var from: float = Clock.game_time
	for i: int in w.plan.steps.size():
		w.plan.steps[i]["kind"] = &"cloudy"
		w.plan.steps[i]["wind_from_deg"] = 90.0
	var bl: Array[Dictionary] = ForecastBoard.blocks(w, from)
	for b: Dictionary in bl:
		assert_almost_eq(float(b["sea_m"]), w.kind(b["kind"]).sea_height_m, 1e-6)
	assert_eq(ForecastBoard.high_seas_line(bl, from), "")
	bl[5]["sea_m"] = 9.0
	bl[5]["wind_from_deg"] = 90.0
	assert_eq(ForecastBoard.sea_text(bl[5]), "Seas to 9 m from E")
	var at: String = ForecastBoard.clock_hhmm(float(bl[5]["start"]) - 6.0 * H)
	assert_eq(ForecastBoard.high_seas_line(bl, from), "Very high seas: 9 m, building from " + at)
	bl[0]["sea_m"] = 9.0
	assert_eq(ForecastBoard.high_seas_line(bl, from), "Very high seas now: 9 m")
	Waves.stop_swell()


func test_the_hurricane_on_the_board_is_the_one_that_comes() -> void:
	var w := _weather()
	Waves.start_swell(w, 5)
	w.force_hurricane_warning()
	var line: String = ForecastBoard.hurricane_line(w, ForecastBoard.blocks(w, Clock.game_time))
	var at: float = w.warning_at
	_step(w)
	var told: float = float(ForecastBoard.blocks(w, Clock.game_time)[-1]["sea_m"])
	while w.target.id != &"hurricane":
		_step(w)
	assert_almost_eq(Clock.game_time, at, 1.0)
	var came: float = Waves.swell.target_height(w, Clock.game_time)
	assert_eq(told, came)
	assert_string_contains(line, "seas to %d m" % roundi(came))
	assert_gt(came, 17.9)
	var grid := ForecastBoard.new()
	grid.size = Vector2(712.0, 10.0)
	add_child_autofree(grid)
	grid.show_from(Clock.game_time)
	assert_lt(grid.custom_minimum_size.y, 330.0)
	Waves.stop_swell()
