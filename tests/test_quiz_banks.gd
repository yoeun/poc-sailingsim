extends GutTest
## Ticket 63: every quiz bank loads and meets the ticket's minimum size; every question has 4
## distinct non-empty options, an explanation, a source and text keys in quiz_en.csv; short
## enough stems (120) and options (50); its picture exists (boat part in PartTags, lights PNG,
## knot SVG, mark kind, chart spot); the generators make valid questions.

const CSV := "res://data/text/quiz_en.csv"
## bank -> minimum fixed questions
const SIZES: Dictionary = {
	&"boat_parts": 39,
	&"safety_rules": 40,
	&"marks": 20,
	&"chart": 9,
	&"night_lights": 14,
	&"emergencies": 20,
	&"knots_gear": 40,
	&"points_of_sail": 0,
	&"forecast": 0,
}
const GENERATED: Array[StringName] = [&"points_of_sail", &"forecast", &"chart"]

var _keys: Dictionary = {}


func before_all() -> void:
	var f := FileAccess.open(CSV, FileAccess.READ)
	assert_not_null(f)
	f.get_csv_line()
	while not f.eof_reached():
		var row: PackedStringArray = f.get_csv_line()
		if row.size() >= 2 and row[0] != "":
			_keys[row[0]] = row[1]


func _check(q: QuizQuestion, where: String, need_keys: bool) -> void:
	var w: String = "%s/%s" % [where, q.id]
	assert_eq(q.option_count(), 4, w + " has 4 options")
	var seen: Dictionary = {}
	for i: int in q.option_count():
		var o: String = q.option(i)
		assert_ne(o, "", w + " option %d empty" % i)
		assert_false(seen.has(o), w + " duplicate option " + o)
		seen[o] = true
		assert_true(o.length() <= 50, w + " option over 50: " + o)
	assert_ne(q.explain(), "", w + " explanation")
	assert_ne(q.source, "", w + " source")
	assert_true(q.stem().length() <= 120, w + " stem over 120")
	if need_keys:
		for k: String in [q.stem_key, q.explain_key] + q.option_keys:
			assert_true(_keys.has(k), w + " key in quiz_en.csv: " + k)
		assert_ne(q.stem(), q.stem_key, w + " stem translated")
	assert_true(
		QuizImage.has_image(q.image_kind, q.image_arg),
		w + " picture %s/%s" % [q.image_kind, q.image_arg]
	)


func test_banks_load_and_are_valid() -> void:
	for id: StringName in SIZES:
		var b: QuizBank = QuizBank.load_bank(id)
		assert_not_null(b, "bank %s" % id)
		if b == null:
			continue
		assert_eq(b.id, id)
		assert_true(_keys.has(b.title_key), "%s title" % id)
		assert_true(b.questions.size() >= int(SIZES[id]), "%s has %d" % [id, b.questions.size()])
		assert_eq(b.generator != null, GENERATED.has(id), "%s generator" % id)
		var ids: Dictionary = {}
		for q: QuizQuestion in b.questions:
			assert_false(ids.has(q.id), "%s unique id %s" % [id, q.id])
			ids[q.id] = true
			_check(q, String(id), true)


func test_boat_parts_cover_every_part() -> void:
	var b: QuizBank = QuizBank.load_bank(&"boat_parts")
	var args: Array[StringName] = []
	for q: QuizQuestion in b.questions:
		assert_eq(q.image_kind, &"boat_part")
		assert_true(PartTags.has(q.image_arg), "PartTags has %s" % q.image_arg)
		args.append(q.image_arg)
	for p: StringName in PartTags.ids():
		assert_true(args.has(p), "a question for %s" % p)
	assert_eq(PartTags.ids().size(), 39)


func test_lights_pictures_one_each() -> void:
	var b: QuizBank = QuizBank.load_bank(&"night_lights")
	var args: Array[StringName] = []
	for q: QuizQuestion in b.questions:
		assert_eq(q.image_kind, &"lights")
		args.append(q.image_arg)
	for l: StringName in QuizImage.LIGHTS:
		assert_true(ResourceLoader.exists(QuizImage.lights_path(l)), "PNG " + String(l))
		assert_true(args.has(l), "question for " + String(l))
	assert_eq(QuizImage.LIGHTS.size(), 14)


func test_knot_svgs_import() -> void:
	for k: StringName in QuizImage.KNOTS:
		var t: Texture2D = load(QuizImage.knot_path(k)) as Texture2D
		assert_not_null(t, "knot " + String(k))
		if t != null:
			assert_eq(t.get_size(), Vector2(512, 512))
		var f := FileAccess.open(QuizImage.knot_path(k), FileAccess.READ)
		assert_false(f.get_as_text().contains("<text"), String(k) + " has no <text>")


func test_point_of_sail_generator() -> void:
	var b: QuizBank = QuizBank.load_bank(&"points_of_sail")
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	for p: StringName in PointsOfSailChecker.POINTS:
		var qs: Array[QuizQuestion] = b.generate(1, rng, {"point": p})
		assert_eq(qs.size(), 1)
		_check(qs[0], "points_of_sail", false)
		assert_eq(qs[0].option(0), tr(PointsOfSailChecker.POINT_KEYS[p]))


func _blocks() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var kinds: Array[StringName] = [
		&"sunny", &"partly_cloudy", &"rain", &"stormy", &"cloudy", &"sunny", &"sunny", &"rain"
	]
	for i: int in 8:
		(
			out
			. append(
				{
					"start": 36000.0 + i * 10800.0,
					"end": 46800.0 + i * 10800.0,
					"kind": kinds[i],
					"wind_from_deg": 60.0 + 20.0 * i,
					"speed_kn": 10.0 + i,
					"speed_lo": 8.0 + i,
					"speed_hi": 12.0 + i,
					"gust_kn": 15.0 + i,
					"squalls": false,
				}
			)
		)
	return out


func test_forecast_generator() -> void:
	var b: QuizBank = QuizBank.load_bank(&"forecast")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var qs: Array[QuizQuestion] = b.generate(2, rng, {"forecast": _blocks()})
	assert_eq(qs.size(), 2)
	for q: QuizQuestion in qs:
		_check(q, "forecast", false)
	assert_eq(qs[1].option(0), tr("WX_STORMY"), "worst in the next 12 h (blocks 0-3)")


func test_chart_generator() -> void:
	var b: QuizBank = QuizBank.load_bank(&"chart")
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	assert_eq(b.generate(1, rng, {}).size(), 0, "no spot: the fixed questions")
	for s: Dictionary in QuizImage.spots():
		var qs: Array[QuizQuestion] = b.generate(2, rng, {"spot": s["id"]})
		assert_eq(qs.size(), 2)
		for q: QuizQuestion in qs:
			_check(q, "chart", false)
			assert_eq(q.image_kind, &"chart")
	var d: Dictionary = QuizImage.spot(&"calder_entrance")
	var m: float = load("res://learn/quiz/generators/chart_gen.gd").bearing_m(d)
	assert_true(m >= 0.0 and m < 360.0)


func test_pictures_build() -> void:
	for kind_arg: Array in [
		[&"boat_part", &"boom_vang"],
		[&"mark", &"red_nun"],
		[&"mark", &"lighthouse_night"],
		[&"day_shape", &"ball_diamond_ball"],
		[&"lights", &"nuc"],
		[&"knot", &"bowline"]
	]:
		var q := QuizQuestion.new()
		q.image_kind = kind_arg[0]
		q.image_arg = kind_arg[1]
		var c: Control = QuizImage.make(q)
		assert_not_null(c, "%s/%s" % kind_arg)
		if c != null:
			add_child_autofree(c)
			assert_eq(c.custom_minimum_size, Vector2(480, 270))
