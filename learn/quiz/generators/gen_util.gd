class_name QuizGenUtil
extends RefCounted
## Helpers for the quiz generators (ticket 63).


## A generated question: the stem, the right option first, the explanation (all already
## translated text; the keys are kept for reference).
static func question(
	id: StringName,
	tags: Array[StringName],
	stem_key: String,
	stem: String,
	opts: Array[String],
	explain: String,
	source: String
) -> QuizQuestion:
	var q := QuizQuestion.new()
	q.id = id
	q.tags = tags
	q.stem_key = stem_key
	q.stem_text = stem
	q.option_texts = opts
	q.option_keys = ["", "", "", ""]
	q.explain_key = stem_key + "_EXPLAIN"
	q.explain_text = explain
	q.source = source
	return q


## `right` plus distinct wrong options from `pool` (in rng order) until there are 4; returns
## fewer when the pool runs out.
static func four(right: String, pool: Array[String], rng: RandomNumberGenerator) -> Array[String]:
	var out: Array[String] = [right]
	var p: Array[String] = pool.duplicate()
	for i: int in range(p.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var t: String = p[i]
		p[i] = p[j]
		p[j] = t
	for s: String in p:
		if out.size() >= 4:
			break
		if s != "" and not out.has(s):
			out.append(s)
	return out


static func tr_s(key: String) -> String:
	return TranslationServer.translate(key)
