extends RefCounted
## K2 (ticket 63): "Which point of sail is this?" for the hold just completed (ctx "point", one
## of PointsOfSailChecker.POINTS; a random one without it), the right point and 3 others.


func make(count: int, rng: RandomNumberGenerator, ctx: Dictionary) -> Array[QuizQuestion]:
	var out: Array[QuizQuestion] = []
	var points: Array[StringName] = PointsOfSailChecker.POINTS
	for n: int in count:
		var p: StringName = StringName(ctx.get("point", &""))
		if not points.has(p) or n > 0:
			p = points[rng.randi_range(0, points.size() - 1)]
		var others: Array[String] = []
		for o: StringName in points:
			if o != p:
				others.append(QuizGenUtil.tr_s(PointsOfSailChecker.POINT_KEYS[o]))
		var right: String = QuizGenUtil.tr_s(PointsOfSailChecker.POINT_KEYS[p])
		var key: String = "QZ_GEN_POS_" + String(p).to_upper()
		out.append(
			QuizGenUtil.question(
				StringName("pos_" + String(p)),
				[&"point_of_sail"],
				"QZ_GEN_POS_STEM",
				QuizGenUtil.tr_s("QZ_GEN_POS_STEM"),
				QuizGenUtil.four(right, others, rng),
				QuizGenUtil.tr_s(key + "_EXPLAIN"),
				"seamanship"
			)
		)
	return out
