class_name QuizBank
extends Resource
## A bank of quiz questions (ticket 63): data/quiz/<id>.tres. A generator script (a class with
## a static or instance `make(count, rng, ctx) -> Array[QuizQuestion]`) builds questions from
## the lesson's data (points of sail, the forecast board, chart spots); with fixed questions as
## well, the generated ones come first.

const DIR: String = "res://data/quiz/"

@export var id: StringName
@export var title_key: String
@export var questions: Array[QuizQuestion] = []
@export var generator: Script


static func path_for(bank_id: StringName) -> String:
	return DIR + String(bank_id) + ".tres"


static func load_bank(bank_id: StringName) -> QuizBank:
	var p: String = path_for(bank_id)
	if not ResourceLoader.exists(p):
		return null
	return load(p) as QuizBank


## Fixed questions kept by a filter: { "tags": [..] } keeps questions with any of these tags.
func filtered(filter: Dictionary) -> Array[QuizQuestion]:
	var tags: Array = filter.get("tags", [])
	var out: Array[QuizQuestion] = []
	for q: QuizQuestion in questions:
		if tags.is_empty() or q.has_tag(tags):
			out.append(q)
	return out


## Questions from the generator (empty without one).
func generate(count: int, rng: RandomNumberGenerator, ctx: Dictionary) -> Array[QuizQuestion]:
	var out: Array[QuizQuestion] = []
	if generator == null or count <= 0:
		return out
	var g: Object = generator.new()
	var made: Array = g.call(&"make", count, rng, ctx)
	for q: Variant in made:
		if q is QuizQuestion:
			out.append(q)
	return out
