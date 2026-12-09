extends RefCounted
## C11 (ticket 63): questions from the lesson's forecast board (ticket 40). ctx "forecast" is
## ForecastBoard.blocks(...) (else the blocks of Weather.main at Clock.game_time): the wind for
## one of the coming blocks (wrong options: the other blocks' winds), and the worst weather in
## the next 12 game hours (wrong options: other weather kinds).

const KINDS: Array[StringName] = [
	&"sunny", &"partly_cloudy", &"cloudy", &"rain", &"stormy", &"hurricane"
]
const AHEAD_H: float = 12.0


func make(count: int, rng: RandomNumberGenerator, ctx: Dictionary) -> Array[QuizQuestion]:
	var out: Array[QuizQuestion] = []
	var bl: Array[Dictionary] = []
	for b: Variant in ctx.get("forecast", []):
		bl.append(b)
	if bl.is_empty() and Weather.main != null:
		bl = ForecastBoard.blocks(Weather.main, Clock.game_time)
	if bl.size() < 2:
		return out
	for n: int in count:
		if n % 2 == 0:
			out.append(wind_question(bl, rng))
		else:
			out.append(worst_question(bl, rng))
	return out


static func wind_text(b: Dictionary) -> String:
	var dir: String = QuizGenUtil.tr_s(ForecastBoard.dir_key(float(b["wind_from_deg"])))
	return QuizGenUtil.tr_s("QZ_GEN_WIND") % [dir, ForecastBoard.speed_text(b)]


static func wind_question(bl: Array[Dictionary], rng: RandomNumberGenerator) -> QuizQuestion:
	var i: int = rng.randi_range(1, bl.size() - 1)
	var b: Dictionary = bl[i]
	var right: String = wind_text(b)
	var pool: Array[String] = []
	for j: int in bl.size():
		if j != i:
			pool.append(wind_text(bl[j]))
	# Too few different winds on the board: the same speed from other quarters, other speeds.
	for turn: float in [90.0, 180.0, 270.0]:
		var v: Dictionary = b.duplicate()
		v["wind_from_deg"] = float(b["wind_from_deg"]) + turn
		pool.append(wind_text(v))
	for add: float in [8.0, -6.0]:
		var v: Dictionary = b.duplicate()
		v["speed_lo"] = maxf(0.0, float(b["speed_lo"]) + add)
		v["speed_hi"] = maxf(4.0, float(b["speed_hi"]) + add)
		pool.append(wind_text(v))
	var opts: Array[String] = QuizGenUtil.four(right, pool.slice(0, bl.size() - 1), rng)
	if opts.size() < 4:
		opts = QuizGenUtil.four(right, pool, rng)
	var when: String = ForecastBoard.range_text(b)
	return QuizGenUtil.question(
		&"forecast_wind",
		[&"forecast"],
		"QZ_GEN_FORECAST_WIND",
		QuizGenUtil.tr_s("QZ_GEN_FORECAST_WIND") % when,
		opts,
		QuizGenUtil.tr_s("QZ_GEN_FORECAST_WIND_EXPLAIN") % [when, right],
		"NOAA marine forecast"
	)


static func kind_label(id: StringName) -> String:
	var path: String = "res://data/weather/%s.tres" % id
	var k: WeatherKind = load(path) as WeatherKind if ResourceLoader.exists(path) else null
	return QuizGenUtil.tr_s(k.label_key) if k != null else String(id)


static func worst_question(bl: Array[Dictionary], rng: RandomNumberGenerator) -> QuizQuestion:
	var t0: float = float(bl[0]["start"])
	var worst: int = -1
	for b: Dictionary in bl:
		if float(b["start"]) >= t0 + AHEAD_H * 3600.0 - 1.0:
			break
		worst = maxi(worst, KINDS.find(StringName(b["kind"])))
	worst = maxi(worst, 0)
	var right: String = kind_label(KINDS[worst])
	var pool: Array[String] = []
	for k: StringName in KINDS:
		if k != KINDS[worst]:
			pool.append(kind_label(k))
	return QuizGenUtil.question(
		&"forecast_worst",
		[&"forecast"],
		"QZ_GEN_FORECAST_WORST",
		QuizGenUtil.tr_s("QZ_GEN_FORECAST_WORST"),
		QuizGenUtil.four(right, pool, rng),
		QuizGenUtil.tr_s("QZ_GEN_FORECAST_WORST_EXPLAIN") % right,
		"NOAA marine forecast"
	)
