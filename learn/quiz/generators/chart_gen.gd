extends RefCounted
## C3 (ticket 63): bearing and distance questions on a chart spot (data/quiz/chart_spots.tres)
## named by ctx "spot": from the red dot to the ringed mark, the magnetic bearing (PlotLayer's
## words, the region's variation) and the distance in nautical miles (1 minute of latitude =
## 1 nm). Without a spot it makes none, so the bank's fixed questions are used.


func make(count: int, rng: RandomNumberGenerator, ctx: Dictionary) -> Array[QuizQuestion]:
	var out: Array[QuizQuestion] = []
	var s: Variant = QuizImage.spot(StringName(ctx.get("spot", &"")))
	if s == null:
		return out
	var d: Dictionary = s
	for n: int in count:
		var q: QuizQuestion = bearing_question(d, rng) if n % 2 == 0 else distance_question(d, rng)
		q.image_kind = &"chart"
		q.image_arg = StringName(d["id"])
		out.append(q)
	return out


## Magnetic bearing (degrees) from the spot's red dot to its mark.
static func bearing_m(d: Dictionary) -> float:
	var a: Vector2 = d["from"]
	var b: Vector2 = d["mark_pos"]
	var t: float = rad_to_deg(atan2(b.x - a.x, -(b.y - a.y)))
	return fposmod(t - NavUtil.variation_deg(), 360.0)


static func bearing_question(d: Dictionary, rng: RandomNumberGenerator) -> QuizQuestion:
	var m: float = bearing_m(d)
	var right: String = PlotLayer.deg_m_text(m)
	var pool: Array[String] = []
	for off: float in [180.0, 30.0, -30.0, 90.0, -60.0]:
		pool.append(PlotLayer.deg_m_text(fposmod(m + off, 360.0)))
	return QuizGenUtil.question(
		&"chart_bearing",
		[&"chart", &"bearing"],
		"QZ_GEN_CHART_BEARING",
		QuizGenUtil.tr_s("QZ_GEN_CHART_BEARING"),
		QuizGenUtil.four(right, pool, rng),
		QuizGenUtil.tr_s("QZ_GEN_CHART_BEARING_EXPLAIN") % right,
		"NOAA Chart No. 1"
	)


static func distance_question(d: Dictionary, rng: RandomNumberGenerator) -> QuizQuestion:
	var a: Vector2 = d["from"]
	var b: Vector2 = d["mark_pos"]
	var m: float = a.distance_to(b)
	var right: String = PlotLayer.nm_text(m)
	var pool: Array[String] = []
	for k: float in [0.5, 2.0, 1.5, 3.0]:
		pool.append(PlotLayer.nm_text(m * k))
	return QuizGenUtil.question(
		&"chart_distance",
		[&"chart", &"distance"],
		"QZ_GEN_CHART_DISTANCE",
		QuizGenUtil.tr_s("QZ_GEN_CHART_DISTANCE"),
		QuizGenUtil.four(right, pool, rng),
		QuizGenUtil.tr_s("QZ_GEN_CHART_DISTANCE_EXPLAIN") % right,
		"seamanship"
	)
